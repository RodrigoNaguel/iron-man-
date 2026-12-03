import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  readFileSync,
  renameSync,
  writeFileSync,
} from "node:fs";
import { dirname, resolve } from "node:path";
import { inspectFitStage, mergeTriathlonFits } from "../fitMerger.js";
import type { IntervalsApi } from "../intervalsApi.js";
import { validateAndOrderFitStages } from "../triathlonAutomation.js";
import type { GarminClient } from "./garminClient.js";

const BASE_SPORTS = ["swimming", "cycling", "running"] as const;
const FIVE_STAGE_SPORTS = [
  "swimming",
  "transition",
  "cycling",
  "transition",
  "running",
] as const;

export interface GarminActivityFile {
  userId: string;
  userAccessToken: string;
  callbackURL: string;
  startTimeInSeconds: number;
  fileType: string;
  activityType: string;
  activityId?: string;
}

interface GarminFileJob extends Omit<GarminActivityFile, "userAccessToken"> {
  id: string;
  status: "queued" | "processing" | "done";
  attempts: number;
  receivedAt: string;
  nextAttemptAt?: string;
}

interface StoredStage {
  id: string;
  userId: string;
  date: string;
  serialNumber?: number;
  sport: string;
  startTime: string;
  endTime: string;
  receivedAt: string;
  filePath: string;
}

export interface MergedGarminActivity {
  id: string;
  date: string;
  createdAt: string;
  stageCount: number;
  filePath: string;
  uploadedToIntervals: boolean;
}

interface GarminState {
  jobs: Record<string, GarminFileJob>;
  stages: Record<string, StoredStage>;
  merged: Record<string, MergedGarminActivity>;
}

export interface GarminTriathlonOrchestratorOptions {
  client: Pick<GarminClient, "downloadActivityFit" | "rawFitBackupPath">;
  dataDirectory?: string;
  settleSeconds?: number;
  intervalsApi?: Pick<IntervalsApi, "uploadActivityFit">;
  uploadProvider?: "intervals" | "none";
  dryRun?: boolean;
  now?: () => Date;
  logger?: Pick<Console, "log" | "error">;
}

export class GarminTriathlonOrchestrator {
  private readonly client: Pick<GarminClient, "downloadActivityFit" | "rawFitBackupPath">;
  private readonly statePath: string;
  private readonly mergedDirectory: string;
  private readonly settleMs: number;
  private readonly intervalsApi: Pick<IntervalsApi, "uploadActivityFit"> | undefined;
  private readonly uploadProvider: "intervals" | "none";
  private readonly dryRun: boolean;
  private readonly now: () => Date;
  private readonly logger: Pick<Console, "log" | "error">;
  private processing = false;

  constructor(options: GarminTriathlonOrchestratorOptions) {
    const dataDirectory = resolve(options.dataDirectory ?? ".data");
    this.client = options.client;
    this.statePath = resolve(dataDirectory, "garmin-state.json");
    this.mergedDirectory = resolve(dataDirectory, "merged");
    this.settleMs = Math.max(0, options.settleSeconds ?? 180) * 1000;
    this.intervalsApi = options.intervalsApi;
    this.uploadProvider = options.uploadProvider ?? "none";
    this.dryRun = options.dryRun ?? true;
    this.now = options.now ?? (() => new Date());
    this.logger = options.logger ?? console;
    if (this.uploadProvider === "intervals" && this.intervalsApi == null && !this.dryRun) {
      throw new Error(
        "TARGET_UPLOAD_PROVIDER=intervals exige INTERVALS_API_KEY para enviar o FIT consolidado.",
      );
    }
  }

  enqueue(file: GarminActivityFile): { id: string; duplicate: boolean } {
    const state = this.loadState();
    const id = file.activityId == null || file.activityId === ""
      ? createHash("sha256")
          .update(`${file.userId}\n${file.callbackURL}`)
          .digest("hex")
      : createHash("sha256")
          .update(`${file.userId}\n${file.activityId}`)
          .digest("hex");
    if (state.jobs[id] != null || state.stages[id] != null) {
      return { id, duplicate: true };
    }

    state.jobs[id] = {
      id,
      userId: file.userId,
      callbackURL: file.callbackURL,
      startTimeInSeconds: file.startTimeInSeconds,
      fileType: file.fileType,
      activityType: file.activityType,
      ...(file.activityId == null ? {} : { activityId: file.activityId }),
      status: "queued",
      attempts: 0,
      receivedAt: this.now().toISOString(),
    };
    this.saveState(state);
    return { id, duplicate: false };
  }

  async processPending(): Promise<void> {
    if (this.processing) {
      return;
    }
    this.processing = true;
    try {
      const state = this.loadState();
      for (const [id, job] of Object.entries(state.jobs)) {
        if (
          job.status !== "queued" ||
          (job.nextAttemptAt != null && Date.parse(job.nextAttemptAt) > this.now().getTime())
        ) {
          continue;
        }

        job.status = "processing";
        this.saveState(state);
        try {
          const fit = await this.client.downloadActivityFit(job.callbackURL);
          const backupPath = this.client.rawFitBackupPath(job.callbackURL);

          const metadata = inspectFitStage(`${id}.fit`, fit);
          const date = new Date(job.startTimeInSeconds * 1000).toISOString().slice(0, 10);
          const receivedStart = Date.parse(metadata.startTime.toISOString());
          if (Math.abs(receivedStart - job.startTimeInSeconds * 1000) > 10 * 60 * 1000) {
            throw new Error("FIT start time differs from the Garmin webhook timestamp.");
          }

          state.stages[id] = {
            id,
            userId: job.userId,
            date,
            ...(metadata.serialNumber == null ? {} : { serialNumber: metadata.serialNumber }),
            sport: normalizeSport(metadata.sport),
            startTime: metadata.startTime.toISOString(),
            endTime: metadata.endTime.toISOString(),
            receivedAt: job.receivedAt,
            filePath: backupPath,
          };
          job.status = "done";
          delete job.nextAttemptAt;
          this.saveState(state);
          this.logger.log(`FIT Garmin recebido e validado; job ${id.slice(0, 12)}.`);
        } catch {
          job.status = "queued";
          job.attempts += 1;
          const retryDelayMs = Math.min(60 * 60_000, 15_000 * 2 ** Math.min(job.attempts, 8));
          job.nextAttemptAt = new Date(this.now().getTime() + retryDelayMs).toISOString();
          this.saveState(state);
          this.logger.error(
            `Falha ao processar FIT Garmin; job ${id.slice(0, 12)} será repetido.`,
          );
        }
      }

      await this.mergeSettledGroups(state);
    } finally {
      this.processing = false;
    }
  }

  listMergedActivities(): Omit<MergedGarminActivity, "filePath">[] {
    return Object.values(this.loadState().merged)
      .map(({ filePath: _filePath, ...activity }) => activity)
      .sort((left, right) => right.createdAt.localeCompare(left.createdAt));
  }

  getMergedActivity(id: string): { metadata: MergedGarminActivity; buffer: Buffer } | undefined {
    if (!/^[a-f0-9]{64}$/.test(id)) {
      return undefined;
    }
    const metadata = this.loadState().merged[id];
    if (metadata == null || !existsSync(metadata.filePath)) {
      return undefined;
    }
    return { metadata, buffer: readFileSync(metadata.filePath) };
  }

  private async mergeSettledGroups(state: GarminState): Promise<void> {
    if (this.uploadProvider === "intervals" && !this.dryRun) {
      for (const merged of Object.values(state.merged)) {
        if (merged.uploadedToIntervals || !existsSync(merged.filePath)) {
          continue;
        }
        try {
          await this.intervalsApi!.uploadActivityFit(
            readFileSync(merged.filePath),
            `Triathlon ${merged.date}`,
          );
          merged.uploadedToIntervals = true;
          this.saveState(state);
        } catch {
          this.logger.error(
            `Falha no envio Intervals.icu da atividade consolidada ${merged.id.slice(0, 12)}.`,
          );
        }
      }
    }

    const groups = new Map<string, StoredStage[]>();
    for (const stage of Object.values(state.stages)) {
      const key = groupKey(stage);
      const entries = groups.get(key) ?? [];
      entries.push(stage);
      groups.set(key, entries);
    }

    for (const [key, stages] of groups) {
      const ordered = [...stages].sort(
        (left, right) => left.startTime.localeCompare(right.startTime),
      );
      if (ordered.some(({ serialNumber }) => serialNumber == null)) {
        continue;
      }
      const sports = ordered.map(({ sport }) => sport);
      const isThreeStage =
        sports.length === BASE_SPORTS.length &&
        sports.every((sport, index) => sport === BASE_SPORTS[index]);
      const isFiveStage =
        sports.length === FIVE_STAGE_SPORTS.length &&
        sports.every((sport, index) => sport === FIVE_STAGE_SPORTS[index]);
      if (!isThreeStage && !isFiveStage) {
        continue;
      }

      const newestReceivedAt = Math.max(...ordered.map(({ receivedAt }) => Date.parse(receivedAt)));
      if (this.now().getTime() - newestReceivedAt < this.settleMs) {
        continue;
      }

      const id = createHash("sha256")
        .update(`${key}\n${ordered.map(({ id: stageId }) => stageId).join("\n")}`)
        .digest("hex");
      if (state.merged[id] != null) {
        continue;
      }

      let mergedFit: Buffer;
      try {
        const inputs = ordered.map((stage) => ({
          name: `${stage.id}.fit`,
          buffer: readFileSync(stage.filePath),
        }));
        mergedFit = mergeTriathlonFits(validateAndOrderFitStages(inputs));
      } catch {
        this.logger.error(
          `As etapas de ${ordered[0]!.date} não puderam ser consolidadas; os arquivos brutos foram preservados.`,
        );
        continue;
      }
      mkdirSync(this.mergedDirectory, { recursive: true, mode: 0o700 });
      const filePath = resolve(this.mergedDirectory, `${id}.fit`);
      writeFileSync(filePath, mergedFit, { mode: 0o600 });

      state.merged[id] = {
        id,
        date: ordered[0]!.date,
        createdAt: this.now().toISOString(),
        stageCount: ordered.length,
        filePath,
        uploadedToIntervals: false,
      };
      this.saveState(state);
      if (this.uploadProvider === "intervals" && !this.dryRun) {
        try {
          await this.intervalsApi!.uploadActivityFit(
            mergedFit,
            `Triathlon ${ordered[0]!.date}`,
          );
          state.merged[id]!.uploadedToIntervals = true;
          this.saveState(state);
        } catch {
          this.logger.error(
            `Falha no envio Intervals.icu da atividade consolidada ${id.slice(0, 12)}.`,
          );
        }
      }
      this.logger.log(
        `Triatlo ${ordered[0]!.date} consolidado com ${ordered.length} arquivos de etapa.`,
      );
    }
  }

  private loadState(): GarminState {
    if (!existsSync(this.statePath)) {
      return { jobs: {}, stages: {}, merged: {} };
    }
    const parsed: unknown = JSON.parse(readFileSync(this.statePath, "utf8"));
    if (!isGarminState(parsed)) {
      throw new Error(`O estado Garmin salvo em ${this.statePath} está inválido.`);
    }

    for (const job of Object.values(parsed.jobs)) {
      if (job.status === "processing") {
        job.status = "queued";
      }
    }
    return parsed;
  }

  private saveState(state: GarminState): void {
    mkdirSync(dirname(this.statePath), { recursive: true, mode: 0o700 });
    const temporaryPath = `${this.statePath}.tmp`;
    writeFileSync(temporaryPath, JSON.stringify(state, null, 2), { mode: 0o600 });
    renameSync(temporaryPath, this.statePath);
  }
}

function isGarminState(value: unknown): value is GarminState {
  return (
    isRecord(value) &&
    isRecord(value.jobs) &&
    Object.values(value.jobs).every(isGarminFileJob) &&
    isRecord(value.stages) &&
    Object.values(value.stages).every(isStoredStage) &&
    isRecord(value.merged) &&
    Object.values(value.merged).every(isMergedGarminActivity)
  );
}

function isGarminFileJob(value: unknown): value is GarminFileJob {
  return (
    isRecord(value) &&
    typeof value.id === "string" &&
    typeof value.userId === "string" &&
    typeof value.callbackURL === "string" &&
    typeof value.startTimeInSeconds === "number" &&
    typeof value.fileType === "string" &&
    typeof value.activityType === "string" &&
    (value.activityId === undefined || typeof value.activityId === "string") &&
    (value.status === "queued" || value.status === "processing" || value.status === "done") &&
    typeof value.attempts === "number" &&
    typeof value.receivedAt === "string" &&
    (value.nextAttemptAt === undefined || typeof value.nextAttemptAt === "string")
  );
}

function isStoredStage(value: unknown): value is StoredStage {
  return (
    isRecord(value) &&
    typeof value.id === "string" &&
    typeof value.userId === "string" &&
    typeof value.date === "string" &&
    (value.serialNumber === undefined || typeof value.serialNumber === "number") &&
    typeof value.sport === "string" &&
    typeof value.startTime === "string" &&
    typeof value.endTime === "string" &&
    typeof value.receivedAt === "string" &&
    typeof value.filePath === "string"
  );
}

function isMergedGarminActivity(value: unknown): value is MergedGarminActivity {
  return (
    isRecord(value) &&
    typeof value.id === "string" &&
    typeof value.date === "string" &&
    typeof value.createdAt === "string" &&
    typeof value.stageCount === "number" &&
    typeof value.filePath === "string" &&
    typeof value.uploadedToIntervals === "boolean"
  );
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return value != null && typeof value === "object" && !Array.isArray(value);
}

function groupKey(stage: StoredStage): string {
  return [
    stage.userId,
    stage.date,
    stage.serialNumber == null ? "unknown-device" : String(stage.serialNumber),
  ].join(":");
}

function normalizeSport(sport: string): string {
  const normalized = sport.toLowerCase();
  if (normalized.includes("swim")) {
    return "swimming";
  }
  if (normalized.includes("transition")) {
    return "transition";
  }
  if (normalized.includes("cycl") || normalized.includes("bik")) {
    return "cycling";
  }
  if (normalized.includes("run")) {
    return "running";
  }
  return normalized;
}
