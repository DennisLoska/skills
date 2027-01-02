import type { OnnxSessionCreateOptionsLike } from "@pelen/kit/ui";
// The default build runs WebGPU through JSEP, which computes the encoder of Whisper Base FP16 wrong: every
// word comes out as ">>". The native backend of this build does not, and it runs int8 on WASM as well.
import { InferenceSession, Tensor } from "onnxruntime-web/webgpu";

// A speech model takes seconds to load and to run, so both happen in here and never stop the page. It
// answers `createWorkerOnnxRuntime` of the kit. Its counterpart there is in one file with all of the
// components, which cannot load in a worker.

interface WireTensor {
  type: "float32" | "int32" | "int64";
  data: Float32Array | Int32Array | BigInt64Array;
  dims: readonly number[];
}
type Request = { id: number } & (
  | { type: "create"; model: Uint8Array; options?: OnnxSessionCreateOptionsLike }
  | { type: "run"; session: number; feeds: Record<string, WireTensor> }
  | { type: "release"; session: number }
);

const sessions = new Map<number, InferenceSession>();
let created = 0;

function sessionOf(id: number): InferenceSession {
  const session = sessions.get(id);
  if (!session) throw new Error("The speech model is no longer loaded");
  return session;
}

async function handle(request: Request): Promise<unknown> {
  switch (request.type) {
    case "create": {
      const { executionProviders = ["wasm"], graphOptimizationLevel = "all" } = request.options ?? {};
      const session = await InferenceSession.create(request.model, {
        executionProviders: [...executionProviders],
        graphOptimizationLevel,
      });
      const id = ++created;
      sessions.set(id, session);
      return {
        session: id,
        inputNames: [...session.inputNames],
        outputNames: [...session.outputNames],
        inputMetadata: session.inputMetadata.map((input) =>
          input.isTensor ? { name: input.name, type: input.type } : { name: input.name },
        ),
      };
    }
    case "run": {
      const feeds = Object.entries(request.feeds).map(([name, { type, data, dims }]) => [
        name,
        new Tensor(type, data, dims),
      ]);
      const outputs = await sessionOf(request.session).run(Object.fromEntries(feeds));
      return Object.fromEntries(
        Object.entries(outputs).map(([name, { type, data, dims }]) => [
          name,
          // The copy leaves the memory of the runtime behind.
          { type, data: (data as WireTensor["data"]).slice(), dims: [...dims] },
        ]),
      );
    }
    case "release":
      await sessionOf(request.session).release();
      sessions.delete(request.session);
      return null;
  }
}

async function answer({ data }: MessageEvent<Request>): Promise<void> {
  try {
    self.postMessage({ id: data.id, ok: true, result: await handle(data) });
  } catch (error) {
    self.postMessage({ id: data.id, ok: false, message: error instanceof Error ? error.message : String(error) });
  }
}

// The runtime starts its threads from this same file, and they have a handler of their own.
if (!self.name.startsWith("em-pthread")) self.onmessage = answer;
