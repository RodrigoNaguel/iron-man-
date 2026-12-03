import { pathToFileURL } from "node:url";
import { IntervalsApi } from "./intervalsApi.js";
import {
  FileAutomationStateStore,
  runAutomationCycle,
} from "./triathlonAutomation.js";

const POLL_INTERVAL_MS = 5 * 60 * 1000;

async function main(): Promise<void> {
  const apiKey = process.env.INTERVALS_API_KEY;
  if (apiKey == null || apiKey.trim() === "" || apiKey === "cole-sua-chave-aqui") {
    throw new Error(
      "Configure INTERVALS_API_KEY no arquivo .env com sua chave pessoal do Intervals.icu.",
    );
  }

  const api = new IntervalsApi({
    apiKey,
    athleteId: process.env.INTERVALS_ATHLETE_ID ?? "0",
  });
  const stateStore = new FileAutomationStateStore(
    process.env.INTERVALS_STATE_FILE ?? ".data/intervals-state.json",
  );
  const dryRun = process.env.INTERVALS_DRY_RUN !== "false";
  const deleteSourceActivities = process.env.DELETE_SOURCE_ACTIVITIES === "true";
  const runOnce = process.argv.includes("--once");
  const abortController = new AbortController();
  const stop = (): void => abortController.abort();

  process.once("SIGINT", stop);
  process.once("SIGTERM", stop);

  console.log(
    `Intervals.icu worker iniciado; polling a cada 5 minutos. ` +
      `Modo: ${dryRun ? "simulação" : "automático"}, ` +
      `exclusão das etapas: ${deleteSourceActivities ? "ativada" : "desativada"}.`,
  );

  do {
    try {
      await runAutomationCycle({
        api,
        stateStore,
        dryRun,
        deleteSourceActivities,
      });
    } catch (error) {
      console.error("Falha ao verificar/consolidar atividades:", error);
      if (runOnce) {
        throw error;
      }
    }

    if (runOnce || abortController.signal.aborted) {
      break;
    }
    await delay(POLL_INTERVAL_MS, abortController.signal);
  } while (!abortController.signal.aborted);
}

function delay(milliseconds: number, signal: AbortSignal): Promise<void> {
  return new Promise((resolveDelay) => {
    const cleanup = (): void => signal.removeEventListener("abort", onAbort);
    const timer = setTimeout(() => {
      cleanup();
      resolveDelay();
    }, milliseconds);
    const onAbort = (): void => {
      clearTimeout(timer);
      cleanup();
      resolveDelay();
    };
    signal.addEventListener("abort", onAbort, { once: true });
  });
}

const entrypoint = process.argv[1];
if (entrypoint != null && import.meta.url === pathToFileURL(entrypoint).href) {
  main().catch((error: unknown) => {
    console.error(error instanceof Error ? error.message : "Falha ao iniciar o worker.");
    process.exitCode = 1;
  });
}
