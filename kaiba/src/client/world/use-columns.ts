import { createSignal, onCleanup, onMount } from "solid-js";

/** From this width of the page on, it has three columns, as world.css says. */
const THREE_COLUMNS_REM = 76;

/**
 * Whether the page that `keepPage` gets has three columns. A card can then move to the one that has the most
 * room for it, which CSS alone cannot do. The width is that of the page: an open chat takes some of the window.
 */
export function createThreeColumns() {
  const [isThree, setThree] = createSignal(false);
  let page: HTMLElement | undefined;
  onMount(() => {
    if (!page) return;
    const element = page;
    const measure = () => {
      const rem = Number.parseFloat(getComputedStyle(document.documentElement).fontSize);
      setThree(element.clientWidth >= THREE_COLUMNS_REM * rem);
    };
    // At once: a link to a part scrolls a frame later, and no card may move after that.
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    onCleanup(() => observer.disconnect());
  });
  const keepPage = (element: HTMLElement) => {
    page = element;
  };
  return { isThree, keepPage };
}
