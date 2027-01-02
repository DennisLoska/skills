import { describe, expect, test } from "bun:test";
import { HOST_PARTS, partId, WORLD_PARTS } from "../../../src/client/world/parts.ts";
import { tabOfKey, tabOfPart, tabOfSearch, tabSearch, worldHref } from "../../../src/client/world/tabs.ts";

describe("the tab in the address", () => {
  test("World has no parameter, the others do", () => {
    expect(tabOfSearch("")).toBe("world");
    expect(tabOfSearch("?tab=models")).toBe("models");
    expect(tabOfSearch("?tab=host")).toBe("host");
    expect(tabOfSearch("?tab=nonsense")).toBe("world");
    expect(tabSearch("", "world")).toBe("");
    expect(tabSearch("", "host")).toBe("?tab=host");
    expect(tabSearch("?tab=host", "world")).toBe("");
    expect(tabSearch("?tab=host", "models")).toBe("?tab=models");
    // What else the address says stays, and a ":" stays readable.
    expect(tabSearch("?node=issue:43&tab=host", "world")).toBe("?node=issue:43");
  });

  test("every part of the page is on one tab", () => {
    expect(HOST_PARTS.map(tabOfPart)).toEqual(["host", "host", "host", "host"]);
    expect(tabOfPart("quota")).toBe("models");
    const rest = WORLD_PARTS.filter((part) => part !== "quota" && !HOST_PARTS.includes(part));
    expect(new Set(rest.map(tabOfPart))).toEqual(new Set(["world"]));
  });

  test("a link to a part names its tab", () => {
    expect(worldHref("leases")).toBe(`/world#${partId("leases")}`);
    expect(worldHref("cpu")).toBe(`/world?tab=host#${partId("cpu")}`);
    expect(worldHref("quota")).toBe(`/world?tab=models#${partId("quota")}`);
    expect(worldHref()).toBe("/world");
  });
});

describe("the keys that switch tabs", () => {
  test("1, 2 and 3 go to a tab", () => {
    for (const from of ["world", "models", "host"] as const) {
      expect(["1", "2", "3"].map((key) => tabOfKey(from, key))).toEqual(["world", "models", "host"]);
    }
  });

  test("h and l go to the one next to it, and stop at the ends", () => {
    expect(tabOfKey("world", "l")).toBe("models");
    expect(tabOfKey("models", "l")).toBe("host");
    expect(tabOfKey("host", "l")).toBe("host");
    expect(tabOfKey("host", "h")).toBe("models");
    expect(tabOfKey("world", "h")).toBe("world");
  });

  test("no other key switches", () => {
    for (const key of ["0", "4", "H", "L", "j", "k", "Enter", "ArrowLeft"]) {
      expect(tabOfKey("models", key)).toBeUndefined();
    }
  });
});
