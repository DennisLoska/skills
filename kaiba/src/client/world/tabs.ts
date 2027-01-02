import { WORLD_PATH } from "../lib/route.ts";
import { HOST_PARTS, partId, type WorldPart } from "./parts.ts";

/** In the order of their keys, 1 to 3. */
export const WORLD_TABS = ["world", "models", "host"] as const;
export type WorldTab = (typeof WORLD_TABS)[number];

const PARAM = "tab";

/** The tab that the query names. The first one needs no name, and gets every one that is none. */
export const tabOfSearch = (search: string): WorldTab => {
  const named = new URLSearchParams(search).get(PARAM);
  return WORLD_TABS.find((tab) => tab === named) ?? "world";
};

/** The query `search` with the tab set. */
export function tabSearch(search: string, tab: WorldTab): string {
  const params = new URLSearchParams(search);
  if (tab === "world") params.delete(PARAM);
  else params.set(PARAM, tab);
  const query = params.toString().replaceAll("%3A", ":");
  return query && `?${query}`;
}

/** Where a part of the page is. */
export const tabOfPart = (part: WorldPart): WorldTab =>
  HOST_PARTS.includes(part) ? "host" : part === "quota" ? "models" : "world";

/** The address of the page, or of one of its parts. */
export const worldHref = (part?: WorldPart): string =>
  part === undefined ? WORLD_PATH : `${WORLD_PATH}${tabSearch("", tabOfPart(part))}#${partId(part)}`;

/** The tab that a key leads to from `current`: its number, or "h" and "l" for the one before and after. */
export function tabOfKey(current: WorldTab, key: string): WorldTab | undefined {
  const at = WORLD_TABS.indexOf(current);
  if (key === "h") return WORLD_TABS[Math.max(0, at - 1)];
  if (key === "l") return WORLD_TABS[Math.min(WORLD_TABS.length - 1, at + 1)];
  return /^[1-9]$/.test(key) ? WORLD_TABS[Number(key) - 1] : undefined;
}
