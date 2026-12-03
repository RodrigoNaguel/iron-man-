import {
  Decoder,
  Encoder,
  Profile,
  Stream,
  type DeveloperDataIdMesg,
  type FieldDescription,
  type FieldDescriptionMesg,
  type FileIdMesg,
  type Mesg,
  type SessionMesg,
} from "@garmin/fitsdk";

export interface FitInput {
  name: string;
  buffer: Buffer;
}

export interface FitStageMetadata {
  sport: string;
  startTime: Date;
  endTime: Date;
  serialNumber?: number;
}

export class FitMergeError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "FitMergeError";
  }
}

type DynamicFitMessage = Mesg & Record<string, unknown>;

interface OrderedMessage {
  mesgNum: number;
  message: DynamicFitMessage;
}

interface DeveloperFieldDefinition {
  developerDataIdMesg: DeveloperDataIdMesg;
  fieldDescriptionMesg: FieldDescriptionMesg;
}

interface DecodedFitFile {
  name: string;
  fileId: FileIdMesg;
  session: SessionMesg;
  records: DynamicFitMessage[];
  laps: DynamicFitMessage[];
  developerFields: Map<number, DeveloperFieldDefinition>;
  developerKeyMap: Map<number, number>;
}

interface RaceStage {
  name: string;
  session: DynamicFitMessage;
  startTime: Date;
  endTime: Date;
  records: DynamicFitMessage[];
  laps: DynamicFitMessage[];
  developerKeyMap: Map<number, number>;
  synthetic: boolean;
}

interface DeveloperFieldRegistry {
  descriptions: Record<number, FieldDescription>;
  developerDataIds: Map<number, DeveloperDataIdMesg>;
  fieldDescriptionMessages: Map<number, FieldDescriptionMesg>;
}

const REQUIRED_PRIMARY_SPORTS = ["swimming", "cycling", "running"] as const;
const REQUIRED_FIVE_STAGE_SPORTS = [
  "swimming",
  "transition",
  "cycling",
  "transition",
  "running",
] as const;
const FIT_MESG = {
  FILE_ID: getMesgNum("FILE_ID"),
  SESSION: getMesgNum("SESSION"),
  LAP: getMesgNum("LAP"),
  RECORD: getMesgNum("RECORD"),
  EVENT: getMesgNum("EVENT"),
  ACTIVITY: getMesgNum("ACTIVITY"),
  DEVELOPER_DATA_ID: getMesgNum("DEVELOPER_DATA_ID"),
  FIELD_DESCRIPTION: getMesgNum("FIELD_DESCRIPTION"),
};

export function mergeTriathlonFits(inputs: readonly FitInput[]): Buffer {
  if (inputs.length !== 3 && inputs.length !== 5) {
    throw new FitMergeError("Envie exatamente 3 FITs (natação, bike, corrida) ou 5 FITs (incluindo T1 e T2).");
  }

  const decoded = inputs.map(decodeFitFile);
  const fileId = getBaseFileId(decoded);
  const registry = buildDeveloperFieldRegistry(decoded);
  const stages = buildRaceStages(decoded);
  const encoded = encodeMultisport(fileId, stages, registry);
  validateOutput(encoded);
  return encoded;
}

export function inspectFitStage(name: string, buffer: Buffer): FitStageMetadata {
  const file = decodeFitFile({ name, buffer });
  const metadata: FitStageMetadata = {
    sport: String(file.session.sport),
    startTime: requireDate(file.session.startTime, `${name}: SESSION.startTime inválido`),
    endTime: requireDate(file.session.timestamp, `${name}: SESSION.timestamp inválido`),
  };
  if (typeof file.fileId.serialNumber === "number") {
    metadata.serialNumber = file.fileId.serialNumber;
  }
  return metadata;
}

function decodeFitFile(input: FitInput): DecodedFitFile {
  if (input.buffer.length === 0) {
    throw new FitMergeError(`${input.name}: arquivo vazio.`);
  }

  const stream = Stream.fromBuffer(input.buffer);
  if (!Decoder.isFIT(stream)) {
    throw new FitMergeError(`${input.name}: não é um arquivo FIT válido.`);
  }

  const decoder = new Decoder(stream);
  if (!decoder.checkIntegrity()) {
    throw new FitMergeError(`${input.name}: FIT corrompido (cabeçalho, tamanho ou CRC inválido).`);
  }

  const orderedMessages: OrderedMessage[] = [];
  const developerFields = new Map<number, DeveloperFieldDefinition>();
  const { errors } = decoder.read({
    convertDateTimesToDates: true,
    convertTypesToStrings: true,
    mesgListener: (mesgNum, message) => {
      orderedMessages.push({
        mesgNum,
        message: { ...message } as DynamicFitMessage,
      });
    },
    fieldDescriptionListener: (key, developerDataIdMesg, fieldDescriptionMesg) => {
      developerFields.set(key, {
        developerDataIdMesg: { ...developerDataIdMesg },
        fieldDescriptionMesg: { ...fieldDescriptionMesg },
      });
    },
  });

  if (errors.length > 0) {
    const detail = errors.map((error) => error.message).join("; ");
    throw new FitMergeError(`${input.name}: erro ao decodificar FIT: ${detail}`);
  }

  const fileIds = orderedMessages.filter(({ mesgNum }) => mesgNum === FIT_MESG.FILE_ID);
  const sessions = orderedMessages.filter(({ mesgNum }) => mesgNum === FIT_MESG.SESSION);
  if (fileIds.length !== 1) {
    throw new FitMergeError(`${input.name}: esperado exatamente uma mensagem FILE_ID.`);
  }
  if (sessions.length !== 1) {
    throw new FitMergeError(`${input.name}: esperado exatamente uma mensagem SESSION.`);
  }

  const session = sessions[0]!.message as SessionMesg;
  const startTime = requireDate(session.startTime, `${input.name}: SESSION.startTime ausente ou inválido`);
  const endTime = requireDate(session.timestamp, `${input.name}: SESSION.timestamp ausente ou inválido`);
  if (endTime.getTime() < startTime.getTime()) {
    throw new FitMergeError(`${input.name}: a sessão termina antes de começar.`);
  }
  requireNonNegativeNumber(session.totalTimerTime, `${input.name}: SESSION.totalTimerTime ausente ou inválido`);

  const laps = orderedMessages
    .filter(({ mesgNum }) => mesgNum === FIT_MESG.LAP)
    .map(({ message }) => message);
  if (laps.length === 0) {
    throw new FitMergeError(`${input.name}: a sessão não contém mensagens LAP.`);
  }

  return {
    name: input.name,
    fileId: fileIds[0]!.message as FileIdMesg,
    session,
    records: orderedMessages
      .filter(({ mesgNum }) => mesgNum === FIT_MESG.RECORD)
      .map(({ message }) => message),
    laps,
    developerFields,
    developerKeyMap: new Map<number, number>(),
  };
}

function getBaseFileId(files: readonly DecodedFitFile[]): FileIdMesg {
  const swimFile = files.find((file) => file.session.sport === "swimming");
  if (swimFile == null) {
    throw new FitMergeError("Não foi possível identificar o FIT da natação para herdar FILE_ID.");
  }

  const { manufacturer, product, timeCreated } = swimFile.fileId;
  if (manufacturer == null || product == null || timeCreated == null) {
    throw new FitMergeError(
      `${swimFile.name}: FILE_ID precisa conter manufacturer, product e timeCreated.`,
    );
  }

  return {
    ...swimFile.fileId,
    mesgNum: FIT_MESG.FILE_ID,
    type: "activity",
  };
}

function buildRaceStages(files: DecodedFitFile[]): RaceStage[] {
  const ordered = [...files].sort((a, b) => {
    const aStart = requireDate(a.session.startTime, `${a.name}: SESSION.startTime inválido`).getTime();
    const bStart = requireDate(b.session.startTime, `${b.name}: SESSION.startTime inválido`).getTime();
    return aStart - bStart;
  });

  if (ordered.length === 3) {
    validateSports(ordered, REQUIRED_PRIMARY_SPORTS);
    const [swim, bike, run] = ordered as [DecodedFitFile, DecodedFitFile, DecodedFitFile];
    return [
      toRaceStage(swim),
      createTransitionStage(swim, bike, "T1"),
      toRaceStage(bike),
      createTransitionStage(bike, run, "T2"),
      toRaceStage(run),
    ];
  }

  validateSports(ordered, REQUIRED_FIVE_STAGE_SPORTS);
  const stages = ordered.map(toRaceStage);
  validateNoOverlaps(stages);
  return stages;
}

function validateSports(
  files: readonly DecodedFitFile[],
  expectedSports: readonly string[],
): void {
  for (let index = 0; index < expectedSports.length; index += 1) {
    const file = files[index]!;
    if (file.session.sport !== expectedSports[index]) {
      throw new FitMergeError(
        `${file.name}: esporte inesperado na posição ${index + 1}; esperado "${expectedSports[index]}", recebido "${String(file.session.sport)}".`,
      );
    }
  }
}

function toRaceStage(file: DecodedFitFile): RaceStage {
  return {
    name: file.name,
    session: file.session as DynamicFitMessage,
    startTime: requireDate(file.session.startTime, `${file.name}: SESSION.startTime inválido`),
    endTime: requireDate(file.session.timestamp, `${file.name}: SESSION.timestamp inválido`),
    records: file.records,
    laps: file.laps,
    developerKeyMap: file.developerKeyMap,
    synthetic: false,
  };
}

function createTransitionStage(
  previous: DecodedFitFile,
  next: DecodedFitFile,
  name: "T1" | "T2",
): RaceStage {
  const startTime = requireDate(previous.session.timestamp, `${previous.name}: SESSION.timestamp inválido`);
  const endTime = requireDate(next.session.startTime, `${next.name}: SESSION.startTime inválido`);
  const gapMs = endTime.getTime() - startTime.getTime();
  if (gapMs < 0) {
    throw new FitMergeError(`${name}: sessões sobrepostas ou fora de ordem cronológica.`);
  }

  const durationSeconds = gapMs / 1000;
  const session: DynamicFitMessage = {
    mesgNum: FIT_MESG.SESSION,
    event: "session",
    eventType: "stop",
    startTime,
    timestamp: endTime,
    sport: "transition",
    subSport: "generic",
    totalElapsedTime: durationSeconds,
    totalTimerTime: durationSeconds,
    totalDistance: 0,
    firstLapIndex: 0,
    numLaps: 1,
    trigger: "autoMultiSport",
  };
  const lap: DynamicFitMessage = {
    mesgNum: FIT_MESG.LAP,
    event: "lap",
    eventType: "stop",
    startTime,
    timestamp: endTime,
    sport: "transition",
    subSport: "generic",
    totalElapsedTime: durationSeconds,
    totalTimerTime: durationSeconds,
    totalDistance: 0,
    lapTrigger: "sessionEnd",
  };

  return {
    name,
    session,
    startTime,
    endTime,
    records: [],
    laps: [lap],
    developerKeyMap: new Map<number, number>(),
    synthetic: true,
  };
}

function validateNoOverlaps(stages: readonly RaceStage[]): void {
  for (let index = 1; index < stages.length; index += 1) {
    const previous = stages[index - 1]!;
    const current = stages[index]!;
    if (current.startTime.getTime() < previous.endTime.getTime()) {
      throw new FitMergeError(
        `${current.name}: sessão começa antes do término de ${previous.name}; confira a ordem e os timestamps.`,
      );
    }
  }
}

function buildDeveloperFieldRegistry(
  files: readonly DecodedFitFile[],
): DeveloperFieldRegistry {
  const descriptions: Record<number, FieldDescription> = {};
  const developerDataIds = new Map<number, DeveloperDataIdMesg>();
  const fieldDescriptionMessages = new Map<number, FieldDescriptionMesg>();
  const developerIndexByIdentity = new Map<string, number>();
  const outputKeyByIdentity = new Map<string, number>();
  const descriptionByIdentity = new Map<string, string>();
  let nextDeveloperIndex = 0;
  let nextOutputKey = 0;

  for (const file of files) {
    for (const [inputKey, definition] of file.developerFields) {
      const developerIdentity = canonicalJson({
        developerId: definition.developerDataIdMesg.developerId,
        applicationId: definition.developerDataIdMesg.applicationId,
        manufacturerId: definition.developerDataIdMesg.manufacturerId,
        applicationVersion: definition.developerDataIdMesg.applicationVersion,
      });
      let outputDeveloperIndex = developerIndexByIdentity.get(developerIdentity);
      if (outputDeveloperIndex == null) {
        if (nextDeveloperIndex > 255) {
          throw new FitMergeError("O arquivo contém mais de 256 aplicações de campos FIT personalizados.");
        }
        outputDeveloperIndex = nextDeveloperIndex;
        nextDeveloperIndex += 1;
        developerIndexByIdentity.set(developerIdentity, outputDeveloperIndex);
        developerDataIds.set(outputDeveloperIndex, {
          ...definition.developerDataIdMesg,
          mesgNum: FIT_MESG.DEVELOPER_DATA_ID,
          developerDataIndex: outputDeveloperIndex,
        });
      }

      const fieldNumber = definition.fieldDescriptionMesg.fieldDefinitionNumber;
      if (fieldNumber == null) {
        throw new FitMergeError(`${file.name}: descrição de campo FIT personalizado sem fieldDefinitionNumber.`);
      }
      const fieldIdentity = `${outputDeveloperIndex}:${fieldNumber}`;
      const descriptorSignature = canonicalJson(
        omitKeys(definition.fieldDescriptionMesg, [
          "key",
          "mesgNum",
          "developerDataIndex",
        ]),
      );
      const existingSignature = descriptionByIdentity.get(fieldIdentity);
      if (existingSignature != null && existingSignature !== descriptorSignature) {
        throw new FitMergeError(
          `${file.name}: definições conflitantes para campo FIT personalizado ${fieldNumber}.`,
        );
      }

      let outputKey = outputKeyByIdentity.get(fieldIdentity);
      if (outputKey == null) {
        outputKey = nextOutputKey;
        nextOutputKey += 1;
        outputKeyByIdentity.set(fieldIdentity, outputKey);
        descriptionByIdentity.set(fieldIdentity, descriptorSignature);

        const fieldDescriptionMesg = {
          ...omitKeys(definition.fieldDescriptionMesg, ["key"]),
          mesgNum: FIT_MESG.FIELD_DESCRIPTION,
          developerDataIndex: outputDeveloperIndex,
        } as FieldDescriptionMesg;
        const developerDataIdMesg = developerDataIds.get(outputDeveloperIndex)!;
        descriptions[outputKey] = {
          developerDataIdMesg,
          fieldDescriptionMesg,
        };
        fieldDescriptionMessages.set(outputKey, fieldDescriptionMesg);
      }

      file.developerKeyMap.set(inputKey, outputKey);
    }
  }

  return {
    descriptions,
    developerDataIds,
    fieldDescriptionMessages,
  };
}

function encodeMultisport(
  fileId: FileIdMesg,
  stages: readonly RaceStage[],
  developerFields: DeveloperFieldRegistry,
): Buffer {
  const encoder = new Encoder({ fieldDescriptions: developerFields.descriptions });
  writeMesg(encoder, FIT_MESG.FILE_ID, fileId as DynamicFitMessage);

  for (const [, developerDataIdMesg] of developerFields.developerDataIds) {
    writeMesg(
      encoder,
      FIT_MESG.DEVELOPER_DATA_ID,
      developerDataIdMesg as DynamicFitMessage,
    );
  }
  for (const [, fieldDescriptionMesg] of developerFields.fieldDescriptionMessages) {
    writeMesg(
      encoder,
      FIT_MESG.FIELD_DESCRIPTION,
      fieldDescriptionMesg as DynamicFitMessage,
    );
  }

  let nextLapIndex = 0;
  let totalTimerTime = 0;
  for (let stageIndex = 0; stageIndex < stages.length; stageIndex += 1) {
    const stage = stages[stageIndex]!;
    const eventGroup = stageIndex;
    const lapStartIndex = nextLapIndex;
    const sourceSession = remapDeveloperFields(stage.session, stage.developerKeyMap);
    const laps = stage.synthetic
      ? stage.laps.map((lap) => ({ ...lap }))
      : stage.laps.map((lap) => remapDeveloperFields(lap, stage.developerKeyMap));

    writeMesg(encoder, FIT_MESG.EVENT, {
      event: "timer",
      eventType: "start",
      timestamp: stage.startTime,
      eventGroup,
    });

    for (const record of stage.records) {
      writeMesg(
        encoder,
        FIT_MESG.RECORD,
        remapDeveloperFields(record, stage.developerKeyMap),
      );
    }

    for (const lap of laps) {
      const lapSport = lap.sport ?? sourceSession.sport;
      writeMesg(encoder, FIT_MESG.LAP, {
        ...lap,
        event: lap.event ?? "lap",
        eventType: lap.eventType ?? "stop",
        messageIndex: nextLapIndex,
        sport: lapSport,
        eventGroup,
      });
      nextLapIndex += 1;
    }

    writeMesg(encoder, FIT_MESG.EVENT, {
      event: "timer",
      eventType: "stopAll",
      timestamp: stage.endTime,
      eventGroup,
    });

    const timerTime = requireNonNegativeNumber(
      sourceSession.totalTimerTime,
      `${stage.name}: SESSION.totalTimerTime ausente ou inválido`,
    );
    totalTimerTime += timerTime;
    writeMesg(encoder, FIT_MESG.SESSION, {
      ...sourceSession,
      event: "session",
      eventType: "stop",
      messageIndex: stageIndex,
      firstLapIndex: lapStartIndex,
      numLaps: laps.length,
      eventGroup,
    });
  }

  writeMesg(encoder, FIT_MESG.ACTIVITY, {
    event: "activity",
    eventType: "stop",
    timestamp: stages[stages.length - 1]!.endTime,
    numSessions: stages.length,
    totalTimerTime,
    type: "autoMultiSport",
  });

  return Buffer.from(encoder.close());
}

function validateOutput(buffer: Buffer): void {
  const stream = Stream.fromBuffer(buffer);
  if (!Decoder.isFIT(stream)) {
    throw new FitMergeError("O Encoder gerou um arquivo que não é reconhecido como FIT.");
  }

  const decoder = new Decoder(stream);
  if (!decoder.checkIntegrity()) {
    throw new FitMergeError("O FIT consolidado falhou na verificação de integridade/CRC.");
  }

  const { messages, errors } = decoder.read();
  if (errors.length > 0) {
    throw new FitMergeError(
      `O FIT consolidado não pôde ser decodificado: ${errors.map((error) => error.message).join("; ")}`,
    );
  }

  const sessions = messages.sessionMesgs ?? [];
  const activityMessages = messages.activityMesgs ?? [];
  const sports = sessions.map(({ sport }) => sport);
  if (
    sessions.length !== 5 ||
    sports.some((sport, index) => sport !== REQUIRED_FIVE_STAGE_SPORTS[index]) ||
    activityMessages.length !== 1 ||
    activityMessages[0]?.type !== "autoMultiSport"
  ) {
    throw new FitMergeError(
      "O FIT consolidado não contém as cinco etapas e uma atividade autoMultiSport esperadas.",
    );
  }
}

export function isMergedTriathlonFit(buffer: Buffer): boolean {
  const stream = Stream.fromBuffer(buffer);
  if (!Decoder.isFIT(stream)) {
    return false;
  }

  const decoder = new Decoder(stream);
  if (!decoder.checkIntegrity()) {
    return false;
  }

  const { messages, errors } = decoder.read({ convertTypesToStrings: true });
  if (errors.length > 0) {
    return false;
  }

  const sessions = messages.sessionMesgs ?? [];
  const sports = sessions.map(({ sport }) => sport);
  const activities = messages.activityMesgs ?? [];
  return (
    sports.length === REQUIRED_FIVE_STAGE_SPORTS.length &&
    sports.every((sport, index) => sport === REQUIRED_FIVE_STAGE_SPORTS[index]) &&
    activities.length === 1 &&
    activities[0]?.type === "autoMultiSport"
  );
}

function remapDeveloperFields(
  message: DynamicFitMessage,
  keyMap: ReadonlyMap<number, number>,
): DynamicFitMessage {
  const developerFields = message.developerFields;
  if (developerFields == null) {
    return { ...message };
  }

  const remapped = {} as NonNullable<Mesg["developerFields"]>;
  for (const [inputKey, value] of Object.entries(developerFields)) {
    const outputKey = keyMap.get(Number(inputKey));
    if (outputKey == null) {
      throw new FitMergeError(
        `Mensagem ${String(message.mesgNum)} contém campo FIT personalizado sem descrição.`,
      );
    }
    remapped[String(outputKey)] = value;
  }
  return { ...message, developerFields: remapped };
}

function writeMesg(
  encoder: Encoder,
  mesgNum: number,
  message: DynamicFitMessage | Record<string, unknown>,
): void {
  encoder.writeMesg({ ...message, mesgNum } as Mesg & { mesgNum: number });
}

function requireDate(value: unknown, message: string): Date {
  if (!(value instanceof Date) || Number.isNaN(value.getTime())) {
    throw new FitMergeError(message);
  }
  return value;
}

function requireNonNegativeNumber(value: unknown, message: string): number {
  if (typeof value !== "number" || !Number.isFinite(value) || value < 0) {
    throw new FitMergeError(message);
  }
  return value;
}

function omitKeys(
  message: object,
  keys: readonly string[],
): Record<string, unknown> {
  const omitted = new Set(keys);
  return Object.fromEntries(
    Object.entries(message).filter(([key]) => !omitted.has(key)),
  );
}

function canonicalJson(value: unknown): string {
  if (Array.isArray(value)) {
    return `[${value.map(canonicalJson).join(",")}]`;
  }
  if (value != null && typeof value === "object") {
    const entries = Object.entries(value as Record<string, unknown>)
      .sort(([left], [right]) => left.localeCompare(right));
    return `{${entries.map(([key, item]) => `${JSON.stringify(key)}:${canonicalJson(item)}`).join(",")}}`;
  }
  return JSON.stringify(value) ?? "undefined";
}

function getMesgNum(name: string): number {
  const value = Profile.MesgNum[name];
  if (value == null) {
    throw new Error(`FIT profile does not define message ${name}.`);
  }
  return value;
}
