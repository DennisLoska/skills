import { IconAlert } from "@pelen/kit/ui";
import Hourglass from "lucide-solid/icons/hourglass";
import MemoryStick from "lucide-solid/icons/memory-stick";
import RefreshCw from "lucide-solid/icons/refresh-cw";
import { createMemo, Index, Match, Show, Switch } from "solid-js";
import { Dynamic } from "solid-js/web";
import type { WorldGpu, WorldGpuWorkload, WorldWait } from "../../shared/contracts.ts";
import { Pill, TINTS } from "../inspector/looks.tsx";
import { Quiet } from "../ui.tsx";
import {
  cardSize,
  changeLabel,
  holderLabel,
  reservedLabel,
  unclaimedState,
  usedShare,
  workloadSize,
} from "../dashboard/gpu.ts";
import { Card, TILE } from "./Card.tsx";
import { WaitingCount } from "./WaitingCount.tsx";
import { waitsForWorkload } from "./waiting.ts";

/** What holds the VRAM of each card, and who has a claim on it. */
export const GpuMemory = (props: {
  gpus: readonly WorldGpu[] | null;
  waits: readonly WorldWait[];
}) => (
  <Card title="GPU VRAM" part="gpu-memory" icon={MemoryStick} scrolls>
    <Show when={props.gpus} fallback={<Quiet>Unavailable</Quiet>}>
      {(gpus) => (
        <Show when={gpus().length > 0} fallback={<Quiet>No GPU found.</Quiet>}>
          <ul class="space-y-1.5">
            <Index each={gpus()}>{(gpu) => <Gpu gpu={gpu()} waits={props.waits} />}</Index>
          </ul>
        </Show>
      )}
    </Show>
  </Card>
);

function Gpu(props: { gpu: WorldGpu; waits: readonly WorldWait[] }) {
  const used = () => usedShare(props.gpu.used_bytes, props.gpu.total_bytes);
  const reserved = () =>
    Math.min(1 - (used() ?? 0), usedShare(props.gpu.reserved_bytes, props.gpu.total_bytes) ?? 0);
  const size = () =>
    props.gpu.reserved_bytes > 0
      ? `${cardSize(props.gpu)}, ${reservedLabel(props.gpu.reserved_bytes)}`
      : cardSize(props.gpu);
  return (
    <li
      data-gpu={props.gpu.id}
      class={`px-2.5 py-1.5 ${TILE}`}
    >
      <div class="flex flex-wrap items-baseline justify-between gap-x-2">
        <p class="min-w-0 text-sm leading-5 font-medium [overflow-wrap:anywhere]" title={props.gpu.id}>
          {props.gpu.name}
        </p>
        <p class="text-xs text-muted-foreground tabular-nums">{size()}</p>
      </div>
      <Show when={used() !== null}>
        <div
          role="progressbar"
          aria-label={`Used VRAM of ${props.gpu.name}`}
          aria-valuemin="0"
          aria-valuemax="100"
          aria-valuenow={Math.round((used() ?? 0) * 100)}
          aria-valuetext={size()}
          class="mt-1 flex h-1.5 overflow-hidden rounded-full bg-muted-foreground/20"
        >
          <div class="h-full bg-primary" style={{ width: `${(used() ?? 0) * 100}%` }} />
          <div class="h-full bg-primary/40" style={{ width: `${reserved() * 100}%` }} />
        </div>
      </Show>
      <Show when={!props.gpu.measured}>
        <p class="mt-1 text-xs text-muted-foreground">
          The VRAM of single programs is unknown.
        </p>
      </Show>
      <Show when={props.gpu.workloads.length > 0}>
        <ul class="mt-1 divide-y divide-border/70">
          <Index each={props.gpu.workloads}>
            {(workload) => (
              <Workload
                workload={workload()}
                total={props.gpu.total_bytes}
                waiting={waitsForWorkload(workload(), props.gpu.id, props.waits)}
              />
            )}
          </Index>
        </ul>
      </Show>
    </li>
  );
}

function Workload(props: {
  workload: WorldGpuWorkload;
  total: number | null;
  /** How many agents want it, or the room that it takes. */
  waiting: number;
}) {
  const unclaimed = createMemo(() => unclaimedState(props.workload));
  return (
    <li data-workload={props.workload.name} class="py-1 text-xs text-muted-foreground last:pb-0">
      <div class="flex items-baseline justify-between gap-3">
        <div class="flex min-w-0 flex-wrap items-center gap-x-2 gap-y-0.5">
          <span class="min-w-0 font-medium text-foreground [overflow-wrap:anywhere]">
            {props.workload.name}
          </span>
          <Index each={props.workload.uses}>
            {(use) => (
              <>
                <span class="min-w-0 [overflow-wrap:anywhere]">{holderLabel(use())}</span>
                <Show when={use().changed}>
                  {(changed) => (
                    <span data-changed={changed()} class="inline-flex">
                      <Pill
                        look={{ icon: IconAlert, tint: TINTS.warn, label: `Changed: ${changed()}` }}
                      />
                    </span>
                  )}
                </Show>
              </>
            )}
          </Index>
          <Switch>
            <Match when={unclaimed() === "active"}>
              <span class="inline-flex" data-unclaimed="active">
                <Pill look={{ icon: IconAlert, tint: TINTS.warn, label: "In use without a claim" }} />
              </span>
            </Match>
            <Match when={unclaimed() === "idle"}>
              <span>Loaded and idle</span>
            </Match>
            <Match when={unclaimed() === "unknown"}>
              <span>No claim</span>
            </Match>
          </Switch>
          <WaitingCount count={props.waiting} />
        </div>
        <span class="shrink-0 text-right tabular-nums">
          {workloadSize(props.workload, props.total)}
          <Show when={props.workload.reserved_bytes > 0}>
            <span class="block">{reservedLabel(props.workload.reserved_bytes)}</span>
          </Show>
        </span>
      </div>
      <Show when={props.workload.change}>
        {(change) => (
          <div
            data-change={change().state}
            class={`mt-1 flex items-start gap-1.5 rounded-md border px-2 py-0.5 ${TINTS.info}`}
          >
            <Dynamic
              component={change().state === "held" ? RefreshCw : Hourglass}
              class="mt-0.5 size-3.5 shrink-0"
              aria-hidden="true"
            />
            <p class="min-w-0 [overflow-wrap:anywhere]">
              <span class="font-medium">{changeLabel(change())}</span>
              <Show when={change().note}>
                {(note) => <span class="text-muted-foreground"> · {note()}</span>}
              </Show>
            </p>
          </div>
        )}
      </Show>
    </li>
  );
}
