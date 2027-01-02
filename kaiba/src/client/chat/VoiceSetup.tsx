import {
  Button,
  cn,
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  ProgressBar,
} from "@pelen/kit/ui";
import Globe from "lucide-solid/icons/globe";
import Laptop from "lucide-solid/icons/laptop";
import { createSignal, For, type JSX, Show } from "solid-js";
import { useAssistant } from "./ChatProvider.tsx";
import { defaultModel, describeModel, formatSize, modelName } from "./voice/models.ts";

/** Asks once how speech becomes text, as both ways need a yes: a download, or the vendor of the browser. */
export function VoiceSetup() {
  const { voice } = useAssistant();
  const { local } = voice;
  const plan = () => {
    const current = voice.plan();
    return current.kind === "setup" ? current : undefined;
  };
  const offersModel = () => (plan()?.local ?? local.download() !== undefined) && local.models().length > 0;
  const load = async () => {
    const model = chosen();
    if (model && (await local.fetchModel(model))) voice.agree("local");
  };
  const [pickedId, setPickedId] = createSignal<string>();
  const chosen = () =>
    local.models().find(({ id }) => id === (pickedId() ?? local.model()?.id)) ?? defaultModel(local.models());
  const close = () => {
    local.cancelDownload();
    voice.closeSetup();
  };
  return (
    <Dialog open={voice.setup() !== undefined} onOpenChange={(open) => !open && close()}>
      <DialogContent class="max-w-lg">
        <DialogHeader>
          <DialogTitle>How should Kaiba hear you?</DialogTitle>
          <DialogDescription>
            {plan()?.browser
              ? "No provider of the chat can turn speech into text. This device or this browser can do it."
              : "This device can turn speech into text. It needs a model for that, which it loads once."}
          </DialogDescription>
        </DialogHeader>
        <div class="mt-4 space-y-3">
          <Show when={offersModel()}>
            <Way icon={<Laptop class="size-5" aria-hidden="true" />} title="On this device">
              <p class="text-sm text-muted-foreground">
                What you say never leaves it. Needs one download from huggingface.co, which stays in this browser.
              </p>
              <fieldset class="mt-3 grid gap-1.5" disabled={local.download() !== undefined}>
                <legend class="sr-only">Speech model</legend>
                <For each={local.models()}>
                  {(model) => (
                    <label
                      class={cn(
                        "flex cursor-pointer items-center gap-2.5 rounded-lg border px-3 py-2 text-sm transition-colors has-focus-visible:ring-2 has-focus-visible:ring-ring",
                        chosen()?.id === model.id ? "border-primary bg-primary/8" : "border-border hover:bg-accent/40",
                      )}
                    >
                      <input
                        type="radio"
                        name="speech-model"
                        class="size-4 accent-primary"
                        checked={chosen()?.id === model.id}
                        onChange={() => setPickedId(model.id)}
                      />
                      <span class="min-w-0 flex-1">
                        <span class="block font-medium">{modelName(model)}</span>
                        <span class="block text-xs text-muted-foreground">{describeModel(model)}</span>
                      </span>
                      <span class="shrink-0 text-muted-foreground tabular-nums">{formatSize(model.totalBytes)}</span>
                    </label>
                  )}
                </For>
              </fieldset>
              <Show when={local.error()}>
                {(error) => (
                  <p role="alert" class="mt-2 text-sm text-destructive">
                    {error()}
                  </p>
                )}
              </Show>
              <div class="mt-3 flex items-end gap-3">
                <Show when={local.download()}>
                  {(download) => (
                    <div class="min-w-0 flex-1">
                      <ProgressBar
                        size="sm"
                        value={download().percent}
                        max={100}
                        showValue
                        label={`Loading ${formatSize(download().loadedBytes)} of ${formatSize(download().model.totalBytes)}`}
                      />
                    </div>
                  )}
                </Show>
                {/* One button for both, so the focus stays in the dialog and Escape still closes it. */}
                <Button
                  variant={local.download() ? "outline" : "default"}
                  onClick={() => (local.download() ? local.cancelDownload() : void load())}
                >
                  {local.download() ? "Cancel" : `Download ${formatSize(chosen()?.totalBytes ?? 0)}`}
                </Button>
              </div>
            </Way>
          </Show>
          <Show when={plan()?.browser}>
            <Way icon={<Globe class="size-5" aria-hidden="true" />} title="This browser">
              <p class="text-sm text-muted-foreground">
                Works at once. The browser can send what you say to its vendor, for example Google for Chrome. Kaiba
                has no control over that.
              </p>
              <Button
                class="mt-3"
                variant="outline"
                disabled={local.download() !== undefined}
                onClick={() => voice.agree("browser")}
              >
                Use this browser
              </Button>
            </Way>
          </Show>
        </div>
      </DialogContent>
    </Dialog>
  );
}

const Way = (props: { icon: JSX.Element; title: string; children: JSX.Element }) => (
  <section class="flex gap-3 rounded-xl border border-border p-4" aria-label={props.title}>
    <span class="grid size-9 shrink-0 place-items-center rounded-lg bg-muted text-muted-foreground">
      {props.icon}
    </span>
    <div class="min-w-0 flex-1">
      <h3 class="font-medium">{props.title}</h3>
      {props.children}
    </div>
  </section>
);
