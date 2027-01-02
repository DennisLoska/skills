import { createMemo, onCleanup } from "solid-js";
import { currentSearch, navigate } from "../lib/navigation.ts";
import { WORLD_PATH } from "../lib/route.ts";
import { partOfHash } from "./parts.ts";
import { tabOfKey, tabOfPart, tabOfSearch, tabSearch, type WorldTab } from "./tabs.ts";

/** Where a key is meant for what has the focus, and so not for the tabs. */
const TAKES_KEYS =
  'input, textarea, select, [contenteditable]:not([contenteditable="false"]), [role="textbox"], [role="combobox"], [role="menu"], [role="listbox"], [role="dialog"], [role="alertdialog"]';

/**
 * The tab of the World page, which is in its address. The keys 1 to 3 and "h" and "l" switch it while nobody
 * types. Switching adds nothing to the history, so one step back still leaves the page.
 */
export function createTabs() {
  const tab = createMemo(() => tabOfSearch(currentSearch()));
  const address = (next: WorldTab, hash = "") => `${WORLD_PATH}${tabSearch(currentSearch(), next)}${hash}`;
  // An address of a part alone, from before there were tabs or from a model, leads to the tab of the part.
  const part = partOfHash(window.location.hash);
  if (part && tabOfPart(part) !== tab()) {
    navigate(address(tabOfPart(part), window.location.hash), { replace: true });
  }

  let list: HTMLElement | undefined;
  const select = (next: WorldTab) => {
    if (next === tab()) return;
    const hadFocus = list?.contains(document.activeElement);
    navigate(address(next), { replace: true });
    // The focus stays on the chosen tab, also when a key has chosen another one.
    if (hadFocus) queueMicrotask(() => list?.querySelector<HTMLElement>('[role="tab"][aria-selected="true"]')?.focus());
  };

  const onKeyDown = (event: KeyboardEvent) => {
    if (event.defaultPrevented || event.ctrlKey || event.metaKey || event.altKey) return;
    if (event.target instanceof Element && event.target.closest(TAKES_KEYS)) return;
    const next = tabOfKey(tab(), event.key);
    if (!next) return;
    event.preventDefault();
    select(next);
  };
  window.addEventListener("keydown", onKeyDown);
  onCleanup(() => window.removeEventListener("keydown", onKeyDown));

  return {
    tab,
    select,
    /** For the list of tabs. */
    keepList: (element: HTMLElement) => {
      list = element;
    },
  };
}
