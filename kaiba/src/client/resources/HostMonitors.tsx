import { cn, EmptyState, Skeleton, SystemMetricCard } from "@pelen/kit/ui";
import { formatPercent } from "@pelen/kit/system";
import Cpu from "lucide-solid/icons/cpu";
import Gpu from "lucide-solid/icons/gpu";
import HardDrive from "lucide-solid/icons/hard-drive";
import MemoryStick from "lucide-solid/icons/memory-stick";
import Unplug from "lucide-solid/icons/unplug";
import { createMemo, createSignal, For, Index, Show } from "solid-js";
import { Dynamic } from "solid-js/web";
import { type LoadLevel, loadLevel } from "../dashboard/load.ts";
import { type Icon, Pill, TINTS } from "../inspector/looks.tsx";
import { PART } from "../world/arrival.ts";
import { TOGGLE } from "../world/Card.tsx";
import { HOST_ID, partId } from "../world/parts.ts";
import { useHost } from "./host.tsx";
import { type HostReading, type HostTile, hostReadings } from "./readings.ts";

/** In the order of the graphs: two columns, each with its own heights. */
const COLUMNS: readonly (readonly { part: HostTile; icon: Icon; none: string; place?: string }[])[] = [
  [
    { part: "cpu", icon: Cpu, none: "No CPU found.", place: "min-h-63" },
    { part: "ram", icon: MemoryStick, none: "No memory found.", place: "min-h-49.5" },
  ],
  [
    { part: "gpu", icon: Gpu, none: "No GPU found.", place: "min-h-53" },
    { part: "disk", icon: HardDrive, none: "No storage found." },
  ],
];

/** It stays as somebody has left it, also when they look at another tab in between. */
const [isOpen, setIsOpen] = createSignal(true);

/** The readings of the host, with their graphs. Without them it is a few lines. */
export function HostMonitors() {
  const { telemetry, status, lastReading } = useHost();
  const readings = createMemo(() => {
    const snapshot = telemetry.snapshot();
    return snapshot && hostReadings(snapshot);
  });
  const lost = () => status() === "lost";
  const isThere = () => telemetry.snapshot() !== undefined || !lost();
  return (
    <section id={HOST_ID} aria-labelledby="host-title" class={cn("rounded-xl", PART)}>
      <div class="mb-1.5 flex min-h-6 flex-wrap items-center gap-2">
        <h2 id="host-title" class="text-sm font-semibold tracking-tight">
          Host
        </h2>
        <Show when={lastReading()}>
          {(text) => <Pill look={{ icon: Unplug, tint: TINTS.warn, label: text() }} />}
        </Show>
        <Show when={isThere()}>
          <button type="button" aria-expanded={isOpen()} onClick={() => setIsOpen(!isOpen())} class={cn(TOGGLE, "ml-auto")}>
            {isOpen() ? "Hide graphs" : "Show graphs"}
          </button>
        </Show>
      </div>
      <Show
        when={isThere()}
        fallback={
          <EmptyState
            icon={<Unplug class="size-6" />}
            title="Host readings are unavailable"
            description="Kaiba cannot read the hardware of this host. It keeps trying."
          />
        }
      >
        {/* One expression: a class that changes would drop those that a classList has added. */}
        <div class={cn("world-host transition-opacity", isOpen() && "world-host-graphs", lost() && "opacity-60")}>
          <For each={COLUMNS}>
            {(column) => (
              <div class="world-host-column">
                <For each={column}>
                  {(tile) => (
                    <div
                      id={partId(tile.part)}
                      class={cn("grid min-w-0 grid-cols-1 rounded-xl", PART, isOpen() && tile.place)}
                    >
                      <Show
                        when={isOpen()}
                        fallback={<Tile icon={tile.icon} readings={readings()?.[tile.part]} none={tile.none} />}
                      >
                        <SystemMetricCard metric={tile.part} telemetry={telemetry} />
                      </Show>
                    </div>
                  )}
                </For>
              </div>
            )}
          </For>
        </div>
      </Show>
    </section>
  );
}

const Tile = (props: { icon: Icon; readings: readonly HostReading[] | undefined; none: string }) => (
  <div class="min-h-22 space-y-2 rounded-xl border border-border bg-card px-3 py-2 text-card-foreground shadow-sm">
    <Show when={props.readings} fallback={<Loading />}>
      {(readings) => (
        <Index each={readings()} fallback={<p class="text-xs text-muted-foreground">{props.none}</p>}>
          {(reading) => <Reading icon={props.icon} reading={reading()} />}
        </Index>
      )}
    </Show>
  </div>
);

const Loading = () => (
  <>
    <Skeleton class="h-5 w-24" />
    <Skeleton class="h-1.5 w-full" />
    <Skeleton class="h-4 w-2/3" />
  </>
);

const METERS: Record<LoadLevel | "fine", { word?: string; text: string; used: string; soft: string }> = {
  critical: { word: "Critical", text: "text-destructive", used: "bg-destructive", soft: "bg-destructive/40" },
  warning: { word: "High", text: "text-warning", used: "bg-warning", soft: "bg-warning/40" },
  fine: { text: "", used: "bg-primary", soft: "bg-primary/40" },
};

function Reading(props: { icon: Icon; reading: HostReading }) {
  const look = () => METERS[loadLevel(props.reading.percent) ?? "fine"];
  const soft = () => Math.min(100 - props.reading.percent, props.reading.soft ?? 0);
  return (
    <div>
      <div class="flex items-baseline justify-between gap-2 text-sm leading-5">
        <p class="min-w-0 [overflow-wrap:anywhere]">
          <Dynamic
            component={props.icon}
            class="mr-1.5 inline size-3.5 align-[-0.15em] text-muted-foreground"
            aria-hidden="true"
          />
          <span class="font-medium">{props.reading.name}</span>
          <Show when={props.reading.hint}>
            {(hint) => (
              <>
                {" "}
                <span class="text-xs text-muted-foreground">{hint()}</span>
              </>
            )}
          </Show>
        </p>
        <span class={`shrink-0 ${look().text}`}>
          <Show when={look().word}>{(word) => <span class="mr-1.5 text-xs">{word()}</span>}</Show>
          <span class="font-mono font-semibold tabular-nums">{formatPercent(props.reading.percent)}</span>
        </span>
      </div>
      <div
        role="progressbar"
        aria-label={props.reading.label}
        aria-valuemin="0"
        aria-valuemax="100"
        aria-valuenow={Math.round(props.reading.percent)}
        class="mt-1 flex h-1.5 overflow-hidden rounded-full bg-muted-foreground/20"
      >
        <div class={`h-full ${look().used}`} style={{ width: `${props.reading.percent}%` }} />
        <div class={`h-full ${look().soft}`} style={{ width: `${soft()}%` }} />
      </div>
      <p class="mt-1 flex flex-wrap gap-x-3 text-xs text-muted-foreground tabular-nums">
        <For each={props.reading.facts}>{(fact) => <span>{fact}</span>}</For>
      </p>
    </div>
  );
}
