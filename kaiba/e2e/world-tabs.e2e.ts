import type { Page } from "@playwright/test";
import type { WorldSnapshot } from "../src/shared/contracts.ts";
import { BUSY_WORLD } from "../tests/client/busy-world.ts";
import { lowContrast } from "./contrast.ts";
import { serveLive } from "./live.ts";
import { expectNoOverflow, isMobile, muteStream, patchJson, shot } from "./pages.ts";
import { expect, test } from "./problems.ts";

async function open(page: Page, path = "/world", change: Partial<WorldSnapshot> = BUSY_WORLD): Promise<void> {
  await muteStream(page);
  await patchJson<WorldSnapshot>(page, "/api/world", (body) => ({ ...body, ...change }));
  await page.goto(path);
}

const chosen = (page: Page) => page.getByRole("tab", { selected: true });
const tab = (page: Page, name: "World" | "Models" | "Host") =>
  page.getByRole("tab", { name: new RegExp(`^${name}`) });
const host = (page: Page) => page.getByRole("region", { name: "Host" });
const quota = (page: Page) => page.getByRole("region", { name: "Model quota" });
const leases = (page: Page) => page.getByRole("region", { name: "Leases" });

test("the World tab is first, and holds neither the quota nor the host", async ({ page }, testInfo) => {
  await open(page);
  await expect(chosen(page)).toHaveText("World");
  await expect(page).toHaveURL("/world");
  await expect(leases(page)).toBeVisible();
  await expect(quota(page)).toHaveCount(0);
  await expect(host(page)).toHaveCount(0);
  // A pool that cannot be used is on the other tab, so its tab says so.
  await expect(tab(page, "Models")).toHaveAccessibleName("Models 1 exhausted");
  await expectNoOverflow(page);
  expect(await lowContrast(page.getByRole("tablist"))).toEqual([]);
  await shot(page, testInfo, "world-tab-world");
});

test("a tab is chosen in the address, which also opens it, and back leaves the page", async ({ page }, testInfo) => {
  await page.goto("/epics");
  await open(page);
  await tab(page, "Models").click();
  await expect(page).toHaveURL("/world?tab=models");
  await expect(quota(page).locator("[data-quota]")).toHaveCount(3);
  await expect(leases(page)).toHaveCount(0);
  await expectNoOverflow(page);
  await shot(page, testInfo, "world-tab-models");

  await tab(page, "Host").click();
  await expect(page).toHaveURL("/world?tab=host");
  await expect(host(page).getByText("Example CPU")).toBeVisible();
  // With their graphs, until somebody hides them.
  await expect(host(page).getByRole("button", { name: "Hide graphs" })).toHaveAttribute("aria-expanded", "true");
  await expectNoOverflow(page);
  await shot(page, testInfo, "world-tab-host");

  await page.reload();
  await expect(chosen(page)).toHaveText("Host");
  await page.goBack();
  await expect(page).toHaveURL("/epics");
});

test("1, 2, 3 and h, l switch the tabs, but not while somebody types", async ({ page }, testInfo) => {
  test.skip(isMobile(testInfo), "a phone has no keys");
  await open(page);
  await expect(leases(page)).toBeVisible();
  for (const [key, name] of [
    ["2", "Models"],
    ["3", "Host"],
    ["1", "World"],
    ["l", "Models"],
    ["l", "Host"],
    ["l", "Host"],
    ["h", "Models"],
    ["h", "World"],
    ["h", "World"],
  ] as const) {
    await page.keyboard.press(key);
    await expect(chosen(page), key).toHaveText(new RegExp(`^${name}`));
  }
  for (const key of ["Control+2", "Alt+2", "Meta+2", "Shift+L", "j", "4"]) await page.keyboard.press(key);
  await expect(page).toHaveURL("/world");

  await page.evaluate(() => {
    const field = document.createElement("input");
    field.setAttribute("aria-label", "Somewhere to type");
    document.querySelector("main")?.append(field);
  });
  const field = page.getByRole("textbox", { name: "Somewhere to type" });
  await field.focus();
  await page.keyboard.type("23hl");
  await expect(field).toHaveValue("23hl");
  await expect(page).toHaveURL("/world");
});

test("with the focus on the tabs the arrows switch, and the focus goes with the choice", async ({ page }, testInfo) => {
  test.skip(isMobile(testInfo));
  await open(page);
  await tab(page, "World").focus();
  await page.keyboard.press("ArrowRight");
  await expect(chosen(page)).toHaveText(/^Models/);
  await page.keyboard.press("3");
  await expect(tab(page, "Host")).toBeFocused();
});

test("the address of a part alone leads to its tab", async ({ page }) => {
  await open(page, "/world#world-quota");
  await expect(page).toHaveURL("/world?tab=models#world-quota");
  await expect(page.locator("#world-quota")).toBeFocused();
  await page.goto("/world#world-gpu");
  await expect(page).toHaveURL("/world?tab=host#world-gpu");
  await expect(page.locator("#world-gpu")).toBeFocused();
});

test("a link to a part from inside Kaiba scrolls once the columns are in place", async ({ page }, testInfo) => {
  test.skip(isMobile(testInfo), "a phone has one column");
  const live = await serveLive(page, 36);
  const base = (await (await page.request.get("/api/world")).json()) as WorldSnapshot;
  await page.goto("/epics");
  await expect(page.getByRole("heading", { level: 1, name: "Epics" })).toBeVisible();
  await live.world({ ...base, ...BUSY_WORLD });
  // The world is there already, so the page scrolls as soon as it is on the screen.
  await page.evaluate(() => {
    const scroll = Element.prototype.scrollIntoView;
    Element.prototype.scrollIntoView = function (options) {
      const third = document.querySelector(".world-column:nth-child(3)");
      if (this.id === "world-emulators") Object.assign(window, { arrived: third?.textContent?.includes("Processes") });
      scroll.call(this, options);
    };
    history.pushState(null, "", "/world#world-emulators");
    dispatchEvent(new PopStateEvent("popstate"));
  });
  await expect(page.locator("#world-emulators")).toBeFocused();
  expect(await page.evaluate(() => Reflect.get(window, "arrived"))).toBe(true);
});

test("running agents are logos with counts, named for who cannot see them", async ({ page }) => {
  await open(page, "/world", {});
  const agents = page.getByRole("region", { name: "Running agents" });
  await expect(agents.locator("[data-agent] .provider-icon")).toHaveCount(4);
  const claude = agents.locator('[data-agent="claudeAgent"]');
  await expect(claude).toHaveAttribute("title", "Claude Code: 2 running");
  await expect(claude.getByText("Claude Code: 2 running")).toBeAttached();
  await expect(claude.locator(".provider-icon")).toHaveAttribute("title", "Claude Code");
  await expect(agents.locator('[data-agent="opencode"]')).toHaveAttribute("title", "OpenCode: unknown");
  // No name is written out.
  expect(await claude.innerText()).not.toContain("Claude Code\n");
  await expect(agents).toContainText("3 running");
});

/** How far the lowest card of each column ends from the bottom of the columns. */
const gaps = (page: Page) =>
  page.locator(".world-columns").evaluate((columns) => {
    const bottom = columns.getBoundingClientRect().bottom;
    return [...columns.querySelectorAll(":scope > .world-column")].map((column) => {
      const cards = [...column.querySelectorAll(":scope > .world-card")];
      return {
        x: Math.round(column.getBoundingClientRect().x),
        gap: Math.round(bottom - Math.max(...cards.map((card) => card.getBoundingClientRect().bottom))),
      };
    });
  });

test("the cards pack without ragged ends at every width, and none takes a whole row", async ({ page }, testInfo) => {
  test.skip(isMobile(testInfo));
  await open(page);
  await expect(page.locator("[data-job]")).toHaveCount(5);
  for (const [width, columns] of [[768, 2], [1024, 2], [1280, 3], [1920, 3]] as const) {
    await page.setViewportSize({ width, height: 900 });
    await expect.poll(async () => new Set((await gaps(page)).map(({ x }) => x)).size, { message: `${width}` }).toBe(columns);
    // Of two in one column only the lower one ends on the line.
    const ends = new Map<number, number>();
    for (const { x, gap } of await gaps(page)) ends.set(x, Math.min(gap, ends.get(x) ?? gap));
    expect([...ends.values()].every((gap) => Math.abs(gap) <= 1), `${width}: ${[...ends.values()]}`).toBe(true);
    const [waiting, all] = await Promise.all([
      page.getByRole("region", { name: "Waiting" }).boundingBox(),
      page.locator(".world-columns").boundingBox(),
    ]);
    expect(waiting?.width ?? 0, `${width}`).toBeLessThan((all?.width ?? 0) * 0.6);
    await expectNoOverflow(page);
  }
});

test("the card of the GPUs is about VRAM", async ({ page }) => {
  await open(page, "/world", {});
  await expect(page.getByRole("region", { name: "GPU VRAM" })).toBeVisible();
  await expect(page.getByRole("progressbar", { name: "Used VRAM of Example Dedicated GPU" })).toBeVisible();
});

test("the card of the world at its button is narrow, and says VRAM", async ({ page }, testInfo) => {
  await page.goto("/epics/example-app-42/chat/orchestrator");
  const button = page.getByRole("button", { name: "World state" });
  // A globe alone.
  await expect(button).toHaveText("");
  const size = isMobile(testInfo) ? 44 : 32;
  expect((await button.boundingBox())?.width).toBeGreaterThanOrEqual(size);
  await (isMobile(testInfo) ? button.tap() : button.click());
  const panel = page.getByRole("region", { name: "World", exact: true });
  await expect(panel.locator('[data-row="gpu:1"]')).toContainText("GPU 2");
  await expect(panel.locator('[data-row="gpu:1"]')).toHaveAttribute("title", /Example integrated GPU/);
  await expect(panel.locator('[data-row="gpu:1"]')).not.toContainText("integrated");
  await expect.poll(async () => (await panel.boundingBox())?.width ?? 0).toBeLessThan(256);
  await panel.getByRole("button", { name: "Choose rows" }).click();
  await page.getByRole("menuitemcheckbox", { name: "GPU 2 VRAM" }).click();
  for (const name of ["CPU queue", "/tmp", "Leases", "AI quota"]) {
    const item = page.getByRole("menuitemcheckbox", { name, exact: true });
    if (await item.count()) await item.click();
  }
  await page.keyboard.press("Escape");
  await expect(panel.locator('[data-row="gpu-memory:1"]')).toContainText(/GPU 2 ?VRAM/);
  const box = await panel.boundingBox();
  // With long rows it grows, but not past 20rem.
  expect(box?.width).toBeLessThanOrEqual(320);
  const cut = await panel.evaluate((element) =>
    [...element.querySelectorAll("[data-row] > span")]
      .filter((part) => part.scrollWidth > part.clientWidth)
      .map((part) => part.textContent),
  );
  expect(cut).toEqual([]);
  await expectNoOverflow(page);
  await shot(page, testInfo, "world-hover-card");
});
