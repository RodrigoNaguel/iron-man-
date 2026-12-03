import { gunzipSync } from "node:zlib";
import { Decoder, Stream } from "@garmin/fitsdk";

export interface IntervalsActivity {
  id: string | number;
  type?: string;
  start_date_local?: string;
  device_name?: string;
}

export interface IntervalsApiOptions {
  apiKey: string;
  athleteId?: string;
  baseUrl?: string;
  fetchImpl?: typeof fetch;
}

export class IntervalsApiError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "IntervalsApiError";
  }
}

export class IntervalsApi {
  private readonly apiKey: string;
  private readonly athleteId: string;
  private readonly baseUrl: string;
  private readonly fetchImpl: typeof fetch;

  constructor(options: IntervalsApiOptions) {
    if (options.apiKey.trim() === "") {
      throw new IntervalsApiError("INTERVALS_API_KEY não pode ficar vazio.");
    }

    this.apiKey = options.apiKey;
    this.athleteId = options.athleteId ?? "0";
    this.baseUrl = (options.baseUrl ?? "https://intervals.icu").replace(/\/+$/, "");
    this.fetchImpl = options.fetchImpl ?? fetch;
  }

  async listActivities(oldest: string, newest: string): Promise<IntervalsActivity[]> {
    const url = new URL(
      `/api/v1/athlete/${encodeURIComponent(this.athleteId)}/activities`,
      this.baseUrl,
    );
    url.searchParams.set("oldest", oldest);
    url.searchParams.set("newest", newest);

    const response = await this.request(url);
    const activities: unknown = await response.json();
    if (!Array.isArray(activities)) {
      throw new IntervalsApiError("Intervals.icu retornou uma lista de atividades inválida.");
    }

    return activities.flatMap((activity: unknown): IntervalsActivity[] => {
      if (
        activity == null ||
        typeof activity !== "object" ||
        !("id" in activity) ||
        (typeof activity.id !== "string" && typeof activity.id !== "number")
      ) {
        return [];
      }

      const row = activity as Record<string, unknown>;
      const result: IntervalsActivity = { id: row.id as string | number };
      if (typeof row.type === "string") {
        result.type = row.type;
      }
      if (typeof row.start_date_local === "string") {
        result.start_date_local = row.start_date_local;
      }
      if (typeof row.device_name === "string") {
        result.device_name = row.device_name;
      }
      return [result];
    });
  }

  async downloadOriginalFit(activityId: string | number): Promise<Buffer> {
    const response = await this.request(
      new URL(`/api/v1/activity/${encodeURIComponent(String(activityId))}/file`, this.baseUrl),
    );
    const downloaded = Buffer.from(await response.arrayBuffer());
    const fit = isGzip(downloaded) ? gunzipSync(downloaded) : downloaded;
    if (!Decoder.isFIT(Stream.fromBuffer(fit)) || !new Decoder(Stream.fromBuffer(fit)).checkIntegrity()) {
      throw new IntervalsApiError(
        `A atividade ${String(activityId)} não retornou um arquivo FIT íntegro.`,
      );
    }
    return fit;
  }

  async replaceActivityFit(activityId: string | number, fit: Buffer): Promise<void> {
    const form = new FormData();
    form.append("file", new Blob([Uint8Array.from(fit)]), "triathlon-multisport.fit");
    const url = new URL(
      `/api/v1/activity/${encodeURIComponent(String(activityId))}/file`,
      this.baseUrl,
    );
    url.searchParams.set("device_name", "Garmin");

    await this.request(url, { method: "POST", body: form });
  }

  async uploadActivityFit(fit: Buffer, name: string): Promise<void> {
    const form = new FormData();
    form.append("file", new Blob([Uint8Array.from(fit)]), "triathlon-multisport.fit");
    form.append("name", name);
    const url = new URL(
      `/api/v1/athlete/${encodeURIComponent(this.athleteId)}/activities`,
      this.baseUrl,
    );
    await this.request(url, { method: "POST", body: form });
  }

  async deleteActivity(activityId: string | number): Promise<void> {
    const url = new URL(
      `/api/v1/activity/${encodeURIComponent(String(activityId))}`,
      this.baseUrl,
    );
    const response = await this.request(url, { method: "DELETE", allowNotFound: true });
    await response.body?.cancel();
  }

  private async request(
    url: URL,
    options: RequestInit & { allowNotFound?: boolean } = {},
  ): Promise<Response> {
    const { allowNotFound = false, ...requestOptions } = options;
    const response = await this.fetchImpl(url, {
      ...requestOptions,
      headers: {
        authorization: `Basic ${Buffer.from(`API_KEY:${this.apiKey}`).toString("base64")}`,
        "user-agent": "garmin-triathlon-fit-merger/1.0",
        ...requestOptions.headers,
      },
    });

    if (allowNotFound && response.status === 404) {
      return response;
    }
    if (!response.ok) {
      const detail = (await response.text()).slice(0, 500);
      throw new IntervalsApiError(
        `Intervals.icu respondeu HTTP ${response.status}${detail ? `: ${detail}` : ""}`,
      );
    }

    return response;
  }
}

function isGzip(buffer: Buffer): boolean {
  return buffer.length >= 2 && buffer[0] === 0x1f && buffer[1] === 0x8b;
}
