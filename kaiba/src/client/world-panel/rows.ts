import { formatGib, formatPercent, formatTempC, type SystemSnapshot } from "@pelen/kit/system";
import type { WorldCpuJob, WorldSnapshot } from "../../shared/contracts.ts";
import { type LoadLevel, loadLevel } from "../dashboard/load.ts";
import { formatElapsed } from "../dashboard/time.ts";
import type { TmpLevel } from "../dashboard/tmp.ts";
import { leaseClock, POSTGRES_LABELS, usageLines } from "../dashboard/world.ts";
import { threadsInUse, threadsInWords } from "../world/cpu-queue.ts";
import { agentsTotal, quotaPools } from "../world/order.ts";
import type { WorldPart } from "../world/parts.ts";

/** What a row is about. Each kind has its own icon and its own part of the World page. */
export type RowKind = WorldPart;

export interface PanelRow {
  /** One per row. A host can have more than one GPU, so their rows have a number. */
  id: string;
  kind: RowKind;
  name: string;
  /** Tells rows of the same kind apart. */
  hint?: string;
  source: "host" | "world";
  /** Whether the host has it. What it does not have is not offered. */
  has: boolean;
  /** Missing until the first reading. */
  value?: string;
  /** More than fits in the line. */
  detail?: string;
  /** What the meter shows, from 0 to 100. */
  percent?: number;
  level?: LoadLevel;
  /** Says in words what `level` warns about. */
  warning?: string;
}

export interface Readings {
  host: SystemSnapshot | undefined;
  /** Whether nobody can read the host, so that waiting for its first reading is no use. */
  hostLost: boolean;
  /** The names of the GPUs of the last visit. They hold the place of their rows until the first reading. */
  lastGpus: readonly string[] | undefined;
  world: WorldSnapshot | undefined;
  worldLost: boolean;
  /** Depends on the level before, see `tmpLevel`. */
  tmp: TmpLevel | undefined;
  /** The time of the server. */
  now: number;
}

/** The kinds that show until the user decides otherwise. */
const SHOWN_AT_FIRST: readonly RowKind[] = ["cpu", "ram", "disk", "gpu"];

const UNKNOWN = "Unknown";
const LEVEL_WORDS: Record<LoadLevel, string> = { warning: "High", critical: "Critical" };

/**
 * Every row there is, in the order of the panel. The GPUs come after the other parts that show at first,
 * as their number is only known from the first reading, and then no other row has to move.
 */
export function panelRows(readings: Readings): PanelRow[] {
  return [...hostRows(readings), ...worldRows(readings)];
}

/** What the user chose, by the ID of the row. A row that is not in it is as it was at first. */
export type Choice = Readonly<Record<string, boolean>>;

/** A row that somebody chose stays when its reading is gone. Otherwise it could not be given up. */
export const isOffered = (row: PanelRow, choice: Choice): boolean =>
  row.has || choice[row.id] === true;

export const isShown = (row: PanelRow, choice: Choice): boolean =>
  choice[row.id] ?? (row.has && SHOWN_AT_FIRST.includes(row.kind));

/** All of a row in one line, for who cannot see its icon, its meter and its color. */
export function rowInWords(row: PanelRow, isOld: boolean): string {
  const name = row.hint ? `${row.name} ${row.hint}` : row.name;
  if (row.value === undefined) return `${name}: loading`;
  return [`${name}: ${row.value}`, row.detail, row.warning, isOld && "old reading"]
    .filter(Boolean)
    .join(", ");
}

function hostRows({ host, hostLost, lastGpus }: Readings): PanelRow[] {
  const row = (kind: RowKind, name: string, more: Partial<PanelRow> = {}): PanelRow => ({
    id: kind,
    kind,
    name,
    source: "host",
    has: true,
    ...(hostLost ? { value: UNKNOWN } : {}),
    ...more,
  });
  const gpuRows = (names: readonly string[], of: (index: number) => [load: object, vram: object] = () => [{}, {}]) => {
    const rows = names.map((_, index) => {
      // More than one needs a number. The name of the card is in the words of the row, and so its tooltip.
      const name = names.length > 1 ? `GPU ${index + 1}` : "GPU";
      const [load, vram] = of(index);
      return [
        row("gpu", name, { id: `gpu:${index}`, ...load }),
        row("gpu-memory", name, { id: `gpu-memory:${index}`, hint: "VRAM", ...vram }),
      ] as const;
    });
    return [...rows.map(([load]) => load), ...rows.map(([, vram]) => vram)];
  };
  if (!host) {
    // Without a visit before, one GPU is the best guess. A host that cannot be read promises none.
    const names = lastGpus ?? (hostLost ? [] : [""]);
    return [row("cpu", "CPU"), row("ram", "RAM"), row("disk", "Disk"), ...gpuRows(names)];
  }

  const { cpu, memory, disks, gpus } = host;
  // The fullest one is the one that matters.
  const disk = [...disks].sort((a, b) => filled(b.usedBytes, b.totalBytes) - filled(a.usedBytes, a.totalBytes))[0];
  return [
    row("cpu", "CPU", {
      ...load(cpu.usagePercent),
      ...(cpu.temperatureC === undefined ? {} : { detail: formatTempC(cpu.temperatureC) }),
    }),
    row("ram", "RAM", {
      ...load(filled(memory.usedBytes, memory.totalBytes)),
      detail: sizes(memory.usedBytes, memory.totalBytes),
    }),
    row("disk", "Disk", {
      has: disk !== undefined,
      value: UNKNOWN,
      ...(disk && {
        ...load(filled(disk.usedBytes, disk.totalBytes)),
        detail: `${formatGib(disk.availableBytes, 0)} free on ${disk.mount}`,
        ...(disks.length > 1 ? { hint: disk.mount } : {}),
      }),
    }),
    ...gpuRows(
      gpus.map(({ name }) => name),
      (index) => {
        const gpu = gpus[index];
        if (!gpu) return [{}, {}];
        const { name, temperatureC, vramUsedBytes, vramTotalBytes } = gpu;
        const temperature = temperatureC === undefined ? "" : `, ${formatTempC(temperatureC)}`;
        return [
          { ...load(gpu.utilizationPercent), detail: `${name}${temperature}` },
          {
            has: vramTotalBytes > 0,
            value: UNKNOWN,
            ...(vramTotalBytes > 0 && {
              ...load(filled(vramUsedBytes, vramTotalBytes)),
              detail: `${name}, ${sizes(vramUsedBytes, vramTotalBytes)}`,
            }),
          },
        ];
      },
    ),
  ];
}

function worldRows({ world, worldLost, tmp: tmpLevel, now }: Readings): PanelRow[] {
  const row = (kind: RowKind, name: string, more: Partial<PanelRow>): PanelRow => ({
    id: kind,
    kind,
    name,
    source: "world",
    has: false,
    ...(world || worldLost ? { value: UNKNOWN } : {}),
    ...more,
  });
  const of = (read: (world: WorldSnapshot) => Partial<PanelRow> | null) => (world && read(world)) ?? {};
  return [
    row("cpu-queue", "CPU queue", of((snapshot) => cpuQueue(snapshot, now))),
    row("emulators", "Emulators", of(emulators)),
    row(
      "tmp",
      "/tmp",
      of(
        ({ tmp }) =>
          tmp && {
            has: true,
            ...percentage(tmp.used_percent),
            detail: sizes(tmp.used_bytes, tmp.total_bytes),
            ...warn(tmpLevel, tmpLevel && LEVEL_WORDS[tmpLevel]),
          },
      ),
    ),
    row(
      "agents",
      "Agents",
      of(({ agents }) => {
        const { running } = agentsTotal(agents);
        return running === null ? null : { has: true, value: running === 0 ? "None" : `${running} running` };
      }),
    ),
    row(
      "leases",
      "Leases",
      of(({ leases }) => {
        const stale = leases.filter((lease) => leaseClock(lease, now).stale).length;
        if (leases.length === 0) return { has: true, value: "None" };
        if (stale === 0) return { has: true, value: `${leases.length} held` };
        return { has: true, value: `${leases.length} held, ${stale} stale`, ...warn("warning") };
      }),
    ),
    row(
      "postgres",
      "Postgres",
      of(({ postgres }) => ({
        has: postgres !== "unknown",
        value: POSTGRES_LABELS[postgres],
        ...warn(postgres === "rejecting" ? "warning" : postgres === "no-response" ? "critical" : undefined),
      })),
    ),
    row("quota", "AI quota", of((snapshot) => quota(snapshot, now))),
  ];
}

/** A full queue is what it is for, so it is no warning. */
function cpuQueue({ cpu }: WorldSnapshot, now: number): Partial<PanelRow> | null {
  if (!cpu) return null;
  const inUse = threadsInUse(cpu);
  const named = (state: WorldCpuJob["state"], of: (job: WorldCpuJob) => string) =>
    cpu.jobs.filter((job) => job.state === state).map((job) => `${job.name} (${of(job)})`);
  const running = named("running", (job) => threadsInWords(job.threads ?? 0));
  const waiting = named("waiting", (job) => formatElapsed(now - Date.parse(job.since)));
  return {
    has: true,
    value: waiting.length > 0 ? `${inUse}/${cpu.capacity}, ${waiting.length} waiting` : `${inUse}/${cpu.capacity}`,
    percent: Math.min(100, filled(inUse, cpu.capacity)),
    detail: [
      `${inUse} of ${threadsInWords(cpu.capacity)} in use`,
      running.length > 0 && `running: ${running.join(", ")}`,
      waiting.length > 0 && `waiting: ${waiting.join(", ")}`,
    ]
      .filter(Boolean)
      .join("; "),
  };
}

function emulators({ observed }: WorldSnapshot): Partial<PanelRow> | null {
  const devices = observed.find((entry) => entry.class === "emulators")?.devices;
  if (!devices) return null;
  if (devices.length === 0) return { has: true, value: "None" };
  // As on the World page: an unclear holder is no warning.
  const loose = devices.filter(({ unheld }) => unheld !== null && unheld !== "unclear").length;
  if (loose === 0) return { has: true, value: `${devices.length} running` };
  return { has: true, value: `${devices.length}, ${loose} unheld`, ...warn("warning") };
}

function quota({ quota }: WorldSnapshot, now: number): Partial<PanelRow> | null {
  const pools = quotaPools(quota, now);
  if (pools.length === 0) return null;
  const exhausted = pools.filter(({ state }) => state === "exhausted").length;
  if (exhausted > 0) {
    return { has: true, value: `${exhausted} of ${pools.length} exhausted`, ...warn("warning") };
  }
  const used = Math.max(0, ...pools.flatMap(({ pool }) => usageLines(pool, now).map((line) => line.usedPercent)));
  const level = loadLevel(used);
  const value = level ? `${Math.round(used)}% used` : `${pools.length} usable`;
  return { has: true, value, ...warn(level, level && LEVEL_WORDS[level]) };
}

const filled = (used: number, total: number) => (total > 0 ? (used / total) * 100 : 0);
const sizes = (used: number, total: number) => `${formatGib(used)} of ${formatGib(total, 0)}`;
const percentage = (percent: number) => ({
  value: formatPercent(percent, 0),
  percent: Math.min(100, Math.max(0, percent)),
});
const warn = (level: LoadLevel | undefined, warning?: string): Partial<PanelRow> =>
  level ? { level, ...(warning ? { warning } : {}) } : {};

function load(percent: number): Partial<PanelRow> {
  const level = loadLevel(percent);
  return { ...percentage(percent), ...warn(level, level && LEVEL_WORDS[level]) };
}
