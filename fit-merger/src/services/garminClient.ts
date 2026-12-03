import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import { mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { Decoder, Stream } from "@garmin/fitsdk";

const MAX_FIT_BYTES = 64 * 1024 * 1024;
const TOKEN_EXPIRY_SKEW_MS = 60_000;

interface GarminTokenSet {
  accessToken: string;
  refreshToken?: string;
  expiresAt?: number;
}

export interface GarminClientOptions {
  clientId?: string;
  clientSecret?: string;
  userAccessToken?: string;
  authorizeUrl?: string;
  tokenUrl?: string;
  redirectUri?: string;
  scope?: string;
  oauthClientAuth?: "body" | "basic";
  callbackAuth?: "bearer" | "none";
  tokenFile?: string;
  fitBackupDirectory?: string;
  allowedCallbackHosts?: readonly string[];
  fetchImpl?: typeof fetch;
}

export class GarminClientError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "GarminClientError";
  }
}

export class GarminClient {
  private readonly clientId: string | undefined;
  private readonly clientSecret: string | undefined;
  private readonly configuredAccessToken: string | undefined;
  private readonly authorizeUrl: string | undefined;
  private readonly tokenUrl: string | undefined;
  private readonly redirectUri: string | undefined;
  private readonly scope: string | undefined;
  private readonly oauthClientAuth: "body" | "basic";
  private readonly callbackAuth: "bearer" | "none";
  private readonly tokenFile: string;
  private readonly fitBackupDirectory: string;
  private readonly allowedCallbackHosts: ReadonlySet<string>;
  private readonly fetchImpl: typeof fetch;

  constructor(options: GarminClientOptions = {}) {
    this.clientId = options.clientId;
    this.clientSecret = options.clientSecret;
    this.configuredAccessToken = options.userAccessToken;
    this.authorizeUrl = options.authorizeUrl;
    this.tokenUrl = options.tokenUrl;
    this.redirectUri = options.redirectUri;
    this.scope = options.scope;
    this.oauthClientAuth = options.oauthClientAuth ?? "body";
    this.callbackAuth = options.callbackAuth ?? "bearer";
    this.tokenFile = resolve(options.tokenFile ?? ".data/garmin-oauth.json");
    this.fitBackupDirectory = resolve(
      options.fitBackupDirectory ?? ".data/fit-backups/garmin",
    );
    this.allowedCallbackHosts = new Set(
      (options.allowedCallbackHosts ?? [
        "apis.garmin.com",
        "connectapi.garmin.com",
        "healthapi.garmin.com",
      ])
        .map((host) => host.trim().toLowerCase())
        .filter(Boolean),
    );
    this.fetchImpl = options.fetchImpl ?? fetch;
  }

  authorizationUrl(state: string): URL {
    const authorizeUrl = this.authorizeUrl;
    const clientId = this.clientId;
    const redirectUri = this.redirectUri;
    if (authorizeUrl == null || clientId == null || redirectUri == null) {
      throw new GarminClientError(
        "Configure GARMIN_CLIENT_ID, GARMIN_OAUTH_AUTHORIZE_URL e GARMIN_REDIRECT_URI para iniciar o OAuth.",
      );
    }

    const url = new URL(authorizeUrl);
    if (url.protocol !== "https:" || url.username !== "" || url.password !== "") {
      throw new GarminClientError("A URL de autorização Garmin precisa usar HTTPS.");
    }
    url.searchParams.set("response_type", "code");
    url.searchParams.set("client_id", clientId);
    url.searchParams.set("redirect_uri", redirectUri);
    url.searchParams.set("state", state);
    if (this.scope != null && this.scope.trim() !== "") {
      url.searchParams.set("scope", this.scope);
    }
    return url;
  }

  createOAuthState(): string {
    return randomBytes(32).toString("base64url");
  }

  async exchangeAuthorizationCode(code: string): Promise<void> {
    const clientId = this.clientId;
    const clientSecret = this.clientSecret;
    const tokenUrl = this.tokenUrl;
    const redirectUri = this.redirectUri;
    if (
      clientId == null ||
      clientSecret == null ||
      tokenUrl == null ||
      redirectUri == null
    ) {
      throw new GarminClientError(
        "Configure as credenciais OAuth 2.0 e GARMIN_OAUTH_TOKEN_URL no .env.",
      );
    }

    const token = await this.requestToken(tokenUrl, {
      grant_type: "authorization_code",
      code,
      client_id: clientId,
      client_secret: clientSecret,
      redirect_uri: redirectUri,
    });
    this.saveToken(token);
  }

  async verifyWebhookAccessToken(token: string): Promise<boolean> {
    const candidates = new Set<string>();
    if (this.configuredAccessToken != null) {
      candidates.add(this.configuredAccessToken);
    }
    const savedToken = this.readSavedToken();
    if (savedToken != null) {
      candidates.add(savedToken.accessToken);
    }

    const incoming = Buffer.from(token);
    for (const candidate of candidates) {
      const expected = Buffer.from(candidate);
      if (incoming.length === expected.length && timingSafeEqual(incoming, expected)) {
        return true;
      }
    }
    return false;
  }

  async downloadActivityFit(callbackUrl: string): Promise<Buffer> {
    const url = this.validateCallbackUrl(callbackUrl);
    const accessToken = await this.getAccessToken();
    const headers: Record<string, string> = {
      accept: "application/vnd.garmin.fit, application/octet-stream",
      "user-agent": "garmin-triathlon-fit-merger/1.0",
    };
    if (this.callbackAuth === "bearer") {
      headers.authorization = `Bearer ${accessToken}`;
    }
    const response = await this.fetchImpl(url, {
      method: "GET",
      headers,
      redirect: "error",
      signal: AbortSignal.timeout(30_000),
    });
    if (!response.ok) {
      await response.body?.cancel();
      throw new GarminClientError(
        `Garmin FIT download returned HTTP ${response.status}.`,
      );
    }

    const contentLength = Number(response.headers.get("content-length"));
    if (Number.isFinite(contentLength) && contentLength > MAX_FIT_BYTES) {
      await response.body?.cancel();
      throw new GarminClientError("O arquivo FIT excede o limite de 64 MiB.");
    }

    const fit = await readResponseBuffer(response);

    this.saveRawFitBackup(callbackUrl, fit);

    const stream = Stream.fromBuffer(fit);
    const decoder = new Decoder(stream);
    if (!Decoder.isFIT(stream) || !decoder.checkIntegrity()) {
      throw new GarminClientError(
        "O backup bruto foi preservado, mas o FIT recebido da Garmin falhou na validação de integridade.",
      );
    }

    return fit;
  }

  rawFitBackupPath(callbackUrl: string): string {
    const id = createHash("sha256").update(callbackUrl).digest("hex");
    return resolve(this.fitBackupDirectory, `${id}.fit`);
  }

  private async getAccessToken(): Promise<string> {
    if (this.configuredAccessToken != null && this.configuredAccessToken.trim() !== "") {
      return this.configuredAccessToken;
    }
    const saved = this.readSavedToken();
    if (
      saved?.refreshToken != null &&
      saved.expiresAt != null &&
      saved.expiresAt <= Date.now() + TOKEN_EXPIRY_SKEW_MS
    ) {
      const token = await this.requestToken(this.requireTokenUrl(), {
        grant_type: "refresh_token",
        refresh_token: saved.refreshToken,
        client_id: this.requireClientId(),
        client_secret: this.requireClientSecret(),
      });
      const refreshed: GarminTokenSet = {
        ...token,
        refreshToken: token.refreshToken ?? saved.refreshToken,
      };
      this.saveToken(refreshed);
      return refreshed.accessToken;
    }

    const accessToken = saved?.accessToken;
    if (accessToken == null || accessToken.trim() === "") {
      throw new GarminClientError(
        "Garmin OAuth não está configurado. Defina GARMIN_USER_ACCESS_TOKEN ou conclua /oauth/garmin/start.",
      );
    }
    return accessToken;
  }

  private async requestToken(
    endpoint: string,
    values: Record<string, string>,
  ): Promise<GarminTokenSet> {
    const url = new URL(endpoint);
    if (url.protocol !== "https:" || url.username !== "" || url.password !== "") {
      throw new GarminClientError("O endpoint OAuth da Garmin precisa usar HTTPS.");
    }
    const bodyValues =
      this.oauthClientAuth === "basic"
        ? Object.fromEntries(
            Object.entries(values).filter(
              ([key]) => key !== "client_id" && key !== "client_secret",
            ),
          )
        : values;
    const headers: Record<string, string> = {
      "content-type": "application/x-www-form-urlencoded",
      accept: "application/json",
    };
    if (this.oauthClientAuth === "basic") {
      headers.authorization = `Basic ${Buffer.from(
        `${this.requireClientId()}:${this.requireClientSecret()}`,
      ).toString("base64")}`;
    }
    const response = await this.fetchImpl(url, {
      method: "POST",
      headers,
      body: new URLSearchParams(bodyValues),
      redirect: "error",
      signal: AbortSignal.timeout(15_000),
    });
    if (!response.ok) {
      await response.body?.cancel();
      throw new GarminClientError(
        `Garmin OAuth token exchange returned HTTP ${response.status}.`,
      );
    }

    const parsed: unknown = await response.json();
    if (
      parsed == null ||
      typeof parsed !== "object" ||
      !("access_token" in parsed) ||
      typeof parsed.access_token !== "string" ||
      parsed.access_token.length === 0
    ) {
      throw new GarminClientError("A resposta OAuth da Garmin não contém access_token.");
    }

    const token: GarminTokenSet = { accessToken: parsed.access_token };
    if ("refresh_token" in parsed && typeof parsed.refresh_token === "string") {
      token.refreshToken = parsed.refresh_token;
    }
    if ("expires_in" in parsed && typeof parsed.expires_in === "number") {
      token.expiresAt = Date.now() + parsed.expires_in * 1000;
    }
    return token;
  }

  private saveToken(token: GarminTokenSet): void {
    mkdirSync(dirname(this.tokenFile), { recursive: true, mode: 0o700 });
    const temporaryPath = `${this.tokenFile}.tmp`;
    writeFileSync(temporaryPath, JSON.stringify(token), { mode: 0o600 });
    renameSync(temporaryPath, this.tokenFile);
  }

  private readSavedToken(): GarminTokenSet | undefined {
    try {
      const parsed: unknown = JSON.parse(readFileSync(this.tokenFile, "utf8"));
      if (
        parsed == null ||
        typeof parsed !== "object" ||
        !("accessToken" in parsed) ||
        typeof parsed.accessToken !== "string"
      ) {
        throw new GarminClientError("O arquivo local de credenciais OAuth Garmin está inválido.");
      }

      const token: GarminTokenSet = { accessToken: parsed.accessToken };
      if ("refreshToken" in parsed && typeof parsed.refreshToken === "string") {
        token.refreshToken = parsed.refreshToken;
      }
      if ("expiresAt" in parsed && typeof parsed.expiresAt === "number") {
        token.expiresAt = parsed.expiresAt;
      }
      return token;
    } catch (error) {
      if (isFileNotFound(error)) {
        return undefined;
      }
      throw error;
    }
  }

  private saveRawFitBackup(callbackUrl: string, fit: Buffer): void {
    mkdirSync(this.fitBackupDirectory, { recursive: true, mode: 0o700 });
    const path = this.rawFitBackupPath(callbackUrl);
    const temporaryPath = `${path}.tmp`;
    writeFileSync(temporaryPath, fit, { mode: 0o600 });
    renameSync(temporaryPath, path);
  }

  validateCallbackUrl(callbackUrl: string): URL {
    let url: URL;
    try {
      url = new URL(callbackUrl);
    } catch {
      throw new GarminClientError("A callbackURL recebida da Garmin é inválida.");
    }
    if (
      url.protocol !== "https:" ||
      (url.port !== "" && url.port !== "443") ||
      url.username !== "" ||
      url.password !== "" ||
      !this.allowedCallbackHosts.has(url.hostname.toLowerCase())
    ) {
      throw new GarminClientError(
        "A callbackURL não usa HTTPS ou não pertence a um host Garmin permitido.",
      );
    }
    return url;
  }

  private requireClientId(): string {
    if (this.clientId == null || this.clientId === "") {
      throw new GarminClientError("Configure GARMIN_CLIENT_ID.");
    }
    return this.clientId;
  }

  private requireClientSecret(): string {
    if (this.clientSecret == null || this.clientSecret === "") {
      throw new GarminClientError("Configure GARMIN_CLIENT_SECRET.");
    }
    return this.clientSecret;
  }

  private requireTokenUrl(): string {
    if (this.tokenUrl == null || this.tokenUrl === "") {
      throw new GarminClientError("Configure GARMIN_OAUTH_TOKEN_URL.");
    }
    return this.tokenUrl;
  }
}

async function readResponseBuffer(response: Response): Promise<Buffer> {
  const reader = response.body?.getReader();
  if (reader == null) {
    throw new GarminClientError("A resposta Garmin não contém um arquivo FIT.");
  }
  const chunks: Uint8Array[] = [];
  let totalBytes = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) {
      break;
    }
    totalBytes += value.byteLength;
    if (totalBytes > MAX_FIT_BYTES) {
      await reader.cancel();
      throw new GarminClientError("O arquivo FIT excede o limite de 64 MiB.");
    }
    chunks.push(value);
  }
  if (totalBytes === 0) {
    throw new GarminClientError("A resposta Garmin está vazia.");
  }
  return Buffer.concat(chunks, totalBytes);
}

function isFileNotFound(error: unknown): boolean {
  return (
    error != null &&
    typeof error === "object" &&
    "code" in error &&
    error.code === "ENOENT"
  );
}
