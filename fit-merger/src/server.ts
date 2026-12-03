import { pathToFileURL } from "node:url";
import express, { type ErrorRequestHandler } from "express";
import multer from "multer";
import { FitMergeError, mergeTriathlonFits } from "./fitMerger.js";

const MAX_UPLOAD_BYTES = 64 * 1024 * 1024;
const upload = multer({
  storage: multer.memoryStorage(),
  limits: {
    fileSize: MAX_UPLOAD_BYTES,
    files: 5,
  },
});

export function createApp(): express.Express {
  const app = express();

  app.get("/health", (_request, response) => {
    response.json({ status: "ok" });
  });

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

  createApp().listen(port, () => {
    console.log(`FIT merger listening on http://localhost:${port}`);
  });
}

const entrypoint = process.argv[1];
if (entrypoint != null && import.meta.url === pathToFileURL(entrypoint).href) {
  startServer();
}
