import { existsSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import express, { type ErrorRequestHandler } from "express";
import multer from "multer";
import { FitMergeError, mergeTriathlonFits } from "./fitMerger.js";
import { IntervalsApi } from "./intervalsApi.js";
import { createGarminWebhookRouter } from "./routes/garminWebhook.js";
import { GarminClient } from "./services/garminClient.js";
import { GarminTriathlonOrchestrator } from "./services/garminTriathlonOrchestrator.js";

const MAX_UPLOAD_BYTES = 64 * 1024 * 1024;
const GARMIN_WORKER_INTERVAL_MS = 15_000;
const PROJECT_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const LOGO_PATH = resolve(PROJECT_ROOT, "resources/drawables/logo.jpeg");
const upload = multer({
  storage: multer.memoryStorage(),
  limits: {
    fileSize: MAX_UPLOAD_BYTES,
    files: 5,
  },
});

interface GarminServices {
  client: GarminClient;
  orchestrator: GarminTriathlonOrchestrator;
  adminToken?: string;
}

export function createApp(garminServices = createGarminServices()): express.Express {
  const app = express();
  app.use(express.json({ limit: "1mb" }));

  app.get("/health", (_request, response) => {
    response.json({ status: "ok" });
  });

  app.get("/logo.jpeg", (_request, response, next) => {
    if (!existsSync(LOGO_PATH)) {
      response.sendStatus(404);
      return;
    }
    response.sendFile(LOGO_PATH, (error) => {
      if (error != null) {
        next(error);
      }
    });
  });

  app.use(
    createGarminWebhookRouter({
      client: garminServices.client,
      orchestrator: garminServices.orchestrator,
      ...(garminServices.adminToken == null
        ? {}
        : { adminToken: garminServices.adminToken }),
    }),
  );

  app.post(
    "/merge-triathlon",
    upload.array("files", 5),
    (request, response, next) => {
      try {
        const uploaded = request.files;
        if (!Array.isArray(uploaded) || (uploaded.length !== 3 && uploaded.length !== 5)) {
          response.status(400).json({
            error: "Envie 3 ou 5 arquivos FIT usando o campo multipart 'files'.",
          });
          return;
        }

        const result = mergeTriathlonFits(
          uploaded.map((file) => ({
            name: file.originalname,
            buffer: file.buffer,
          })),
        );

        response
          .status(200)
          .type("application/fit")
          .setHeader("Content-Disposition", 'attachment; filename="triathlon-multisport.fit"')
          .send(result);
      } catch (error) {
        next(error);
      }
    },
  );

  const errorHandler: ErrorRequestHandler = (error, _request, response, _next) => {
    if (error instanceof FitMergeError) {
      response.status(400).json({ error: error.message });
      return;
    }
    if (error instanceof multer.MulterError) {
      response.status(400).json({ error: `Upload recusado: ${error.message}` });
      return;
    }
    if (
      error != null &&
      typeof error === "object" &&
      "type" in error &&
      error.type === "entity.parse.failed"
    ) {
      response.status(400).json({ error: "JSON de webhook inválido." });
      return;
    }

    console.error("FIT merge request failed:", error);
    response.status(500).json({ error: "Falha interna ao consolidar os arquivos FIT." });
  };
  app.use(errorHandler);

  return app;
}

function startServer(): void {
  const port = Number(process.env.PORT ?? 3000);
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new Error("PORT precisa ser um número entre 1 e 65535.");
  }

  const garminServices = createGarminServices();
  createApp(garminServices).listen(port, () => {
    console.log(`FIT merger listening on http://localhost:${port}`);
    void garminServices.orchestrator.processPending().catch(() => {
      console.error("Falha ao recuperar a fila Garmin persistida.");
    });
    const worker = setInterval(() => {
      void garminServices.orchestrator.processPending().catch(() => {
        console.error("Falha no ciclo assíncrono da fila Garmin.");
      });
    }, GARMIN_WORKER_INTERVAL_MS);
    worker.unref();
  });
}

function createGarminServices(): GarminServices {
  const oauthClientAuth = process.env.GARMIN_OAUTH_CLIENT_AUTH ?? "body";
  if (oauthClientAuth !== "body" && oauthClientAuth !== "basic") {
    throw new Error("GARMIN_OAUTH_CLIENT_AUTH precisa ser 'body' ou 'basic'.");
  }
  const callbackAuth = process.env.GARMIN_CALLBACK_AUTH ?? "bearer";
  if (callbackAuth !== "bearer" && callbackAuth !== "none") {
    throw new Error("GARMIN_CALLBACK_AUTH precisa ser 'bearer' ou 'none'.");
  }
  const allowedHosts = process.env.GARMIN_CALLBACK_ALLOWED_HOSTS
    ?.split(",")
    .map((host) => host.trim())
    .filter(Boolean);
  const client = new GarminClient({
    ...(process.env.GARMIN_CLIENT_ID == null ? {} : { clientId: process.env.GARMIN_CLIENT_ID }),
    ...(process.env.GARMIN_CLIENT_SECRET == null
      ? {}
      : { clientSecret: process.env.GARMIN_CLIENT_SECRET }),
    ...(process.env.GARMIN_USER_ACCESS_TOKEN == null
      ? {}
      : { userAccessToken: process.env.GARMIN_USER_ACCESS_TOKEN }),
    ...(process.env.GARMIN_OAUTH_AUTHORIZE_URL == null
      ? {}
      : { authorizeUrl: process.env.GARMIN_OAUTH_AUTHORIZE_URL }),
    ...(process.env.GARMIN_OAUTH_TOKEN_URL == null
      ? {}
      : { tokenUrl: process.env.GARMIN_OAUTH_TOKEN_URL }),
    ...(process.env.GARMIN_REDIRECT_URI == null
      ? {}
      : { redirectUri: process.env.GARMIN_REDIRECT_URI }),
    ...(process.env.GARMIN_OAUTH_SCOPE == null
      ? {}
      : { scope: process.env.GARMIN_OAUTH_SCOPE }),
    oauthClientAuth,
    callbackAuth,
    ...(process.env.GARMIN_OAUTH_TOKEN_FILE == null
      ? {}
      : { tokenFile: process.env.GARMIN_OAUTH_TOKEN_FILE }),
    fitBackupDirectory: `${process.env.GARMIN_DATA_DIR ?? ".data"}/fit-backups/garmin`,
    ...(allowedHosts == null ? {} : { allowedCallbackHosts: allowedHosts }),
  });
  const uploadProvider = process.env.TARGET_UPLOAD_PROVIDER ?? "none";
  if (uploadProvider !== "intervals" && uploadProvider !== "none") {
    throw new Error("TARGET_UPLOAD_PROVIDER precisa ser 'intervals' ou 'none'.");
  }
  const intervalsApi =
    uploadProvider === "intervals" && process.env.INTERVALS_API_KEY != null
      ? new IntervalsApi({
          apiKey: process.env.INTERVALS_API_KEY,
          ...(process.env.INTERVALS_ATHLETE_ID == null
            ? {}
            : { athleteId: process.env.INTERVALS_ATHLETE_ID }),
        })
      : undefined;
  const dryRun = parseBoolean(process.env.GARMIN_DRY_RUN, true);
  const orchestrator = new GarminTriathlonOrchestrator({
    client,
    dataDirectory: process.env.GARMIN_DATA_DIR ?? ".data",
    settleSeconds: parsePositiveInteger(process.env.GARMIN_STAGE_SETTLE_SECONDS, 180),
    uploadProvider,
    dryRun,
    ...(intervalsApi == null ? {} : { intervalsApi }),
  });
  return {
    client,
    orchestrator,
    ...(process.env.GARMIN_ADMIN_TOKEN == null
      ? {}
      : { adminToken: process.env.GARMIN_ADMIN_TOKEN }),
  };
}

function parseBoolean(value: string | undefined, defaultValue: boolean): boolean {
  if (value == null || value.trim() === "") {
    return defaultValue;
  }
  if (value.toLowerCase() === "true") {
    return true;
  }
  if (value.toLowerCase() === "false") {
    return false;
  }
  throw new Error("GARMIN_DRY_RUN precisa ser 'true' ou 'false'.");
}

function parsePositiveInteger(value: string | undefined, defaultValue: number): number {
  if (value == null || value.trim() === "") {
    return defaultValue;
  }
  const parsed = Number(value);
  if (!Number.isInteger(parsed) || parsed < 0) {
    throw new Error("GARMIN_STAGE_SETTLE_SECONDS precisa ser um inteiro não negativo.");
  }
  return parsed;
}

const entrypoint = process.argv[1];
if (entrypoint != null && import.meta.url === pathToFileURL(entrypoint).href) {
  startServer();
}
