import { createEffect, onCleanup } from "solid-js";
import { HOST_ID, HOST_PARTS, partId, partOfHash, type WorldPart } from "./parts.ts";

/**
 * Brings the part that the address names into view, once and as soon as nothing above it can still grow.
 * A link inside Kaiba loads no page, so the browser does not do it.
 */
export function createArrival(isReady: (part: WorldPart) => boolean): void {
  let part = partOfHash(window.location.hash);
  let frame = 0;
  createEffect(() => {
    if (part === undefined || !isReady(part)) return;
    const wanted = part;
    part = undefined;
    // A frame later, when also the tab that holds the part is there.
    frame = requestAnimationFrame(() => {
      const element =
        document.getElementById(partId(wanted)) ??
        (HOST_PARTS.includes(wanted) ? document.getElementById(HOST_ID) : null);
      if (!element) return;
      element.scrollIntoView({ block: "start" });
      // The next Tab goes on from here, and a screen reader says where it is.
      element.tabIndex = -1;
      element.focus({ preventScroll: true });
      element.dataset.arrived = "";
      element.addEventListener(
        "blur",
        () => {
          delete element.dataset.arrived;
          element.removeAttribute("tabindex");
        },
        { once: true },
      );
    });
  });
  onCleanup(() => cancelAnimationFrame(frame));
}

/** For an element with the ID of a part: below the header, which stays at the top. */
export const PART = "world-part scroll-mt-24 outline-none";
