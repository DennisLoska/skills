import { cn } from "@pelen/kit/ui";
import { createUniqueId, type JSX, type ParentProps, Show } from "solid-js";
import { Dynamic } from "solid-js/web";
import type { Icon } from "../inspector/looks.tsx";
import { PART } from "./arrival.ts";
import { partId, type WorldPart } from "./parts.ts";

/** A thing in a card. It stands on a ground of its own, so there is no border within a border. */
export const TILE = "rounded-lg border border-transparent bg-foreground/5";

/** What opens and closes a part of a card. */
export const TOGGLE =
  "min-h-6 rounded-sm text-xs font-medium text-primary underline-offset-2 hover:underline focus-visible:ring-2 focus-visible:ring-ring focus-visible:outline-none max-md:min-h-8";

/** One part of the world. All of them have the same header, padding and distances. */
export function Card(
  props: ParentProps<{
    title: string;
    /** Makes it a place that an address can lead to. */
    part?: WorldPart;
    icon: Icon;
    aside?: JSX.Element;
    /** Can be long, so it scrolls where the whole page has to fit on the screen, see world.css. */
    scrolls?: boolean;
    /** Only the line of the title, for a part that has nothing to show. */
    slim?: boolean;
  }>,
) {
  const id = createUniqueId();
  return (
    <section
      id={props.part && partId(props.part)}
      aria-labelledby={id}
      data-scrolls={props.scrolls && !props.slim ? "" : undefined}
      data-slim={props.slim ? "" : undefined}
      class={cn(
        "world-card flex min-w-0 flex-col rounded-xl border border-border bg-card py-2.5 text-card-foreground shadow-sm",
        props.part && PART,
        props.slim && "py-2",
      )}
    >
      <div class={cn("flex min-h-5 flex-none items-center justify-between gap-3 px-3", !props.slim && "mb-1.5")}>
        <h2 id={id} class="flex items-center gap-2 text-sm font-semibold tracking-tight">
          <Dynamic component={props.icon} class="size-4 text-muted-foreground" aria-hidden="true" />
          {props.title}
        </h2>
        <Show when={props.aside}>
          <span class="text-right text-xs text-muted-foreground tabular-nums">{props.aside}</span>
        </Show>
      </div>
      <Show when={!props.slim}>
        <div class="world-card-body px-3">{props.children}</div>
      </Show>
    </section>
  );
}
