import { type ChildProcess, execFile, spawn } from "node:child_process";
import { once } from "node:events";
import { cp, mkdir, mkdtemp, readFile, rm, utimes, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { promisify } from "node:util";
import type { Page } from "@playwright/test";
import type { EpicDetail, ExecutiveSummary } from "../src/shared/contracts.ts";
import { FIXTURES, GOLDEN } from "../tests/fixtures.ts";
import { EPIC as OLD_EPIC, history } from "../tests/server/waits/helpers.ts";
import { expectNoOverflow } from "./pages.ts";
import { expect, test as base } from "./problems.ts";

// The real server, the real client and the real epic-gate, on a state directory of their own. What the
// command writes has to reach the open page through the ingestor, SQLite and the stream.

const run = promisify(execFile);
const KAIBA = join(import.meta.dirname, "..");
const GATE = join(KAIBA, "../bin/epic-gate");
const EPIC = "example-app-77";
const TITLE = "Share notes with a link";

interface Stack {
  url: string;
  /** Runs `epic-gate`, and returns the `data` of its answer. */
  gate: (...args: string[]) => Promise<Record<string, unknown>>;
  /** A directory for the files that a command reads. */
  work: string;
}

/** An epic from long ago, in which the agent of `issue:43` still waits. */
interface StuckStack {
  url: string;
  /** What the only session of that agent has got from its CLI, which is a fake. */
  received: () => Promise<string>;
}

const GPU_HOST = join(FIXTURES, "gpu-host");
const SESSION = "00000000-0000-4000-8000-000000000001";

const test = base.extend<{ stack: Stack; stuck: StuckStack }>({
  stack: async ({ page }, use) => {
    const root = await mkdtemp(join(tmpdir(), "live-"));
    const [home, repo, work] = ["home", "repo", "work"].map((name) => join(root, name)) as [
      string,
      string,
      string,
    ];
    let server: ChildProcess | undefined;
    try {
      for (const directory of [home, repo, work]) await mkdir(directory);
      // Only what both programs need, so no epic, lease or quota of this machine gets into the page.
      const env: NodeJS.ProcessEnv = {
        PATH: process.env.PATH,
        HOME: home,
        TMPDIR: work,
        XDG_STATE_HOME: join(root, "state"),
        AGENT_WORLD_DRM_DIR: join(GPU_HOST, "drm"),
        AGENT_WORLD_PROC_DIR: join(GPU_HOST, "proc"),
        AGENT_WORLD_NVIDIA_SMI: join(GPU_HOST, "nvidia-smi"),
      };
      await run("git", ["init", "--quiet", "--initial-branch=main", repo], { env });
      server = startServer({
        ...env,
        KAIBA_POLL_MS: "100",
        KAIBA_PROC_DIR: join(GPU_HOST, "proc"),
        KAIBA_NVIDIA_SMI: join(GPU_HOST, "nvidia-smi"),
      });
      const url = await listening(server);
      await use({
        url,
        work,
        async gate(...args) {
          const { stdout } = await run("python3", [GATE, ...args], { cwd: repo, env });
          const answer = JSON.parse(stdout);
          expect(answer.ok, stdout).toBe(true);
          return answer.data;
        },
      });
      // Closes the streams of the page, which would otherwise complain when the server goes away.
      await page.goto("about:blank");
    } finally {
      try {
        if (server) await stop(server);
      } finally {
        await rm(root, { recursive: true, force: true });
      }
    }
  },
  stuck: async ({ page }, use) => {
    const root = await mkdtemp(join(tmpdir(), "live-"));
    const [home, repo, bin, proc, epic, world] = ["home", "repo", "bin", "proc", "epic", "world"].map(
      (name) => join(root, name),
    ) as [string, string, string, string, string, string];
    const sessions = join(home, ".claude", "projects", "-repo");
    let server: ChildProcess | undefined;
    try {
      for (const directory of [repo, bin, proc, epic, sessions, join(home, ".claude", "sessions"), join(world, "registry")]) {
        await mkdir(directory, { recursive: true });
      }
      // No process of this machine, and no CLI but fakes. Only the one of the session keeps what it gets.
      await writeFile(join(proc, "locks"), "");
      for (const name of ["claude", "codex", "opencode", "agy", "t3"]) {
        const script = name === "claude" ? '/bin/cat >> "$0.stdin"' : "exit 1";
        await writeFile(join(bin, name), `#!/bin/sh\n${script}\n`, { mode: 0o755 });
      }
      const session = join(sessions, `${SESSION}.jsonl`);
      const time = new Date("2026-01-05T10:02:00.000Z");
      const prompt = { role: "user", content: "Add the store" };
      await writeFile(session, lines({ type: "user", message: prompt, timestamp: time, cwd: repo }));
      await utimes(session, time, time);
      const thread = { url: `t3-thread://v2/x/${SESSION}`, status: "completed" };
      const waits = { min: 1, patch: { nodes: { "issue:43": { status: "waiting", thread } } } };
      await writeFile(join(epic, "events.jsonl"), lines(...history(waits)));
      await writeFile(
        join(world, "registry", `${OLD_EPIC}.json`),
        lines({ v: 1, epic_id: OLD_EPIC, dir: epic, repo: "example/app", registered_at: time }),
      );
      server = startServer({
        PATH: `${bin}:${process.env.PATH}`,
        HOME: home,
        TMPDIR: root,
        KAIBA_AGENT_WORLD_DIR: world,
        KAIBA_POLL_MS: "50",
        KAIBA_PROC_DIR: proc,
        KAIBA_WAIT_WARN_MINUTES: "20",
        KAIBA_WAIT_STUCK_MINUTES: "60",
        KAIBA_WAIT_POLL_MS: "50",
      });
      const url = await listening(server);
      await use({ url, received: () => readFile(join(bin, "claude.stdin"), "utf8") });
      await page.goto("about:blank");
    } finally {
      try {
        if (server) await stop(server);
      } finally {
        await rm(root, { recursive: true, force: true });
      }
    }
  },
});

const lines = (...all: unknown[]) => all.map((line) => `${JSON.stringify(line)}\n`).join("");

const startServer = (env: NodeJS.ProcessEnv) =>
  spawn("bun", ["run", "server/main.ts"], {
    cwd: KAIBA,
    env: {
      KAIBA_PORT: "0",
      KAIBA_DIST_DIR: join(KAIBA, ".verify/dist-e2e"),
      KAIBA_DRM_DIR: join(GPU_HOST, "drm"),
      KAIBA_QUOTA_LEDGERS: "",
      ...env,
    },
    stdio: ["ignore", "pipe", "inherit"],
  });

async function stop(server: ChildProcess): Promise<void> {
  const isRunning = () =>
    server.pid !== undefined && server.exitCode === null && server.signalCode === null;
  if (!isRunning()) return;
  const gone = once(server, "exit");
  server.kill("SIGTERM");
  const force = setTimeout(() => server.kill("SIGKILL"), 5_000);
  await gone;
  clearTimeout(force);
}

/** The address that the server prints when it is ready. */
async function listening(server: ChildProcess): Promise<string> {
  if (!server.stdout) throw new Error("The server has no output");
  for await (const line of createInterface({ input: server.stdout })) {
    const url = /^kaiba listening on (http:\S+)$/.exec(line)?.[1];
    if (url) return url;
  }
  throw new Error(`The server stopped with code ${server.exitCode}`);
}

const node = (type: string, label: string, status: string, more = {}) => ({
  type,
  label,
  status,
  ...more,
});
const START = {
  epic: {
    title: TITLE,
    repo: "example/app",
    issue: 77,
    url: "https://github.com/example/app/issues/77",
    status: "active",
    phase: "execution",
    provenance: "live",
  },
  nodes: {
    "phase:charter": node("phase", "Charter", "passed"),
    "issue:78": node("issue", "Create the link", "pending", { wave: 0, repo: "example/app" }),
    "issue:79": node("issue", "Show who opened it", "pending", { wave: 1, repo: "example/app" }),
  },
  edges: {
    "phase:charter->issue:78": { kind: "feeds" },
    "issue:78->issue:79": { kind: "depends_on" },
  },
};

const live = (page: Page) => page.getByRole("banner").getByText("Live", { exact: true });
const navLink = (page: Page, name: string) =>
  page.getByRole("navigation").getByRole("link", { name, exact: true });

test("the page follows epic-gate from the first event to the summary, without a reload", async ({
  page,
  stack,
}, testInfo) => {
  test.setTimeout(60_000);
  const { gate, url, work } = stack;
  // The server reads the real hardware, which does not belong into a picture.
  const hardware = [
    page.getByRole("region", { name: "Host" }),
    page.getByRole("link", { name: /^World, with the resources of the host/ }),
    page.getByRole("region", { name: "Shared services" }),
  ];
  const shot = (name: string) =>
    page.screenshot({
      mask: hardware,
      path: `.verify/screenshots/live-${name}-${testInfo.project.name}.png`,
      animations: "disabled",
    });
  let loads = 0;
  page.on("domcontentloaded", () => {
    loads += 1;
  });
  await page.goto(`${url}/epics`);
  await expect(live(page)).toBeVisible();
  await expect(page.getByText("No epics yet")).toBeVisible();
  const card = page.locator(`[data-epic="${EPIC}"]`);

  await test.step("an epic appears on the dashboard and moves on", async () => {
    await gate(
      ...["event", "emit", "--epic", EPIC, "--kind", "epic.started", "--actor", "coordinator"],
      ...["--summary", "Epic opened", "--patch", JSON.stringify(START)],
    );
    await expect(card).toContainText(TITLE);
    await expect(card).toContainText("In progress");
    // The charter has passed, but a phase does not count.
    await expect(card.getByRole("progressbar")).toHaveAttribute("aria-valuenow", "0");
    await expect(card).toContainText("0%");
    await card.getByRole("button", { name: TITLE }).click();
    await expect(card).toContainText("0 / 2 nodes done");
    // News must not take the focus away.
    const filter = page.getByRole("button", { name: /^Active/ });
    await filter.focus();
    await gate(
      ...["event", "emit", "--epic", EPIC, "--kind", "child.launched", "--actor", "coordinator"],
      ...["--target", "child:78", "--node", "issue:78", "--status", "running"],
      ...["--summary", "Child 78 launched"],
    );
    await expect(card).toContainText("1 running");
    await expect(filter).toBeFocused();
  });

  await test.step("a lease is held, and then released", async () => {
    await navLink(page, "World").click();
    const held = page.locator('[data-lease="heavy-tmp-db"]');
    const tmp = page.getByTestId("tmp");
    const lease = ["heavy-tmp-db", "--owner", "child:78", "--epic", EPIC];
    const emulator = ["emulators", "--owner", "child:78", "--device", "emulator-5554"];
    await expect(page.getByText("Nobody holds a lease.")).toBeVisible();
    await expect(tmp).not.toContainText("reserved");
    await expect(page.locator('[data-capacity="heavy-tmp-db"]')).toHaveCount(0);
    await expect(page.locator('[data-capacity="emulators"]')).toContainText("0 / 3 leased, 3 free");
    await expect(page.locator('[data-observed="emulators"]')).toContainText("Nothing running");
    await expect(page.locator("[data-unleased]")).toHaveCount(0);
    // Small, because it has to fit into the temp space of the machine that runs this.
    await gate("lease", "acquire", ...lease, "--need", "256MiB", "--ttl-min", "10");
    await expect(held).toContainText("child:78");
    await expect(held.getByRole("link", { name: EPIC })).toBeVisible();
    await expect(held.locator("time")).toHaveText(/^(10m 00s|9m \d\ds)$/);
    await expect(held).toContainText("0.3 GiB");
    await expect(tmp).toContainText("0.3 GiB reserved");
    await gate("lease", "acquire", ...emulator);
    await expect(page.locator('[data-lease="emulators"]')).toContainText("emulator-5554");
    await expect(page.locator('[data-capacity="emulators"]')).toContainText("1 / 3 leased, 2 free");
    await shot("world");
    await gate("lease", "release", ...emulator);

    await gate("lease", "acquire", "repo-release", "--scope", "example/app", "--owner", "me");
    await expect(page.locator('[data-capacity="repo-release:example/app"]')).toContainText(
      "none free",
    );
    await gate("lease", "release", "repo-release", "--scope", "example/app", "--owner", "me");
    await gate("lease", "release", ...lease);
    await expect(held).toHaveCount(0);
    await expect(page.getByText("Nobody holds a lease.")).toBeVisible();
    await expect(tmp).not.toContainText("reserved");
    await expect(page.locator('[data-capacity="emulators"]')).toContainText("0 / 3 leased, 3 free");
    await expect(page.locator('[data-observed="emulators"]')).toContainText("Nothing running");
    await expect(page.locator("[data-unleased]")).toHaveCount(0);
  });

  await test.step("a GPU claim reaches the open page, and release removes it", async () => {
    const workload = page
      .locator('[data-gpu="0000:01:00.0"]')
      .locator('[data-workload="example-render"]');
    await expect(workload).toContainText("In use without a claim");
    await gate(
      "gpu",
      "use",
      "--pool",
      "0000:01:00.0",
      "--target",
      "example-render",
      "--owner",
      "child:78",
      "--epic",
      EPIC,
    );
    await expect(workload).toContainText(`child:78 (${EPIC})`);
    await gate(
      "gpu",
      "release",
      "--pool",
      "0000:01:00.0",
      "--target",
      "example-render",
      "--owner",
      "child:78",
      "--epic",
      EPIC,
    );
    await expect(workload).not.toContainText("child:78");
    // Kaiba measures every 5 seconds, and work that it saw at the time of a claim needs none. So when a
    // measurement fell into that time, only the second one after it brings the warning back.
    await expect(workload).toContainText("In use without a claim", { timeout: 15_000 });
  });

  await test.step("the canvas shows a new status and a hazard, until it is resolved", async () => {
    await navLink(page, "Epics").click();
    await shot("dashboard");
    await card.getByRole("link", { name: `Graph of ${EPIC}` }).click();
    await expect(page).toHaveURL(`${url}/epics/${EPIC}/canvas`);
    const issue = page.locator('[data-node="issue:78"]');
    await expect(issue).toHaveAttribute("data-status", "running");
    await gate(
      ...["event", "emit", "--epic", EPIC, "--kind", "child.stalled", "--actor", "coordinator"],
      ...["--node", "issue:78", "--status", "blocked", "--severity", "warn"],
      ...["--summary", "Child 78 waits for a decision"],
    );
    await expect(issue).toHaveAttribute("data-status", "blocked");
    await expect(issue).toContainText("Blocked");

    const { hazard_id: hazard } = await gate(
      ...["hazard", "emit", "--epic", EPIC, "--category", "data-loss", "--severity", "error"],
      ...["--node", "issue:78", "--summary", "A link can outlive its note"],
    );
    await expect(issue).toHaveAccessibleName(/Blocked, 1 open hazard$/);
    await expect(issue.locator(".node-hazards")).toHaveText("1");
    await shot("canvas");
    await gate("hazard", "emit", "--epic", EPIC, "--resolve", String(hazard));
    await expect(issue.locator(".node-hazards")).toHaveCount(0);
    await gate(
      ...["event", "emit", "--epic", EPIC, "--kind", "pr.merged", "--actor", "github"],
      ...["--node", "issue:78", "--status", "merged", "--summary", "PR 80 merged"],
    );
    await expect(issue).toHaveAttribute("data-status", "merged");
  });

  await test.step("the summary replaces its placeholder when it is published", async () => {
    await page.getByRole("button", { name: "More views" }).click();
    await page.getByRole("menuitem", { name: "Summary" }).click();
    await expect(page.getByText("Executive summary not published yet")).toBeVisible();

    const golden: ExecutiveSummary = JSON.parse(
      await readFile(`${GOLDEN}/summary/executive-summary.json`, "utf8"),
    );
    const input = join(work, "summary.json");
    const assets = join(work, "assets");
    await cp(`${GOLDEN}/summary/assets`, assets, { recursive: true });
    await writeFile(input, JSON.stringify({ ...golden, epic_id: EPIC, title: TITLE }));
    await gate("summary", "publish", "--epic", EPIC, "--input", input, "--assets-dir", assets);

    const main = page.getByRole("main");
    await expect(main.getByRole("heading", { level: 1 })).toHaveText(TITLE);
    await expect(main).toContainText("Issues shipped");
    await expect(page.locator('[data-delta="Cold start"]')).toContainText("-59.3%");
    await expect(
      main.getByRole("link", { name: "Pull request 51 of example/app" }),
    ).toHaveAttribute("href", "https://github.com/example/app/pull/51");
    // Both an SVG and a PNG, as the server stored them.
    const pictures = main.locator("figure img");
    await expect(pictures).toHaveCount(2);
    for (const picture of await pictures.all()) {
      await picture.scrollIntoViewIfNeeded();
      await expect
        .poll(() => picture.evaluate((element) => (element as HTMLImageElement).naturalWidth))
        .toBeGreaterThan(0);
    }
    await expectNoOverflow(page);
    await shot("summary");

    // An event that leaves the summary alone keeps every element, and with it the focus.
    const picture = main.getByRole("button", { name: "Enlarge: The new sync icon" });
    await picture.focus();
    const answer = page.waitForResponse(`**/api/epics/${EPIC}/summary`);
    await gate(
      ...["event", "emit", "--epic", EPIC, "--kind", "note", "--actor", "user"],
      ...["--summary", "Well done"],
    );
    await (await answer).finished();
    // Long enough for the page to show the answer.
    await page.waitForTimeout(200);
    await expect(picture).toBeFocused();
  });

  await navLink(page, "Epics").click();
  await expect(card).toContainText("1 / 2 nodes done");
  await expect(live(page)).toBeVisible();

  await test.step("the world opens from the tab, and after a hard reload", async () => {
    await navLink(page, "World").click();
    await expect(page).toHaveURL(`${url}/world`);
    await page.getByRole("tab", { name: "Host" }).click();
    const cpu = page.getByRole("region", { name: "Host" }).getByText("Load avg");
    await expect(cpu).toBeVisible();
    expect(loads).toBe(1);
    expect((await page.reload())?.status()).toBe(200);
    await expect(cpu).toBeVisible();
    await expect(live(page)).toBeVisible();
    await expectNoOverflow(page);
  });
});

test("a stuck agent gets exactly the message that the page shows, and only once", async ({
  page,
  stuck,
}) => {
  test.setTimeout(60_000);
  const { url, received } = stuck;
  await page.goto(`${url}/epics/${OLD_EPIC}/canvas?node=issue:43`);
  const panel = page.locator(".inspector[data-open]");
  await expect(panel.getByTestId("node-now")).toHaveAttribute("data-level", "stuck", { timeout: 15_000 });
  await expect(page.locator('[data-node="issue:43"]')).toHaveAttribute("data-wait", "stuck");

  const detail = (await (await page.request.get(`${url}/api/epics/${OLD_EPIC}`)).json()) as EpicDetail;
  const wait = detail.waits.find(({ node }) => node === "issue:43");
  const data = { waitId: wait?.id, sessionId: wait?.offer?.targets[0]?.sessionId };
  await panel.locator(".node-chat").click();
  const suggestion = panel.getByTestId("wait-suggestion");
  const text = await suggestion.getByTestId("wait-text").textContent();
  expect(text).toContain("The agent of issue:43 in the epic");
  await suggestion.getByRole("button", { name: "Send message" }).click();
  await expect(suggestion).toHaveCount(0);
  await panel.getByRole("button", { name: /^Back to/ }).click();
  const message = panel.getByTestId("wait-message");
  await expect(message).toHaveAttribute("data-status", "delivered");
  await expect(message).toContainText("sent by you to Claude Code");
  expect(await received()).toBe(text);

  const again = await page.request.post(`${url}/api/epics/${OLD_EPIC}/nodes/issue%3A43/nudge`, {
    headers: { Origin: url },
    data,
  });
  expect(again.status()).toBe(409);
  expect(await again.json()).toEqual({ error: "A message was already sent for this wait" });
  expect(await received()).toBe(text);
});
