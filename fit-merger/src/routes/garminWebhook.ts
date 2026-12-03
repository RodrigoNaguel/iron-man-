import { timingSafeEqual } from "node:crypto";
import { Router, type Request } from "express";
import type { GarminClient } from "../services/garminClient.js";
import type {
  GarminActivityFile,
  GarminTriathlonOrchestrator,
} from "../services/garminTriathlonOrchestrator.js";

const OAUTH_STATE_TTL_MS = 10 * 60 * 1000;

interface GarminWebhookDependencies {
  client: Pick<
    GarminClient,
    | "createOAuthState"
    | "authorizationUrl"
    | "exchangeAuthorizationCode"
    | "verifyWebhookAccessToken"
    | "validateCallbackUrl"
  >;
  orchestrator: Pick<
    GarminTriathlonOrchestrator,
    "enqueue" | "processPending" | "listMergedActivities" | "getMergedActivity"
  >;
  logger?: Pick<Console, "error">;
  adminToken?: string;
}

export function createGarminWebhookRouter(
  dependencies: GarminWebhookDependencies,
): Router {
  const router = Router();
  const logger = dependencies.logger ?? console;
  const oauthStates = new Map<string, number>();

  router.post(
    "/webhooks/garmin/activity-files",
    (request, response, next) => {
      void (async () => {
        const body = request.body as unknown;
        if (
          body == null ||
          typeof body !== "object" ||
          !("activityFiles" in body) ||
          !Array.isArray(body.activityFiles)
        ) {
          response.status(400).json({ error: "Payload precisa conter activityFiles[]." });
          return;
        }
        if (body.activityFiles.length > 20) {
          response.status(413).json({ error: "Um webhook pode conter no máximo 20 arquivos." });
          return;
        }

        const activityFiles: GarminActivityFile[] = [];
        for (const rawFile of body.activityFiles) {
          const parsed = parseActivityFile(rawFile);
          if (parsed == null) {
            response.status(400).json({
              error:
                "Cada activityFiles[] deve conter userId, userAccessToken, callbackURL, startTimeInSeconds, fileType e activityType válidos.",
            });
            return;
          }
          if (parsed.fileType.toUpperCase() !== "FIT") {
            continue;
          }
          try {
            dependencies.client.validateCallbackUrl(parsed.callbackURL);
          } catch {
            response.status(400).json({ error: "callbackURL Garmin inválida ou não permitida." });
            return;
          }
          if (
            !(await dependencies.client.verifyWebhookAccessToken(parsed.userAccessToken))
          ) {
            response.status(401).json({ error: "Token de usuário Garmin não autorizado." });
            return;
          }
          activityFiles.push(parsed);
        }

        let queued = 0;
        let duplicates = 0;
        for (const file of activityFiles) {
          const result = dependencies.orchestrator.enqueue(file);
          if (result.duplicate) {
            duplicates += 1;
          } else {
            queued += 1;
          }
        }

        response.status(200).json({ status: "accepted", queued, duplicates });
        setImmediate(() => {
          void dependencies.orchestrator.processPending().catch(() => {
            logger.error("Falha ao processar a fila Garmin; os jobs persistidos serão repetidos.");
          });
        });
      })().catch(next);
    },
  );

  router.get("/oauth/garmin/start", (_request, response) => {
    try {
      for (const [storedState, expiresAt] of oauthStates) {
        if (expiresAt < Date.now()) {
          oauthStates.delete(storedState);
        }
      }
      const state = dependencies.client.createOAuthState();
      const authorizeUrl = dependencies.client.authorizationUrl(state);
      oauthStates.set(state, Date.now() + OAUTH_STATE_TTL_MS);
      response.redirect(authorizeUrl.toString());
    } catch (error) {
      response.status(503).json({
        error: error instanceof Error ? error.message : "OAuth Garmin indisponível.",
      });
    }
  });

  router.get("/oauth/garmin/callback", (request, response, next) => {
    void (async () => {
      const error = queryString(request, "error");
      if (error != null) {
        response.status(400).json({ error: "Autorização Garmin recusada." });
        return;
      }

      const state = queryString(request, "state");
      const code = queryString(request, "code");
      const expiresAt = state == null ? undefined : oauthStates.get(state);
      if (
        state == null ||
        code == null ||
        expiresAt == null ||
        expiresAt < Date.now()
      ) {
        if (state != null) {
          oauthStates.delete(state);
        }
        response.status(400).json({ error: "Callback OAuth Garmin inválido ou expirado." });
        return;
      }

      oauthStates.delete(state);
      await dependencies.client.exchangeAuthorizationCode(code);
      response.status(200).json({ status: "Garmin conectado." });
    })().catch(next);
  });

  router.get("/merged-activities", (request, response) => {
    if (!isAuthorizedAdmin(request, dependencies.adminToken)) {
      response.status(401).json({ error: "Autorização administrativa necessária." });
      return;
    }
    response.json(dependencies.orchestrator.listMergedActivities());
  });

  router.get("/merged-activities/:id", (request, response) => {
    if (!isAuthorizedAdmin(request, dependencies.adminToken)) {
      response.status(401).json({ error: "Autorização administrativa necessária." });
      return;
    }
    const activity = dependencies.orchestrator.getMergedActivity(request.params.id);
    if (activity == null) {
      response.status(404).json({ error: "Atividade consolidada não encontrada." });
      return;
    }
    response
      .type("application/fit")
      .setHeader(
        "Content-Disposition",
        `attachment; filename="triathlon-${activity.metadata.date}.fit"`,
      )
      .send(activity.buffer);
  });

  return router;
}

function isAuthorizedAdmin(request: Request, adminToken: string | undefined): boolean {
  const authorization = request.get("authorization");
  if (
    adminToken == null ||
    adminToken === "" ||
    authorization == null ||
    !authorization.startsWith("Bearer ")
  ) {
    return false;
  }
  const supplied = Buffer.from(authorization.slice("Bearer ".length));
  const expected = Buffer.from(adminToken);
  return supplied.length === expected.length && timingSafeEqual(supplied, expected);
}

function parseActivityFile(value: unknown): GarminActivityFile | undefined {
  if (value == null || typeof value !== "object") {
    return undefined;
  }
  const file = value as Record<string, unknown>;
  const userId =
    typeof file.userId === "string" ||
    (typeof file.userId === "number" && Number.isSafeInteger(file.userId))
      ? String(file.userId)
      : undefined;
  const activityId =
    typeof file.activityId === "string" ||
    (typeof file.activityId === "number" && Number.isSafeInteger(file.activityId))
      ? String(file.activityId)
      : undefined;
  const startTimeInSeconds =
    typeof file.startTimeInSeconds === "number" ? file.startTimeInSeconds : undefined;
  const activityType =
    typeof file.activityType === "string" ? file.activityType : undefined;

  if (
    userId == null ||
    userId.length === 0 ||
    userId.length > 256 ||
    typeof file.userAccessToken !== "string" ||
    file.userAccessToken.length === 0 ||
    file.userAccessToken.length > 8192 ||
    typeof file.callbackURL !== "string" ||
    file.callbackURL.length > 2048 ||
    startTimeInSeconds == null ||
    !Number.isSafeInteger(startTimeInSeconds) ||
    startTimeInSeconds <= 0 ||
    typeof file.fileType !== "string" ||
    activityType == null ||
    activityType.length > 128 ||
    (activityId != null && activityId.length > 512) ||
    !Number.isFinite(new Date(startTimeInSeconds * 1000).getTime())
  ) {
    return undefined;
  }

  return {
    userId,
    userAccessToken: file.userAccessToken,
    callbackURL: file.callbackURL,
    startTimeInSeconds,
    fileType: file.fileType,
    activityType,
    ...(activityId == null ? {} : { activityId }),
  };
}

function queryString(request: Request, key: string): string | undefined {
  const value = request.query[key];
  return typeof value === "string" ? value : undefined;
}
