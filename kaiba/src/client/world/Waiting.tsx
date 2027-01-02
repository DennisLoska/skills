import ArrowRight from "lucide-solid/icons/arrow-right";
import ArrowUp from "lucide-solid/icons/arrow-up";
import CircleCheck from "lucide-solid/icons/circle-check";
import Hourglass from "lucide-solid/icons/hourglass";
import LockOpen from "lucide-solid/icons/lock-open";
import OctagonAlert from "lucide-solid/icons/octagon-exclamation-point";
import { For, type JSX, type ParentProps, Show } from "solid-js";
import type { WorldSnapshot } from "../../shared/contracts.ts";
import { formatCountdown } from "../dashboard/time.ts";
import { Pill, TINTS, WAIT_LOOKS } from "../inspector/looks.tsx";
import { createReconciledList } from "../lib/live.tsx";
import { AgentName } from "./AgentName.tsx";
import { Card, TILE } from "./Card.tsx";
import {
  type Circle,
  circles,
  type Holder,
  LONG_WAIT_MS,
  rowInWords,
  type Thing,
  type WaitingRow,
  waitingRows,
} from "./waiting.ts";

interface Shared {
  /** The time of the server. */
  now: number;
  /** The epics that Kaiba knows. An agent can name another one, which has no page. */
  epicIds: ReadonlySet<string>;
}

/** Who waits for whom at `epic-gate`, and where nobody can go on. */
export function Waiting(
  props: Shared & { world: Pick<WorldSnapshot, "waits" | "leases" | "gpus"> },
) {
  const loops = createReconciledList(() => circles(props.world), "id");
  const rows = createReconciledList(() => waitingRows(props.world), "id");
  const count = () => props.world.waits.length;
  return (
    <Card
      title="Waiting"
      icon={Hourglass}
      scrolls
      slim={count() === 0}
      aside={
        <Show when={count() > 0} fallback="Nobody waits for anything.">
          {count()} waiting
          <Show when={loops().length > 0}>
            ,{" "}
            <span class="font-medium text-destructive">
              {loops().length === 1 ? "1 circle" : `${loops().length} circles`}
            </span>
          </Show>
        </Show>
      }
    >
      <Show when={count() > 0}>
        <div class="@container space-y-1.5">
          <For each={loops()}>
            {(loop) => <Loop loop={loop} now={props.now} epicIds={props.epicIds} />}
          </For>
          <Show when={rows().length > 0}>
            <ul class="space-y-1.5">
              <For each={rows()}>
                {(row) => <Row row={row} now={props.now} epicIds={props.epicIds} />}
              </For>
            </ul>
          </Show>
        </div>
      </Show>
    </Card>
  );
}

/** One chain from left to right, or from top to bottom where the card is narrow. */
function Row(props: Shared & { row: WaitingRow }) {
  const isLong = () => props.now - Date.parse(props.row.since) >= LONG_WAIT_MS;
  return (
    <li
      data-wait={props.row.id}
      data-long={isLong() ? "" : undefined}
      class={`rise px-2.5 py-1.5 ${isLong() ? "rounded-lg border border-warning/50 bg-warning/10" : TILE}`}
    >
      <div
        role="group"
        aria-label={rowInWords(props.row, props.now)}
        class="grid grid-cols-[minmax(0,1fr)_auto] items-start gap-x-3 gap-y-1.5 @2xl:items-center"
      >
        {/* Where it is narrow, only the agent is next to the time, and the rest has the whole width. */}
        <div class="contents @2xl:flex @2xl:min-w-0 @2xl:flex-wrap @2xl:items-center @2xl:gap-x-2.5 @2xl:gap-y-1.5">
          <For each={props.row.links}>
            {(link, index) => (
              <>
                <Show when={index() === 0}>
                  <AgentName agent={link.agent} epicIds={props.epicIds} flat />
                </Show>
                <Part word="wants">
                  <ThingName thing={link.wants} />
                </Part>
                <Show
                  when={link.free}
                  fallback={
                    <Part word={link.word}>
                      <For each={link.holders}>
                        {(holder) => <HolderName holder={holder} epicIds={props.epicIds} />}
                      </For>
                    </Part>
                  }
                >
                  {(text) => (
                    <p class="flex items-center gap-1.5 text-xs text-muted-foreground @max-2xl:col-span-2">
                      <CircleCheck class="size-3.5 shrink-0" aria-hidden="true" />
                      {text()}
                    </p>
                  )}
                </Show>
              </>
            )}
          </For>
        </div>
        <div class="flex flex-col items-end gap-1 text-right @2xl:flex-row-reverse @2xl:items-center @2xl:gap-3 @max-2xl:col-start-2 @max-2xl:row-start-1 text-xs text-muted-foreground tabular-nums">
          <Since ts={props.row.since} now={props.now} />
          <Show when={props.row.place}>
            {(place) => (
              <span>
                {place().at} of {place().of} in line
              </span>
            )}
          </Show>
          <Show when={isLong()}>
            <Pill look={WAIT_LOOKS.warning} />
          </Show>
        </div>
      </div>
    </li>
  );
}

const Since = (props: { ts: string; now: number }) => (
  <time
    dateTime={props.ts}
    title={`Waiting since ${props.ts}`}
    class="shrink-0 font-mono text-xs leading-5 font-medium whitespace-nowrap text-foreground tabular-nums"
  >
    {formatCountdown(props.now - Date.parse(props.ts))}
  </time>
);

/** A word with an arrow, and what it leads to. Both stay together when a row wraps. */
const Part = (props: ParentProps<{ word: string }>) => (
  <div class="flex min-w-0 items-center gap-2.5 @max-2xl:col-span-2">
    <span class="inline-flex shrink-0 items-center justify-between gap-1 text-xs text-muted-foreground @max-2xl:w-20">
      {props.word}
      <ArrowRight class="size-3.5 shrink-0" aria-hidden="true" />
    </span>
    <div class="flex min-w-0 flex-wrap items-center gap-1.5">{props.children}</div>
  </div>
);

const Box = (props: { class?: string; children: JSX.Element }) => (
  <span
    class={`flex min-w-0 flex-wrap items-baseline gap-x-1.5 rounded-md border px-2 py-0.5 text-xs leading-4 ${props.class ?? "border-transparent bg-card"}`}
  >
    {props.children}
  </span>
);

const ThingName = (props: { thing: Thing }) => (
  <Box class="border-info/50 bg-card">
    <span class="block text-sm leading-5 font-medium [overflow-wrap:anywhere] text-foreground">
      {props.thing.name}
    </span>
    <span class="block [overflow-wrap:anywhere] text-muted-foreground">{props.thing.detail}</span>
  </Box>
);

const HolderName = (props: { holder: Holder; epicIds: ReadonlySet<string> }) => (
  <Box class={props.holder.also === "circle" ? TINTS.bad : undefined}>
    <AgentName agent={props.holder} epicIds={props.epicIds} flat />
    <Show when={props.holder.isSelf}>
      <span class="block text-muted-foreground">the same agent</span>
    </Show>
    <Show when={props.holder.also}>
      {(also) => (
        <span class="flex items-center gap-1">
          <Show when={also() === "circle"} fallback={<>waits too</>}>
            <OctagonAlert class="size-3" aria-hidden="true" />
            in the circle above
          </Show>
        </span>
      )}
    </Show>
  </Box>
);

/** Agents that wait for each other. A line leads from the last one back to the first. */
function Loop(props: Shared & { loop: Circle }) {
  const steps = () => props.loop.steps;
  return (
    <div
      role="group"
      aria-label={props.loop.sentence}
      data-circle={props.loop.id}
      class="rise rounded-lg border border-destructive/45 bg-destructive/10 px-2.5 py-2"
    >
      <div class="flex items-start justify-between gap-3">
        <div class="flex min-w-0 items-start gap-2">
          <OctagonAlert class="mt-0.5 size-4 shrink-0 text-destructive" aria-hidden="true" />
          <div class="min-w-0">
            <p class="text-sm leading-5 font-semibold [overflow-wrap:anywhere]">
              {props.loop.release}.
            </p>
            <p class="text-xs text-muted-foreground">
              {steps().length > 1
                ? "These agents wait for each other, so none of them can go on."
                : "This agent waits for what it holds itself, so it cannot go on."}
            </p>
          </div>
        </div>
        <Since ts={props.loop.since} now={props.now} />
      </div>
      <div class="circle mt-2">
        <ol>
          <For each={steps()}>
            {(step, index) => (
              <>
                <Show when={index() > 0}>
                  <li aria-hidden="true" class="circle-next text-destructive">
                    <ArrowRight class="size-4" />
                  </li>
                </Show>
                <li
                  class={`min-w-0 flex-1 rounded-lg border bg-card px-2.5 py-1.5 ${index() === 0 ? "border-destructive/60" : "border-transparent"}`}
                >
                  <div class="flex items-start justify-between gap-2">
                    <AgentName agent={step.agent} epicIds={props.epicIds} />
                    <Show when={step.since}>
                      {(since) => <Since ts={since()} now={props.now} />}
                    </Show>
                  </div>
                  <dl class="mt-1 grid grid-cols-[auto_minmax(0,1fr)] gap-x-2 gap-y-1 text-xs leading-4">
                    <dt class="text-muted-foreground">holds</dt>
                    <dd class="flex flex-wrap items-center gap-1.5 font-medium [overflow-wrap:anywhere]">
                      {step.holds.join(", ")}
                      <Show when={index() === 0}>
                        <Pill look={{ icon: LockOpen, tint: TINTS.bad, label: "Release this" }} />
                      </Show>
                    </dd>
                    <dt class="text-muted-foreground">wants</dt>
                    <dd class="[overflow-wrap:anywhere]">
                      <span class="font-medium">{step.wants.name}</span>{" "}
                      <span class="text-muted-foreground">{step.wants.detail}</span>
                    </dd>
                  </dl>
                </li>
              </>
            )}
          </For>
        </ol>
        <div aria-hidden="true" class="circle-back pulse-live text-destructive">
          <ArrowUp class="size-4" />
        </div>
      </div>
    </div>
  );
}
