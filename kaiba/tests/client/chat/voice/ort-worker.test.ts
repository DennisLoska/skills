import { expect, mock, test } from "bun:test";

// The default build of onnxruntime-web runs WebGPU through JSEP, which computes the encoder of Whisper
// Base FP16 wrong: every word comes out as ">>". The build with the native WebGPU backend does not.
test("the speech models run on the native WebGPU build of the runtime", async () => {
  const created: string[] = [];
  const runtime = (build: string) => () => ({
    Tensor: class {},
    InferenceSession: {
      create: async (_model: Uint8Array, { executionProviders }: { executionProviders: string[] }) => {
        created.push(`${build}:${executionProviders.join(",")}`);
        return { inputNames: [], outputNames: [], inputMetadata: [] };
      },
    },
  });
  mock.module("onnxruntime-web", runtime("jsep"));
  mock.module("onnxruntime-web/webgpu", runtime("native"));
  const replies: unknown[] = [];
  const answered = Promise.withResolvers<void>();
  const worker = {
    name: "",
    onmessage: null as ((event: unknown) => void) | null,
    postMessage: (reply: unknown) => {
      replies.push(reply);
      answered.resolve();
    },
  };
  const self = Object.getOwnPropertyDescriptor(globalThis, "self");
  Object.defineProperty(globalThis, "self", { value: worker, configurable: true });
  try {
    await import("../../../../src/client/chat/voice/ort.worker.ts");
    worker.onmessage?.({ data: { id: 1, type: "create", model: new Uint8Array(), options: { executionProviders: ["webgpu", "wasm"] } } });
    await answered.promise;
  } finally {
    if (self) Object.defineProperty(globalThis, "self", self);
  }
  expect(created).toEqual(["native:webgpu,wasm"]);
  expect(replies).toMatchObject([{ id: 1, ok: true }]);
});
