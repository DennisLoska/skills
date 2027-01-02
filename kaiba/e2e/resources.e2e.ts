import type { Locator, Page } from "@playwright/test";
import type { SystemSnapshot } from "@pelen/kit/system";
import type { WorldSnapshot } from "../src/shared/contracts.ts";
import { expectNoOverflow, isDark, isMobile, muteStream, patchJson, shot } from "./pages.ts";
import { expect, test } from "./problems.ts";

const CARDS = ["Leases", "Capacity", "GPU VRAM", "Shared services", "Model quota", "Running agents"] as const;
/** What the World tab shows of them. The quota has a tab of its own. */
const WORLD_CARDS = CARDS.filter((name) => name !== "Model quota");
const card = (page: Page, name: (typeof CARDS)[number]) =>
  page.getByRole("region", { name, exact: true });
const host = (page: Page) => page.getByRole("region", { name: "Host" });
const strip = (page: Page) =>
  page.getByRole("banner").getByRole("link", { name: /^World, with the resources of the host/ });
const live = (page: Page) => page.getByRole("banner").getByText("Live", { exact: true });
const tab = (page: Page, name: string) =>
  page.getByRole("navigation").getByRole("link", { name, exact: true });

/** The width of the screen from which the header has room for the strip, on every page. */
const STRIP_FROM = 1280;

async function boxOf(locator: Locator) {
  const box = await locator.boundingBox();
  if (!box) throw new Error("The element is not visible");
  return box;
}

test("opens from its address and after a hard reload, with every reading", async ({
  page,
}, testInfo) => {
  await page.goto("/world?tab=host");
  for (const load of ["direct", "reload"]) {
    if (load === "reload") expect((await page.reload())?.status()).toBe(200);
    await expect(page).toHaveURL("/world?tab=host");
    await expect(page).toHaveTitle("World · Kaiba");
    await expect(page.getByRole("heading", { level: 1, name: "World" })).toBeVisible();
    await expect(tab(page, "World")).toHaveAttribute("aria-current", "page");
    await expect(tab(page, "Epics")).not.toHaveAttribute("aria-current");
    // Both GPUs, and the readings of the fixture.
    for (const text of ["37.0%", "Example dedicated GPU", "Example integrated GPU", "62.5%"]) {
      await expect(host(page).getByText(text).first()).toBeVisible();
    }
    await expect(host(page).getByRole("progressbar", { name: /Example/ })).toHaveCount(2);
    await expect(host(page).getByText("Storage")).toBeVisible();
  }
  await expect(page.locator("html")).toHaveCSS("color-scheme", isDark(testInfo) ? "dark" : "light");
  await expect(live(page)).toBeVisible();
  await expectNoOverflow(page);
  await shot(page, testInfo, "world");
});

test("shows every card of the world, and the quota on its tab", async ({ page }, testInfo) => {
  await page.goto("/world");
  for (const name of WORLD_CARDS) {
    await expect(card(page, name).getByRole("heading", { level: 2, name })).toBeVisible();
  }
  const leases = card(page, "Leases").locator("[data-lease]");
  await expect(leases).toHaveCount(4);
  // The stale one, and then the one that ends next.
  expect(
    await leases.evaluateAll((all) => all.map((row) => row.getAttribute("data-lease"))),
  ).toEqual(["emulators", "heavy-tmp-db", "repo-release", "emulators"]);
  await expect(card(page, "Leases")).toContainText("4 held, 1 stale");
  await expect(page.locator('[data-lease="emulators"]').first()).toContainText("Stale");
  await expect(page.locator('[data-lease="emulators"]').nth(1)).toContainText("emu-pool");
  await expect(page.locator('[data-capacity="emulators"]')).toContainText("2 / 3 leased, 1 free");
  await expect(page.locator('[data-lease="emulators"]').first()).toContainText("emulator-5556");
  await expect(page.locator('[data-lease="emulators"]').nth(1)).toContainText("emulator-5554");
  await expect(page.locator('[data-lease="heavy-tmp-db"]')).toContainText("2.0 GiB");
  // Temp databases go by the free space, so there is nothing to count.
  await expect(page.locator('[data-capacity="heavy-tmp-db"]')).toHaveCount(0);

  const observed = page.locator('[data-observed="emulators"]');
  await expect(observed.locator("[data-emulator]")).toHaveCount(2);
  const held = observed.locator('[data-emulator="example-avd"]');
  await expect(held).toContainText(/emulator-5554 · held by example-mobile/);
  await expect(held).toContainText(/up (9|1\d)m \d\ds/);
  await expect(held).not.toHaveAttribute("data-unleased");
  await expect(held).not.toContainText("Nobody holds it");
  const expired = observed.locator('[data-emulator="example-old-avd"]');
  await expect(expired).toHaveAttribute("data-unheld", "expired");
  await expect(expired).toHaveAttribute("data-unleased", "");
  await expect(expired).toContainText("up 9d 2h");
  await expect(expired).toContainText("Nobody holds it");
  await expect(expired).toContainText("Its lease expired while it kept running.");
  await expect(observed.locator("[data-unleased]")).toHaveCount(1);
  await expect(page.locator('[data-capacity="repo-migration"]')).toContainText("No repo holds it");

  // The GPU memory card shows the golden cards, workloads, claims, and changes.
  const dedicated = page.locator('[data-gpu="0000:01:00.0"]');
  await expect(dedicated).toContainText("Example Dedicated GPU");
  await expect(dedicated).toContainText("22.0 GiB of 32 GiB");
  await expect(dedicated).toContainText("8.0 GiB reserved");
  await expect(dedicated.getByRole("progressbar", { name: "Used VRAM of Example Dedicated GPU" })).toBeVisible();
  await expect(dedicated.locator('[data-workload="example-render"]')).toContainText("child:43 (example-app-42)");
  await expect(dedicated.locator('[data-workload="example-voice"] [data-changed="shrunk"]')).toContainText("Changed: shrunk");
  await expect(dedicated.locator('[data-workload="example-train"]')).toContainText("8.0 GiB reserved");

  const integrated = page.locator('[data-gpu="0000:02:00.0"]');
  await expect(integrated).toContainText("Example Integrated GPU");
  await expect(integrated.locator('[data-workload="Example-Chat-35B"] [data-change="pending"]')).toContainText(
    "Change requested by coordinator (example-app-42): other settings",
  );
  await expect(integrated.locator('[data-workload="example-browser"]')).toContainText("Loaded and idle");
  await expect(card(page, "GPU VRAM").locator("[data-unclaimed]")).toHaveCount(0);
  await expect(integrated.locator('[data-workload="example-music"] [data-changed="gone"]')).toContainText("Changed: gone");

  await expect(page.locator('[data-gpu="0000:03:00.0"]')).toContainText("GPU 0000:03:00.0");
  await expect(card(page, "Shared services").getByTestId("tmp")).toContainText("50% used, 32.0 GiB of 64 GiB");
  // It can be another directory than /tmp, and the snapshot does not say which.
  await expect(card(page, "Shared services").getByTestId("tmp")).toContainText("Temp space");
  await expect(card(page, "Shared services").getByTestId("tmp")).not.toContainText("/tmp");
  await expect(card(page, "Shared services").getByTestId("tmp")).toContainText("2.0 GiB reserved");
  await expect(card(page, "Shared services").getByRole("progressbar", { name: "Used temp space" })).toHaveAttribute(
    "aria-valuetext",
    "50% used, 2.0 GiB reserved",
  );
  await expect(card(page, "Shared services").getByTestId("postgres")).toContainText("Accepting");
  await expect(page.locator('[data-agent="claudeAgent"]')).toContainText("Claude Code: 2 running");
  await expect(page.locator('[data-agent="codex"]')).toContainText("Codex: none running");
  await expect(page.locator('[data-agent="opencode"]')).toContainText("OpenCode: unknown");
  await expect(card(page, "Running agents")).toContainText("3 running");
  await expect(card(page, "Running agents")).toContainText("The total leaves out OpenCode.");
  await expectNoOverflow(page);
  await shot(page, testInfo, "world-cards");

  await page.getByRole("tab", { name: /^Models/ }).click();
  await expect(card(page, "Model quota").getByRole("heading", { level: 2, name: "Model quota" })).toBeVisible();
  await expect(page.locator('[data-quota="example-large"]')).toContainText(/Exhausted.*Back in 4h/s);
  await expect(page.locator('[data-quota="example-large"]')).toContainText("Usage not reported");
  await expect(page.locator('[data-quota="example-small"]')).toContainText("Recovered");
  const steady = page.locator('[data-quota="example-steady"]');
  await expect(steady).toContainText(/Available.*5h limit: 42% used.*7d limit: 64% used/s);
  await expect(steady).not.toContainText("Back");
  await expect(steady.getByRole("progressbar")).toHaveCount(2);
  await expect(steady.getByRole("progressbar", { name: "5h limit of example-steady" })).toHaveAttribute(
    "aria-valuenow",
    "42",
  );
  await expectNoOverflow(page);
});

test("a lease counts down on the clock of the server", async ({ page }) => {
  await page.goto("/world");
  const left = page.locator('[data-lease="heavy-tmp-db"] time');
  // The fixture is from January, so the clock of this browser would call every lease stale.
  await expect(left).toHaveText(/^(17m 00s|16m \d\ds)$/);
  const first = await left.textContent();
  await expect(left).not.toHaveText(first ?? "");
  await expect(page.locator("[data-lease][data-stale]")).toHaveCount(1);
});

test("a lease keeps its time while another view is open", async ({ page }) => {
  await page.clock.install();
  await page.goto("/world");
  const lease = page.locator('[data-lease="heavy-tmp-db"]');
  await expect(lease.locator("time")).toHaveText(/^(17m 00s|16m \d\ds)$/);
  await tab(page, "Kaiba").click();
  await expect(page.locator('[data-node="issue:43"]')).toBeVisible();
  await page.clock.fastForward("20:00");
  await page.goBack();
  // The server only ever sends its first snapshot again, which is 20 minutes old by now.
  await expect(lease).toContainText("Stale");
});

test("the link of a lease leads to its epic", async ({ page }) => {
  await page.goto("/world");
  await page.locator('[data-lease="repo-release"]').getByRole("link").click();
  await expect(page).toHaveURL("/epics/example-app-42/canvas");
});

test("an unavailable reading says so, and is never a zero", async ({ page }, testInfo) => {
  await muteStream(page);
  await patchJson<WorldSnapshot>(page, "/api/world", (body) => ({
    ...body,
    leases: [],
    capacity: [],
    gpus: null,
    tmp: null,
    postgres: "unknown",
    quota: [],
    observed: [{ class: "emulators", devices: null }],
    agents: body.agents.map(({ provider }) => ({ provider, running: null })),
  }));
  await page.goto("/world");
  await expect(card(page, "Shared services").getByTestId("tmp")).toContainText("Unavailable");
  await expect(card(page, "Shared services").getByTestId("postgres")).toContainText("Unknown");
  await expect(card(page, "GPU VRAM").getByText("Unavailable")).toBeVisible();
  await expect(page.locator('[data-capacity="emulators"]')).toContainText("Unknown");
  await expect(page.locator('[data-observed="emulators"]')).toContainText("Use unknown");
  await expect(card(page, "Leases")).toContainText("Nobody holds a lease.");
  await expect(page.locator('[data-agent="codex"]')).toContainText("Codex: unknown");
  await expect(card(page, "Running agents")).toContainText("Unknown");
  for (const name of WORLD_CARDS) {
    await expect(card(page, name)).not.toContainText(/\b0\b/);
    await expect(card(page, name).getByRole("progressbar")).toHaveCount(0);
  }
  await shot(page, testInfo, "world-unknown");
  await page.getByRole("tab", { name: /^Models/ }).click();
  await expect(card(page, "Model quota")).toContainText("No pool is known.");
  await expect(card(page, "Model quota")).not.toContainText(/\b0\b/);
  await expect(card(page, "Model quota").getByRole("progressbar")).toHaveCount(0);
});

test("empty GPU list and unknown GPU memory values never show 0", async ({ page }) => {
  await muteStream(page);
  await patchJson<WorldSnapshot>(page, "/api/world", (body) => ({
    ...body,
    gpus: [],
  }));
  await page.goto("/world");
  await expect(card(page, "GPU VRAM").getByText("No GPU found.")).toBeVisible();

  await page.unroute("**/api/world");
  await patchJson<WorldSnapshot>(page, "/api/world", (body) => ({
    ...body,
    gpus: [
      {
        id: "0000:01:00.0",
        name: "Example Unknown GPU",
        total_bytes: null,
        used_bytes: null,
        reserved_bytes: 0,
        measured: false,
        workloads: [
          {
            name: "example-mystery",
            bytes: null,
            reserved_bytes: 0,
            activity: null,
            uses: [{ owner: "child:1", epic_id: null, changed: null }],
            change: null,
          },
        ],
      },
    ],
  }));
  await page.reload();
  const gpuCard = page.locator('[data-gpu="0000:01:00.0"]');
  await expect(gpuCard).toContainText("Unknown");
  await expect(gpuCard.locator('[data-workload="example-mystery"]')).toContainText("Unknown");
  await expect(gpuCard).not.toContainText(/\b0\b/);
});

test("long observed and GPU names wrap inside their cards without horizontal overflow", async ({
  page,
}) => {
  await muteStream(page);
  await patchJson<WorldSnapshot>(page, "/api/world", (body) => ({
    ...body,
    observed: [
      {
        class: "emulators",
        devices: [
          {
            name: "example_emulator_with_a_very_long_name_that_has_no_spaces_and_goes_on_and_on",
            serial: "emulator-5554",
            started_at: "2025-12-27T09:00:00.000Z",
            holder: null,
            unheld: "no-lease",
          },
          {
            name: "example_emulator_2",
            serial: "emulator-5556",
            started_at: "2025-12-27T09:00:00.000Z",
            holder: {
              owner: "child-with-a-very-long-owner-identifier-example-1234567890-1234567890",
              epic_id: "example-epic-with-a-long-id-that-goes-on-and-on",
              source: "agent-world",
            },
            unheld: null,
          },
        ],
      },
    ],
    gpus: [
      {
        id: "0000:01:00.0",
        name: "Example Very Long Graphics Card Name That Wraps Cleanly On Narrow Phones",
        total_bytes: 32 * 1024 ** 3,
        used_bytes: 16 * 1024 ** 3,
        reserved_bytes: 0,
        measured: true,
        workloads: [
          {
            name: "example-extremely-long-quantized-model-name-that-has-no-spaces",
            bytes: 16 * 1024 ** 3,
            reserved_bytes: 0,
            activity: "active",
            uses: [
              {
                owner: "child-with-a-very-long-owner-identifier-example-1234567890",
                epic_id: "example-epic-with-a-long-id",
                changed: null,
              },
            ],
            change: {
              owner: "coordinator-with-a-long-owner-name",
              epic_id: "example-epic-with-a-long-id",
              state: "held",
              reason: "wedged",
              note: "A very long note explaining why this workload is being restarted on the host right now.",
            },
          },
        ],
      },
    ],
  }));
  await page.goto("/world");

  const emuObserved = page.locator('[data-observed="emulators"]');
  await expect(emuObserved.locator("[data-unleased]")).toHaveCount(1);
  await expect(emuObserved.locator('[data-unheld="no-lease"]')).toContainText("Nobody holds it");
  await expect(emuObserved).toContainText("child-with-a-very-long-owner-identifier");
  await expect(page.locator('[data-gpu="0000:01:00.0"] [data-change="held"]')).toContainText(
    "Being changed by coordinator-with-a-long-owner-name",
  );
  await expectNoOverflow(page);

  const [panelBox, gpuPanelBox, emuBox, gpuBox] = await Promise.all([
    card(page, "Capacity").boundingBox(),
    card(page, "GPU VRAM").boundingBox(),
    emuObserved.boundingBox(),
    page.locator('[data-gpu="0000:01:00.0"]').boundingBox(),
  ]);
  if (!panelBox || !gpuPanelBox || !emuBox || !gpuBox) throw new Error("Observed or GPU row missing");
  expect(emuBox.x + emuBox.width).toBeLessThanOrEqual(panelBox.x + panelBox.width);
  expect(gpuBox.x + gpuBox.width).toBeLessThanOrEqual(gpuPanelBox.x + gpuPanelBox.width);

  const clipped = await emuObserved.evaluate((el) =>
    [el, ...el.querySelectorAll("li, div, p")]
      .filter((part) => part.scrollWidth > part.clientWidth)
      .map((part) => part.textContent),
  );
  expect(clipped).toEqual([]);

  // Bottom-nav on mobile (and top-nav on desktop) must stay clickable without <main> intercepting.
  await page.getByRole("navigation").getByRole("link", { name: "Epics", exact: true }).click();
  await expect(page).toHaveURL("/epics");
});

test("an emulator without a holder says why, and only warns when it is sure", async ({
  page,
}, testInfo) => {
  await muteStream(page);
  await patchJson<WorldSnapshot>(page, "/api/world", (body) => {
    const device = (name: string, unheld: string | null, more = {}) => ({
      name,
      serial: "emulator-5554",
      started_at: "2026-01-05T09:00:00.000Z",
      holder: unheld ? null : { owner: "child:43", epic_id: "example-app-42", source: "agent-world" },
      unheld,
      ...more,
    });
    const devices = [
      device("held", null),
      device("late", "expired"),
      device("left", "holder-gone"),
      device("outside", "no-lease"),
      device("maybe", "unclear", { serial: null, started_at: null }),
    ];
    return { ...body, observed: [{ class: "emulators", devices }] };
  });
  await page.goto("/world");
  const row = (name: string) => page.locator(`[data-emulator="${name}"]`);
  await expect(row("held")).toContainText("held by child:43 (example-app-42)");
  await expect(row("held")).toContainText(/up 2h 15m/);
  for (const [name, reason, text] of [
    ["late", "expired", "Its lease expired while it kept running."],
    ["left", "holder-gone", "Left behind: the process that held it is gone."],
    ["outside", "no-lease", "No lease names it. It was started outside the gate"],
  ] as const) {
    await expect(row(name)).toHaveAttribute("data-unheld", reason);
    await expect(row(name)).toContainText("Nobody holds it");
    await expect(row(name)).toContainText(text);
    // A color alone would not tell everybody.
    await expect(row(name).locator("svg")).toHaveCount(1);
  }
  await expect(row("maybe")).toContainText("serial unknown");
  await expect(row("maybe")).toContainText("age unknown");
  await expect(row("maybe")).toContainText(
    "Holder unclear. A lease is held that does not say for which device.",
  );
  await expect(row("maybe").locator("svg")).toHaveCount(0);
  await expect(page.locator("[data-unleased]")).toHaveCount(3);
  await expectNoOverflow(page);
  await shot(page, testInfo, "world-emulators");
});

test("a workload without a claim is a warning only while it works", async ({ page }, testInfo) => {
  await muteStream(page);
  await patchJson<WorldSnapshot>(page, "/api/world", (body) => {
    const workload = (name: string, activity: string | null, more = {}) => ({
      name,
      bytes: 4 * 1024 ** 3,
      reserved_bytes: 0,
      activity,
      uses: [],
      change: null,
      ...more,
    });
    const uses = [{ owner: "child:43", epic_id: null, changed: null }];
    const workloads = [
      workload("works", "active"),
      workload("rests", "idle"),
      workload("unknown", null),
      workload("claimed", "active", { uses }),
    ];
    return { ...body, gpus: body.gpus?.slice(0, 1).map((gpu) => ({ ...gpu, workloads })) };
  });
  await page.goto("/world");
  const row = (name: string) => page.locator(`[data-workload="${name}"]`);
  await expect(row("works").locator('[data-unclaimed="active"]')).toHaveText("In use without a claim");
  await expect(row("works").locator("svg")).toHaveCount(1);
  await expect(row("rests")).toContainText("Loaded and idle");
  await expect(row("unknown")).toContainText("No claim");
  await expect(row("claimed")).toContainText("child:43");
  await expect(page.locator("[data-unclaimed]")).toHaveCount(1);
  await expect(page.locator("[data-workload] svg")).toHaveCount(1);
  await expectNoOverflow(page);
  await shot(page, testInfo, "world-gpu-activity");
});

test("a lease of an epic that Kaiba does not know has no link", async ({ page }) => {
  await muteStream(page);
  await patchJson<WorldSnapshot>(page, "/api/world", (body) => ({
    ...body,
    leases: body.leases.map((lease) => ({ ...lease, epic_id: "example-gone-1" })),
  }));
  await page.goto("/world");
  await expect(card(page, "Leases").getByText("example-gone-1").first()).toBeVisible();
  await expect(card(page, "Leases").getByRole("link")).toHaveCount(0);
});

test("every pool of the quota is there, also without a report of its usage", async ({
  page,
}, testInfo) => {
  await muteStream(page);
  await patchJson<WorldSnapshot>(page, "/api/world", (body) => {
    const at = (hours: number) => new Date(Date.parse(body.ts) + hours * 3_600_000).toISOString();
    const free = { exhausted_at: null, retry_after: null, note: "", state: "available" };
    const usage = [{ used_percent: 46, window_minutes: 10_080, resets_at: at(120) }];
    return {
      ...body,
      quota: [
        { ...free, pool: "claude-code", provider: "claudeAgent" },
        {
          pool: "codex",
          provider: "codex",
          exhausted_at: at(-60),
          retry_after: at(-3),
          note: "usage limit reached",
          state: "recovered",
          usage,
        },
        {
          pool: "antigravity-gemini",
          provider: "antigravity",
          exhausted_at: at(-1),
          retry_after: at(50),
          note: "individual quota reached, reset in about 51h",
          state: "exhausted",
        },
        { ...free, pool: "made-by-hand", provider: "somebody" },
      ],
    };
  });
  await page.goto("/world?tab=models");
  const quota = card(page, "Model quota");
  const pools = quota.locator("[data-quota]");
  await expect(pools).toHaveCount(4);
  await expect(pools.nth(0)).toContainText(
    /Antigravity antigravity-gemini.*Exhausted.*Back in 2d 2h.*individual quota reached.*Usage not reported/s,
  );
  await expect(pools.nth(1)).toContainText(
    /Codex codex.*Recovered.*Back since .*usage limit reached.*7d limit: 46% used, resets in 5d 0h/s,
  );
  await expect(pools.nth(2)).toContainText(/Claude Code claude-code.*Available.*Usage not reported/s);
  await expect(pools.nth(3)).toContainText(/somebody made-by-hand/);
  await expect(quota).toContainText("1 of 4 exhausted");
  await expect(quota.getByRole("progressbar")).toHaveCount(1);
  await expectNoOverflow(page);
  await shot(page, testInfo, "world-quota");
});

test("placeholders stand in until the world is known, and the host does not wait", async ({
  page,
}) => {
  const answer = Promise.withResolvers<void>();
  await page.route("**/api/{world,stream}", async (route) => {
    await answer.promise;
    await route.continue();
  });
  await page.goto("/world");
  await expect(page.getByLabel("Loading the world state")).toBeVisible();
  await page.getByRole("tab", { name: "Host" }).click();
  await expect(host(page).getByText("37.0%")).toBeVisible();
  await page.getByRole("tab", { name: "World" }).click();
  await expect(page.locator("[data-lease]")).toHaveCount(0);
  answer.resolve();
  await expect(page.locator("[data-lease]")).toHaveCount(4);
  await expect(page.getByLabel("Loading the world state")).toHaveCount(0);
});

test("on every screen nothing overflows and no text is cut", async ({ page }, testInfo) => {
  test.skip(isMobile(testInfo));
  for (const [name, path, ready] of [
    ["world", "/world", "[data-lease]"],
    ["models", "/world?tab=models", "[data-quota]"],
    ["host", "/world?tab=host", "#world-cpu"],
  ] as const) {
    await page.goto(path);
    await expect(page.locator(ready).first()).toBeVisible();
    for (const width of [390, 767, 768, 1023, 1024, 1280, 1536, 1920]) {
      await page.setViewportSize({ width, height: 900 });
      await expectNoOverflow(page);
      const cut = await page.getByRole("main").evaluate((main) =>
        [...main.querySelectorAll("section, li, p")]
          .filter((part) => part.scrollWidth > part.clientWidth + 1)
          .map((part) => part.textContent),
      );
      expect(cut, `${name} ${width}`).toEqual([]);
      await page.screenshot({
        path: `.verify/screenshots/${name}-${width}-${isDark(testInfo) ? "dark" : "light"}.png`,
        fullPage: true,
        animations: "disabled",
      });
    }
  }
});

test("the old address is replaced, and back never returns to it", async ({ page }) => {
  await page.goto("/epics");
  const entries = () => page.evaluate(() => window.history.length);
  const start = await entries();
  await page.goto("/resources");
  await expect(page).toHaveURL("/world");
  await expect(card(page, "Leases")).toBeVisible();
  expect(await entries()).toBe(start + 1);
  await page.reload();
  await expect(page).toHaveURL("/world");
  await page.goBack();
  await expect(page).toHaveURL("/epics");
  await expect(page.getByRole("heading", { level: 1, name: "Epics" })).toBeVisible();
  await page.goForward();
  await expect(page).toHaveURL("/world");
  await expect(card(page, "Leases")).toBeVisible();

  await page.goto("/resources/?from=note");
  await expect(page).toHaveURL("/world?from=note");
  await expect(page).toHaveTitle("World · Kaiba");

  // An entry of the history that is older than the new address.
  await page.goto("/epics");
  await expect(page.getByRole("heading", { level: 1, name: "Epics" })).toBeVisible();
  const before = await entries();
  await page.evaluate(() => {
    window.history.pushState(null, "", "/resources?from=link");
    window.dispatchEvent(new PopStateEvent("popstate"));
  });
  await expect(page).toHaveURL("/world?from=link");
  await expect(card(page, "Leases")).toBeVisible();
  expect(await entries()).toBe(before + 1);
  await page.goBack();
  await expect(page).toHaveURL("/epics");
});

test("the tabs lead from the dashboard to the world, to an epic and back", async ({ page }) => {
  await page.goto("/epics");
  // The dashboard has no host section any more.
  await expect(host(page)).toHaveCount(0);
  await tab(page, "World").click();
  await expect(page).toHaveURL("/world");
  await expect(card(page, "Leases")).toBeVisible();
  await page.goBack();
  await expect(page.getByRole("heading", { level: 1, name: "Epics" })).toBeVisible();

  await page.getByRole("button", { name: /Offline mode for the example app/ }).click();
  await page.getByRole("link", { name: "Graph of example-app-42" }).click();
  await expectNoOverflow(page);
  await tab(page, "World").click();
  await expect(card(page, "Leases")).toBeVisible();
  await tab(page, "Epics").click();
  await expect(page).toHaveTitle("Epics · Kaiba");
});

test("every page and tab shares one connection for the readings", async ({ page }) => {
  let snapshots = 0;
  let streams = 0;
  page.on("request", (request) => {
    const { pathname } = new URL(request.url());
    if (pathname === "/api/system") snapshots += 1;
    if (pathname === "/api/system/stream") streams += 1;
  });
  await page.goto("/world?tab=host");
  await expect(host(page).getByText("37.0%")).toBeVisible();
  for (const name of ["Epics", "World", "Epics", "World"]) {
    await tab(page, name).click();
    await expect(tab(page, name)).toHaveAttribute("aria-current", "page");
  }
  // The latest reading is still there, so the page does not start empty.
  await page.getByRole("tab", { name: "Host" }).click();
  await expect(host(page).getByText("37.0%")).toBeVisible();
  expect(streams).toBe(1);
  // The stream starts with the latest reading, so nothing asks for it separately.
  expect(snapshots).toBe(0);
});

test.describe("the strip in the header", () => {
  test("is as wide as its content, next to the live badge, and leads to the world", async ({
    page,
  }, testInfo) => {
    test.skip(isMobile(testInfo));
    await page.goto("/epics");
    await expect(strip(page)).toContainText(/CPU\s*37\.0%.*RAM\s*80\.0 GiB.*GPU\s*60\.0%/s);
    await expect(live(page)).toBeVisible();
    await expect(page.getByRole("main").getByText("37.0%")).toHaveCount(0);

    const [link, badge, header] = await Promise.all([
      boxOf(strip(page)),
      boxOf(page.getByRole("banner").getByRole("status")),
      boxOf(page.getByRole("banner")),
    ]);
    const gap = badge.x - (link.x + link.width);
    expect(gap).toBeGreaterThanOrEqual(4);
    expect(gap).toBeLessThanOrEqual(16);
    expect(Math.abs(link.y + link.height / 2 - (badge.y + badge.height / 2))).toBeLessThan(2);
    expect(link.height).toBeLessThan(32);
    expect(header.height).toBeLessThan(60);
    // Nothing but the padding and the border is left over around the readings.
    const spare = await strip(page).evaluate((element) => {
      const readings = [...element.querySelectorAll("[data-metric]")]
        .map((metric) => metric.getBoundingClientRect())
        .filter(({ width }) => width > 0);
      const left = Math.min(...readings.map((box) => box.left));
      const right = Math.max(...readings.map((box) => box.right));
      return element.getBoundingClientRect().width - (right - left);
    });
    expect(spare).toBeLessThan(30);

    await strip(page).click();
    await expect(page).toHaveURL("/world?tab=host");
    await expect(host(page)).toBeVisible();
    // Neither the click nor the other page moves it.
    await expect.poll(() => boxOf(strip(page))).toEqual(link);
  });

  test("leads there from an epic with the keyboard, too", async ({ page }, testInfo) => {
    test.skip(isMobile(testInfo));
    await page.goto("/epics/example-app-42/summary");
    await strip(page).focus();
    await page.keyboard.press("Enter");
    await expect(page).toHaveURL("/world?tab=host");
  });

  for (const path of ["/epics", "/world", "/epics/example-app-42/canvas"]) {
    for (const status of ["Live", "Reconnecting"]) {
      test.describe(() => {
        test.use({ allowedProblems: status === "Live" ? [] : [/Failed to load resource/] });

        test(`leaves room for one row on every screen, on ${path} while ${status}`, async ({
          page,
        }, testInfo) => {
          test.skip(isMobile(testInfo));
          if (status !== "Live") {
            await page.route("**/api/stream", (route) => route.fulfill({ status: 502 }));
          }
          await page.goto(path);
          await expect(page.getByRole("banner").getByText(status, { exact: true })).toBeVisible();
          // The readings, not their placeholder.
          await expect(strip(page)).toContainText("GPU");
          for (const width of [320, 360, 390, 767, 768, 1023, 1024, 1279, 1280, 1440]) {
            await page.setViewportSize({ width, height: 800 });
            await expect(strip(page)).toBeVisible({ visible: width >= STRIP_FROM });
            await expectNoOverflow(page);
            expect((await boxOf(page.getByRole("banner"))).height, `${width}`).toBeLessThan(60);
            const cut = await page
              .getByRole("navigation", { name: /^(Main|Mobile)/ })
              .getByRole("list")
              .evaluate((list) =>
                [list, ...list.querySelectorAll("span")]
                  .filter((element) => element.scrollWidth > element.clientWidth)
                  .filter((element) => getComputedStyle(element).display !== "inline")
                  .map((element) => element.textContent),
              );
            expect(cut, `${width}`).toEqual([]);
            // Nothing lies on its neighbor.
            const parts = await page
              .getByRole("banner")
              .locator("a, button, [role=status]")
              .evaluateAll((all) =>
                all.map((part) => part.getBoundingClientRect()).filter((box) => box.width > 0).map(({ left, right }) => [left, right]),
              );
            const ends = parts.toSorted(([a = 0], [b = 0]) => a - b);
            for (const [index, [left = 0]] of ends.entries()) {
              expect(left, `${width}`).toBeGreaterThanOrEqual((ends[index - 1]?.[1] ?? 0) - 1);
            }
          }
        });
      });
    }
  }

  test("has its place before the first reading, and keeps the focus", async ({
    page,
  }, testInfo) => {
    test.skip(isMobile(testInfo));
    const answer = Promise.withResolvers<void>();
    await page.route("**/api/system/stream", async (route) => {
      await answer.promise;
      await route.continue();
    });
    await page.goto("/epics");
    await expect(live(page)).toBeVisible();
    await strip(page).focus();
    const before = await boxOf(strip(page));
    answer.resolve();
    await expect(strip(page)).toContainText("GPU");
    await expect(strip(page)).toBeFocused();
    const after = await boxOf(strip(page));
    expect(Math.abs(after.x - before.x)).toBeLessThan(4);
    expect(after.height).toBe(before.height);
  });

  test("is not there on a phone, where the tab leads to the world", async ({
    page,
  }, testInfo) => {
    test.skip(!isMobile(testInfo));
    await page.goto("/epics");
    await expect(live(page)).toBeVisible();
    await expect(strip(page)).toBeHidden();
    await tab(page, "World").click();
    await expect(card(page, "Leases")).toBeVisible();
    await expectNoOverflow(page);
  });
});

test("the strip leaves out the storage, and a GPU that is not there", async ({
  page,
  request,
}, testInfo) => {
  test.skip(isMobile(testInfo));
  const reading = (await (await request.get("/api/system")).json()) as SystemSnapshot;
  const disks = reading.disks.map((disk) => ({
    ...disk,
    readBytesPerSec: 5_000_000,
    writeBytesPerSec: 1_000_000,
  }));
  const body = `event: snapshot\ndata: ${JSON.stringify({ ...reading, disks, gpus: [] })}\n\n`;
  await page.route("**/api/system/stream", (route) =>
    route.fulfill({ contentType: "text/event-stream", body }),
  );
  await page.goto("/epics");
  await expect(strip(page).locator('[data-metric="cpu"]')).toBeVisible();
  await expect(strip(page).locator('[data-metric="gpu"]')).toHaveCount(0);
  await expect(strip(page).locator('[data-metric="disk"]')).toHaveCount(1);
  await expect(strip(page).locator('[data-metric="disk"]')).toBeHidden();
});

test("a hidden tab lets go of the readings, and gets them back", async ({ page }) => {
  const streams: string[] = [];
  const isStream = (url: string) => new URL(url).pathname === "/api/system/stream";
  page.on("request", (request) => {
    if (isStream(request.url())) streams.push("open");
  });
  page.on("requestfailed", (request) => {
    if (isStream(request.url())) streams.push("closed");
  });
  const hide = (hidden: boolean) =>
    page.evaluate((value) => {
      Object.defineProperty(document, "hidden", { configurable: true, get: () => value });
      document.dispatchEvent(new Event("visibilitychange"));
    }, hidden);
  await page.goto("/world?tab=host");
  await expect(host(page).getByText("37.0%")).toBeVisible();
  await hide(true);
  await expect.poll(() => streams).toEqual(["open", "closed"]);
  await expect(host(page).getByText(/^Last reading at/)).toBeVisible();
  await hide(false);
  await expect(host(page).getByText(/^Last reading at/)).toHaveCount(0);
  expect(streams).toEqual(["open", "closed", "open"]);
});

test("an old reading of the host says from when it is", async ({ page, request }, testInfo) => {
  const reading = await (await request.get("/api/system")).text();
  let connections = 0;
  await page.route("**/api/system/stream", async (route) => {
    connections += 1;
    // One reading, and then nothing any more.
    if (connections > 1) return;
    const body = `event: snapshot\ndata: ${reading}\n\n`;
    await route.fulfill({ contentType: "text/event-stream", body });
  });
  await page.goto("/world?tab=host");
  const old = /Last reading at \d\d:\d\d:\d\d$/;
  await expect(host(page).getByText(old)).toBeVisible();
  await expect(host(page).getByText("37.0%")).toBeVisible();
  if (!isMobile(testInfo)) await expect(strip(page)).toHaveAccessibleName(old);
  await expectNoOverflow(page);
  await shot(page, testInfo, "world-old-reading");
  // Old readings stay faded, with and without their graphs.
  const readings = page.locator(".world-host");
  await expect(readings).toHaveClass(/opacity-60/);
  await host(page).getByRole("button", { name: "Hide graphs" }).click();
  await expect(readings).toHaveClass(/opacity-60/);
  await host(page).getByRole("button", { name: "Show graphs" }).click();
  await expect(readings).toHaveClass(/opacity-60/);
});

test.describe("without the server", () => {
  test.use({ allowedProblems: [/Failed to load resource/] });

  test("the readings are unavailable, and they come back", async ({ page }, testInfo) => {
    let down = true;
    await page.route("**/api/system{,/stream}", (route) =>
      down ? route.fulfill({ status: 502 }) : route.continue(),
    );
    await page.goto("/world?tab=host");
    await expect(page.getByText("Host readings are unavailable")).toBeVisible();
    await expect(strip(page)).toHaveCount(0);
    await expectNoOverflow(page);
    await shot(page, testInfo, "world-lost");
    down = false;
    await expect(host(page).getByText("37.0%")).toBeVisible({ timeout: 15_000 });
    if (!isMobile(testInfo)) await expect(strip(page)).toContainText("37.0%");
  });
});

test.describe("without the world", () => {
  test.use({ allowedProblems: [/Failed to load resource/] });

  test("the host is still there, and the world can be tried again", async ({ page }) => {
    let broken = true;
    await muteStream(page);
    await page.route("**/api/world", (route) =>
      broken
        ? route.fulfill({ status: 500, json: { error: "Internal server error" } })
        : route.continue(),
    );
    await page.goto("/world");
    await expect(page.getByRole("alert")).toContainText("The world state could not be loaded");
    await expect(page.getByRole("alert")).toContainText("Internal server error");
    await page.getByRole("tab", { name: "Host" }).click();
    await expect(host(page).getByText("37.0%")).toBeVisible();
    await page.getByRole("tab", { name: "World" }).click();
    broken = false;
    await page.getByRole("button", { name: "Try again" }).click();
    await expect(page.locator("[data-lease]")).toHaveCount(4);
    await expect(page.getByRole("alert")).toHaveCount(0);
  });

  test("the world is still there without the host, and says from when it is", async ({
    page,
  }, testInfo) => {
    await page.route("**/api/{stream,system,system/stream}", (route) =>
      route.fulfill({ status: 502 }),
    );
    await page.goto("/world");
    await expect(page.locator("[data-lease]")).toHaveCount(4);
    await expect(page.getByText(/^No connection since/)).toBeVisible();
    await expect(page.getByRole("main").getByText(/^As of \d\d:\d\d:\d\d$/)).toHaveCount(1);
    await shot(page, testInfo, "world-stale");
    await page.getByRole("tab", { name: "Host" }).click();
    await expect(page.getByText("Host readings are unavailable")).toBeVisible();
  });
});

test("on a phone the tabs are large enough", async ({ page }, testInfo) => {
  test.skip(!isMobile(testInfo));
  await page.goto("/epics/example-app-42/canvas");
  for (const link of await page.getByRole("navigation").getByRole("link").all()) {
    const { width, height } = await boxOf(link);
    expect(height).toBeGreaterThanOrEqual(44);
    expect(width).toBeGreaterThanOrEqual(44);
  }
});
