import type { Page } from "@playwright/test";
import type { EpicDetail, EpicListResponse } from "../src/shared/contracts.ts";
import type { NodeSessionsResponse } from "../src/shared/sessions.ts";
import type { NodeThread, ThreadQuestion } from "../src/shared/truth.ts";
import { allowSpeech, listenButton, speakToAssistant } from "./microphone.ts";
import { expectNoOverflow, isMobile, patchJson, shot } from "./pages.ts";
import { expect, test } from "./problems.ts";

const EPIC = "example-app-42";
/** The assistant next to the epic. */
const CHAT = `/epics/${EPIC}/chat`;
const NODE_CHAT = `/epics/${EPIC}/chat/issue:43`;

const tab = (page: Page, name: string) => page.getByRole("navigation").getByRole("link", { name, exact: true });
/** From any page to the chat of the epic. */
async function openPage(page: Page): Promise<void> {
  await tab(page, "Kaiba").click();
  await tab(page, "Chat").click();
}
/** The answer to spoken words, next to a page that is no chat. */
const sidebar = (page: Page) => page.getByRole("button", { name: "Close assistant" });
const composer = (page: Page) => page.getByRole("textbox", { name: "Message", exact: true });

const message = (page: Page) => page.getByRole("textbox", { name: "Message to Claude Code" });
const log = (page: Page) => page.getByRole("region", { name: "Session log" });
const chats = (page: Page) => page.getByRole("region", { name: "Chats" });
/** On a phone the list is a sheet. */
async function openList(page: Page): Promise<void> {
  const button = page.getByRole("button", { name: "All chats" });
  await expect(page.locator(".chat-page")).toBeVisible();
  if (await button.isVisible()) await button.click();
  await expect(chats(page)).toBeVisible();
}

const ago = (minutes: number) => new Date(Date.now() - minutes * 60_000).toISOString();
const thread = (state: NodeThread["state"], minutes: number, question: ThreadQuestion | null = null): NodeThread => ({
  host: "t3code",
  url: "t3-thread://v2/example/43",
  title: null,
  role: null,
  state,
  since: ago(minutes),
  updated_at: ago(0),
  question,
  reset_at: null,
  linked_by: "event",
});
/** What the agents of some nodes do. All others are finished. */
const observe = (page: Page, threads: Record<string, NodeThread>) =>
  patchJson<EpicDetail>(page, `/api/epics/${EPIC}`, (detail) => {
    for (const [id, observed] of Object.entries(threads)) {
      detail.truth.nodes[id] = { status: "running", reason: "thread", thread: observed, pr: null };
    }
    return detail;
  });

/** Every test has a chat of its own in the fixture server. */
test.beforeEach(async ({ page }, { testId, repeatEachIndex, retry }) => {
  await page.setExtraHTTPHeaders({ "x-kaiba-fixture": `${testId}-${repeatEachIndex}-${retry}` });
});

async function say(page: Page, text: string): Promise<void> {
  await composer(page).fill(text);
  await page.getByRole("button", { name: "Send message" }).click();
}

test("the chat page opens from its tab and its address, and survives a reload", async ({ page }, testInfo) => {
  await page.goto("/epics");
  await openPage(page);
  await expect(page).toHaveURL(CHAT);
  await expect(page).toHaveTitle(`Chat · ${EPIC} · Kaiba`);
  await expect(tab(page, "Chat")).toHaveAttribute("aria-current", "page");
  await expect(page.getByRole("heading", { level: 1, name: "Assistant" })).toBeVisible();
  await expect(composer(page)).toBeEnabled();
  await expect(composer(page)).toBeInViewport({ ratio: 1 });
  await expectNoOverflow(page);
  await say(page, "hello");
  await expect(page.getByText(`You said "hello" on ${CHAT}.`)).toBeVisible();
  await shot(page, testInfo, "chat-page");
  await page.reload();
  await expect(page.getByText(`You said "hello" on ${CHAT}.`)).toBeVisible();
  await expect(composer(page)).toBeEnabled();
});

test("the page and the answer to spoken words are the same conversation", async ({ page }, testInfo) => {
  await allowSpeech(page);
  await page.goto("/world");
  await speakToAssistant(page, "from the world");
  await composer(page).fill("a draft");
  if (isMobile(testInfo)) await sidebar(page).click();
  await openPage(page);
  await expect(page.getByRole("heading", { level: 1, name: "Assistant" })).toBeVisible();
  await expect(sidebar(page)).toHaveCount(0);
  await expect(page.getByText('You said "from the world" on /world.')).toBeVisible();
  await expect(composer(page)).toHaveValue("a draft");
  await say(page, "from the page");
  await expect(page.getByText(`You said "from the page" on ${CHAT}.`)).toBeVisible();
  await tab(page, "World").click();
  // Next to a page it was open before, so it comes back by itself. A phone has closed it.
  await expect(sidebar(page)).toHaveCount(isMobile(testInfo) ? 0 : 1);
});

test("no page has a button of the chat at its corner", async ({ page }) => {
  // The button that listens comes with the same part of the page, so then that part is there.
  await allowSpeech(page);
  for (const path of ["/epics", "/world", "/settings", `/epics/${EPIC}/canvas`, `/epics/${EPIC}/summary`]) {
    await page.goto(path);
    await expect(listenButton(page)).toBeVisible();
    await expect(page.getByRole("button", { name: /assistant/i })).toHaveCount(0);
  }
});

test("the chat page can lead to another page", async ({ page }) => {
  await page.goto("/chat");
  await expect(composer(page)).toBeEnabled();
  await say(page, "open: summary");
  await expect(page).toHaveURL(`/epics/${EPIC}/summary`);
});

test("the chat with the agent of a node opens from its address and after a reload", async ({ page }, testInfo) => {
  await page.goto(NODE_CHAT);
  const message = page.getByRole("textbox", { name: "Message to Claude Code" });
  for (const isReload of [false, true]) {
    if (isReload) await page.reload();
    await expect(page).toHaveTitle(`Chat · issue:43 · ${EPIC} · Kaiba`);
    await expect(page.getByRole("heading", { level: 1 })).toHaveText("Add a transactional note store");
    await expect(tab(page, "Chat")).toHaveAttribute("aria-current", "page");
    await expect(message).toBeVisible();
    await expect(page.locator(".chat-header [data-agent-role]")).toHaveText("implementer");
  }
  await expect(message).toBeInViewport({ ratio: 1 });
  await expectNoOverflow(page);
  await shot(page, testInfo, "node-chat");
  await page.getByRole("button", { name: "More about this chat" }).click();
  await page.getByRole("menuitem", { name: "Show on the canvas" }).click();
  await expect(page).toHaveURL(`/epics/${EPIC}/canvas?node=issue:43`);
  await page.goBack();
  await openList(page);
  await chats(page).getByRole("link", { name: "Assistant", exact: true }).click();
  await expect(page).toHaveURL(CHAT);
  await expect(composer(page)).toBeVisible();
});

test("the list shows who needs somebody first, and finds the others", async ({ page }, testInfo) => {
  await observe(page, { "issue:43": thread("running", 12), "issue:44": thread("limited", 90) });
  await page.goto("/chat");
  await openList(page);
  const agents = chats(page).getByRole("region", { name: "Offline mode for the example app" });
  const rows = agents.getByRole("link");
  await expect(rows).toHaveText([
    /^Offline mode for the example apporchestratorDone$/,
    /implementer#44Quota used up1h 30m$/,
    /^Add a transactional note storeimplementer#43Working12m$/,
  ]);
  await expect(agents.getByRole("heading")).toContainText("1 need attention");
  await shot(page, testInfo, "chat-list");

  await agents.getByRole("button", { name: /\d+ finished/ }).click();
  await expect(rows.nth(3)).toContainText("Done");
  const search = page.getByRole("searchbox", { name: "Search the agents" });
  await search.fill("43 note");
  await expect(rows).toHaveCount(1);
  await search.fill("nobody has this name");
  await expect(rows).toHaveCount(0);
  await search.fill("");
  await rows.nth(2).click();
  await expect(page).toHaveURL(NODE_CHAT);
  await expect(message(page)).toBeVisible();
  // The sheet of a phone is in front of the chat, so it goes.
  await expect(chats(page)).toBeVisible({ visible: !isMobile(testInfo) });
  await expect(log(page)).toBeVisible();
});

test("a keyboard is enough to pick an agent and to write to it", async ({ page }, testInfo) => {
  test.skip(isMobile(testInfo), "a phone has no keyboard of its own");
  await observe(page, { "issue:43": thread("running", 12) });
  await page.goto("/chat");
  await expect(composer(page)).toBeFocused();
  await expect(chats(page).getByRole("link", { name: /note store/ })).toBeVisible();
  for (let steps = 0; steps < 40; steps++) {
    await page.keyboard.press("Shift+Tab");
    if (await page.getByRole("searchbox").evaluate((field) => field === document.activeElement)) break;
  }
  await page.keyboard.type("note store");
  await expect(chats(page).getByRole("link")).toHaveCount(1);
  await page.keyboard.press("ArrowDown");
  await page.keyboard.press("ArrowDown");
  await expect(chats(page).getByRole("link")).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(message(page)).toBeFocused();
  const text = `By keyboard, ${testInfo.project.name}`;
  await page.keyboard.type(text);
  await page.keyboard.press("Enter");
  await expect(log(page).getByText(text)).toBeVisible();
  await expect(message(page)).toHaveValue("");
});

test("older conversations with the assistant can be opened again", async ({ page }) => {
  await page.goto("/chat");
  await expect(composer(page)).toBeEnabled();
  await say(page, "the first chat");
  await expect(page.getByText(`You said "the first chat" on ${CHAT}.`)).toBeVisible();
  await page.getByRole("button", { name: /^(Start a new|New) chat$/ }).click();
  await say(page, "the second chat");
  await expect(page.getByText(`You said "the second chat" on ${CHAT}.`)).toBeVisible();
  await openList(page);
  const saved = chats(page).getByRole("list", { name: "Saved chats" }).getByRole("button");
  await expect(saved).toHaveCount(2);
  await expect(saved.first()).toHaveAttribute("aria-current", "true");
  await saved.last().click();
  await expect(page.getByText(`You said "the first chat" on ${CHAT}.`)).toBeVisible();
  await expect(page.getByText('You said "the second chat"')).toHaveCount(0);
});

test("the log of an agent has most of the page", async ({ page }, testInfo) => {
  await page.goto(NODE_CHAT);
  await expect(message(page)).toBeVisible();
  const share = await page.evaluate(() => {
    const height = (selector: string) => document.querySelector(selector)?.getBoundingClientRect().height ?? 0;
    return height(".agent-log-scroller") / height(".chat-page");
  });
  expect(share).toBeGreaterThanOrEqual(0.6);
  // Nothing may move the page itself, as its header would be gone.
  expect(await page.getByRole("main").evaluate((main) => main.scrollHeight - main.clientHeight)).toBe(0);
  if (isMobile(testInfo)) return;
  await expect(page.getByRole("heading", { level: 1 })).toBeInViewport({ ratio: 1 });
});

test("the options of a question fill the field, and the user sends it", async ({ page }, testInfo) => {
  const question: ThreadQuestion = {
    id: "q",
    asked_at: ago(3),
    questions: [
      {
        header: "Storage",
        question: "Which store should keep the notes?",
        multi: false,
        options: [
          { label: "IndexedDB", description: "Works everywhere" },
          { label: "SQLite", description: "Faster" },
        ],
      },
    ],
  };
  await observe(page, { "issue:43": thread("asking", 3, question) });
  let posts = 0;
  page.on("request", (request) => {
    if (request.method() === "POST" && request.url().endsWith("/messages")) posts++;
  });
  await page.goto(NODE_CHAT);
  await expect(page.getByTestId("session-state")).toHaveText("Has a question");
  await expect(page.getByText("Which store should keep the notes?")).toBeVisible();
  await page.getByRole("button", { name: "SQLite" }).click();
  await expect(message(page)).toHaveValue("SQLite");
  await page.getByRole("button", { name: "IndexedDB" }).click();
  await expect(message(page)).toHaveValue("IndexedDB");
  await expect(page.getByRole("button", { name: "IndexedDB" })).toHaveAttribute("aria-pressed", "true");
  expect(posts).toBe(0);
  await shot(page, testInfo, "chat-question");
  const text = `IndexedDB for ${testInfo.project.name}`;
  await message(page).fill(text);
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await expect(log(page).getByText(text)).toBeVisible();
  expect(posts).toBe(1);
});

test("who may not write learns it before they type", async ({ page }, testInfo) => {
  let canWrite = false;
  await page.route("**/api/access", (route) =>
    route.fulfill({
      json: { can_write: canWrite, via: "tailnet", reason: canWrite ? null : "This login is not in KAIBA_OPERATORS." },
    }),
  );
  await page.goto(NODE_CHAT);
  await expect(page.getByTestId("no-access")).toContainText("This login is not in KAIBA_OPERATORS.");
  await expect(log(page)).toContainText("I start with a failing test");
  await expect(message(page)).toHaveCount(0);
  await expect(page.getByRole("button", { name: "Start voice input" })).toHaveCount(0);
  await shot(page, testInfo, "chat-no-access");
  canWrite = true;
  await page.getByRole("button", { name: "Check again" }).click();
  await expect(message(page)).toBeEnabled();
});

test.describe("the orchestrator", () => {
  const ORCHESTRATOR = `${CHAT}/orchestrator`;
  const TITLE = "Offline mode for the example app";
  const patchEpic = (page: Page, change: (detail: EpicDetail) => void) =>
    patchJson<EpicDetail>(page, `/api/epics/${EPIC}`, (detail) => {
      change(detail);
      return detail;
    });

  test("is the first of its epic, and can be read and written to", async ({ page }, testInfo) => {
    await observe(page, { "issue:43": thread("asking", 12) });
    await page.goto(CHAT);
    await openList(page);
    const first = chats(page).getByRole("region", { name: TITLE }).getByRole("link").first();
    await expect(first.locator("[data-agent-role]")).toHaveText("orchestrator");
    await first.click();
    await expect(page).toHaveURL(ORCHESTRATOR);
    await expect(page.getByRole("heading", { level: 1 })).toHaveText(TITLE);
    await expect(page.locator(".chat-header [data-agent-role]")).toHaveText("orchestrator");
    await expect(log(page)).toContainText("All four issues are merged, and the summary is published.");
    await expectNoOverflow(page);
    await shot(page, testInfo, "chat-orchestrator");

    const text = `Start the next wave, ${testInfo.project.name}`;
    await page.getByRole("textbox", { name: "Message to T3 Code" }).fill(text);
    await page.getByRole("button", { name: "Send", exact: true }).click();
    await expect(log(page).getByText(text)).toBeVisible();

    await page.getByRole("button", { name: "More about this chat" }).click();
    await expect(page.getByRole("menuitemradio")).toContainText("Runs this epic");
    // The details are those of a node.
    await expect(page.getByRole("menuitem", { name: "Details" })).toHaveCount(0);
    await expect(page.getByRole("menuitem", { name: "Open thread" })).toHaveAttribute("href", "t3-thread://v2/example/42");
    await page.getByRole("menuitem", { name: "Show on the canvas" }).click();
    await expect(page).toHaveURL(`/epics/${EPIC}/canvas`);
  });

  test("with a question needs somebody", async ({ page }) => {
    await patchEpic(page, ({ truth }) => {
      truth.epic = { status: "active", closed_at: null };
      truth.coordinator = { ...thread("asking", 5), role: "orchestrator", title: "orchestrator: wave 2" };
    });
    await page.goto(CHAT);
    await openList(page);
    const epic = chats(page).getByRole("region", { name: TITLE });
    await expect(epic.getByRole("link").first()).toHaveText(/^wave 2orchestratorHas a question5m$/);
    await expect(epic.getByRole("heading")).toContainText("1 need attention");
  });

  test("that nobody has found says so", async ({ page }) => {
    await patchEpic(page, ({ state }) => {
      delete state.epic.orchestrator_url;
    });
    await patchJson<EpicListResponse>(page, "/api/epics", ({ epics }) => ({
      epics: epics.map((epic) => ({ ...epic, orchestrator_url: null })),
    }));
    await page.route(`**/api/epics/${EPIC}/nodes/orchestrator/sessions`, (route) => route.fulfill({ json: { sessions: [] } }));
    await page.goto(ORCHESTRATOR);
    await expect(page.getByRole("heading", { name: "No orchestrator found" })).toBeVisible();
    await expect(page.getByRole("link", { name: "Open its thread" })).toHaveCount(0);
    await openList(page);
    await expect(chats(page).getByRole("link", { name: /Not found/ })).toHaveAttribute("aria-current", "page");
  });

  test("who takes over gets no answer that was meant for the one before", async ({ page }) => {
    const question: ThreadQuestion = {
      id: "q",
      asked_at: ago(1),
      questions: [{ header: "Wave", question: "Start wave 3?", multi: false, options: [{ label: "Yes", description: "Now" }] }],
    };
    let isOver = false;
    await patchEpic(page, ({ truth }) => {
      truth.epic = { status: "active", closed_at: null };
      truth.coordinator = thread("asking", 1, question);
    });
    await page.route(`**/api/epics/${EPIC}/nodes/orchestrator/sessions`, async (route) => {
      const response = await route.fetch();
      const { sessions } = (await response.json()) as NodeSessionsResponse;
      await route.fulfill({ json: { sessions: isOver ? sessions.map((each) => ({ ...each, id: "f".repeat(32) })) : sessions } });
    });
    await page.goto(ORCHESTRATOR);
    await expect(page.getByText("Start wave 3?")).toBeVisible();
    isOver = true;
    await page.getByRole("button", { name: /^Refresh/ }).click();
    await expect(page.getByTestId("chat-notice")).toContainText("no longer listed");
    await expect(page.getByText("Start wave 3?")).toHaveCount(0);
  });

  test("without a session Kaiba can read leads to its thread", async ({ page }) => {
    await page.route(`**/api/epics/${EPIC}/nodes/orchestrator/sessions`, (route) => route.fulfill({ json: { sessions: [] } }));
    await page.goto(ORCHESTRATOR);
    await expect(page.getByRole("link", { name: "Open its thread" })).toHaveAttribute("href", "t3-thread://v2/example/42");
  });
});

test.describe("the list of chats", () => {
  const list = (page: Page) => page.getByRole("complementary", { name: "All chats" });
  const edge = (page: Page) => page.getByRole("separator", { name: "Resize the list of chats" });
  const widthOf = async (page: Page) => Math.round((await list(page).boundingBox())?.width ?? 0);

  test("can be wider and narrower, and stays so", async ({ page }, testInfo) => {
    test.skip(isMobile(testInfo), "a phone has the list in a sheet");
    await page.setViewportSize({ width: 1600, height: 900 });
    await page.goto(NODE_CHAT);
    await expect(message(page)).toBeVisible();
    await expect.poll(() => widthOf(page)).toBe(288);
    const box = await edge(page).boundingBox();
    if (!box) throw new Error("The edge is not visible");
    const y = box.y + 200;
    await page.mouse.move(box.x + box.width / 2, y);
    await page.mouse.down();
    await page.mouse.move(box.x + box.width / 2 + 90, y, { steps: 5 });
    await page.mouse.up();
    await expect.poll(() => widthOf(page)).toBe(378);
    await page.reload();
    await expect(message(page)).toBeVisible();
    await expect.poll(() => widthOf(page)).toBe(378);
    await shot(page, testInfo, "chat-wide-list");
    // The keyboard does it, too, and never below what a row needs.
    await edge(page).focus();
    for (let steps = 0; steps < 20; steps++) await page.keyboard.press("ArrowLeft");
    await expect.poll(() => widthOf(page)).toBe(200);
    await expectNoOverflow(page);
  });

  test("leaves the chat enough room, and is a sheet where it cannot", async ({ page }, testInfo) => {
    test.skip(isMobile(testInfo), "a phone has the list in a sheet");
    await page.addInitScript(() => {
      localStorage.setItem("kaiba:chat:list-width", "420");
      localStorage.setItem("kaiba:epics:width", "384");
    });
    for (const width of [1440, 1100, 1000, 900, 800]) {
      await page.setViewportSize({ width, height: 800 });
      await page.goto(NODE_CHAT);
      await expect(message(page)).toBeVisible();
      // The list slides to its width.
      const room = async () => (await page.locator(".chat-main").boundingBox())?.width;
      await expect.poll(room, { message: `${width}` }).toBeGreaterThanOrEqual(384);
      await expect(page.getByRole("button", { name: "All chats" })).toHaveCount((await list(page).count()) === 0 ? 1 : 0);
      await expectNoOverflow(page);
      await shot(page, testInfo, `chat-at-${width}`);
    }
  });
});

test.describe("the state of this computer", () => {
  const button = (page: Page) => page.getByRole("button", { name: "World state" });
  const panel = (page: Page) => page.getByRole("region", { name: "World" });
  const row = (page: Page) => panel(page).getByRole("link", { name: /^CPU/ });

  test("comes with the pointer on a card, and goes with it", async ({ page }, testInfo) => {
    test.skip(isMobile(testInfo), "a finger does not hover");
    await page.goto(NODE_CHAT);
    await expect(message(page)).toBeFocused();
    const before = await page.locator(".chat-main").boundingBox();
    await button(page).hover();
    await expect(row(page)).toBeVisible();
    // It is above the chat, which neither moves nor loses the focus.
    expect(await page.locator(".chat-main").boundingBox()).toEqual(before);
    await expect(message(page)).toBeFocused();
    await shot(page, testInfo, "chat-world");
    await row(page).hover();
    await page.waitForTimeout(500);
    await expect(row(page)).toBeVisible();
    await message(page).hover();
    await expect(panel(page)).toHaveCount(0);
    await expect(message(page)).toBeFocused();

    await button(page).hover();
    await expect(row(page)).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(panel(page)).toHaveCount(0);
    await expect(message(page)).toBeFocused();
  });

  test("stays after a click, until Escape or a click elsewhere", async ({ page }, testInfo) => {
    test.skip(isMobile(testInfo), "a finger has a test of its own");
    await page.goto(CHAT);
    await expect(composer(page)).toBeEnabled();
    await button(page).hover();
    await expect(row(page)).toBeVisible();
    await button(page).click();
    await composer(page).hover();
    await page.waitForTimeout(500);
    await expect(row(page)).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(panel(page)).toHaveCount(0);
    await expect(composer(page)).toBeFocused();

    // The keyboard goes into the card, and back to its button.
    await button(page).press("Enter");
    await expect(panel(page).getByRole("button", { name: "Choose rows" })).toBeFocused();
    await page.keyboard.press("Escape");
    await expect(panel(page)).toHaveCount(0);
    await expect(button(page)).toBeFocused();

    // Its list of rows closes before it does.
    await page.keyboard.press("Enter");
    await expect(row(page)).toBeVisible();
    await panel(page).getByRole("button", { name: "Choose rows" }).click();
    await page.getByRole("menuitemcheckbox", { name: "CPU" }).click();
    await expect(row(page)).toHaveCount(0);
    await page.getByRole("menuitemcheckbox", { name: "CPU" }).click();
    await composer(page).hover({ force: true });
    await page.waitForTimeout(500);
    await page.keyboard.press("Escape");
    await expect(page.getByRole("menu")).toHaveCount(0);
    await expect(row(page)).toBeVisible();
    await composer(page).click();
    await expect(panel(page)).toHaveCount(0);
    await expect(composer(page)).toBeFocused();

    await button(page).click();
    await expect(row(page)).toBeVisible();
    await button(page).click();
    await expect(panel(page)).toHaveCount(0);
  });

  test("opens with a tap, and leads to the World page", async ({ page }, testInfo) => {
    test.skip(!isMobile(testInfo), "a mouse has tests of its own");
    await page.goto(NODE_CHAT);
    await button(page).tap();
    await expect(row(page)).toBeVisible();
    await expectNoOverflow(page);
    await shot(page, testInfo, "chat-world");
    await button(page).tap();
    await expect(panel(page)).toHaveCount(0);
    await button(page).tap();
    await expect(row(page)).toBeVisible();
    await page.touchscreen.tap(60, 500);
    await expect(panel(page)).toHaveCount(0);
    await button(page).tap();
    await row(page).tap();
    await expect(page).toHaveURL("/world?tab=host#world-cpu");
    await page.goBack();
    await expect(log(page)).toBeVisible();
    await expect(panel(page)).toHaveCount(0);
  });
});

test("an unknown node and a malformed address say so", async ({ page }) => {
  await page.goto(`/epics/${EPIC}/chat/release:v9.9.9`);
  await expect(page.getByRole("heading", { name: "Node not found" })).toBeVisible();
  await expect(page.getByText(`The epic ${EPIC} has no node release:v9.9.9.`)).toBeVisible();
  await page.goto(`/chat/${EPIC}`);
  await expect(page.getByRole("heading", { name: "Page not found" })).toBeVisible();
});

test.describe("an unknown epic", () => {
  test.use({ allowedProblems: [/status of 404/] });

  test("says so, and leads to the chat", async ({ page }) => {
    await page.goto("/chat/example-gone-1/issue:43");
    await expect(page.getByRole("heading", { name: "Epic not found" })).toBeVisible();
    await expect(page.getByText("Kaiba does not know an epic example-gone-1.")).toBeVisible();
    await page.getByRole("button", { name: "Go to the chat" }).click();
    await expect(page).toHaveURL(CHAT);
    await expect(composer(page)).toBeEnabled();
  });
});
