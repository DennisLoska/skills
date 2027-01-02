import {
  createDefaultModelStore,
  createLocalWebGpuEngine,
  createWorkerOnnxRuntime,
  DEFAULT_LOCAL_MODEL_CACHE_NAME,
  detectLocalVoiceRuntime,
  downloadLocalModel,
  LOCAL_VOICE_MODELS,
  type LocalModelStore,
  type LocalVoiceModel,
  type LocalVoiceModelsController,
  type LocalVoiceModelsOptions,
  type LocalWebGpuEngine,
  type OnnxWorkerLike,
} from "@pelen/kit/ui";
import { batch, createSignal } from "solid-js";
import { setSpeechModel, speechLanguage, speechModel } from "../preferences.ts";
import {
  allModels,
  type Device,
  fits,
  isInt8,
  isStillNeeded,
  modelInUse,
  modelsFor,
  movedChoice,
} from "./models.ts";
import type { ModelState } from "./plan.ts";

export interface Download {
  model: LocalVoiceModel;
  loadedBytes: number;
  percent: number;
}

const CATALOG = allModels(LOCAL_VOICE_MODELS);
const NOT_USED = "Not used here, as this device runs the FP16 models. Delete it to free space.";
const has = (models: readonly LocalVoiceModel[], id: string) => models.some((model) => model.id === id);

/**
 * Speech recognition on this device. Its model comes from Hugging Face after a click that names its
 * size, and stays in the cache of this browser. Everything else, such as its runtime, is from Kaiba.
 * The kit holds the downloads, so its list in the settings and the dialog of the chat show the same ones.
 */
export function createLocalSpeech() {
  const store = createStore();
  const isPhone = window.matchMedia("(pointer: coarse) and (width < 64rem)").matches;
  /**
   * The list of the kit, which reads it each time. Until `detect`, it has every precision, so a loaded
   * model is found. Then `detect` leaves the ones for this device, in place.
   */
  const offered = [...modelsFor(LOCAL_VOICE_MODELS, { isPhone, hasWebGpu: false })];
  offered.push(...modelsFor(LOCAL_VOICE_MODELS, { isPhone, hasWebGpu: true }).filter(({ id }) => !has(offered, id)));
  /** What the kit has done with these models. It is there once the voice controller is. */
  let kit: LocalVoiceModelsController | undefined;
  const [cached, setCached] = createSignal<ReadonlySet<string>>();
  const [device, setDevice] = createSignal<Device>();
  const [canRun, setCanRun] = createSignal(typeof WebAssembly === "object");

  const isInstalled = (id: string) => kit?.status(id)?.installed ?? cached()?.has(id) ?? false;
  const model = (): LocalVoiceModel | undefined => modelInUse(offered, speechModel(), isInstalled, device());
  const state = (): ModelState => {
    if (!canRun()) return "impossible";
    if (!cached()) return "unknown";
    return isInstalled(model()?.id ?? "") ? "installed" : "missing";
  };

  const look = async () => {
    const found = await Promise.all(
      offered.map(async ({ id, files }) => {
        for (const { url } of files) if (!(await store.has(url))) return [];
        return [id];
      }),
    );
    setCached(new Set(found.flat()));
  };
  let looking: Promise<void> | undefined;
  const lookOnce = () => {
    // Such as a private window without a cache. The other ways still work.
    looking ??= look().catch(() => void setCanRun(false));
    return looking;
  };
  let detecting: Promise<void> | undefined;
  /** What this device could run. Not before somebody asks, as that wakes the graphics processor. */
  const detect = () => {
    detecting ??= (async () => {
      const [{ executionProvider }] = await Promise.all([detectLocalVoiceRuntime(), lookOnce()]);
      const found = { isPhone, hasWebGpu: executionProvider === "webgpu" };
      const fitting = modelsFor(LOCAL_VOICE_MODELS, found);
      // A loaded one stays, so it can still be used and deleted. An int8 one where fp16 runs: only deleted.
      const loaded = CATALOG.filter(({ id }) => isInstalled(id) && !has(fitting, id)).map((each) =>
        fits(each.id, found) ? each : { ...each, description: NOT_USED },
      );
      const moved = movedChoice(CATALOG, speechModel(), found);
      batch(() => {
        if (executionProvider === "none") setCanRun(false);
        offered.splice(0, offered.length, ...loaded, ...fitting);
        if (moved) setSpeechModel(moved);
        setDevice(found);
      });
    })();
    return detecting;
  };
  /**
   * What this browser has already. An int8 model may have to make way for its fp16 one, so then it also
   * looks at what this device can run.
   */
  const prepare = async () => {
    await lookOnce();
    if ([speechModel() ?? "", ...(cached() ?? [])].some(isInt8)) await detect();
  };

  const options: LocalVoiceModelsOptions = {
    store,
    models: offered,
    async download(target, settings) {
      try {
        const files = await downloadLocalModel(target, settings);
        setSpeechModel(target.id);
        return files;
      } catch (cause) {
        throw new Error(downloadProblem(cause));
      }
    },
  };

  const download = (): Download | undefined => {
    for (const target of offered) {
      const progress = kit?.progress(target.id);
      if (progress) return { model: target, loadedBytes: progress.loadedBytes, percent: progress.percent };
    }
    return undefined;
  };

  let engine: LocalWebGpuEngine | undefined;
  /** It loads its model with the first words. */
  const engineOf = (target: LocalVoiceModel): LocalWebGpuEngine => {
    engine ??= createLocalWebGpuEngine({ model: target, store, loadOrt: async () => createWorkerOnnxRuntime(spawn) });
    if (engine.getModel().id !== target.id) engine.setModel(target);
    return engine;
  };

  return {
    /** For the voice controller of the kit. */
    options,
    attach(models: LocalVoiceModelsController): void {
      kit = models;
    },
    state,
    /** Those to choose from, empty until `detect`. The list of the kit can have one more, only to delete it. */
    models: (): readonly LocalVoiceModel[] => {
      const found = device();
      return found ? offered.filter(({ id }) => fits(id, found)) : [];
    },
    model,
    isInstalled,
    prepare,
    detect,
    download,
    error: () => kit?.error() ?? undefined,
    async fetchModel(target: LocalVoiceModel): Promise<boolean> {
      await kit?.download(target);
      return kit?.status(target.id)?.installed === true;
    },
    cancelDownload() {
      const running = download();
      if (running) kit?.cancelDownload(running.model.id);
    },
    loadedModelId: () => engine?.getLoadedModelId() ?? null,
    unload: async () => void (await engine?.unload()),
    async transcribe(audio: Blob | Float32Array, signal: AbortSignal): Promise<string> {
      const target = model();
      if (!target) throw new Error("This device has no speech model");
      // The tests have no model. Vite leaves this out of every other build.
      if (import.meta.env.MODE === "e2e") return "Words of this device";
      return (await engineOf(target).transcribe(audio, { signal, language: speechLanguage() })).text;
    },
  };
}

const spawn = (): OnnxWorkerLike =>
  new Worker(new URL("./ort.worker.ts", import.meta.url), { type: "module" }) as unknown as OnnxWorkerLike;

function downloadProblem(cause: unknown): string {
  if (cause instanceof DOMException && cause.name === "QuotaExceededError") {
    return "This browser has no room for the model.";
  }
  return cause instanceof TypeError
    ? "huggingface.co does not answer. Check the connection, then try again."
    : `The model could not be loaded: ${cause instanceof Error ? cause.message : String(cause)}`;
}

const PIECE_BYTES = 16 * 1024 * 1024;

/**
 * The store of the kit, which writes a file in one piece. Chromium can fail at that with one of several
 * hundred megabytes, but not with the same bytes as a stream.
 */
function createStore(): LocalModelStore {
  const store = createDefaultModelStore();
  if (store.kind !== "cache-storage") return store;
  return {
    ...store,
    async delete(url) {
      if (!(await isStillNeeded(LOCAL_VOICE_MODELS, url, (other) => store.has(other)))) await store.delete(url);
    },
    async put(url, bytes, contentType = "application/octet-stream") {
      let offset = 0;
      const pieces = new ReadableStream<Uint8Array>({
        pull(controller) {
          if (offset < bytes.byteLength) controller.enqueue(bytes.slice(offset, (offset += PIECE_BYTES)));
          if (offset >= bytes.byteLength) controller.close();
        },
      });
      const headers = { "content-type": contentType, "content-length": String(bytes.byteLength) };
      const cache = await caches.open(DEFAULT_LOCAL_MODEL_CACHE_NAME);
      await cache.put(url, new Response(pieces, { headers }));
    },
  };
}
