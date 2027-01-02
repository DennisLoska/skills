import type { Locator, Page } from "@playwright/test";
import type { SystemSnapshot } from "@pelen/kit/system";
import type { WorldSnapshot } from "../src/shared/contracts.ts";
import { lowContrast } from "./contrast.ts";
import { expectNoOverflow, hideEpics, isMobile } from "./pages.ts";
import { expect, test } from "./problems.ts";

test.beforeEach(({ page }) => hideEpics(page));

// See e2e/panel/main.tsx: the panel over a page of text, and the World page that its rows lead to.
const PAGE = "/e2e/panel/index.html";
const KEY = "kaiba:world-panel";
const EVERY_ROW = [
  ...["cpu", "ram", "disk", "gpu:0", "gpu:1", "gpu-memory:0", "gpu-memory:1"],
  ...["emulators", "tmp", "agents", "leases", "postgres", "quota"],
];
const AT_FIRST = EVERY_ROW.slice(0, 5);

const panel = (page: Page) => page.getByRole("region", { name: "World", exact: true });
const row = (page: Page, id: string) => page.locator(`[data-row="${id}"]`);
const menu = (page: Page) => page.getByRole("menu", { name: "Choose rows" });
const choice = (page: Page, name: string) => menu(page).getByRole("menuitemcheckbox", { name, exact: true });
const button = (page: Page) => panel(page).getByRole("button", { name: "Choose rows" });
const rowIds = (page: Page) =>
  page.locator("[data-row]").evaluateAll((all) => all.map((each) => each.getAttribute("data-row")));

async function boxOf(locator: Locator) {
  const box = await locator.boundingBox();
  if (!box) throw new Error("The element is not visible");
  return box;
}

/** A browser that has used the panel before. */
const remember = (page: Page, saved: object) =>
  page.addInitScript(([key, value]) => {
    if (localStorage.getItem(key as string) === null) localStorage.setItem(key as string, value as string);
  }, [KEY, JSON.stringify({ open: true, ...saved })]);
const withEveryRow = { rows: Object.fromEntries(EVERY_ROW.map((id) => [id, true])) };

async function open(page: Page, saved: object = {}): Promise<void> {
  await remember(page, saved);
  await page.goto(PAGE);
  await expect(row(page, "cpu")).toContainText("37%");
}

/** Where the panel and its parts are, without what an animation still moves. */
const places = async (page: Page) =>
  Promise.all([panel(page), ...(await page.locator("[data-row]").all())].map(boxOf));
async function settled(page: Page) {
  let last = "";
  await expect(async () => {
    const next = JSON.stringify(await places(page));
    const same = next === last;
    last = next;
    expect(same).toBe(true);
  }).toPass({ intervals: [100] });
  return places(page);
}

/** Waits until the element neither moves nor grows. */
async function settledBox(locator: Locator): Promise<void> {
  let last = "";
  await expect(async () => {
    const next = JSON.stringify(await boxOf(locator));
    const same = next === last;
    last = next;
    expect(same).toBe(true);
  }).toPass({ intervals: [100] });
}

const picture = (page: Page, project: string, name: string) =>
  page.screenshot({ path: `.verify/screenshots/panel-${name}-${project}.png`, animations: "disabled" });

test("shows one line for CPU, RAM, disk and each GPU, within 18rem", async ({ page }, testInfo) => {
  await open(page);
  expect(await rowIds(page)).toEqual(AT_FIRST);
  for (const [id, text] of [
    ["cpu", /^CPU\s*37%$/],
    ["ram", /^RAM\s*63%$/],
    ["disk", /^Disk\s*70%$/],
    ["gpu:0", /^GPU 1\s*40%$/],
    ["gpu:1", /^GPU 2\s*60%$/],
  ] as const) {
    await expect(row(page, id)).toHaveText(text);
  }
  await expect(row(page, "ram")).toHaveAccessibleName("RAM: 63%, 80.0 GiB of 128 GiB");
  await settled(page);
  expect((await boxOf(panel(page))).width).toBe(288);
  const height = isMobile(testInfo) ? 44 : 28;
  for (const id of AT_FIRST) expect((await boxOf(row(page, id))).height).toBe(height);
  await expectNoOverflow(page);
  await picture(page, testInfo.project.name, "first");
});

test("every row fits, warns with an icon and can be read", async ({ page }, testInfo) => {
  await open(page, withEveryRow);
  expect(await rowIds(page)).toEqual(EVERY_ROW);
  await expect(row(page, "emulators")).toContainText("2, 1 unheld");
  await expect(row(page, "tmp")).toContainText("50%");
  await expect(row(page, "agents")).toContainText("3 running");
  await expect(row(page, "leases")).toContainText("4 held, 1 stale");
  await expect(row(page, "postgres")).toContainText("Accepting");
  await expect(row(page, "quota")).toContainText("1 of 3 exhausted");
  const icon = (id: string) => row(page, id).locator("svg").first().innerHTML();
  expect(await icon("leases")).toBe(await icon("quota"));
  expect(await icon("agents")).not.toBe(await icon("quota"));
  const cut = await panel(page).evaluate((element) =>
    [...element.querySelectorAll("[data-row] > span, h2")]
      .filter((part) => part.scrollWidth > part.clientWidth)
      .map((part) => part.textContent),
  );
  expect(cut).toEqual([]);
  await settled(page);
  expect(await lowContrast(panel(page))).toEqual([]);
  await picture(page, testInfo.project.name, "every-row");

  await button(page).click();
  await expect(menu(page)).toBeVisible();
  await page.waitForTimeout(250);
  expect(await lowContrast(menu(page))).toEqual([]);
  await picture(page, testInfo.project.name, "choose");
  await expectNoOverflow(page);
});

test.describe("the list of rows opens", () => {
  test("with its button, and keeps what was chosen over a reload", async ({ page }, testInfo) => {
    await open(page);
    if (isMobile(testInfo)) await button(page).tap();
    else await button(page).click();
    await expect(menu(page).getByRole("menuitemcheckbox")).toHaveCount(EVERY_ROW.length);
    await expect(choice(page, "CPU")).toBeChecked();
    await expect(choice(page, "/tmp")).not.toBeChecked();
    // It stays open for the next one.
    await choice(page, "/tmp").click();
    await choice(page, "CPU").click();
    await expect(choice(page, "/tmp")).toBeChecked();
    await expect(row(page, "tmp")).toContainText("50%");
    await expect(row(page, "cpu")).toHaveCount(0);
    await page.keyboard.press("Escape");
    await expect(menu(page)).toHaveCount(0);
    await expect(button(page)).toBeFocused();
    await page.reload();
    await expect(row(page, "tmp")).toContainText("50%");
    expect(await rowIds(page)).toEqual(["ram", "disk", "gpu:0", "gpu:1", "tmp"]);
  });

  test("with a right click, at the pointer", async ({ page }, testInfo) => {
    test.skip(isMobile(testInfo));
    await open(page);
    const at = await boxOf(row(page, "ram"));
    await row(page, "ram").click({ button: "right", position: { x: 20, y: 10 } });
    await expect(menu(page)).toBeVisible();
    await expect(page).toHaveURL(PAGE);
    const box = await boxOf(menu(page));
    expect(Math.abs(box.x - (at.x + 20))).toBeLessThan(12);
    expect(Math.abs(box.y - (at.y + 10))).toBeLessThan(12);
    await choice(page, "Agents").click();
    await expect(row(page, "agents")).toContainText("3 running");
    // A right click in the list is not one on the panel.
    await settledBox(menu(page));
    const before = await boxOf(menu(page));
    await choice(page, "Postgres").click({ button: "right" });
    await page.waitForTimeout(300);
    expect(await boxOf(menu(page))).toEqual(before);
    // A click next to it closes it.
    await page.mouse.click(20, 500);
    await expect(menu(page)).toHaveCount(0);
  });

  test("and who goes on in a text field keeps the focus there", async ({ page }, testInfo) => {
    await open(page);
    const field = page.getByRole("textbox", { name: "Message" });
    for (const way of ["key", "button"]) {
      if (way === "key") {
        await row(page, "ram").focus();
        await page.keyboard.press("Shift+F10");
      } else await button(page).click();
      await expect(menu(page)).toBeVisible();
      if (isMobile(testInfo)) await field.tap();
      else await field.click();
      await expect(menu(page)).toHaveCount(0);
      await page.waitForTimeout(200);
      await expect(field).toBeFocused();
    }
    await page.keyboard.type("Hello");
    await expect(field).toHaveValue("Hello");
  });

  test("with a long press, which is no tap on the row", async ({ page, context }, testInfo) => {
    test.skip(!isMobile(testInfo));
    await open(page);
    await settled(page);
    const { x, y } = await boxOf(row(page, "ram"));
    const touch = await context.newCDPSession(page);
    const point = { x: x + 60, y: y + 20 };
    await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [point] });
    await expect(menu(page)).toBeVisible();
    await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    await page.waitForTimeout(300);
    await expect(menu(page)).toBeVisible();
    await expect(page).toHaveURL(PAGE);
    await choice(page, "Leases").tap();
    await expect(row(page, "leases")).toContainText("4 held, 1 stale");

    // A finger that rests in the list does not move the list.
    await settledBox(menu(page));
    const before = await boxOf(menu(page));
    const item = await boxOf(choice(page, "RAM"));
    const inList = { x: item.x + 60, y: item.y + 20 };
    await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [inList] });
    await page.waitForTimeout(800);
    expect(await boxOf(menu(page))).toEqual(before);
    await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  });

  test("with a long press, and Enter opens a row right after it", async ({ page, context }, testInfo) => {
    test.skip(!isMobile(testInfo));
    await open(page);
    await settled(page);
    const { x, y } = await boxOf(row(page, "ram"));
    const touch = await context.newCDPSession(page);
    await touch.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x: x + 60, y: y + 20 }] });
    await expect(menu(page)).toBeVisible();
    await touch.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
    await page.keyboard.press("Escape");
    await expect(menu(page)).toHaveCount(0);
    await row(page, "disk").focus();
    await page.keyboard.press("Enter");
    await expect(page).toHaveURL("/world?tab=host#world-disk");
  });

  for (const key of ["Shift+F10", "ContextMenu"]) {
    test(`with ${key}, and everything else works with the keyboard, too`, async ({ page }) => {
      await open(page);
      await row(page, "disk").focus();
      await page.keyboard.press(key);
      await expect(menu(page)).toBeVisible();
      await page.keyboard.press("End");
      await expect(choice(page, "AI quota")).toBeFocused();
      await page.keyboard.press("Space");
      await expect(row(page, "quota")).toContainText("1 of 3 exhausted");
      await page.keyboard.press("Escape");
      await expect(menu(page)).toHaveCount(0);
      // Back to where it was asked for.
      await expect(row(page, "disk")).toBeFocused();
      await page.keyboard.press("Enter");
      await expect(page).toHaveURL("/world?tab=host#world-disk");
    });
  }
});

test("without any row it says how to get one", async ({ page }) => {
  await remember(page, { rows: Object.fromEntries(AT_FIRST.map((id) => [id, false])) });
  await page.goto(PAGE);
  await expect(panel(page)).toContainText("No row is chosen.");
  await panel(page).getByText("Choose rows", { exact: true }).click();
  await choice(page, "RAM").click();
  await expect(row(page, "ram")).toContainText("63%");
});

test("a full storage only costs the memory", async ({ page }) => {
  await page.addInitScript(() => {
    Storage.prototype.setItem = () => {
      throw new DOMException("Full", "QuotaExceededError");
    };
  });
  await page.goto(PAGE);
  await page.getByRole("button", { name: "World panel", exact: true }).click();
  await expect(row(page, "gpu:1")).toContainText("60%");
  await button(page).click();
  await choice(page, "Agents").click();
  await choice(page, "Postgres").click();
  await expect(row(page, "agents")).toContainText("3 running");
  await expect(row(page, "postgres")).toContainText("Accepting");
});

test("two tabs show the same", async ({ page, context }) => {
  await open(page);
  const other = await context.newPage();
  await other.goto(PAGE);
  await expect(row(other, "cpu")).toContainText("37%");
  await button(page).click();
  await choice(page, "Postgres").click();
  await expect(row(other, "postgres")).toContainText("Accepting");
  await expect(menu(page)).toBeVisible();
  await panel(other).getByRole("button", { name: "Close the world panel" }).click();
  await expect(panel(other)).toBeHidden();
  await expect(panel(page)).toBeHidden();
  // Its list goes with it, and does not come back with it.
  await expect(menu(page)).toHaveCount(0);
  await page.getByRole("button", { name: "World panel", exact: true }).click();
  await expect(panel(page)).toBeVisible();
  await expect(menu(page)).toHaveCount(0);
  await other.close();
});

test("two tabs that know different GPUs leave each other alone", async ({ page, context, request }) => {
  const host = (await (await request.get("/api/system")).json()) as SystemSnapshot;
  // A hidden tab keeps its last reading, and that one can be without a GPU that was slow to answer.
  const other = await context.newPage();
  const body = `event: snapshot\ndata: ${JSON.stringify({ ...host, gpus: host.gpus.slice(0, 1) })}\n\n`;
  let connections = 0;
  await other.route("**/api/system/stream", async (route) => {
    connections += 1;
    if (connections === 1) await route.fulfill({ contentType: "text/event-stream", body });
  });
  await context.addInitScript(() => {
    const write = Storage.prototype.setItem;
    Object.assign(window, { writes: 0 });
    Storage.prototype.setItem = function (key, value) {
      if (key === "kaiba:world-panel") (window as unknown as { writes: number }).writes += 1;
      write.call(this, key, value);
    };
  });
  await open(page);
  await other.goto(PAGE);
  await expect(row(other, "gpu:0")).toContainText("40%");
  await button(page).click();
  await choice(page, "Agents").click();
  await expect(row(other, "agents")).toContainText("3 running");
  // Neither answers the other, which would go on forever.
  const writes = () => page.evaluate(() => (window as unknown as { writes: number }).writes);
  await page.waitForTimeout(300);
  const before = await writes();
  await page.waitForTimeout(500);
  expect(await writes()).toBe(before);
  await other.close();
});

test("opens and closes, also in the middle of it, and the page stays still", async ({ page }) => {
  await page.goto(PAGE);
  const toggle = page.getByRole("button", { name: "World panel", exact: true });
  await expect(panel(page)).toBeHidden();
  await expect(page.locator("[data-row]").first()).toBeHidden();
  const text = page.getByText("The page below the panel");
  const before = await boxOf(text);
  for (let index = 0; index < 5; index += 1) await toggle.click();
  await expect(toggle).toHaveAttribute("aria-pressed", "true");
  await expect(panel(page)).toBeVisible();
  await expect(row(page, "cpu")).toContainText("37%");
  expect(await boxOf(text)).toEqual(before);
  await page.reload();
  await expect(panel(page)).toBeVisible();
  await panel(page).getByRole("button", { name: "Close the world panel" }).click();
  await expect(panel(page)).toBeHidden();
  // What is hidden gets no focus.
  await page.keyboard.press("Tab");
  expect(await page.evaluate(() => document.activeElement?.closest("[data-world-panel]"))).toBeNull();
});

test("nothing moves when the first data arrives, nor when a number grows", async ({ page, request }) => {
  const world = (await (await request.get("/api/world")).json()) as WorldSnapshot;
  const host = (await (await request.get("/api/system")).json()) as SystemSnapshot;
  const answer = Promise.withResolvers<void>();
  const full = {
    ...host,
    cpu: { ...host.cpu, usagePercent: 100 },
    gpus: host.gpus.map((gpu) => ({ ...gpu, utilizationPercent: 3 })),
  };
  const event = (name: string, data: object) => `event: ${name}\ndata: ${JSON.stringify(data)}\n\n`;
  // The first reading, then another one. The stream ends after it, so this only looks at the places.
  await page.route("**/api/system/stream", async (route) => {
    await answer.promise;
    await route.fulfill({ contentType: "text/event-stream", body: event("snapshot", full) });
  });
  await page.route("**/api/stream", async (route) => {
    await answer.promise;
    await route.fulfill({ contentType: "text/event-stream", body: event("world", world) });
  });
  await remember(page, { ...withEveryRow, gpus: host.gpus.map(({ name }) => name) });
  await page.goto(PAGE);
  await expect(row(page, "cpu")).toHaveAccessibleName("CPU: loading");
  const empty = await settled(page);
  expect(empty).toHaveLength(EVERY_ROW.length + 1);
  answer.resolve();
  await expect(row(page, "cpu")).toContainText("100%");
  await expect(row(page, "quota")).toContainText("1 of 3 exhausted");
  expect(await settled(page)).toEqual(empty);
});

test("on the first visit ever, only the rows of more GPUs are new, at the end", async ({ page }) => {
  const answer = Promise.withResolvers<void>();
  await page.route("**/api/system/stream", async (route) => {
    await answer.promise;
    await route.continue();
  });
  await remember(page, {});
  await page.goto(PAGE);
  const [, ...rows] = await settled(page);
  expect(rows).toHaveLength(4);
  answer.resolve();
  await expect(row(page, "gpu:1")).toBeVisible();
  const [, ...after] = await settled(page);
  expect(after.slice(0, 4)).toEqual(rows);
});

test("uses the connections of the page, and opens none", async ({ page }) => {
  const paths: string[] = [];
  page.on("request", (request) => {
    const { pathname } = new URL(request.url());
    if (pathname.startsWith("/api/")) paths.push(pathname);
  });
  await open(page, withEveryRow);
  await expect(row(page, "quota")).toContainText("exhausted");
  // The list of epics belongs to the page, which asks again once its stream is open.
  const own = paths.filter((path) => path !== "/api/epics");
  expect(own.sort()).toEqual(["/api/stream", "/api/system/stream"]);
});

test("a row leads to its part of the World page", async ({ page }) => {
  await open(page, withEveryRow);
  for (const [id, part, query] of [
    ["ram", "world-ram", "?tab=host"],
    ["gpu-memory:1", "world-gpu-memory", ""],
    ["quota", "world-quota", "?tab=models"],
    ["postgres", "world-postgres", ""],
  ] as const) {
    await row(page, id).click();
    await expect(page).toHaveURL(`/world${query}#${part}`);
    const target = page.locator(`#${part}`);
    await expect(target).toBeFocused();
    await expect(target).toBeInViewport();
    await page.goBack();
    await expect(row(page, id)).toBeVisible();
  }
});

test("a host without a GPU has no row for one", async ({ page, request }) => {
  const host = (await (await request.get("/api/system")).json()) as SystemSnapshot;
  const body = `event: snapshot\ndata: ${JSON.stringify({ ...host, gpus: [] })}\n\n`;
  await page.route("**/api/system/stream", (route) => route.fulfill({ contentType: "text/event-stream", body }));
  await open(page);
  expect(await rowIds(page)).toEqual(["cpu", "ram", "disk"]);
  await button(page).click();
  await expect(menu(page).getByRole("menuitemcheckbox", { name: /GPU/ })).toHaveCount(0);
});

test("a full disk and a hot CPU are more than a color", async ({ page, request }, testInfo) => {
  const host = (await (await request.get("/api/system")).json()) as SystemSnapshot;
  const change = {
    cpu: { ...host.cpu, usagePercent: 80 },
    disks: host.disks.map((disk) => ({ ...disk, usedBytes: disk.totalBytes * 0.95 })),
  };
  const body = `event: snapshot\ndata: ${JSON.stringify({ ...host, ...change })}\n\n`;
  let connections = 0;
  await page.route("**/api/system/stream", async (route) => {
    connections += 1;
    // The server answers the next attempts as it is, so only this reading counts as from now.
    if (connections === 1) await route.fulfill({ contentType: "text/event-stream", body });
  });
  await remember(page, {});
  await page.goto(PAGE);
  await expect(row(page, "cpu")).toHaveAttribute("data-level", "warning");
  await expect(row(page, "disk")).toHaveAttribute("data-level", "critical");
  await expect(row(page, "cpu")).toHaveAccessibleName(/^CPU: 80%, 61°C, High/);
  await expect(row(page, "disk")).toHaveAccessibleName(/^Disk: 95%, .*Critical/);
  await picture(page, testInfo.project.name, "warnings");
});

test.describe("without the server", () => {
  test.use({ allowedProblems: [/Failed to load resource/] });

  test("old data says from when it is, and nothing moves", async ({ page }, testInfo) => {
    let down = false;
    for (const path of ["**/api/stream", "**/api/system/stream"]) {
      await page.route(path, async (route) => {
        if (down) return route.fulfill({ status: 502 });
        const response = path.includes("system")
          ? `event: snapshot\ndata: ${await (await page.request.get("/api/system")).text()}\n\n`
          : `event: world\ndata: ${await (await page.request.get("/api/world")).text()}\n\n`;
        down = path.includes("system") ? true : down;
        return route.fulfill({ contentType: "text/event-stream", body: response });
      });
    }
    await remember(page, { ...withEveryRow, gpus: ["A", "B"] });
    await page.goto(PAGE);
    const before = await settled(page);
    await expect(panel(page).locator("[data-old]").first()).toContainText(/^As of \d\d:\d\d:\d\d$/);
    for (const id of ["cpu", "gpu:1"]) {
      await expect(row(page, id)).toHaveAttribute("data-old", "");
      await expect(row(page, id)).toHaveAccessibleName(/, old reading$/);
    }
    expect(await settled(page)).toEqual(before);
    expect(await lowContrast(panel(page))).toEqual([]);
    await picture(page, testInfo.project.name, "old");
  });

  test("a host that cannot be read is unknown, not zero", async ({ page }) => {
    await page.route("**/api/{stream,system/stream}", (route) => route.fulfill({ status: 502 }));
    await remember(page, {});
    await page.goto(PAGE);
    await expect(row(page, "cpu")).toContainText("Unknown");
    expect(await rowIds(page)).toEqual(["cpu", "ram", "disk"]);
    await expect(panel(page)).not.toContainText("%");
    // The World page has no card for it then, but it says why.
    await row(page, "cpu").click();
    await expect(page.locator("#world-host")).toBeFocused();
    await expect(page.getByText("Host readings are unavailable")).toBeInViewport();
  });
});

test("fits a small phone", async ({ page }, testInfo) => {
  test.skip(!isMobile(testInfo));
  await page.setViewportSize({ width: 320, height: 640 });
  await open(page, withEveryRow);
  await expectNoOverflow(page);
  const box = await boxOf(panel(page));
  expect(box.x).toBeGreaterThanOrEqual(0);
  await button(page).tap();
  await expect(menu(page)).toBeVisible();
  await page.waitForTimeout(250);
  const list = await boxOf(menu(page));
  expect(list.x).toBeGreaterThanOrEqual(0);
  expect(list.x + list.width).toBeLessThanOrEqual(320);
  expect(list.y + list.height).toBeLessThanOrEqual(640);
  for (const item of await menu(page).getByRole("menuitemcheckbox").all()) {
    expect((await boxOf(item)).height).toBeGreaterThanOrEqual(44);
  }
  for (const each of await panel(page).getByRole("button").all()) {
    expect((await boxOf(each)).height).toBeGreaterThanOrEqual(44);
  }
});

test("with reduced motion nothing of it moves", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "reduce" });
  await open(page);
  const longest = await panel(page).evaluate((element) => {
    const seconds = [element, ...element.querySelectorAll("*")].flatMap((part) => {
      const { transitionDuration, animationName, animationDuration } = getComputedStyle(part);
      return [transitionDuration, ...(animationName === "none" ? [] : [animationDuration])].flatMap((list) =>
        list.split(",").map(Number.parseFloat),
      );
    });
    return Math.max(...seconds);
  });
  // The kit sets a time so short that no frame is between its start and its end.
  expect(longest).toBeLessThan(0.001);
});
