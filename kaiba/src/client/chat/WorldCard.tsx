import { Popover } from "@kobalte/core/popover";
import { buttonVariants, cn } from "@pelen/kit/ui";
import Globe from "lucide-solid/icons/globe";
import { createSignal, onCleanup } from "solid-js";
import { WorldPanel } from "../world-panel/index.tsx";

/** Nobody asks for it on the way to another button, and a hand needs a moment from the button to the card. */
const OPEN_MS = 120;
const CLOSE_MS = 220;

/**
 * The state of this computer, on a card at its button. It comes with the pointer and goes with it. A click, a
 * tap or the keyboard keeps it until the next one, Escape, or a click elsewhere.
 */
export function WorldCard() {
  const [isOpen, setOpen] = createSignal(false);
  /** Whether it stays without the pointer. */
  let isKept = false;
  let isClick = false;
  let isByKeyboard = false;
  let button: HTMLButtonElement | undefined;
  let timer: ReturnType<typeof setTimeout> | undefined;
  onCleanup(() => clearTimeout(timer));

  const change = (open: boolean) => {
    clearTimeout(timer);
    if (isClick && !open && !isKept) {
      // The pointer has opened it already, so this click does not mean to close it.
      isKept = true;
    } else {
      // Only the keyboard, a click and a tap come this way with `open`.
      if (open) isKept = true;
      setOpen(open);
    }
    isClick = false;
  };
  const keep = () => {
    isKept = true;
  };
  const onPointerEnter = (event: PointerEvent) => {
    if (event.pointerType !== "mouse") return;
    clearTimeout(timer);
    if (isOpen()) return;
    timer = setTimeout(() => {
      isKept = false;
      setOpen(true);
    }, OPEN_MS);
  };
  const onPointerLeave = (event: PointerEvent) => {
    if (event.pointerType !== "mouse") return;
    clearTimeout(timer);
    timer = setTimeout(() => !isKept && setOpen(false), CLOSE_MS);
  };

  return (
    <Popover open={isOpen()} onOpenChange={change} placement="bottom-end" gutter={6}>
      <Popover.Trigger
        ref={button}
        aria-label="World state"
        class={cn(
          buttonVariants({ variant: "ghost", size: "icon" }),
          "world-button press rounded-lg text-muted-foreground aria-expanded:bg-accent aria-expanded:text-foreground max-md:size-11",
        )}
        onClick={(event) => {
          isClick = true;
          isByKeyboard = event.detail === 0;
        }}
        onPointerEnter={onPointerEnter}
        onPointerLeave={onPointerLeave}
      >
        <Globe class="size-4.5" aria-hidden="true" />
      </Popover.Trigger>
      <Popover.Portal>
        <Popover.Content
          aria-label="World state"
          class="world-card-pop z-50 outline-none"
          onPointerEnter={onPointerEnter}
          onPointerLeave={onPointerLeave}
          // Who chooses its rows goes on in a list next to it.
          onPointerDown={keep}
          onFocusIn={keep}
          // The pointer takes the focus from nobody who writes.
          onOpenAutoFocus={(event) => !(isKept && isByKeyboard) && event.preventDefault()}
          onCloseAutoFocus={(event) => {
            event.preventDefault();
            // Who has gone on somewhere else keeps the focus there.
            if (isKept && (document.activeElement ?? document.body) === document.body) button?.focus();
          }}
        >
          {/* As narrow as its rows, so the chat below stays in sight. */}
          <WorldPanel
            open
            class="max-h-[var(--kb-popper-content-available-height)] w-max max-w-[min(20rem,calc(100vw-1rem))] min-w-56"
          />
        </Popover.Content>
      </Popover.Portal>
    </Popover>
  );
}
