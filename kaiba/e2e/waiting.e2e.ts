import type { Page } from "@playwright/test";
import type { WorldSnapshot, WorldWait } from "../src/shared/contracts.ts";
import {
  aGpu,
  aLease,
  emulator,
  gateWait,
  GIB,
  graphicsCard,
  heldLease,
  minutesAgo,
  NOW,
  workload,
} from "../tests/client/gate.ts";
import { serveLive } from "./live.ts";
import { expectNoOverflow, isMobile, muteStream, patchJson, shot } from "./pages.ts";
import { expect, test } from "./problems.ts";

const EPIC = "example-app-42";
const ours = (owner: string) => ({ owner, epic_id: EPIC });
const waiting = (page: Page) => page.getByRole("region", { name: "Waiting", exact: true });
const row = (page: Page, id: string) => waiting(page).locator(`[data-wait="${id}"]`);
const circle = (page: Page) => waiting(page).locator("[data-circle]");

/** child:43 > emulator > child:44 > release lock > coordinator, and example-batch for the emulator, too. */
const CHAIN: Partial<WorldSnapshot> = {
  waits: [
    gateWait("first", emulator(), [], {
      ...ours("child:43"),
      blocked_by: [ours("child:44"), { owner: "example-mobile", epic_id: null }],
      since: minutesAgo(12),
    }),
    gateWait("second", aLease(), [], {
      ...ours("child:44"),
      blocked_by: [ours("coordinator")],
      since: minutesAgo(4),
    }),
    gateWait("third", emulator(), [], {
      ...ours("example-batch"),
      epic_id: null,
      blocked_by: [ours("child:44"), { owner: "example-mobile", epic_id: null }],
      since: minutesAgo(1),
    }),
  ],
  leases: [
    heldLease("child:44", { ...ours("child:44"), class: "emulators", scope: null, device: "emulator-5554" }),
    heldLease("example-mobile", { class: "emulators", scope: null, slot: 1, device: "emulator-5556" }),
    heldLease("coordinator", ours("coordinator")),
  ],
  capacity: [
    { class: "emulators", used: 2, total: 2 },
    { class: "repo-release:example/app", used: 1, total: 1 },
  ],
};

const chat = aGpu("example-chat", { type: "change" });
const CIRCLE_WAITS: [WorldWait, WorldWait] = [
  gateWait("coordinator", chat, [], {
    ...ours("coordinator"),
    blocked_by: [ours("child:44")],
    since: minutesAgo(5),
  }),
  gateWait("child", aLease(), [], {
    ...ours("child:44"),
    blocked_by: [ours("coordinator")],
    since: minutesAgo(3),
    deadlock: {
      cycle: [
        { ...ours("child:44"), resource: aLease() },
        { ...ours("coordinator"), resource: chat },
      ],
      release: [aGpu("example-chat")],
    },
  }),
];
const CIRCLE: Partial<WorldSnapshot> = {
  waits: [
    gateWait("behind", aLease(), [], {
      ...ours("child:45"),
      blocked_by: [ours("coordinator")],
      since: minutesAgo(35),
    }),
    ...CIRCLE_WAITS,
  ],
  leases: [heldLease("coordinator", ours("coordinator"))],
  gpus: [
    graphicsCard([
      { ...workload("example-chat"), uses: [{ ...ours("child:44"), changed: null }] },
    ]),
  ],
};

async function open(page: Page, change: Partial<WorldSnapshot>) {
  await muteStream(page);
  await patchJson<WorldSnapshot>(page, "/api/world", (body) => ({ ...body, ...change }));
  await page.goto("/world");
  await expect(waiting(page)).toBeVisible();
}

/** Parts of the waiting card whose text does not fit. */
const cut = (page: Page) =>
  waiting(page).evaluate((card) =>
    [card, ...card.querySelectorAll("div, li, p, span, dd")]
      .filter((part) => getComputedStyle(part).display !== "inline")
      .filter((part) => !part.classList.contains("sr-only"))
      .filter((part) => part.scrollWidth > part.clientWidth + 2)
      .map((part) => part.textContent),
  );

test("without a wait the card is one quiet line", async ({ page }, testInfo) => {
  await open(page, { waits: [] });
  await expect(waiting(page)).toContainText("Nobody waits for anything.");
  const box = await waiting(page).boundingBox();
  expect(box?.height).toBeLessThan(60);
  await expect(page.locator("[data-waiting]")).toHaveCount(0);
  await shot(page, testInfo, "waiting-quiet");
});

test("a chain reads from the agent to what the holder waits for", async ({ page }, testInfo) => {
  await open(page, CHAIN);
  await expect(waiting(page)).toContainText("3 waiting");
  const rows = waiting(page).locator("[data-wait]");
  expect(await rows.evaluateAll((all) => all.map((one) => one.getAttribute("data-wait")))).toEqual([
    "first",
    "second",
    "third",
  ]);
  await expect(row(page, "first")).toHaveText(
    /child:43.*wants.*Android emulator.*held by.*example-mobile.*child:44.*wants.*Release lock.*example\/app.*held by.*coordinator/s,
  );
  await expect(
    row(page, "first").getByRole("group", {
      name: "child:43 (example-app-42) has been waiting for an Android emulator for 12m, held by example-mobile and child:44 (example-app-42). child:44 (example-app-42) waits for the release lock of example/app, held by coordinator (example-app-42). Place 1 of 2 in line.",
    }),
  ).toBeVisible();
  await expect(row(page, "first")).toContainText("1 of 2 in line");
  await expect(row(page, "second")).not.toContainText("in line");
  await expect(row(page, "third")).toContainText("2 of 2 in line");
  // What child:44 waits for is in the first row.
  await expect(row(page, "third")).toContainText("waits too");
  await expect(row(page, "third")).not.toContainText("Release lock");

  const time = row(page, "first").locator("time");
  await expect(time).toHaveText(/^12m \d\ds$/);
  const before = (await time.textContent()) ?? "";
  await expect(time).not.toHaveText(before);

  await test.step("what they hold says how many wait", async () => {
    const count = (selector: string) => page.locator(`${selector} [data-waiting]`);
    await expect(count('[data-lease="emulators"]')).toHaveText(["2 waiting", "2 waiting"]);
    await expect(count('[data-lease="repo-release"]')).toHaveText("1 waiting");
    // None is free, so the leases say it.
    await expect(count('[data-capacity="emulators"]')).toHaveCount(0);
  });
  await expectNoOverflow(page);
  expect(await cut(page)).toEqual([]);
  await shot(page, testInfo, "waiting-chain");

  await row(page, "first").getByRole("link", { name: EPIC }).first().click();
  await expect(page).toHaveURL(`/epics/${EPIC}/canvas`);
});

test("something free with a wait says so", async ({ page }) => {
  await open(page, {
    leases: [],
    capacity: [{ class: "emulators", used: 1, total: 2 }],
    waits: [
      gateWait("phone", emulator(), [], { since: minutesAgo(3) }),
      gateWait("lock", aLease({ class: "repo-migration" }), []),
      gateWait("room", aGpu("example-render", { need_bytes: 12 * GIB }), [], { reason: "no-room" }),
    ],
  });
  await expect(row(page, "phone")).toContainText("Free now, the agent will ask again");
  await expect(row(page, "room")).toContainText("No agent is in the way, but there may be too little room");
  await expect(page.locator('[data-capacity="emulators"] [data-waiting]')).toHaveText("1 waiting");
  await expect(page.locator('[data-capacity="repo-migration"] [data-waiting]')).toHaveText("1 waiting");
});

test("a circle is above the rows, closes, and says who has to release what", async ({
  page,
}, testInfo) => {
  await open(page, CIRCLE);
  await expect(waiting(page)).toContainText("3 waiting, 1 circle");
  await expect(circle(page)).toHaveCount(1);
  await expect(circle(page)).toContainText("child:44 (example-app-42) has to release example-chat.");
  await expect(page.getByRole("group", { name: /^These agents wait for each other: child:44/ })).toBeVisible();
  const agents = circle(page).getByRole("listitem");
  await expect(agents).toHaveCount(2);
  await expect(agents.nth(0)).toHaveText(
    /child:44.*holds.*example-chat.*Release this.*wants.*Release lock.*example\/app/s,
  );
  await expect(agents.nth(1)).toHaveText(
    /coordinator.*holds.*the release lock of example\/app.*wants.*example-chat.*to change it/s,
  );
  // Its waits are not told twice, and who waits behind it is a long wait.
  await expect(waiting(page).locator("[data-wait]")).toHaveCount(1);
  await expect(row(page, "behind")).toContainText("in the circle above");
  await expect(row(page, "behind")).toContainText("Long wait");
  await expect(page.locator('[data-workload="example-chat"] [data-waiting]')).toHaveText("1 waiting");

  await test.step("the line leads from the last agent back to the first", async () => {
    const boxOf = async (at: number | "line") => {
      const locator = at === "line" ? circle(page).locator(".circle-back") : agents.nth(at);
      const box = await locator.boundingBox();
      if (!box) throw new Error("not visible");
      return box;
    };
    const [first, last, line] = [await boxOf(0), await boxOf(1), await boxOf("line")];
    const isBetween = (value: number, from: number, size: number) =>
      value >= from && value <= from + size;
    // The card is a column, so one agent is below the other on every screen.
    expect(last.y).toBeGreaterThanOrEqual(first.y + first.height);
    expect(isBetween(line.y, first.y, first.height)).toBe(true);
    expect(isBetween(line.y + line.height, last.y, last.height)).toBe(true);
    expect(line.x).toBeGreaterThanOrEqual(first.x + first.width);
  });
  await expectNoOverflow(page);
  expect(await cut(page)).toEqual([]);
  await shot(page, testInfo, "waiting-circle");

  await page.emulateMedia({ reducedMotion: "reduce" });
  await expect(circle(page).locator(".circle-back")).toHaveCSS("animation-name", "none");
  await expect(circle(page)).toHaveCSS("animation-name", "none");
});

test("a circle goes away with the next snapshot, and the rows stay", async ({ page }) => {
  const live = await serveLive(page, 36);
  await patchJson<WorldSnapshot>(page, "/api/world", (body) => ({ ...body, ...CIRCLE }));
  const base = (await (await page.request.get("/api/world")).json()) as WorldSnapshot;
  const after = (seconds: number, change: Partial<WorldSnapshot>) =>
    live.world({ ...base, ...CIRCLE, ts: new Date(NOW + seconds * 1_000).toISOString(), ...change });
  await page.goto("/world");
  await expect(circle(page)).toHaveCount(1);
  const link = row(page, "behind").getByRole("link").first();
  await link.focus();

  const [coordinator, child] = CIRCLE_WAITS;
  const behind = CIRCLE.waits?.[0] as WorldWait;
  await after(5, { waits: [behind, { ...coordinator, blocked_by: [] }, { ...child, deadlock: null }] });
  await expect(circle(page)).toHaveCount(0);
  await expect(waiting(page).locator("[data-wait]")).toHaveCount(3);
  await expect(row(page, "coordinator")).toContainText("Free now");
  await expect(row(page, "child")).toContainText("coordinator");
  await expect(link).toBeFocused();

  await after(10, { waits: [] });
  await expect(waiting(page)).toContainText("Nobody waits for anything.");
});

test("long names fit on a small phone", async ({ page }, testInfo) => {
  test.skip(!isMobile(testInfo));
  await page.setViewportSize({ width: 360, height: 780 });
  const long = (name: string) => `${name}-with-a-very-long-owner-identifier-1234567890-1234567890`;
  const model = "example-extremely-long-quantized-model-name-that-has-no-spaces-at-all";
  const [a, b, c] = [long("first"), long("second"), long("third")];
  const use = aGpu(model);
  const lock = aLease({ scope: "example-organisation-with-a-long-name/example-repository" });
  await open(page, {
    leases: [heldLease(b, { scope: lock.scope })],
    gpus: [graphicsCard([workload(model, [a])])],
    waits: [
      gateWait("row", use, [a, c], { ...ours(long("waits")), since: minutesAgo(3_000) }),
      gateWait("next", aLease({ class: "repo-migration" }), ["x"], { owner: c }),
      gateWait("b", { ...use, type: "change" }, [a], { owner: b }),
      gateWait("a", lock, [b], {
        owner: a,
        deadlock: {
          cycle: [
            { owner: a, epic_id: null, resource: lock },
            { owner: b, epic_id: null, resource: { ...use, type: "change" } },
          ],
          release: [use],
        },
      }),
    ],
  });
  await expect(circle(page)).toHaveCount(1);
  await expect(waiting(page).locator("[data-wait]")).toHaveCount(2);
  await expectNoOverflow(page);
  expect(await cut(page)).toEqual([]);
  await shot(page, testInfo, "waiting-long");
});

test("a circle and a long wait are alerts that lead to the world, and stay dismissed", async ({
  page,
}, testInfo) => {
  const live = await serveLive(page, 36);
  await patchJson<WorldSnapshot>(page, "/api/world", (body) => ({ ...body, ...CIRCLE, quota: [] }));
  const base = (await (await page.request.get("/api/world")).json()) as WorldSnapshot;
  const after = (seconds: number, change: Partial<WorldSnapshot> = {}) => {
    const ts = new Date(NOW + seconds * 1_000).toISOString();
    return live.world({ ...base, ...CIRCLE, quota: [], ts, ...change });
  };
  await page.goto(`/epics/${EPIC}/canvas`);
  const button = page.getByRole("button", { name: /^(Alerts:|No alerts)/ });
  await expect(button).toHaveAccessibleName("Alerts: 2, highest critical");
  await button.click();
  const drawer = page.getByRole("complementary", { name: "Alerts" });
  const stuck = drawer.locator('[data-alert="host:deadlock:child"]');
  const starved = drawer.locator('[data-alert="host:starved:behind"]');
  await expect(stuck).toContainText("child:44 (example-app-42) has to release example-chat");
  await expect(stuck).toContainText(/Agents wait for each other for 3m/);
  await expect(starved).toContainText("has been waiting a while for the release lock of example/app");
  await shot(page, testInfo, "waiting-alerts");

  await stuck.getByRole("button", { name: /^Dismiss/ }).click();
  await expect(stuck).toHaveCount(0);
  await after(60);
  await expect(starved).toContainText("Waits for 36m");
  await expect(stuck).toHaveCount(0);
  await expect(page.getByTestId("alert-news")).toHaveText("");

  await starved.getByRole("link", { name: "Show who waits" }).click();
  await expect(page).toHaveURL("/world");
  await expect(circle(page)).toBeVisible();
});

test("the header mentions a circle next to the readings of the host", async ({ page }, testInfo) => {
  test.skip(isMobile(testInfo));
  const live = await serveLive(page, 36);
  const base = (await (await page.request.get("/api/world")).json()) as WorldSnapshot;
  await page.goto("/epics");
  const strip = page.getByRole("banner").getByRole("link", { name: /^World, with the resources/ });
  await expect(strip).toContainText("GPU");
  await expect(strip).toHaveAttribute("href", "/world?tab=host");
  await live.world({ ...base, ...CIRCLE });
  await expect(strip).toHaveAccessibleName(/Agents wait for each other$/);
  await live.world({ ...base, ts: new Date(NOW + 5_000).toISOString(), waits: [] });
  await expect(strip).not.toHaveAccessibleName(/Agents wait/);
  // With a circle it leads to where the circle is.
  await live.world({ ...base, ...CIRCLE, ts: new Date(NOW + 10_000).toISOString() });
  await expect(strip).toHaveAccessibleName(/Agents wait for each other$/);
  await strip.click();
  await expect(page).toHaveURL("/world");
  await expect(circle(page)).toBeVisible();
});
