import {
  existsSync,
  mkdirSync,
  readFileSync,
  renameSync,
  writeFileSync,
} from "node:fs";
import { createHash } from "node:crypto";
import { dirname, resolve } from "node:path";
import {
  FitMergeError,
  inspectFitStage,
  isMergedTriathlonFit,
  mergeTriathlonFits,
  type FitInput,
} from "./fitMerger.js";
import type { IntervalsActivity } from "./intervalsApi.js";

const POLL_LOOKBACK_DAYS = 3;
const TRIATHLON_SPORTS = ["swimming", "cycling", "running"] as const;
const MULTISPORT_SPORTS = [
  "swimming",
  "transition",
  "cycling",
  "transition",
  "running",
] as const;
const MAX_STAGE_GAP_MS = 90 * 60 * 1000;
const MAX_RACE_DURATION_MS = 24 * 60 * 60 * 1000;

export interface IntervalsAutomationApi {
  listActivities(oldest: string, newest: string): Promise<IntervalsActivity[]>;
  downloadOriginalFit(activityId: string): Promise<Buffer>;
  replaceActivityFit(activityId: string, fit: Buffer): Promise<void>;
  deleteActivity(activityId: string): Promise<void>;
}

export interface TriathlonActivityGroup {
  date: string;
  activities: IntervalsActivity[];
  signature: string;
}

export interface PendingMerge {
  date: string;
  targetActivityId: string;
  activityIds: string[];
  sourceActivityIds: string[];
  merged: boolean;
}

export interface AutomationState {
  pendingMerges: Record<string, PendingMerge>;
  completedGroups: string[];
}

export interface AutomationStateStore {
  load(): AutomationState;
  save(state: AutomationState): void;
}

export interface AutomationOptions {
  api: IntervalsAutomationApi;
  stateStore: AutomationStateStore;
  dryRun: boolean;
  deleteSourceActivities: boolean;
  backupDirectory?: string;
  now?: Date;
  logger?: Pick<Console, "log" | "error">;
}

export class FileAutomationStateStore implements AutomationStateStore {
  private readonly path: string;

  constructor(path: string) {
    this.path = resolve(path);
  }

  load(): AutomationState {
    if (!existsSync(this.path)) {
      return { pendingMerges: {}, completedGroups: [] };
    }

    const parsed: unknown = JSON.parse(readFileSync(this.path, "utf8"));
    if (
      parsed == null ||
      typeof parsed !== "object" ||
      !("pendingMerges" in parsed) ||
      !("completedGroups" in parsed) ||
      parsed.pendingMerges == null ||
      typeof parsed.pendingMerges !== "object" ||
      !Array.isArray(parsed.completedGroups) ||
      !parsed.completedGroups.every((item) => typeof item === "string") ||
      !Object.values(parsed.pendingMerges).every(isPendingMerge)
    ) {
      throw new Error(`O estado salvo em ${this.path} está inválido.`);
    }

    return parsed as AutomationState;
  }

  save(state: AutomationState): void {
    mkdirSync(dirname(this.path), { recursive: true });
    const temporaryPath = `${this.path}.tmp`;
    writeFileSync(temporaryPath, JSON.stringify(state, null, 2), { mode: 0o600 });
    renameSync(temporaryPath, this.path);
  }
}

function isPendingMerge(value: unknown): value is PendingMerge {
  if (value == null || typeof value !== "object") {
    return false;
  }
  const pending = value as Record<string, unknown>;
  return (
    typeof pending.date === "string" &&
    typeof pending.targetActivityId === "string" &&
    Array.isArray(pending.activityIds) &&
    pending.activityIds.every((id) => typeof id === "string") &&
    Array.isArray(pending.sourceActivityIds) &&
    pending.sourceActivityIds.every((id) => typeof id === "string") &&
    typeof pending.merged === "boolean"
  );
}

export function findTriathlonGroups(
  activities: readonly IntervalsActivity[],
): TriathlonActivityGroup[] {
  const groupedByDate = new Map<string, IntervalsActivity[]>();
  for (const activity of activities) {
    const date = activity.start_date_local?.slice(0, 10);
    if (date == null || !/^\d{4}-\d{2}-\d{2}$/.test(date) || stageSport(activity.type) == null) {
      continue;
    }
    const sameDay = groupedByDate.get(date) ?? [];
    sameDay.push(activity);
    groupedByDate.set(date, sameDay);
  }

  const groups: TriathlonActivityGroup[] = [];
  for (const [date, sameDay] of groupedByDate) {
    const ordered = [...sameDay].sort((left, right) =>
      (left.start_date_local ?? "").localeCompare(right.start_date_local ?? ""),
    );
    const expected = ordered.length === TRIATHLON_SPORTS.length
      ? TRIATHLON_SPORTS
      : ordered.length === MULTISPORT_SPORTS.length
        ? MULTISPORT_SPORTS
        : null;
    if (
      expected == null ||
      ordered.some((activity, index) => stageSport(activity.type) !== expected[index]) ||
      hasDifferentDevices(ordered)
    ) {
      continue;
    }

    const ids = ordered.map(({ id }) => String(id));
    groups.push({
      date,
      activities: ordered,
      signature: `${date}:${ids.join(":")}`,
    });
  }
  return groups;
}

export async function runAutomationCycle(options: AutomationOptions): Promise<void> {
  const logger = options.logger ?? console;
  const state = options.stateStore.load();

  if (!options.dryRun) {
    for (const [signature, job] of Object.entries(state.pendingMerges)) {
      if (job.merged && !options.deleteSourceActivities) {
        continue;
      }
      await finishPendingMerge(signature, job, state, options, logger);
    }
  }

  const now = options.now ?? new Date();
  const oldest = localDateOffset(now, -POLL_LOOKBACK_DAYS + 1);
  const newest = localDateOffset(now, 0);
  const activities = await options.api.listActivities(oldest, newest);
  const groups = findTriathlonGroups(activities);
  if (groups.length === 0) {
    logger.log("Nenhuma sequência completa de triatlo encontrada neste ciclo.");
  }

  for (const group of groups) {
    if (
      state.completedGroups.includes(group.signature) ||
      state.pendingMerges[group.signature] != null
    ) {
      continue;
    }

    const inputs = await downloadGroupFits(group, options.api);
    const mergedFit = mergeTriathlonFits(inputs);
    const targetActivityId = String(
      group.activities.find((activity) => stageSport(activity.type) === "swimming")!.id,
    );
    const sourceActivityIds = group.activities
      .map(({ id }) => String(id))
      .filter((id) => id !== targetActivityId);

    if (options.dryRun) {
      logger.log(
        `[DRY RUN] ${group.date}: FIT multisport validado (${group.activities.length} etapas). ` +
          `Substituiria a atividade ${targetActivityId}` +
          (options.deleteSourceActivities
            ? ` e excluiria ${sourceActivityIds.join(", ")}.`
            : "; as etapas originais seriam mantidas."),
      );
      continue;
    }

    state.pendingMerges[group.signature] = {
      date: group.date,
      targetActivityId,
      activityIds: group.activities.map(({ id }) => String(id)),
      sourceActivityIds,
      merged: false,
    };
    options.stateStore.save(state);
    await finishPendingMerge(
      group.signature,
      state.pendingMerges[group.signature]!,
      state,
      options,
      logger,
    );
  }
}

async function finishPendingMerge(
  signature: string,
  job: PendingMerge,
  state: AutomationState,
  options: AutomationOptions,
  logger: Pick<Console, "log" | "error">,
): Promise<void> {
  if (!job.merged) {
    const targetFit = await options.api.downloadOriginalFit(job.targetActivityId);
    if (isMergedTriathlonFit(targetFit)) {
      job.merged = true;
      options.stateStore.save(state);
    } else {
      const inputs = await Promise.all(
        job.activityIds.map(async (activityId): Promise<FitInput> => ({
          name: `${activityId}.fit`,
          buffer: activityId === job.targetActivityId
            ? targetFit
            : await options.api.downloadOriginalFit(activityId),
        })),
      );
      const orderedInputs = validateAndOrderFitStages(inputs);
      const mergedFit = mergeTriathlonFits(orderedInputs);
      saveFitBackups(
        job,
        signature,
        orderedInputs,
        mergedFit,
        options.backupDirectory ?? ".data/fit-backups",
      );
      await options.api.replaceActivityFit(job.targetActivityId, mergedFit);

      const verifiedFit = await options.api.downloadOriginalFit(job.targetActivityId);
      if (!isMergedTriathlonFit(verifiedFit)) {
        throw new Error(
          `A substituição da atividade ${job.targetActivityId} não foi confirmada como multisport.`,
        );
      }
      job.merged = true;
      options.stateStore.save(state);
    }
  }

  if (!options.deleteSourceActivities) {
    logger.log(
      `${job.date}: atividade ${job.targetActivityId} foi unificada; ` +
        "etapas antigas mantidas. Ative DELETE_SOURCE_ACTIVITIES=true para removê-las.",
    );
    return;
  }

  for (const activityId of job.sourceActivityIds) {
    await options.api.deleteActivity(activityId);
  }

  delete state.pendingMerges[signature];
  state.completedGroups = [...state.completedGroups, signature].slice(-500);
  options.stateStore.save(state);
  logger.log(
    `${job.date}: atividade ${job.targetActivityId} unificada e ${job.sourceActivityIds.length} etapas removidas.`,
  );
}

function saveFitBackups(
  job: PendingMerge,
  signature: string,
  inputs: readonly FitInput[],
  mergedFit: Buffer,
  rootDirectory: string,
): void {
  const signatureHash = createHash("sha256").update(signature).digest("hex").slice(0, 16);
  const directory = resolve(rootDirectory, `${job.date}-${signatureHash}`);
  mkdirSync(directory, { recursive: true, mode: 0o700 });

  for (const input of inputs) {
    const filename = input.name.replace(/[^a-zA-Z0-9_.-]/g, "_");
    const path = resolve(directory, filename);
    if (!existsSync(path)) {
      writeFileSync(path, input.buffer, { mode: 0o600 });
    }
  }

  const mergedPath = resolve(directory, "triathlon-multisport.fit");
  if (!existsSync(mergedPath)) {
    writeFileSync(mergedPath, mergedFit, { mode: 0o600 });
  }
}

async function downloadGroupFits(
  group: TriathlonActivityGroup,
  api: IntervalsAutomationApi,
): Promise<FitInput[]> {
  const inputs = await Promise.all(
    group.activities.map(async (activity) => ({
      name: `${String(activity.id)}.fit`,
      buffer: await api.downloadOriginalFit(String(activity.id)),
    })),
  );
  return validateAndOrderFitStages(inputs);
}

export function validateAndOrderFitStages(inputs: readonly FitInput[]): FitInput[] {
  const stages = inputs
    .map((input) => ({ input, metadata: inspectFitStage(input.name, input.buffer) }))
    .sort((left, right) => left.metadata.startTime.getTime() - right.metadata.startTime.getTime());
  const expectedSports = stages.length === 3 ? TRIATHLON_SPORTS : MULTISPORT_SPORTS;
  if (
    stages.length !== expectedSports.length ||
    stages.some((stage, index) => stage.metadata.sport !== expectedSports[index])
  ) {
    throw new FitMergeError("Os esportes encontrados nos FITs não formam as etapas de um triatlo.");
  }

  const serialNumbers = new Set(
    stages
      .map(({ metadata }) => metadata.serialNumber)
      .filter((serialNumber): serialNumber is number => serialNumber != null),
  );
  if (serialNumbers.size > 1) {
    throw new FitMergeError("Os FITs parecem ter sido gravados por dispositivos diferentes.");
  }

  for (let index = 1; index < stages.length; index += 1) {
    const gapMs =
      stages[index]!.metadata.startTime.getTime() -
      stages[index - 1]!.metadata.endTime.getTime();
    if (gapMs > MAX_STAGE_GAP_MS) {
      throw new FitMergeError(
        "O intervalo entre etapas excede 90 minutos; a sequência não será unificada automaticamente.",
      );
    }
  }

  const durationMs =
    stages[stages.length - 1]!.metadata.endTime.getTime() -
    stages[0]!.metadata.startTime.getTime();
  if (durationMs > MAX_RACE_DURATION_MS) {
    throw new FitMergeError(
      "A duração total excede 24 horas; a sequência não será unificada automaticamente.",
    );
  }

  return stages.map(({ input }) => input);
}

function stageSport(type: string | undefined): string | null {
  const normalized = type?.toLowerCase() ?? "";
  if (normalized.includes("swim")) {
    return "swimming";
  }
  if (normalized.includes("transition")) {
    return "transition";
  }
  if (normalized.includes("ride") || normalized.includes("cycling") || normalized.includes("cycle")) {
    return "cycling";
  }
  if (normalized.includes("run") || normalized.includes("running")) {
    return "running";
  }
  return null;
}

function hasDifferentDevices(activities: readonly IntervalsActivity[]): boolean {
  const devices = new Set(
    activities
      .map(({ device_name }) => device_name?.trim().toLowerCase())
      .filter((name): name is string => name != null && name !== ""),
  );
  return devices.size > 1;
}

function localDateOffset(date: Date, offsetDays: number): string {
  const shifted = new Date(date);
  shifted.setDate(shifted.getDate() + offsetDays);
  const year = shifted.getFullYear();
  const month = String(shifted.getMonth() + 1).padStart(2, "0");
  const day = String(shifted.getDate()).padStart(2, "0");
  return `${year}-${month}-${day}`;
}
