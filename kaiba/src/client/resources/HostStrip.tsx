import { SystemStatusStrip } from "@pelen/kit/ui";
import OctagonAlert from "lucide-solid/icons/octagon-exclamation-point";
import Unplug from "lucide-solid/icons/unplug";
import { createMemo, Show } from "solid-js";
import { serverTime } from "../dashboard/world.ts";
import { useEpics } from "../lib/epics.tsx";
import { useLive } from "../lib/live.tsx";
import { AppLink } from "../lib/navigation.ts";
import { WORLD_PATH } from "../lib/route.ts";
import { tabSearch } from "../world/tabs.ts";
import { CIRCLE_ALERT_MS, circles } from "../world/waiting.ts";
import { useHost } from "./host.tsx";

/** CPU, RAM and GPU in the header, as wide as its content. A click leads to the details, or to a circle. */
export function HostStrip() {
  const { telemetry, status, lastReading } = useHost();
  const live = useLive();
  const { now } = useEpics();
  const found = createMemo(() => circles(live.world()?.snapshot ?? { waits: [], leases: [], gpus: [] }));
  /** As an alert, this waits until the agents had time to solve it. */
  const hasCircle = createMemo(() => {
    const world = live.world();
    return (
      world !== undefined &&
      found().some(({ since }) => serverTime(world, now()) - Date.parse(since) >= CIRCLE_ALERT_MS)
    );
  });
  // The placeholder is as large as the readings of a host with a GPU, so the strip does not grow.
  const look = () => {
    if (!telemetry.snapshot()) return "min-w-[25.45rem]";
    return lastReading() ? "opacity-60" : "";
  };
  return (
    <Show when={telemetry.snapshot() || status() !== "lost"}>
      <AppLink
        // A circle is on the first tab of the page, and the readings are on the tab of the host.
        href={hasCircle() ? WORLD_PATH : `${WORLD_PATH}${tabSearch("", "host")}`}
        class="press group relative inline-flex w-fit rounded-md focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring max-xl:hidden"
      >
        <span class="sr-only">World, with the resources of the host</span>
        {/* The storage is on the page behind the link. */}
        <SystemStatusStrip
          telemetry={telemetry}
          variant="compact"
          class={`min-h-6.5 flex-nowrap transition-colors group-hover:bg-muted/40 [&_[data-metric=disk]]:hidden ${look()}`}
        />
        <Show when={lastReading()}>
          {(text) => (
            // On the corner, so the header does not move when a reading gets old.
            <span
              title={text()}
              class="absolute -top-1.5 -left-1.5 rounded-full border border-warning/50 bg-background p-0.5 text-warning"
            >
              <Unplug class="size-3" aria-hidden="true" />
              <span class="sr-only">{text()}</span>
            </span>
          )}
        </Show>
        <Show when={hasCircle()}>
          <span
            title="Agents wait for each other"
            class="absolute -top-1.5 -right-1.5 rounded-full border border-destructive/50 bg-background p-0.5 text-destructive"
          >
            <OctagonAlert class="size-3" aria-hidden="true" />
            <span class="sr-only">Agents wait for each other</span>
          </span>
        </Show>
      </AppLink>
    </Show>
  );
}
