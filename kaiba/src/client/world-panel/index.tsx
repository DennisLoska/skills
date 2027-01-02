import { DropdownMenu as Menu } from "@kobalte/core/dropdown-menu";
import { Button, cn, DropdownMenuContent, IconAlert } from "@pelen/kit/ui";
import Bot from "lucide-solid/icons/bot";
import Check from "lucide-solid/icons/check";
import Clock from "lucide-solid/icons/clock";
import Coins from "lucide-solid/icons/coins";
import Cpu from "lucide-solid/icons/cpu";
import Database from "lucide-solid/icons/database";
import FolderClock from "lucide-solid/icons/folder-clock";
import Globe from "lucide-solid/icons/globe";
import Gpu from "lucide-solid/icons/gpu";
import HardDrive from "lucide-solid/icons/hard-drive";
import KeyRound from "lucide-solid/icons/key-round";
import ListChecks from "lucide-solid/icons/list-checks";
import ListOrdered from "lucide-solid/icons/list-ordered";
import MemoryStick from "lucide-solid/icons/memory-stick";
import Microchip from "lucide-solid/icons/microchip";
import OctagonAlert from "lucide-solid/icons/octagon-exclamation-point";
import Smartphone from "lucide-solid/icons/smartphone";
import X from "lucide-solid/icons/x";
import { createEffect, createMemo, createSignal, createUniqueId, For, on, onCleanup, Show } from "solid-js";
import { Dynamic } from "solid-js/web";
import { formatClock } from "../inspector/format.ts";
import type { Icon } from "../inspector/looks.tsx";
import { createMediaQuery } from "../inspector/motion.ts";
import type { LoadLevel } from "../dashboard/load.ts";
import { type TmpLevel, tmpLevel } from "../dashboard/tmp.ts";
import { serverTime } from "../dashboard/world.ts";
import { useEpics } from "../lib/epics.tsx";
import { sameItems, useLive } from "../lib/live.tsx";
import { AppLink } from "../lib/navigation.ts";
import { useHost } from "../resources/host.tsx";
import { worldHref } from "../world/tabs.ts";
import { isOffered, isShown, type PanelRow, panelRows, type RowKind, rowInWords } from "./rows.ts";
import { panelState } from "./state.ts";
import "./world-panel.css";

/** Whether the panel is open. The browser remembers it, and every page and tab shows the same. */
export const isWorldPanelOpen = panelState.isOpen;
export const setWorldPanelOpen = panelState.setOpen;

const ICONS: Record<RowKind, Icon> = {
  cpu: Cpu,
  ram: MemoryStick,
  disk: HardDrive,
  gpu: Gpu,
  "gpu-memory": Microchip,
  "cpu-queue": ListOrdered,
  emulators: Smartphone,
  tmp: FolderClock,
  agents: Bot,
  leases: KeyRound,
  postgres: Database,
  quota: Coins,
};

/** A triangle and an octagon, so the two differ without their color. */
const LEVELS: Record<LoadLevel, { icon: Icon; text: string; bar: string }> = {
  warning: { icon: IconAlert, text: "text-warning", bar: "bg-warning" },
  critical: { icon: OctagonAlert, text: "text-destructive", bar: "bg-destructive" },
};

/** How long a finger has to rest, and how far it may slip meanwhile. */
const LONG_PRESS_MS = 500;
const LONG_PRESS_SLACK = 10;

interface Spot {
  x: number;
  y: number;
}

/**
 * The state of the host in a few lines, for a page that is about something else. It uses what the page
 * already receives, and is as large as its rows. The caller gives it a place with `class`, and a
 * `max-height` where there is little room, and then the rows scroll. Without `onClose` it has no button for that.
 */
export function WorldPanel(props: { open: boolean; onClose?: () => void; class?: string }) {
  const { telemetry, status, lastReading } = useHost();
  const live = useLive();
  const { now } = useEpics();
  const titleId = createUniqueId();
  let panel: HTMLElement | undefined;

  const gpuNames = createMemo(() => telemetry.snapshot()?.gpus.map(({ name }) => name), undefined, {
    equals: (a, b) => a === b || (a !== undefined && b !== undefined && sameItems(a, b)),
  });
  // Only when a reading brings other names. Two tabs can know different ones, and an answer to each change
  // of the storage would never end.
  createEffect(on(gpuNames, (names) => names && panelState.rememberGpus(names)));
  const world = () => live.world()?.snapshot;
  const tmp = createMemo<TmpLevel | undefined>((before) => {
    const used = world()?.tmp?.used_percent;
    return used === undefined ? undefined : tmpLevel(used, before);
  });
  const rows = createMemo(() => {
    const received = live.world();
    return panelRows({
      host: telemetry.snapshot(),
      hostLost: status() === "lost",
      lastGpus: panelState.lastGpus(),
      world: received?.snapshot,
      worldLost: live.lost(),
      tmp: tmp(),
      now: received ? serverTime(received, now()) : now(),
    });
  });
  const rowOf = createMemo(() => new Map(rows().map((row) => [row.id, row])));
  // By their IDs, so a row keeps its element and the focus while its reading changes.
  const ids = (test: typeof isShown) =>
    createMemo(
      () => rows().filter((row) => test(row, panelState.choice())).map(({ id }) => id),
      [],
      { equals: sameItems },
    );
  const shown = ids(isShown);
  const offered = ids(isOffered);

  const isOld = (source: PanelRow["source"]) =>
    source === "host"
      ? lastReading() !== undefined
      : live.status() === "reconnecting" && world() !== undefined;
  /** From when the oldest reading in sight is, if any of them is old. */
  const oldest = () => {
    const sources = new Set(shown().flatMap((id) => rowOf().get(id)?.source ?? []));
    const times = [...sources].filter(isOld).flatMap((source) => {
      const snapshot = telemetry.snapshot();
      const ts = source === "host" ? snapshot && new Date(snapshot.timestamp).toISOString() : world()?.ts;
      return ts ?? [];
    });
    return times.sort()[0];
  };

  // The list of rows opens at its button, or where somebody asked for it.
  const [isChoosing, setChoosing] = createSignal(false);
  const [spot, setSpot] = createSignal<Spot>();
  // Another tab can close the panel, too, and the list is not inside of it.
  createEffect(() => {
    if (!props.open) setChoosing(false);
  });
  const isWide = createMediaQuery("(width >= 48rem)");
  /** What gets the focus back. */
  let origin: HTMLElement | undefined;
  const choose = (at?: Spot) => {
    const active = document.activeElement;
    origin = active instanceof HTMLElement && panel?.contains(active) ? active : undefined;
    setSpot(at);
    setChoosing(true);
  };
  const press = createLongPress(choose);
  /** Solid also hands over the events of the list, which is somewhere else on the page. */
  const isOnPanel = (event: Event) => event.target instanceof Node && panel?.contains(event.target) === true;
  const onKeyDown = (event: KeyboardEvent) => {
    if (!isOnPanel(event)) return;
    // A Mac has no key for this, and its browsers do not know this one.
    if (event.key !== "ContextMenu" && !(event.key === "F10" && event.shiftKey)) return;
    event.preventDefault();
    const box = (event.target as HTMLElement).getBoundingClientRect();
    choose({ x: box.left + 24, y: box.bottom });
  };

  return (
    <section
      ref={panel}
      aria-labelledby={titleId}
      data-world-panel
      data-open={props.open ? "" : undefined}
      inert={!props.open}
      onKeyDown={onKeyDown}
      onContextMenu={(event) => {
        if (!isOnPanel(event)) return;
        event.preventDefault();
        press.cancel();
        choose({ x: event.clientX, y: event.clientY });
      }}
      onPointerDown={(event) => isOnPanel(event) && press.start(event)}
      onPointerMove={press.move}
      onPointerUp={press.cancel}
      onPointerCancel={press.cancel}
      on:touchend={{ handleEvent: press.onLift, passive: false }}
      on:click={{ handleEvent: press.onClick, capture: true }}
      class={cn(
        "world-panel w-72 max-w-full overflow-hidden rounded-xl border border-border bg-popover text-popover-foreground shadow-lg",
        props.class,
      )}
    >
      <div class="flex shrink-0 items-center gap-2 py-1 pr-1 pl-3.5">
        <h2 id={titleId} class="flex min-w-0 flex-1 items-center gap-2 text-sm font-semibold tracking-tight">
          <Globe class="size-4 shrink-0 text-muted-foreground" aria-hidden="true" />
          World
        </h2>
        <Show when={oldest()}>
          {(ts) => (
            <span
              data-old
              title="Kaiba keeps trying and then updates this by itself"
              class="inline-flex items-center gap-1 text-xs font-medium whitespace-nowrap text-warning tabular-nums"
            >
              <Clock class="size-3.5 shrink-0" aria-hidden="true" />
              As of {formatClock(ts())}
            </span>
          )}
        </Show>
        <div class="flex shrink-0">
          <Menu
            open={isChoosing()}
            onOpenChange={(open) => {
              if (open) choose();
              else setChoosing(false);
            }}
            modal={false}
            gutter={4}
            placement={spot() ? "bottom-start" : isWide() ? "left-start" : "bottom-end"}
            flip="right-start bottom-start"
            getAnchorRect={(anchor) => {
              const at = spot();
              if (at) return { ...at, width: 0, height: 0 };
              // Beside the panel, so that one sees the rows come and go. A phone has no room there.
              return (isWide() ? panel : anchor)?.getBoundingClientRect();
            }}
          >
            <Menu.Trigger aria-label="Choose rows" title="Choose rows" class={HEADER_BUTTON}>
              <ListChecks class="size-4" aria-hidden="true" />
            </Menu.Trigger>
            <DropdownMenuContent
              class="pelen-scrollbar max-h-[min(30rem,var(--kb-popper-content-available-height))] w-60 max-w-[calc(100vw-1rem)] overflow-y-auto overscroll-contain"
              onCloseAutoFocus={() => {
                // The list is gone, and the focus with it. Who went on elsewhere, for example in a text
                // field, keeps it there.
                if (document.activeElement && document.activeElement !== document.body) return;
                const target = origin;
                // After the menu has given the focus to its button.
                queueMicrotask(() => target?.isConnected && target.focus({ preventScroll: true }));
              }}
            >
              <For each={offered()}>
                {(id) => (
                  <Show when={rowOf().get(id)}>
                    {(row) => (
                      <Choice
                        row={row()}
                        checked={isShown(row(), panelState.choice())}
                        onChange={(checked) => panelState.choose(id, checked)}
                      />
                    )}
                  </Show>
                )}
              </For>
            </DropdownMenuContent>
          </Menu>
          <Show when={props.onClose}>
            {(close) => (
              <button
                type="button"
                aria-label="Close the world panel"
                title="Close"
                onClick={() => close()()}
                class={HEADER_BUTTON}
              >
                <X class="size-4" aria-hidden="true" />
              </button>
            )}
          </Show>
        </div>
      </div>
      <Show
        when={shown().length > 0}
        fallback={
          <div class="flex items-center justify-between gap-2 px-3.5 pb-3 text-sm text-muted-foreground">
            No row is chosen.
            <Button variant="outline" size="sm" class="press" onClick={() => choose()}>
              Choose rows
            </Button>
          </div>
        }
      >
        <ul class="pelen-scrollbar min-h-0 overflow-y-auto overscroll-contain px-1.5 pb-1.5">
          <For each={shown()}>
            {(id) => (
              <Show when={rowOf().get(id)}>
                {(row) => <Row row={row()} isOld={isOld(row().source)} />}
              </Show>
            )}
          </For>
        </ul>
      </Show>
    </section>
  );
}

const HEADER_BUTTON =
  "press inline-flex size-8 items-center justify-center rounded-md text-muted-foreground hover:bg-accent hover:text-accent-foreground focus-visible:ring-2 focus-visible:ring-ring focus-visible:outline-none aria-expanded:bg-accent aria-expanded:text-accent-foreground max-md:size-11";

/** One line. The icon, the meter and the number keep their places, whatever the number is. */
function Row(props: { row: PanelRow; isOld: boolean }) {
  const level = () => props.row.level && LEVELS[props.row.level];
  const words = () => rowInWords(props.row, props.isOld);
  const percent = () => (props.row.value === undefined ? 0 : props.row.percent);
  return (
    <li>
      <AppLink
        href={worldHref(props.row.kind)}
        aria-label={words()}
        title={words()}
        data-row={props.row.id}
        data-level={props.row.level}
        data-old={props.isOld ? "" : undefined}
        class="press flex h-7 items-center gap-2 rounded-md px-2 text-sm hover:bg-accent hover:text-accent-foreground focus-visible:ring-2 focus-visible:ring-ring focus-visible:outline-none focus-visible:ring-inset max-md:h-11"
      >
        <Dynamic
          component={level()?.icon ?? ICONS[props.row.kind]}
          class={`size-4 shrink-0 ${level()?.text ?? "text-muted-foreground"}`}
          aria-hidden="true"
        />
        <span class="min-w-0 flex-1 truncate">
          {props.row.name}
          <Show when={props.row.hint}>
            {(hint) => <span class="ml-1.5 text-xs text-muted-foreground">{hint()}</span>}
          </Show>
        </span>
        <Show when={percent() !== undefined}>
          <span class="h-1 w-8 shrink-0 overflow-hidden rounded-full bg-muted-foreground/20" aria-hidden="true">
            <span
              class={`world-meter block h-full rounded-full ${level()?.bar ?? (props.isOld ? "bg-muted-foreground/60" : "bg-primary")}`}
              style={{ translate: `${(percent() ?? 0) - 100}% 0` }}
            />
          </span>
        </Show>
        <span
          class={cn(
            "min-w-9 shrink-0 text-right text-xs font-medium whitespace-nowrap tabular-nums",
            level()?.text ?? (props.isOld && "text-muted-foreground"),
          )}
        >
          <Show
            when={props.row.value}
            fallback={<span class="pulse-live inline-block h-2.5 w-7 rounded-full bg-muted-foreground/20 align-middle" />}
          >
            {(value) => value()}
          </Show>
        </span>
      </AppLink>
    </li>
  );
}

/** A row in the list of all rows. The list stays open, as most visitors change more than one. */
function Choice(props: { row: PanelRow; checked: boolean; onChange: (checked: boolean) => void }) {
  return (
    <Menu.CheckboxItem
      checked={props.checked}
      onChange={props.onChange}
      data-choice={props.row.id}
      class="group flex min-h-8 cursor-pointer items-center gap-2.5 rounded-sm px-2 text-sm outline-none select-none data-[highlighted]:bg-accent data-[highlighted]:text-accent-foreground max-md:min-h-11"
    >
      <span class="grid size-4 shrink-0 place-items-center rounded-sm border border-muted-foreground/70 text-primary-foreground group-data-[checked]:border-primary group-data-[checked]:bg-primary">
        <Menu.ItemIndicator as="span">
          <Check class="size-3" aria-hidden="true" />
        </Menu.ItemIndicator>
      </span>
      <Dynamic component={ICONS[props.row.kind]} class="size-4 shrink-0 text-muted-foreground" aria-hidden="true" />
      <span class="min-w-0 flex-1 truncate">
        {props.row.name}
        <Show when={props.row.hint}>
          {(hint) => <span class="text-muted-foreground"> {hint()}</span>}
        </Show>
      </span>
    </Menu.CheckboxItem>
  );
}

/** A finger that rests on the panel. Not every browser turns that into a `contextmenu` event. */
function createLongPress(onPress: (at: Spot) => void) {
  let timer: ReturnType<typeof setTimeout> | undefined;
  let start: Spot = { x: 0, y: 0 };
  let wasLong = false;
  const cancel = () => clearTimeout(timer);
  onCleanup(cancel);
  return {
    cancel,
    start(event: PointerEvent) {
      cancel();
      wasLong = false;
      if (event.pointerType === "mouse") return;
      start = { x: event.clientX, y: event.clientY };
      timer = setTimeout(() => {
        wasLong = true;
        onPress(start);
      }, LONG_PRESS_MS);
    },
    move(event: PointerEvent) {
      if (Math.hypot(event.clientX - start.x, event.clientY - start.y) > LONG_PRESS_SLACK) cancel();
    },
    /** The browser follows a touch with the events of a mouse. They would take the focus from the list. */
    onLift(event: Event) {
      if (!wasLong || !event.cancelable) return;
      event.preventDefault();
      // So no click follows that would have to be ignored.
      wasLong = false;
    },
    /** With a pen, too, lifting it is no click on the link below it. The Enter key is always one. */
    onClick(event: MouseEvent) {
      const isLift = wasLong && event.detail > 0;
      wasLong = false;
      if (!isLift) return;
      event.preventDefault();
      event.stopPropagation();
    },
  };
}
