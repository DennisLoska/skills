import type { LocalVoiceModel } from "@pelen/kit/ui";

/** What this device can do. */
export interface Device {
  isPhone: boolean;
  hasWebGpu: boolean;
}

/** Enough for half a minute of speech, which is what Whisper takes at once. Without a limit, it can go on
 * for minutes over nothing but noise. */
const MAX_TOKENS = 128;

/** The catalog of the kit, with that limit. */
export const allModels = (catalog: readonly LocalVoiceModel[]): LocalVoiceModel[] =>
  catalog.map((model) =>
    "maxTokens" in model.config ? { ...model, config: { ...model.config, maxTokens: MAX_TOKENS } } : model,
  );

/** Half precision is for a graphics processor, but not for that of a phone, which has too little memory. */
const takesFp16 = ({ isPhone, hasWebGpu }: Device) => hasWebGpu && !isPhone;

export const isInt8 = (id: string): boolean => id.endsWith("-int8");

/** Whether the device can use this model. One that takes fp16 never uses int8, also when only that is there. */
export const fits = (id: string, device: Device): boolean => !(takesFp16(device) && isInt8(id));

/**
 * The models to offer, the smallest first. A graphics processor takes the ones with half precision, and
 * everything else the ones with whole numbers, which are smaller.
 */
export function modelsFor(catalog: readonly LocalVoiceModel[], device: Device): LocalVoiceModel[] {
  const kind = takesFp16(device) ? "fp16" : "int8";
  return allModels(catalog)
    // Parakeet needs about 2 GB of memory while it runs, which is too much for a phone.
    .filter(({ id, architecture }) => id.endsWith(`-${kind}`) && !(device.isPhone && architecture === "parakeet-tdt"))
    .toSorted((a, b) => a.totalBytes - b.totalBytes);
}

/** Whisper Base knows many languages and is still quick. */
export const defaultModel = (models: readonly LocalVoiceModel[]): LocalVoiceModel | undefined =>
  models.find(({ id }) => id.startsWith("whisper-base")) ?? models[0];

/** What an earlier choice of an int8 model becomes on a device that takes fp16, if it becomes something else. */
export function movedChoice(catalog: readonly LocalVoiceModel[], id: string | undefined, device: Device): string | undefined {
  if (!id || !isInt8(id) || !takesFp16(device)) return;
  const half = id.replace(/-int8$/, "-fp16");
  return catalog.some((model) => model.id === half) ? half : undefined;
}

/**
 * The model that the user has loaded or chosen, else the one to offer. Before the device is known, every
 * model can be the one. After that, an int8 choice on a device that takes fp16 means the fp16 one.
 */
export function modelInUse(
  catalog: readonly LocalVoiceModel[],
  chosenId: string | undefined,
  isInstalled: (id: string) => boolean,
  device?: Device,
): LocalVoiceModel | undefined {
  const wanted = (device && movedChoice(catalog, chosenId, device)) ?? chosenId;
  const usable = device ? catalog.filter(({ id }) => fits(id, device)) : catalog;
  const chosen = usable.find(({ id }) => id === wanted);
  if (chosen && isInstalled(chosen.id)) return chosen;
  const loaded = usable.find(({ id }) => isInstalled(id));
  return loaded ?? chosen ?? defaultModel(device ? modelsFor(catalog, device) : catalog);
}

/**
 * Whether a file must stay when a model is deleted. The two precisions of a model share some files, and
 * the kit would take them away from the one that stays. It deletes the weights first, which no model
 * shares, so the one on its way out no longer counts by then.
 */
export async function isStillNeeded(
  catalog: readonly LocalVoiceModel[],
  url: string,
  has: (url: string) => Promise<boolean>,
): Promise<boolean> {
  const users = (file: string) => catalog.filter(({ files }) => files.some((each) => each.url === file));
  const sharing = users(url);
  if (sharing.length < 2) return false;
  for (const { files } of sharing) {
    const own = files.filter((file) => users(file.url).length === 1);
    if ((await Promise.all(own.map((file) => has(file.url)))).every(Boolean)) return true;
  }
  return false;
}

/** "Whisper Base (INT8)" says nothing more to most people. */
export const modelName = ({ label }: Pick<LocalVoiceModel, "label">): string =>
  label.replace(/\s*\((?:INT8|FP16|ONNX)[^)]*\)\s*$/i, "");

export const describeModel = ({ id, languages }: Pick<LocalVoiceModel, "id" | "languages">): string => {
  if (id.startsWith("parakeet")) return "The most accurate one, English only";
  const range = languages.length === 1 && languages[0] === "en" ? "English only" : "Many languages";
  return id.includes("tiny") ? `${range}, the smallest and least accurate one` : `${range}, a good start`;
};

/** 78994184 becomes "79 MB", and 1429191434 becomes "1.4 GB". */
export const formatSize = (bytes: number): string =>
  bytes < 1e9 ? `${Math.round(bytes / 1e6)} MB` : `${(bytes / 1e9).toFixed(1)} GB`;
