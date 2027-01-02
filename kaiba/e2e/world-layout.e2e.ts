import type { Page } from "@playwright/test";
import type { WorldSnapshot } from "../src/shared/contracts.ts";
import { BUSY_WORLD } from "../tests/client/busy-world.ts";
import { allowSpeech, speakToAssistant } from "./microphone.ts";
import { expectNoOverflow, isDark, isMobile, muteStream, patchJson, shot } from "./pages.ts";
import { expect, test } from "./problems.ts";

const DESKTOPS = [
  [1920, 1080],
  [2560, 1440],
  [1440, 900],
  [1536, 864],
] as const;

async function open(page: Page, path = "/world"): Promise<void> {
  await muteStream(page);
  await patchJson<WorldSnapshot>(page, "/api/world", (body) => ({ ...body, ...BUSY_WORLD }));
  await page.goto(path);
  await expect(page.locator("[data-job]")).toHaveCount(5);
  await expect(page.locator("[data-gpu]").first()).toBeVisible();
}

const heights = (page: Page) =>
  page.evaluate(() => [document.documentElement.scrollHeight, document.documentElement.clientHeight] as const);

/** The cards that scroll by themselves. */
const scrolling = (page: Page) =>
  page.locator(".world-card-body").evaluateAll((all) =>
    all
      .filter((body) => body.scrollHeight > body.clientHeight + 1)
      .map((body) => `${body.parentElement?.querySelector("h2")?.textContent} ${body.clientHeight} of ${body.scrollHeight}`),
  );

test("a busy world is centered and fits on the screen of a desktop", async ({ page }, testInfo) => {
  test.skip(isMobile(testInfo));
  await open(page);
  for (const [width, height] of DESKTOPS) {
    await page.setViewportSize({ width, height });
    const [all, seen] = await heights(page);
    await page.screenshot({
      path: `.verify/screenshots/world-busy-${width}-${isDark(testInfo) ? "dark" : "light"}.png`,
      animations: "disabled",
    });
    expect(all, `${width}x${height}`).toBe(seen);
    await expectNoOverflow(page);
    const box = await page.locator(".world-page").boundingBox();
    if (!box) throw new Error("No page");
    expect(box.x, `${width}`).toBeGreaterThanOrEqual(width * 0.035);
    expect(Math.abs(box.x - (width - box.x - box.width)), `${width}`).toBeLessThan(2);
    expect(box.width).toBeLessThanOrEqual(88 * 16);
    // The large screens show all of it at once.
    if (height > 1_200) await expect.poll(() => scrolling(page)).toEqual([]);
  }
});

test("what a card has no room for can be scrolled to", async ({ page }, testInfo) => {
  test.skip(isMobile(testInfo));
  await page.setViewportSize({ width: 1440, height: 900 });
  await open(page);
  expect(await scrolling(page)).not.toEqual([]);
  for (const last of ["[data-job]", "[data-workload]", "[data-lease]", "[data-emulator]"]) {
    const row = page.locator(last).last();
    await row.scrollIntoViewIfNeeded();
    await expect(row).toBeInViewport({ ratio: 0.9 });
  }
});

test("an address leads to a part inside a card that scrolls", async ({ page }, testInfo) => {
  test.skip(isMobile(testInfo));
  for (const [width, height] of [[1536, 864], [1440, 900], [1280, 720]] as const) {
    await page.setViewportSize({ width, height });
    await open(page, "/world#world-emulators");
    const part = page.locator("#world-emulators");
    await expect(part).toBeFocused();
    await expect(page.locator("[data-emulator]").first()).toBeInViewport({ ratio: 0.9 });
    const [header, top] = await Promise.all([page.getByRole("banner").boundingBox(), part.boundingBox()]);
    expect(top?.y, `${width}x${height}`).toBeGreaterThanOrEqual((header?.y ?? 0) + (header?.height ?? 0));
    await page.goto("about:blank");
  }
});

test("next to an answer of the assistant it has fewer columns, and nothing is cut", async ({ page }, testInfo) => {
  test.skip(isMobile(testInfo));
  // A chat of its own, as in chat.e2e.ts.
  await page.setExtraHTTPHeaders({ "x-kaiba-fixture": `${testInfo.testId}-${testInfo.repeatEachIndex}-${testInfo.retry}` });
  await allowSpeech(page);
  await page.setViewportSize({ width: 1440, height: 900 });
  await open(page);
  const columns = () =>
    page.locator(".world-column").evaluateAll((all) => new Set(all.map((one) => Math.round(one.getBoundingClientRect().x))).size);
  expect(await columns()).toBe(3);
  await speakToAssistant(page, "hello");
  await expect.poll(columns).toBe(2);
  await expect.poll(() => scrolling(page)).toEqual([]);
  await expectNoOverflow(page);
});

test("on a phone it is one column, and only the page scrolls", async ({ page }, testInfo) => {
  test.skip(!isMobile(testInfo));
  await open(page);
  const [all, seen] = await heights(page);
  expect(all).toBeGreaterThan(seen);
  // The rows slide in first.
  await expect.poll(() => scrolling(page)).toEqual([]);
  const edges = await page.locator(".world-card").evaluateAll((cards) => cards.map((card) => card.getBoundingClientRect().x));
  expect(new Set(edges).size).toBe(1);
  await expectNoOverflow(page);
  await shot(page, testInfo, "world-busy");
});

test("the graphs of the host close and open", async ({ page }, testInfo) => {
  await open(page);
  await page.getByRole("tab", { name: "Host" }).click();
  const host = page.getByRole("region", { name: "Host" });
  await expect(host.getByRole("progressbar", { name: /Example dedicated GPU/ })).toBeVisible();
  await expect(host.getByText("Cached")).toBeVisible();
  await expectNoOverflow(page);
  await shot(page, testInfo, "world-graphs");
  await host.getByRole("button", { name: "Hide graphs" }).click();
  await expect(host.getByRole("button", { name: "Show graphs" })).toHaveAttribute("aria-expanded", "false");
  await expect(host.getByText("Example CPU")).toBeVisible();
  await expectNoOverflow(page);
  await shot(page, testInfo, "world-tiles");
  // It stays so on another tab and back.
  await page.getByRole("tab", { name: "World" }).click();
  await page.getByRole("tab", { name: "Host" }).click();
  await host.getByRole("button", { name: "Show graphs" }).click();
  await expect(host.getByText("Cached")).toBeVisible();
});
