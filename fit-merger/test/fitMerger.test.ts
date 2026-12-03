import assert from "node:assert/strict";
import { once } from "node:events";
import { after, test } from "node:test";
import { mkdtempSync, readFileSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { gzipSync } from "node:zlib";
import {
  Decoder,
  Encoder,
  Profile,
  Stream,
  type FitMessages,
  type Mesg,
} from "@garmin/fitsdk";
import { createApp } from "../src/server.js";
import {
  FitMergeError,
  isMergedTriathlonFit,
  mergeTriathlonFits,
  type FitInput,
} from "../src/fitMerger.js";
import {
  findTriathlonGroups,
  runAutomationCycle,
  type AutomationState,
  type AutomationStateStore,
  type IntervalsAutomationApi,
} from "../src/triathlonAutomation.js";
import { IntervalsApi } from "../src/intervalsApi.js";
import { GarminClient } from "../src/services/garminClient.js";
import { GarminTriathlonOrchestrator } from "../src/services/garminTriathlonOrchestrator.js";

const BASE_TIME = Date.UTC(2025, 0, 1);
const server = createApp().listen(0);
await once(server, "listening");
const address = server.address();
if (address == null || typeof address === "string") {
  throw new Error("Could not start test HTTP server.");
}
const serverUrl = `http://127.0.0.1:${address.port}`;

after(async () => {
  server.close();
  await once(server, "close");
});

test("merges three sport FITs, inserts T1/T2, and retains per-stage records", () => {
  const inputs = [
    createFit("run.fit", "running", 30, 40, 300),
    createFit("swim.fit", "swimming", 0, 10, 100),
    createFit("bike.fit", "cycling", 15, 25, 200),
  ];

  const result = mergeTriathlonFits(inputs);
  const decoded = readFit(result);
  const sessions = decoded.sessionMesgs ?? [];
  const laps = decoded.lapMesgs ?? [];
  const records = decoded.recordMesgs ?? [];
  const events = decoded.eventMesgs ?? [];
  const activity = decoded.activityMesgs ?? [];

  assert.deepEqual(sessions.map(({ sport }) => sport), [
    "swimming",
    "transition",
    "cycling",
    "transition",
    "running",
  ]);
  assert.deepEqual(sessions.map(({ totalTimerTime }) => totalTimerTime), [10, 5, 10, 5, 10]);
  assert.deepEqual(sessions.map(({ messageIndex }) => messageIndex), [0, 1, 2, 3, 4]);
  assert.deepEqual(sessions.map(({ firstLapIndex }) => firstLapIndex), [0, 1, 2, 3, 4]);
  assert.equal(laps.length, 5);
  assert.deepEqual(laps.map(({ messageIndex }) => messageIndex), [0, 1, 2, 3, 4]);
  assert.deepEqual(records.map(({ heartRate }) => heartRate), [100, 115, 130]);
  assert.deepEqual(records.map(({ distance }) => distance), [100, 200, 300]);
  assert.equal(events.filter(({ eventType }) => eventType === "start").length, 5);
  assert.equal(events.filter(({ eventType }) => eventType === "stopAll").length, 5);
  assert.equal(activity.length, 1);
  assert.equal(activity[0]?.type, "autoMultiSport");
  assert.equal(activity[0]?.numSessions, 5);
  assert.equal(activity[0]?.totalTimerTime, 40);
});

test("accepts five existing FIT stages in chronological order", () => {
  const inputs = [
    createFit("run.fit", "running", 26, 36, 300),
    createFit("transition-2.fit", "transition", 23, 26, 0),
    createFit("bike.fit", "cycling", 13, 23, 200),
    createFit("swim.fit", "swimming", 0, 10, 100),
    createFit("transition-1.fit", "transition", 10, 13, 0),
  ];

  const decoded = readFit(mergeTriathlonFits(inputs));
  assert.deepEqual(
    (decoded.sessionMesgs ?? []).map(({ sport }) => sport),
    ["swimming", "transition", "cycling", "transition", "running"],
  );
  assert.deepEqual(
    (decoded.sessionMesgs ?? []).map(({ totalTimerTime }) => totalTimerTime),
    [10, 3, 10, 3, 10],
  );
});

test("rejects malformed or incomplete FIT inputs with an actionable error", () => {
  assert.throws(
    () =>
      mergeTriathlonFits([
        { name: "broken.fit", buffer: Buffer.from("not FIT") },
        createFit("bike.fit", "cycling", 15, 25, 200),
        createFit("run.fit", "running", 30, 40, 300),
      ]),
    (error: unknown) =>
      error instanceof FitMergeError && error.message.includes("não é um arquivo FIT válido"),
  );
});

test("HTTP endpoint returns a validated FIT file for multipart uploads", async () => {
  const form = new FormData();
  for (const input of [
    createFit("swim.fit", "swimming", 0, 10, 100),
    createFit("bike.fit", "cycling", 15, 25, 200),
    createFit("run.fit", "running", 30, 40, 300),
  ]) {
    form.append("files", new Blob([Uint8Array.from(input.buffer)]), input.name);
  }

  const response = await fetch(`${serverUrl}/merge-triathlon`, {
    method: "POST",
    body: form,
  });
  assert.equal(response.status, 200);
  assert.match(response.headers.get("content-type") ?? "", /application\/fit/);
  const output = Buffer.from(await response.arrayBuffer());
  assert.equal(Decoder.isFIT(Stream.fromBuffer(output)), true);
  assert.equal(readFit(output).sessionMesgs?.length, 5);
});

test("HTTP endpoint serves the repository logo as JPEG", async () => {
  const response = await fetch(`${serverUrl}/logo.jpeg`);
  assert.equal(response.status, 200);
  assert.match(response.headers.get("content-type") ?? "", /^image\/jpeg/);
  const image = Buffer.from(await response.arrayBuffer());
  assert.deepEqual(image.subarray(0, 3), Buffer.from([0xff, 0xd8, 0xff]));
});

test("groups only a complete chronological triathlon sequence from one device", () => {
  const activities = [
    { id: "run", type: "Run", start_date_local: "2025-01-01T10:00:00", device_name: "Garmin" },
    { id: "bike", type: "Ride", start_date_local: "2025-01-01T08:00:00", device_name: "Garmin" },
    { id: "swim", type: "OpenWaterSwim", start_date_local: "2025-01-01T07:00:00", device_name: "Garmin" },
    { id: "another-run", type: "Run", start_date_local: "2025-01-01T11:00:00", device_name: "Garmin" },
  ];

  assert.deepEqual(findTriathlonGroups(activities), []);
  assert.deepEqual(
    findTriathlonGroups(activities.slice(0, 3)).map(({ activities: stages }) =>
      stages.map(({ id }) => id),
    ),
    [["swim", "bike", "run"]],
  );
  assert.deepEqual(
    findTriathlonGroups(
      activities.slice(0, 3).map((activity, index) =>
        index === 1 ? { ...activity, device_name: "Another watch" } : activity,
      ),
    ),
    [],
  );
  assert.deepEqual(
    findTriathlonGroups([
      ...activities.slice(0, 3),
      { id: "t1", type: "Transition", start_date_local: "2025-01-01T07:30:00", device_name: "Other" },
    ]),
    [],
  );
});

test("automation dry-run validates a group without changing Intervals activities", async () => {
  const api = createFakeIntervalsApi();
  const stateStore = new MemoryStateStore();
  const logs: string[] = [];

  await runAutomationCycle({
    api,
    stateStore,
    dryRun: true,
    deleteSourceActivities: true,
    now: new Date("2025-01-01T12:00:00"),
    logger: { log: (message) => logs.push(String(message)), error: console.error },
  });

  assert.match(logs[0] ?? "", /DRY RUN/);
  assert.equal(api.replacedActivityId, undefined);
  assert.deepEqual(api.deletedActivityIds, []);
  assert.deepEqual(stateStore.load().completedGroups, []);
});

test("automation replaces the swim file, verifies it, then removes only the other stages", async () => {
  const api = createFakeIntervalsApi();
  const stateStore = new MemoryStateStore();
  const backupDirectory = mkdtempSync(join(tmpdir(), "fit-merger-test-"));

  try {
    await runAutomationCycle({
      api,
      stateStore,
      dryRun: false,
      deleteSourceActivities: true,
      backupDirectory,
      now: new Date("2025-01-01T12:00:00"),
      logger: { log: () => undefined, error: console.error },
    });

    assert.equal(api.replacedActivityId, "swim");
    assert.deepEqual(api.deletedActivityIds, ["bike", "run"]);
    assert.equal(isMergedTriathlonFit(api.files.get("swim")!), true);
    assert.equal(Object.keys(stateStore.load().pendingMerges).length, 0);
    assert.equal(stateStore.load().completedGroups.length, 1);
    const backupFiles = readdirSync(join(backupDirectory, readdirSync(backupDirectory)[0]!));
    assert.equal(backupFiles.length, 4);
    assert.ok(backupFiles.includes("triathlon-multisport.fit"));
  } finally {
    rmSync(backupDirectory, { recursive: true, force: true });
  }
});

test("automation rejects suspiciously long gaps before changing remote activities", async () => {
  const api = new FakeIntervalsApi(
    [
      { id: "swim", type: "Swim", start_date_local: "2025-01-01T07:00:00", device_name: "Garmin" },
      { id: "bike", type: "Ride", start_date_local: "2025-01-01T09:00:00", device_name: "Garmin" },
      { id: "run", type: "Run", start_date_local: "2025-01-01T10:00:00", device_name: "Garmin" },
    ],
    new Map([
      ["swim", createFit("swim.fit", "swimming", 0, 10, 100).buffer],
      ["bike", createFit("bike.fit", "cycling", 5_500, 5_510, 200).buffer],
      ["run", createFit("run.fit", "running", 5_520, 5_530, 300).buffer],
    ]),
  );
  const stateStore = new MemoryStateStore();

  await assert.rejects(
    runAutomationCycle({
      api,
      stateStore,
      dryRun: false,
      deleteSourceActivities: true,
      now: new Date("2025-01-01T12:00:00"),
      logger: { log: () => undefined, error: console.error },
    }),
    /excede 90 minutos/,
  );
  assert.equal(api.replacedActivityId, undefined);
  assert.deepEqual(api.deletedActivityIds, []);
  assert.deepEqual(stateStore.load().pendingMerges, {});
});

test("automation does not delete source stages when the replaced file fails verification", async () => {
  const api = createFakeIntervalsApi();
  api.replaceActivityFit = async (activityId) => {
    api.replacedActivityId = activityId;
  };
  const stateStore = new MemoryStateStore();
  const backupDirectory = mkdtempSync(join(tmpdir(), "fit-merger-failed-"));

  try {
    await assert.rejects(
      runAutomationCycle({
        api,
        stateStore,
        dryRun: false,
        deleteSourceActivities: true,
        backupDirectory,
        now: new Date("2025-01-01T12:00:00"),
        logger: { log: () => undefined, error: console.error },
      }),
      /não foi confirmada como multisport/,
    );
    assert.equal(api.replacedActivityId, "swim");
    assert.deepEqual(api.deletedActivityIds, []);
  } finally {
    rmSync(backupDirectory, { recursive: true, force: true });
  }
});

test("Intervals API uses personal-key auth and decompresses original activity FITs", async () => {
  const sourceFit = createFit("swim.fit", "swimming", 0, 10, 100).buffer;
  const requests: Array<{ url: string; authorization: string | null }> = [];
  const api = new IntervalsApi({
    apiKey: "test-secret",
    baseUrl: "https://intervals.test",
    fetchImpl: async (input, init) => {
      const requestUrl = String(input);
      requests.push({
        url: requestUrl,
        authorization: new Headers(init?.headers).get("authorization"),
      });
      if (requestUrl.includes("/activities?")) {
        return new Response(JSON.stringify([{ id: "swim", type: "Swim" }]), {
          status: 200,
          headers: { "content-type": "application/json" },
        });
      }
      return new Response(Uint8Array.from(gzipSync(sourceFit)), { status: 200 });
    },
  });

  const activities = await api.listActivities("2025-01-01", "2025-01-02");
  const downloaded = await api.downloadOriginalFit("swim");

  assert.equal(activities[0]?.id, "swim");
  assert.deepEqual(downloaded, sourceFit);
  assert.match(requests[0]?.url ?? "", /oldest=2025-01-01&newest=2025-01-02/);
  assert.equal(
    requests[0]?.authorization,
    `Basic ${Buffer.from("API_KEY:test-secret").toString("base64")}`,
  );
});

test("Intervals API replaces an activity FIT in place and treats deleted sources idempotently", async () => {
  const calls: Array<{
    url: string;
    method: string;
    authorization: string | null;
    body: FormData | null;
  }> = [];
  const api = new IntervalsApi({
    apiKey: "test-secret",
    baseUrl: "https://intervals.test",
    fetchImpl: async (input, init) => {
      calls.push({
        url: String(input),
        method: init?.method ?? "GET",
        authorization: new Headers(init?.headers).get("authorization"),
        body: init?.body instanceof FormData ? init.body : null,
      });
      return new Response(null, { status: calls.at(-1)?.method === "DELETE" ? 404 : 200 });
    },
  });

  const fit = createFit("triathlon.fit", "swimming", 0, 10, 100).buffer;
  await api.replaceActivityFit("original-swim", fit);
  await api.deleteActivity("old-bike");

  assert.equal(calls[0]?.method, "POST");
  assert.match(calls[0]?.url ?? "", /\/api\/v1\/activity\/original-swim\/file\?device_name=Garmin/);
  assert.equal(calls[0]?.authorization, `Basic ${Buffer.from("API_KEY:test-secret").toString("base64")}`);
  assert.equal(calls[0]?.body?.get("file") instanceof Blob, true);
  assert.equal(calls[1]?.method, "DELETE");
  assert.match(calls[1]?.url ?? "", /\/api\/v1\/activity\/old-bike$/);
});

test("Intervals API can create a new activity from a consolidated FIT", async () => {
  let requestUrl = "";
  let requestBody: FormData | undefined;
  const api = new IntervalsApi({
    apiKey: "test-secret",
    athleteId: "athlete-1",
    baseUrl: "https://intervals.test",
    fetchImpl: async (input, init) => {
      requestUrl = String(input);
      requestBody = init?.body instanceof FormData ? init.body : undefined;
      return new Response(null, { status: 201 });
    },
  });

  await api.uploadActivityFit(
    createFit("triathlon.fit", "swimming", 0, 10, 100).buffer,
    "Triathlon 2025-01-01",
  );

  assert.equal(requestUrl, "https://intervals.test/api/v1/athlete/athlete-1/activities");
  assert.equal(requestBody?.get("name"), "Triathlon 2025-01-01");
  assert.equal(requestBody?.get("file") instanceof Blob, true);
});

test("Garmin OAuth 2 callback, push webhook and async triathlon merge are idempotent", async () => {
  const dataDirectory = mkdtempSync(join(tmpdir(), "garmin-webhook-test-"));
  const fits = new Map([
    ["swim", createFit("swim.fit", "swimming", 0, 10, 100).buffer],
    ["bike", createFit("bike.fit", "cycling", 15, 25, 200).buffer],
    ["run", createFit("run.fit", "running", 30, 40, 300).buffer],
  ]);
  const oauthRequests: Array<{ url: string; body: URLSearchParams | null }> = [];
  const downloadAuthorization: Array<string | null> = [];
  const uploadedNames: string[] = [];
  const client = new GarminClient({
    clientId: "test-client",
    clientSecret: "test-secret",
    authorizeUrl: "https://garmin.test/oauth/authorize",
    tokenUrl: "https://garmin.test/oauth/token",
    redirectUri: "https://service.test/oauth/garmin/callback",
    tokenFile: join(dataDirectory, "oauth.json"),
    fitBackupDirectory: join(dataDirectory, "fit-backups/garmin"),
    allowedCallbackHosts: ["garmin.test"],
    fetchImpl: async (input, init) => {
      const url = String(input);
      if (url === "https://garmin.test/oauth/token") {
        oauthRequests.push({
          url,
          body: init?.body instanceof URLSearchParams ? init.body : null,
        });
        return Response.json({ access_token: "issued-token", expires_in: 3600 });
      }

      const stage = new URL(url).pathname.slice(1);
      downloadAuthorization.push(new Headers(init?.headers).get("authorization"));
      const fit = fits.get(stage);
      return fit == null
        ? new Response(null, { status: 404 })
        : new Response(Uint8Array.from(fit), { status: 200 });
    },
  });
  const orchestrator = new GarminTriathlonOrchestrator({
    client,
    dataDirectory,
    settleSeconds: 0,
    uploadProvider: "intervals",
    dryRun: false,
    intervalsApi: {
      uploadActivityFit: async (_fit, name) => {
        uploadedNames.push(name);
      },
    },
    now: () => new Date(BASE_TIME + 60_000),
    logger: { log: () => undefined, error: console.error },
  });
  const appServer = createApp({ client, orchestrator, adminToken: "private-token" }).listen(0);
  await once(appServer, "listening");
  const address = appServer.address();
  if (address == null || typeof address === "string") {
    throw new Error("Could not start Garmin integration test server.");
  }
  const url = `http://127.0.0.1:${address.port}`;

  try {
    const startResponse = await fetch(`${url}/oauth/garmin/start`, {
      redirect: "manual",
    });
    assert.equal(startResponse.status, 302);
    const authorizeUrl = new URL(startResponse.headers.get("location")!);
    assert.equal(authorizeUrl.searchParams.get("client_id"), "test-client");
    const state = authorizeUrl.searchParams.get("state");
    assert.ok(state);

    const callbackResponse = await fetch(
      `${url}/oauth/garmin/callback?code=auth-code&state=${encodeURIComponent(state)}`,
    );
    assert.equal(callbackResponse.status, 200);
    assert.equal(oauthRequests[0]?.body?.get("grant_type"), "authorization_code");
    assert.equal(oauthRequests[0]?.body?.get("code"), "auth-code");
    assert.equal((await fetch(`${url}/merged-activities`)).status, 401);

    const activityFiles = [
      { activityId: "swim", path: "swim", start: 0, sport: "swimming" },
      { activityId: "bike", path: "bike", start: 15, sport: "cycling" },
      { activityId: "run", path: "run", start: 30, sport: "running" },
    ].map(({ activityId, path, start, sport }) => ({
      userId: 12345,
      userAccessToken: "issued-token",
      callbackURL: `https://garmin.test/${path}`,
      startTimeInSeconds: Math.floor((BASE_TIME + start * 1000) / 1000),
      fileType: "FIT",
      activityType: sport,
      activityId,
    }));
    const webhookStartedAt = Date.now();
    const webhookResponse = await fetch(`${url}/webhooks/garmin/activity-files`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ activityFiles }),
    });
    assert.ok(Date.now() - webhookStartedAt < 2_000);
    assert.equal(webhookResponse.status, 200);
    assert.deepEqual(await webhookResponse.json(), {
      status: "accepted",
      queued: 3,
      duplicates: 0,
    });

    await waitFor(async () => orchestrator.listMergedActivities().length === 1);
    assert.deepEqual(uploadedNames, ["Triathlon 2025-01-01"]);
    assert.equal(orchestrator.listMergedActivities()[0]?.uploadedToIntervals, true);
    assert.deepEqual(downloadAuthorization, [
      "Bearer issued-token",
      "Bearer issued-token",
      "Bearer issued-token",
    ]);
    const merged = orchestrator.listMergedActivities()[0]!;
    const listResponse = await fetch(`${url}/merged-activities`, {
      headers: { authorization: "Bearer private-token" },
    });
    assert.equal(listResponse.status, 200);
    assert.equal((await listResponse.json() as unknown[]).length, 1);
    const downloadedFit = await fetch(`${url}/merged-activities/${merged.id}`, {
      headers: { authorization: "Bearer private-token" },
    });
    assert.equal(downloadedFit.status, 200);
    assert.equal(readFit(Buffer.from(await downloadedFit.arrayBuffer())).sessionMesgs?.length, 5);

    const duplicateResponse = await fetch(`${url}/webhooks/garmin/activity-files`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ activityFiles }),
    });
    assert.deepEqual(await duplicateResponse.json(), {
      status: "accepted",
      queued: 0,
      duplicates: 3,
    });
    assert.equal(
      readdirSync(join(dataDirectory, "fit-backups/garmin")).filter((file) =>
        file.endsWith(".fit"),
      ).length,
      3,
    );
    assert.equal(
      readFileSync(join(dataDirectory, "garmin-state.json"), "utf8").includes("issued-token"),
      false,
    );
  } finally {
    appServer.close();
    await once(appServer, "close");
    rmSync(dataDirectory, { recursive: true, force: true });
  }
});

test("Garmin webhook rejects callback URLs outside the configured HTTPS host allowlist", async () => {
  const client = new GarminClient({
    userAccessToken: "test-token",
    allowedCallbackHosts: ["garmin.test"],
  });
  const dataDirectory = mkdtempSync(join(tmpdir(), "garmin-url-test-"));
  const orchestrator = new GarminTriathlonOrchestrator({
    client,
    dataDirectory,
  });
  const appServer = createApp({ client, orchestrator }).listen(0);
  await once(appServer, "listening");
  const address = appServer.address();
  if (address == null || typeof address === "string") {
    throw new Error("Could not start Garmin URL test server.");
  }

  try {
    const response = await fetch(
      `http://127.0.0.1:${address.port}/webhooks/garmin/activity-files`,
      {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          activityFiles: [
            {
              userId: "athlete",
              userAccessToken: "test-token",
              callbackURL: "http://127.0.0.1/private",
              startTimeInSeconds: 1,
              fileType: "FIT",
              activityType: "running",
            },
          ],
        }),
      },
    );
    assert.equal(response.status, 400);
  } finally {
    appServer.close();
    await once(appServer, "close");
    rmSync(dataDirectory, { recursive: true, force: true });
  }
});

function createFit(
  name: string,
  sport: string,
  startSeconds: number,
  endSeconds: number,
  distance: number,
): FitInput {
  const encoder = new Encoder();
  const startTime = new Date(BASE_TIME + startSeconds * 1000);
  const endTime = new Date(BASE_TIME + endSeconds * 1000);
  const mesg = (name: string): number => {
    const value = Profile.MesgNum[name];
    if (value == null) {
      throw new Error(`Unknown FIT message: ${name}`);
    }
    return value;
  };

  encoder.writeMesg({
    mesgNum: mesg("FILE_ID"),
    type: "activity",
    manufacturer: "garmin",
    product: 1,
    serialNumber: 123,
    timeCreated: startTime,
  } as Mesg & { mesgNum: number });
  encoder.writeMesg({
    mesgNum: mesg("SESSION"),
    event: "session",
    eventType: "stop",
    startTime,
    timestamp: endTime,
    sport,
    subSport: "generic",
    totalElapsedTime: endSeconds - startSeconds,
    totalTimerTime: endSeconds - startSeconds,
    totalDistance: distance,
    firstLapIndex: 0,
    numLaps: 1,
    messageIndex: 0,
  } as Mesg & { mesgNum: number });
  encoder.writeMesg({
    mesgNum: mesg("RECORD"),
    timestamp: new Date(startTime.getTime() + 5000),
    distance,
    heartRate: startSeconds + 100,
  } as Mesg & { mesgNum: number });
  encoder.writeMesg({
    mesgNum: mesg("LAP"),
    event: "lap",
    eventType: "stop",
    startTime,
    timestamp: endTime,
    sport,
    totalElapsedTime: endSeconds - startSeconds,
    totalTimerTime: endSeconds - startSeconds,
    totalDistance: distance,
    messageIndex: 0,
  } as Mesg & { mesgNum: number });
  encoder.writeMesg({
    mesgNum: mesg("ACTIVITY"),
    event: "activity",
    eventType: "stop",
    timestamp: endTime,
    numSessions: 1,
    totalTimerTime: endSeconds - startSeconds,
    type: "manual",
  } as Mesg & { mesgNum: number });

  return { name, buffer: Buffer.from(encoder.close()) };
}

function readFit(buffer: Buffer): FitMessages {
  const decoder = new Decoder(Stream.fromBuffer(buffer));
  assert.equal(decoder.checkIntegrity(), true);
  const { messages, errors } = decoder.read({
    convertDateTimesToDates: true,
    convertTypesToStrings: true,
  });
  assert.deepEqual(errors, []);
  return messages;
}

async function waitFor(
  predicate: () => Promise<boolean> | boolean,
  timeoutMs = 2_000,
): Promise<void> {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (await predicate()) {
      return;
    }
    await new Promise((resolve) => setTimeout(resolve, 10));
  }
  assert.fail("Timed out waiting for expected asynchronous result.");
}

function createFakeIntervalsApi(): FakeIntervalsApi {
  const swim = createFit("swim.fit", "swimming", 0, 10, 100).buffer;
  const bike = createFit("bike.fit", "cycling", 15, 25, 200).buffer;
  const run = createFit("run.fit", "running", 30, 40, 300).buffer;
  return new FakeIntervalsApi(
    [
      { id: "run", type: "Run", start_date_local: "2025-01-01T08:30:00", device_name: "Garmin" },
      { id: "bike", type: "Ride", start_date_local: "2025-01-01T08:15:00", device_name: "Garmin" },
      { id: "swim", type: "Swim", start_date_local: "2025-01-01T08:00:00", device_name: "Garmin" },
    ],
    new Map([
      ["swim", swim],
      ["bike", bike],
      ["run", run],
    ]),
  );
}

class FakeIntervalsApi implements IntervalsAutomationApi {
  replacedActivityId: string | undefined;
  readonly deletedActivityIds: string[] = [];

  constructor(
    private readonly activities: Array<{
      id: string;
      type: string;
      start_date_local: string;
      device_name: string;
    }>,
    readonly files: Map<string, Buffer>,
  ) {}

  async listActivities(): Promise<typeof this.activities> {
    return this.activities;
  }

  async downloadOriginalFit(activityId: string): Promise<Buffer> {
    const file = this.files.get(activityId);
    if (file == null) {
      throw new Error(`Missing fixture FIT for ${activityId}`);
    }
    return file;
  }

  async replaceActivityFit(activityId: string, fit: Buffer): Promise<void> {
    this.replacedActivityId = activityId;
    this.files.set(activityId, fit);
  }

  async deleteActivity(activityId: string): Promise<void> {
    this.deletedActivityIds.push(activityId);
    this.files.delete(activityId);
  }
}

class MemoryStateStore implements AutomationStateStore {
  private state: AutomationState = { pendingMerges: {}, completedGroups: [] };

  load(): AutomationState {
    return structuredClone(this.state);
  }

  save(state: AutomationState): void {
    this.state = structuredClone(state);
  }
}
