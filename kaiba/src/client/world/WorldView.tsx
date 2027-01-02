import { Skeleton, Tabs, TabsContent, TabsList, TabsTrigger } from "@pelen/kit/ui";
import Bot from "lucide-solid/icons/bot";
import Clock from "lucide-solid/icons/clock";
import Coins from "lucide-solid/icons/coins";
import Gauge from "lucide-solid/icons/gauge";
import Globe from "lucide-solid/icons/globe";
import Hourglass from "lucide-solid/icons/hourglass";
import KeyRound from "lucide-solid/icons/key-round";
import MemoryStick from "lucide-solid/icons/memory-stick";
import Server from "lucide-solid/icons/server";
import { createMemo, For, type JSX, Match, type ParentProps, Show, Switch } from "solid-js";
import { Dynamic } from "solid-js/web";
import { ConnectionBanner } from "../ConnectionBanner.tsx";
import { latestWorld, serverTime } from "../dashboard/world.ts";
import { formatClock } from "../inspector/format.ts";
import { type Icon, Pill, TINTS } from "../inspector/looks.tsx";
import { api } from "../lib/api.ts";
import { useEpics } from "../lib/epics.tsx";
import { createLiveQuery, useLive } from "../lib/live.tsx";
import { HostMonitors } from "../resources/HostMonitors.tsx";
import { useHost } from "../resources/host.tsx";
import { LoadAlert } from "../ui.tsx";
import type { WorldSnapshot } from "../../shared/contracts.ts";
import { Agents } from "./Agents.tsx";
import { createArrival } from "./arrival.ts";
import { Capacity } from "./Capacity.tsx";
import { Card } from "./Card.tsx";
import { CpuQueue } from "./CpuQueue.tsx";
import { GpuMemory } from "./GpuMemory.tsx";
import { Leases } from "./Leases.tsx";
import { quotaPools } from "./order.ts";
import { HOST_PARTS } from "./parts.ts";
import { Processes } from "./Processes.tsx";
import { Quota } from "./Quota.tsx";
import { Services } from "./Services.tsx";
import type { WorldTab } from "./tabs.ts";
import { createThreeColumns } from "./use-columns.ts";
import { createTabs } from "./use-tabs.ts";
import { Waiting } from "./Waiting.tsx";
import "./world.css";

const TABS: readonly { tab: WorldTab; label: string; icon: Icon }[] = [
  { tab: "world", label: "World", icon: Globe },
  { tab: "models", label: "Models", icon: Coins },
  { tab: "host", label: "Host", icon: Server },
];

/** What the host has to share right now and who holds it, the quota of the models, and the host itself. */
export default function WorldView() {
  const live = useLive();
  const { epics, now } = useEpics();
  const epicIds = createMemo(() => new Set(epics().map(({ epic_id }) => epic_id)));
  // The stream sends the world, too. REST answers also while the stream is down.
  const loaded = createLiveQuery(
    async () => ({ snapshot: await api.world(), receivedAt: Date.now() }),
    () => false,
  );
  const received = createMemo(() => latestWorld(live.world(), loaded.data()));
  const world = () => received()?.snapshot;
  const serverNow = () => {
    const latest = received();
    return latest ? serverTime(latest, now()) : now();
  };
  // Its card is not on the first tab, so the tab says when a pool cannot be used.
  const exhausted = createMemo(
    () => quotaPools(world()?.quota ?? [], serverNow()).filter(({ state }) => state === "exhausted").length,
  );

  const { tab, select, keepList } = createTabs();
  const columns = createThreeColumns();
  const { telemetry, status } = useHost();
  createArrival((part) => {
    // The host has its own readings, and its tab does not wait for the world.
    if (HOST_PARTS.includes(part)) return telemetry.snapshot() !== undefined || status() === "lost";
    return world() !== undefined || loaded.error() !== undefined;
  });

  /** The world, once it is there. Before that the shape of it, or why it is not. */
  const FromWorld = (props: { loading: () => JSX.Element; children: (world: () => WorldSnapshot) => JSX.Element }) => (
    <Switch fallback={props.loading()}>
      <Match when={world()}>{(snapshot) => props.children(snapshot)}</Match>
      <Match when={loaded.error()}>
        <LoadAlert title="The world state could not be loaded" error={loaded.error()} onRetry={loaded.refetch} />
      </Match>
    </Switch>
  );
  const shared = () => ({ now: serverNow(), epicIds: epicIds() });
  // With two columns it is with the work. With three, the limits have the most room for it.
  const processes = (snapshot: () => WorldSnapshot) => (
    <Show when={snapshot().processes}>{(found) => <Processes processes={found()} {...shared()} />}</Show>
  );

  return (
    <div class="world" ref={columns.keepPage}>
      <Tabs value={tab()} onChange={(next) => select(next as WorldTab)} class="world-page gap-3" data-tab={tab()}>
        <header class="flex min-h-8 flex-wrap items-center justify-between gap-x-3 gap-y-1">
          <h1 class="sr-only">World</h1>
          <TabsList aria-label="World page" ref={keepList}>
            <For each={TABS}>
              {(entry, index) => (
                <TabsTrigger
                  value={entry.tab}
                  title={`${entry.label} (${index() + 1}, or h and l)`}
                  aria-keyshortcuts={`${index() + 1}`}
                  touchTarget="auto"
                  class="press gap-1.5"
                >
                  <Dynamic component={entry.icon} class="size-3.5" aria-hidden="true" />
                  {entry.label}
                  <Show when={entry.tab === "models" && exhausted() > 0}>
                    <span
                      data-exhausted={exhausted()}
                      class="min-w-4 rounded-full bg-warning/15 px-1 text-[0.6875rem] leading-4 text-warning tabular-nums"
                    >
                      {exhausted()}
                      <span class="sr-only"> exhausted</span>
                    </span>
                  </Show>
                </TabsTrigger>
              )}
            </For>
          </TabsList>
          {/* The host says on its own from when its readings are. */}
          <Show when={tab() !== "host" && live.status() === "reconnecting" && world()}>
            {(last) => <Pill look={{ icon: Clock, tint: TINTS.warn, label: `As of ${formatClock(last().ts)}` }} />}
          </Show>
        </header>
        <ConnectionBanner />
        <TabsContent value="world">
          <FromWorld loading={WorldLoading}>
            {(snapshot) => (
              <div class="world-columns">
                <div class="world-column">
                  <Waiting world={snapshot()} {...shared()} />
                  <Agents agents={snapshot().agents} />
                  <Show when={snapshot().cpu}>{(cpu) => <CpuQueue cpu={cpu()} {...shared()} />}</Show>
                  <Show when={!columns.isThree()}>{processes(snapshot)}</Show>
                </div>
                <div class="world-column">
                  <Services tmp={snapshot().tmp} postgres={snapshot().postgres} />
                  <GpuMemory gpus={snapshot().gpus} waits={snapshot().waits} />
                </div>
                <div class="world-column">
                  <Capacity
                    capacity={snapshot().capacity}
                    observed={snapshot().observed}
                    waits={snapshot().waits}
                    now={serverNow()}
                  />
                  <Leases leases={snapshot().leases} waits={snapshot().waits} {...shared()} />
                  <Show when={columns.isThree()}>{processes(snapshot)}</Show>
                </div>
              </div>
            )}
          </FromWorld>
        </TabsContent>
        <TabsContent value="models">
          <FromWorld loading={ModelsLoading}>
            {(snapshot) => <Quota quota={snapshot().quota} now={serverNow()} />}
          </FromWorld>
        </TabsContent>
        <TabsContent value="host">
          <HostMonitors />
        </TabsContent>
      </Tabs>
    </div>
  );
}

/** The cards with their titles, about as large as on a host where some work is going on. */
const WorldLoading = () => (
  <Busy label="Loading the world state">
    <div class="world-columns">
      <div class="world-column">
        <Card title="Waiting" icon={Hourglass} slim />
        <Placeholder title="Running agents" icon={Bot} lines={2} />
      </div>
      <div class="world-column">
        <Placeholder title="Shared services" icon={Server} lines={2} />
        <Placeholder title="GPU VRAM" icon={MemoryStick} lines={12} />
      </div>
      <div class="world-column">
        <Placeholder title="Capacity" icon={Gauge} lines={4} />
        <Placeholder title="Leases" icon={KeyRound} lines={4} />
      </div>
    </div>
  </Busy>
);

const ModelsLoading = () => (
  <Busy label="Loading the model quota">
    <Placeholder title="Model quota" icon={Coins} lines={5} />
  </Busy>
);

const Busy = (props: ParentProps<{ label: string }>) => (
  <div aria-busy="true" aria-label={props.label}>
    {props.children}
  </div>
);

const Placeholder = (props: { title: string; icon: Icon; lines: number }) => (
  <Card title={props.title} icon={props.icon} scrolls>
    <div class="space-y-2">
      <For each={Array.from({ length: props.lines })}>
        {(_, index) => <Skeleton class={`h-4 ${index() % 2 === 0 ? "w-full" : "w-2/3"}`} />}
      </For>
    </div>
  </Card>
);
