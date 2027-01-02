import { describe, expect, test } from "bun:test";
import type { SystemSnapshot } from "@pelen/kit/system";
import {
  type Choice,
  isOffered,
  isShown,
  type PanelRow,
  panelRows,
  type Readings,
  rowInWords,
} from "../../../src/client/world-panel/rows.ts";
import type { WorldCpuJob, WorldSnapshot } from "../../../src/shared/contracts.ts";
import { FIXTURES, readJson } from "../../fixtures.ts";
import { BUSY } from "../cpu-queue.ts";

const world = (await readJson(`${FIXTURES}/world.json`)) as WorldSnapshot;
const GIB = 1024 ** 3;
const gpu = (name: string, change = {}) => ({
  index: 0,
  name,
  vendor: "nvidia" as const,
  utilizationPercent: 40,
  vramUsedBytes: 8 * GIB,
  vramTotalBytes: 32 * GIB,
  ...change,
});
const host: SystemSnapshot = {
  timestamp: Date.parse(world.ts),
  platform: "linux",
  uptimeSec: 1,
  cpu: { usagePercent: 37.4, cores: [], loadAvg: [0, 0, 0], temperatureC: 61 },
  memory: {
    totalBytes: 128 * GIB,
    usedBytes: 80 * GIB,
    freeBytes: 48 * GIB,
    cachedBytes: 0,
    swapTotalBytes: 0,
    swapUsedBytes: 0,
  },
  gpus: [gpu("NVIDIA GeForce RTX 5090"), gpu("AMD Radeon 8060S Graphics")],
  disks: [{ mount: "/", totalBytes: 100 * GIB, usedBytes: 70 * GIB, availableBytes: 30 * GIB }],
};
const readings = (change: Partial<Readings> = {}): Readings => ({
  host,
  hostLost: false,
  lastGpus: undefined,
  world,
  worldLost: false,
  tmp: undefined,
  now: Date.parse(world.ts),
  ...change,
});
const rowsOf = (change: Partial<Readings> = {}) => panelRows(readings(change));
const row = (id: string, change: Partial<Readings> = {}): PanelRow => {
  const found = rowsOf(change).find((each) => each.id === id);
  if (!found) throw new Error(`No row ${id}`);
  return found;
};
const shown = (change: Partial<Readings> = {}, choice: Choice = {}) =>
  rowsOf(change).filter((each) => isShown(each, choice)).map(({ id }) => id);
const offered = (change: Partial<Readings> = {}, choice: Choice = {}) =>
  rowsOf(change).filter((each) => isOffered(each, choice)).map(({ id }) => id);
const withWorld = (change: Partial<WorldSnapshot>) => ({ world: { ...world, ...change } });

describe("which rows there are", () => {
  test("at first CPU, RAM, disk and every GPU, and all others on request", () => {
    expect(shown()).toEqual(["cpu", "ram", "disk", "gpu:0", "gpu:1"]);
    expect(offered()).toEqual([
      ...["cpu", "ram", "disk", "gpu:0", "gpu:1", "gpu-memory:0", "gpu-memory:1"],
      ...["emulators", "tmp", "agents", "leases", "postgres", "quota"],
    ]);
  });

  test("a choice counts for its own row only", () => {
    expect(shown({}, { "gpu:1": false, quota: true, gone: true })).toEqual([
      ...["cpu", "ram", "disk", "gpu:0", "quota"],
    ]);
  });

  test("a host without a GPU offers none", () => {
    const without = { host: { ...host, gpus: [] } };
    expect(shown(without)).toEqual(["cpu", "ram", "disk"]);
    expect(offered(without).filter((id) => id.startsWith("gpu"))).toEqual([]);
    // Not even while it is read again, as the last visit has found none.
    expect(shown({ host: undefined, lastGpus: [] })).toEqual(["cpu", "ram", "disk"]);
  });

  test("a GPU that does not report its memory has no row for it", () => {
    const change = { host: { ...host, gpus: [gpu("Example", { vramTotalBytes: 0, vramUsedBytes: 0 })] } };
    expect(offered(change)).toContain("gpu:0");
    expect(offered(change)).not.toContain("gpu-memory:0");
  });

  test("what the host does not have is not offered", () => {
    const change = withWorld({
      observed: [{ class: "emulators", devices: null }],
      tmp: null,
      postgres: "unknown",
      quota: [],
      agents: world.agents.map(({ provider }) => ({ provider, running: null })),
    });
    expect(offered(change).slice(7)).toEqual(["leases"]);
    // Somebody who chose it can still see that, and give it up.
    expect(offered(change, { tmp: true })).toContain("tmp");
    expect(row("tmp", change).value).toBe("Unknown");
  });

  test("before the first reading the rows of the last visit hold their place", () => {
    const empty = { host: undefined, world: undefined };
    expect(shown(empty)).toEqual(["cpu", "ram", "disk", "gpu:0"]);
    expect(shown({ ...empty, lastGpus: ["A", "B"] })).toEqual(["cpu", "ram", "disk", "gpu:0", "gpu:1"]);
    expect(shown(empty, { tmp: true })).toContain("tmp");
    expect(row("cpu", empty).value).toBeUndefined();
    expect(row("cpu", { ...empty, hostLost: true }).value).toBe("Unknown");
    expect(shown({ ...empty, hostLost: true })).toEqual(["cpu", "ram", "disk"]);
  });
});

describe("what a row says", () => {
  test("percentages in whole numbers, with the sizes behind them", () => {
    expect(row("cpu")).toMatchObject({ value: "37%", percent: 37.4, detail: "61°C" });
    expect(row("ram")).toMatchObject({ value: "63%", detail: "80.0 GiB of 128 GiB" });
    expect(row("disk")).toMatchObject({ value: "70%", detail: "30 GiB free on /" });
    expect(row("gpu:0")).toMatchObject({ name: "GPU 1", value: "40%" });
    expect(row("gpu-memory:1")).toMatchObject({ name: "GPU 2", hint: "VRAM", value: "25%" });
  });

  test("the fullest of several disks", () => {
    const disks = [...host.disks, { mount: "/data", totalBytes: 100, usedBytes: 95, availableBytes: 5 }];
    expect(row("disk", { host: { ...host, disks } })).toMatchObject({
      hint: "/data",
      value: "95%",
      level: "critical",
    });
  });

  test("warns from the limits of the hardware cards on, and in words", () => {
    const at = (usagePercent: number) => row("cpu", { host: { ...host, cpu: { ...host.cpu, usagePercent } } });
    expect(at(74.9).level).toBeUndefined();
    expect(at(75)).toMatchObject({ level: "warning", warning: "High" });
    expect(at(90)).toMatchObject({ level: "critical", warning: "Critical" });
    // Temp space is full earlier, and its level depends on the one before.
    expect(row("tmp").level).toBeUndefined();
    expect(row("tmp", { tmp: "critical" })).toMatchObject({ level: "critical", warning: "Critical" });
  });

  test("counts of the world, as on its page", () => {
    expect(row("emulators")).toMatchObject({ value: "2, 1 unheld", level: "warning" });
    expect(row("agents").value).toBe("3 running");
    expect(row("leases")).toMatchObject({ value: "4 held, 1 stale", level: "warning" });
    expect(row("postgres").value).toBe("Accepting");
    expect(row("quota")).toMatchObject({ value: "1 of 3 exhausted", level: "warning" });
  });

  test("a lease gets stale with the time, without a new snapshot", () => {
    const later = Date.parse(world.ts) + 20 * 60_000;
    expect(row("leases", { now: later }).value).toBe("4 held, 2 stale");
  });

  test("nothing in use is a word, never a zero", () => {
    const change = withWorld({
      observed: [{ class: "emulators", devices: [] }],
      leases: [],
      agents: world.agents.map(({ provider }) => ({ provider, running: 0 })),
    });
    for (const id of ["emulators", "leases", "agents"]) expect(row(id, change).value).toBe("None");
  });

  test("the CPU queue says what runs, what waits and for how long, and has no row without a queue", () => {
    expect(row("cpu-queue").has).toBe(false);
    const [, job, , , line] = BUSY.jobs as [WorldCpuJob, WorldCpuJob, WorldCpuJob, WorldCpuJob, WorldCpuJob];
    const now = Date.parse(line.since) + 3 * 60_000;
    const cpu = { ...BUSY, used: 8, jobs: [job, line] };
    expect(row("cpu-queue", { world: { ...world, cpu }, now })).toMatchObject({
      has: true,
      value: "12/24, 1 waiting",
      percent: 50,
      detail: "12 of 24 threads in use; running: bunx playwright (8 threads); waiting: a-build-script-with-a-long-name (3m)",
    });
    const full = row("cpu-queue", { world: { ...world, cpu: { ...cpu, used: 24, outside: 0, jobs: [job] } } });
    expect(full).toMatchObject({ value: "24/24", percent: 100 });
    expect(full.level).toBeUndefined();
  });

  test("an unclear holder of an emulator is no warning", () => {
    const device = { name: "a", serial: null, started_at: null, holder: null, unheld: "unclear" as const };
    const change = withWorld({ observed: [{ class: "emulators", devices: [device] }] });
    expect(row("emulators", change)).toMatchObject({ value: "1 running" });
    expect(row("emulators", change).level).toBeUndefined();
  });

  test("a quota that is nearly used up says how far", () => {
    const quota = world.quota.filter(({ state }) => state === "available");
    expect(row("quota", withWorld({ quota })).value).toBe("1 usable");
    const nearly = quota.map((pool) => ({
      ...pool,
      usage: pool.usage?.map((limit) => ({ ...limit, used_percent: 91 })),
    }));
    expect(row("quota", withWorld({ quota: nearly }))).toMatchObject({ value: "91% used", level: "critical" });
  });

  test("postgres warns when it takes no connection", () => {
    expect(row("postgres", withWorld({ postgres: "rejecting" })).level).toBe("warning");
    expect(row("postgres", withWorld({ postgres: "no-response" })).level).toBe("critical");
  });

  test("all of it in one line", () => {
    // The full name of a card is only in the words, which are also the tooltip.
    expect(rowInWords(row("gpu:0"), false)).toBe("GPU 1: 40%, NVIDIA GeForce RTX 5090");
    expect(rowInWords(row("gpu-memory:1"), false)).toBe(
      "GPU 2 VRAM: 25%, AMD Radeon 8060S Graphics, 8.0 GiB of 32 GiB",
    );
    expect(rowInWords(row("leases"), true)).toBe("Leases: 4 held, 1 stale, old reading");
    expect(rowInWords(row("cpu", { host: undefined }), false)).toBe("CPU: loading");
    const hot = { ...host, cpu: { ...host.cpu, usagePercent: 99 } };
    expect(rowInWords(row("cpu", { host: hot }), false)).toBe("CPU: 99%, 61°C, Critical");
  });
});

describe("names of GPUs and of the temp space", () => {
  const names = (change: Partial<Readings> = {}) =>
    rowsOf(change)
      .filter(({ id }) => id.startsWith("gpu") || id === "tmp")
      .map(({ name, hint }) => (hint ? `${name} ${hint}` : name));

  test("one GPU needs no number, and its memory is VRAM", () => {
    expect(names({ host: { ...host, gpus: [gpu("NVIDIA GeForce RTX 5090")] } })).toEqual(["GPU", "GPU VRAM", "/tmp"]);
  });

  test("more GPUs are numbered, and no row shows the name of a card", () => {
    expect(names()).toEqual(["GPU 1", "GPU 2", "GPU 1 VRAM", "GPU 2 VRAM", "/tmp"]);
    expect(names({ host: undefined, lastGpus: ["A", "B"] })).toEqual(names());
  });
});
