import { expect, test } from "bun:test";
import type { LocalVoiceModel } from "@pelen/kit/ui";
import {
  allModels,
  defaultModel,
  formatSize,
  isStillNeeded,
  modelInUse,
  modelName,
  modelsFor,
  movedChoice,
} from "../../../../src/client/chat/voice/models.ts";

const model = (id: string, totalBytes: number, architecture = "whisper") =>
  ({ id, label: id, architecture, totalBytes, languages: [], files: [], config: { maxTokens: 448 } }) as unknown as LocalVoiceModel;
const CATALOG = [
  model("parakeet-v2-int8", 646e6, "parakeet-tdt"),
  model("whisper-base-int8", 79e6),
  model("whisper-base-fp16", 145e6),
  model("whisper-tiny-int8", 43e6),
];
const ids = (models: readonly LocalVoiceModel[]) => models.map(({ id }) => id);

test("a device gets the models that it can run, the smallest first", () => {
  expect(ids(modelsFor(CATALOG, { isPhone: false, hasWebGpu: false }))).toEqual([
    "whisper-tiny-int8",
    "whisper-base-int8",
    "parakeet-v2-int8",
  ]);
  expect(ids(modelsFor(CATALOG, { isPhone: false, hasWebGpu: true }))).toEqual(["whisper-base-fp16"]);
  expect(ids(modelsFor(CATALOG, { isPhone: true, hasWebGpu: true }))).toEqual(["whisper-tiny-int8", "whisper-base-int8"]);
});

test("the one to begin with is Whisper Base", () => {
  expect(defaultModel(modelsFor(CATALOG, { isPhone: false, hasWebGpu: false }))?.id).toBe("whisper-base-int8");
  expect(defaultModel([])).toBeUndefined();
});

const GPU = { isPhone: false, hasWebGpu: true };
const CPU = { isPhone: false, hasWebGpu: false };
const PHONE = { isPhone: true, hasWebGpu: true };

test("a graphics processor moves an earlier int8 choice to its fp16 one", () => {
  expect(movedChoice(CATALOG, "whisper-base-int8", GPU)).toBe("whisper-base-fp16");
  // Nothing to move to, or nothing to move.
  expect(movedChoice(CATALOG, "whisper-tiny-int8", GPU)).toBeUndefined();
  expect(movedChoice(CATALOG, "whisper-base-fp16", GPU)).toBeUndefined();
  expect(movedChoice(CATALOG, undefined, GPU)).toBeUndefined();
  expect(movedChoice(CATALOG, "whisper-base-int8", CPU)).toBeUndefined();
  expect(movedChoice(CATALOG, "whisper-base-int8", PHONE)).toBeUndefined();
});

test("a graphics processor never uses an int8 model, also when only that one is there", () => {
  const installed = (...there: string[]) => (id: string) => there.includes(id);
  const used = (chosen: string | undefined, there: string[], device?: typeof GPU) =>
    modelInUse(CATALOG, chosen, installed(...there), device)?.id;
  expect(used("whisper-base-fp16", ["whisper-base-int8"], GPU)).toBe("whisper-base-fp16");
  expect(used(undefined, ["whisper-base-int8"], GPU)).toBe("whisper-base-fp16");
  expect(used("whisper-base-int8", ["whisper-base-int8", "whisper-base-fp16"], GPU)).toBe("whisper-base-fp16");
  // Without one, and before the device is known, it is the chosen one or any that is there.
  expect(used("whisper-base-int8", ["whisper-base-int8"], CPU)).toBe("whisper-base-int8");
  expect(used("whisper-base-int8", ["whisper-base-int8"])).toBe("whisper-base-int8");
  expect(used("whisper-base-fp16", ["whisper-base-fp16"], CPU)).toBe("whisper-base-fp16");
  expect(used(undefined, [], CPU)).toBe("whisper-base-int8");
  expect(used("whisper-tiny-int8", [], CPU)).toBe("whisper-tiny-int8");
  expect(used(undefined, [])).toBe("whisper-base-int8");
});

test("an int8 model that is chosen anew where fp16 runs means its fp16 one", () => {
  const there = ["parakeet-v2-fp16", "whisper-base-fp16", "whisper-base-int8"];
  const catalog = [model("parakeet-v2-fp16", 1.4e9, "parakeet-tdt"), ...CATALOG];
  expect(modelInUse(catalog, "whisper-base-int8", (id) => there.includes(id), GPU)?.id).toBe("whisper-base-fp16");
});

test("deleting one precision keeps the files that the other one still needs", async () => {
  const files = (...urls: string[]) => ({ files: urls.map((url) => ({ url })) }) as unknown as LocalVoiceModel;
  const catalog = [files("int8.onnx", "tokenizer.json"), files("fp16.onnx", "tokenizer.json")];
  const needed = (url: string, there: string[]) => isStillNeeded(catalog, url, async (other) => there.includes(other));
  // The weights of the one that goes are gone already.
  expect(await needed("tokenizer.json", ["fp16.onnx", "tokenizer.json"])).toBe(true);
  expect(await needed("tokenizer.json", ["tokenizer.json"])).toBe(false);
  expect(await needed("int8.onnx", ["int8.onnx", "fp16.onnx"])).toBe(false);
});

test("no model can talk on for minutes", () => {
  for (const { config } of allModels(CATALOG)) expect((config as { maxTokens: number }).maxTokens).toBeLessThan(200);
});

test("names and sizes are for people", () => {
  expect(modelName({ label: "Whisper Base (INT8)" })).toBe("Whisper Base");
  expect(formatSize(78_994_184)).toBe("79 MB");
  expect(formatSize(1_429_191_434)).toBe("1.4 GB");
});
