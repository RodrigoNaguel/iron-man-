import { readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { FitMergeError, mergeTriathlonFits } from "./fitMerger.js";

interface CliOptions {
  inputPaths: string[];
  outputPath: string;
}

function parseArguments(args: readonly string[]): CliOptions {
  const inputPaths: string[] = [];
  let outputPath = "triathlon-multisport.fit";

  for (let index = 0; index < args.length; index += 1) {
    const argument = args[index]!;
    if (argument === "-o" || argument === "--output") {
      const output = args[index + 1];
      if (output == null || output.startsWith("-")) {
        throw new FitMergeError(`Falta o caminho de saída após ${argument}.`);
      }
      outputPath = output;
      index += 1;
    } else if (argument.startsWith("-")) {
      throw new FitMergeError(`Opção desconhecida: ${argument}.`);
    } else {
      inputPaths.push(argument);
    }
  }

  if (inputPaths.length !== 3 && inputPaths.length !== 5) {
    throw new FitMergeError(
      "Uso: npm run cli -- swim.fit bike.fit run.fit [-o saida.fit] ou informe também t1.fit e t2.fit.",
    );
  }

  return { inputPaths, outputPath };
}

function main(): void {
  try {
    const options = parseArguments(process.argv.slice(2));
    const inputs = options.inputPaths.map((path) => ({
      name: path,
      buffer: readFileSync(resolve(path)),
    }));
    const merged = mergeTriathlonFits(inputs);
    writeFileSync(resolve(options.outputPath), merged);
    console.log(`FIT multisport salvo em ${resolve(options.outputPath)}`);
  } catch (error) {
    if (error instanceof FitMergeError || error instanceof Error) {
      console.error(error.message);
    } else {
      console.error("Erro desconhecido ao consolidar os arquivos FIT.");
    }
    process.exitCode = 1;
  }
}

main();
