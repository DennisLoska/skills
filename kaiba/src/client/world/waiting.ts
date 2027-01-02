import type {
  LeaseClass,
  WaitResource,
  WorldGpu,
  WorldGpuWorkload,
  WorldLease,
  WorldSnapshot,
  WorldWait,
} from "../../shared/contracts.ts";
import { holderLabel, memorySize } from "../dashboard/gpu.ts";
import { elapsedSince } from "../lib/waits.ts";

// Who waits at `epic-gate`, for what, and who has it. Only the server knows who is in the way, so nothing
// here decides that again. It brings the waits into an order and into words.

type Agent = Pick<WorldWait, "owner" | "epic_id">;
type Reason = WorldWait["reason"];
type World = Pick<WorldSnapshot, "waits" | "leases" | "gpus">;

/** What somebody waits for. */
export interface Thing {
  name: string;
  detail: string;
  /** Behind "waits": "for the release lock of example/app". */
  goal: string;
  /** Behind "holds" and "has to release". */
  held: string;
}

export interface Holder extends Agent {
  /** An agent can wait for a second one of what it has already. */
  isSelf: boolean;
  /** It waits as well, and this row does not say for what. Or it is part of a circle. */
  also: "waits" | "circle" | null;
}

/** An agent, what it waits for, and who has that. */
export interface Link {
  agent: Agent;
  wants: Thing;
  /** Between the thing and the holders. */
  word: string;
  /** The last one is the agent of the next link. */
  holders: Holder[];
  /** What to say when nobody has it. */
  free: string | null;
}

export interface WaitingRow {
  /** That of the wait. */
  id: string;
  since: string;
  /** Null when nobody else waits for the same thing. */
  place: { at: number; of: number } | null;
  links: Link[];
}

export interface Circle {
  /** That of the wait whose agent has to release something. */
  id: string;
  /** From here on, every agent of it waits. */
  since: string;
  /** Each one waits for the next, and the last one for the first, which has to release something. */
  steps: {
    agent: Agent;
    holds: string[];
    wants: Thing;
    /** Null when the gate has no wait of it, as an older one writes none for a change. */
    since: string | null;
  }[];
  /** "child:44 has to release example-chat" */
  release: string;
  sentence: string;
}

/** An agent that follows the rules lets go of something before this. */
export const CIRCLE_ALERT_MS = 2 * 60_000;
export const LONG_WAIT_MS = 30 * 60_000;
/** A longer chain goes on in the rows of the others. */
const MAX_LINKS = 4;

const WORDS: Record<Reason, string> = {
  device: "held by",
  full: "held by",
  space: "space held by",
  "no-room": "VRAM held by",
  change: "changed by",
  loading: "being loaded by",
  "in-use": "used by",
  turn: "after",
};

const LEASE_WORDS: Record<LeaseClass, { name: string; held: string }> = {
  emulators: { name: "Android emulator", held: "an Android emulator" },
  "heavy-tmp-db": { name: "Temp database", held: "a temp database" },
  "repo-release": { name: "Release lock", held: "the release lock" },
  "repo-migration": { name: "Migration lock", held: "the migration lock" },
};

export const listed = (items: readonly string[]): string =>
  items.length < 2 ? (items[0] ?? "") : `${items.slice(0, -1).join(", ")} and ${items.at(-1)}`;

const keyOf = ({ owner, epic_id: epicId }: Agent) => JSON.stringify([owner, epicId]);
const isSame = (a: Agent, b: Agent) => a.owner === b.owner && a.epic_id === b.epic_id;

/** The oldest first, and always in the same order. */
const byAge = (waits: readonly WorldWait[]) =>
  [...waits].sort((a, b) => (`${a.since} ${a.id}` < `${b.since} ${b.id}` ? -1 : 1));

export function thing(
  resource: WaitResource,
  reason: Reason | null,
  gpus: readonly WorldGpu[] | null,
): Thing {
  if (resource.kind === "lease") return leaseThing(resource);
  const { target, pool, need_bytes: need } = resource;
  if (resource.type === "change") {
    return { name: target, detail: "to change it", goal: `to change ${target}`, held: target };
  }
  const card = gpus?.find(({ id }) => id === pool)?.name ?? `GPU ${pool}`;
  if (reason !== "no-room" || need === null) {
    return { name: target, detail: `on ${card}`, goal: `for ${target}`, held: target };
  }
  const room = `${memorySize(need)} on ${card}`;
  return { name: target, detail: room, goal: `for ${room} for ${target}`, held: target };
}

function leaseThing({
  class: leaseClass,
  scope,
  device,
  need_bytes: need,
}: Pick<WorldLease, "class" | "scope" | "device" | "need_bytes">): Thing {
  const { name, held: words } = LEASE_WORDS[leaseClass];
  let held = words;
  if (device !== null) held = `the ${name} ${device}`;
  else if (scope !== null) held += ` of ${scope}`;
  else if (need !== null) held += ` of ${memorySize(need)}`;
  const detail = device ?? scope ?? (need === null ? "any" : memorySize(need));
  return { name, detail, goal: `for ${held}`, held };
}

/** Whoever waits for the same thing is in one line. */
function lineOf({ resource, reason }: WorldWait): string {
  if (resource.kind === "lease") {
    return JSON.stringify([resource.class, resource.scope, resource.device]);
  }
  // Loading something needs room on one card, and a program can be on two of them.
  return JSON.stringify(reason === "no-room" ? ["room", resource.pool] : ["gpu", resource.target]);
}

function placeOf(wait: WorldWait, waits: readonly WorldWait[]): WaitingRow["place"] {
  const line = byAge(waits.filter((other) => lineOf(other) === lineOf(wait)));
  return line.length > 1 ? { at: line.indexOf(wait) + 1, of: line.length } : null;
}

/** The waits that keep a circle closed. */
function waitsOf({ deadlock }: WorldWait, waits: readonly WorldWait[]): (WorldWait | undefined)[] {
  return (deadlock?.cycle ?? []).map((step) =>
    waits.find(
      (wait) => isSame(wait, step) && JSON.stringify(keyOfThing(wait)) === JSON.stringify(keyOfThing(step)),
    ),
  );
}

/** Without the size, which says nothing about who is in the way. */
const keyOfThing = ({ resource }: Pick<WorldWait, "resource">) =>
  resource.kind === "lease"
    ? [resource.class, resource.scope, resource.device]
    : [resource.type, resource.pool, resource.target];

/** The ids of all waits that are part of a circle. */
export function waitsInCircles(waits: readonly WorldWait[]): ReadonlySet<string> {
  const reports = waits.filter(({ deadlock }) => deadlock);
  return new Set(
    reports.flatMap((wait) => [wait.id, ...waitsOf(wait, waits).flatMap((found) => found?.id ?? [])]),
  );
}

/** One row for each wait, the oldest first. Those of a circle are in `circles`. */
export function waitingRows({ waits, gpus }: World): WaitingRow[] {
  const inCircle = waitsInCircles(waits);
  const stuck = new Set(
    waits.flatMap(({ deadlock }) => deadlock?.cycle ?? []).map((agent) => keyOf(agent)),
  );
  const open = byAge(waits.filter(({ id }) => !inCircle.has(id)));
  const oldestOf = new Map<string, WorldWait>();
  for (const wait of open) if (!oldestOf.has(keyOf(wait))) oldestOf.set(keyOf(wait), wait);
  /** What a row of somebody else who waits for the same agent says already. */
  const told = new Set<string>();

  function chainOf(first: WorldWait): Link[] {
    const links: Link[] = [];
    const seen: Agent[] = [];
    let wait: WorldWait | undefined = first;
    while (wait) {
      const { reason, blocked_by: blockers }: WorldWait = wait;
      const agent: Agent = { owner: wait.owner, epic_id: wait.epic_id };
      seen.push(agent);
      // Who only asked first has a row further up, and the agent itself is the start of this one.
      const waitOf = (holder: Agent) =>
        reason === "turn" || isSame(holder, agent) ? undefined : oldestOf.get(keyOf(holder));
      const [next] = byAge(
        blockers
          .filter((holder) => !stuck.has(keyOf(holder)) && !seen.some((one) => isSame(one, holder)))
          .flatMap((holder) => waitOf(holder) ?? []),
      );
      const isTold = links.length === 0 && next !== undefined && told.has(next.id);
      const followed: WorldWait | undefined =
        isTold || links.length + 1 === MAX_LINKS ? undefined : next;
      if (links.length === 0 && followed) told.add(followed.id);
      const isFollowed = (holder: Agent) => followed !== undefined && isSame(holder, followed);
      links.push({
        agent,
        wants: thing(wait.resource, reason, gpus),
        word: WORDS[reason],
        holders: [
          ...blockers.filter((holder) => !isFollowed(holder)),
          ...blockers.filter(isFollowed),
        ].map((holder) => ({
          ...holder,
          isSelf: isSame(holder, agent),
          also: stuck.has(keyOf(holder))
            ? "circle"
            : waitOf(holder) && !isFollowed(holder)
              ? "waits"
              : null,
        })),
        free: blockers.length > 0 ? null : freeText(reason),
      });
      wait = followed;
    }
    return links;
  }

  return open.map((wait) => ({
    id: wait.id,
    since: wait.since,
    place: placeOf(wait, waits),
    links: chainOf(wait),
  }));
}

function freeText(reason: Reason): string {
  if (reason === "space" || reason === "no-room") {
    return "No agent is in the way, but there may be too little room";
  }
  // The one before it may have taken it.
  if (reason === "turn") return "Nobody is before it any more, the agent will ask again";
  return "Free now, the agent will ask again";
}

/** The circles that the gate found, the oldest first. */
export function circles(world: World): Circle[] {
  const { waits, gpus } = world;
  const found = new Map<string, Circle>();
  for (const wait of byAge(waits)) {
    if (!wait.deadlock) continue;
    const { cycle, release } = wait.deadlock;
    // Two agents can have been told about the same one.
    const key = cycle.map((step) => keyOf(step) + JSON.stringify(keyOfThing(step))).sort().join();
    if (found.has(key)) continue;
    const own = waitsOf(wait, waits);
    const steps = cycle.map((step, index): Circle["steps"][number] => {
      const before = cycle.at(index - 1) ?? step;
      return {
        agent: { owner: step.owner, epic_id: step.epic_id },
        holds:
          index === 0
            ? release.map((resource) => thing(resource, null, gpus).held)
            : heldBy(step, before.resource, world),
        wants: thing(step.resource, own[index]?.reason ?? null, gpus),
        since: own[index]?.since ?? null,
      };
    });
    const releases = `${holderLabel(wait)} has to release ${listed(steps[0]?.holds ?? [])}`;
    const each = steps.map(
      ({ agent, holds, wants }) => `${holderLabel(agent)} holds ${listed(holds)} and waits ${wants.goal}.`,
    );
    const start = steps.length > 1 ? "These agents wait for each other" : "This agent waits for itself";
    found.set(key, {
      id: wait.id,
      since: steps.reduce((last, { since }) => (since !== null && since > last ? since : last), wait.since),
      steps,
      release: releases,
      sentence: `${start}: ${each.join(" ")} ${releases}.`,
    });
  }
  return [...found.values()];
}

/** What `agent` has of `resource`. For room on a card, these are the workloads that take it. */
function heldBy(agent: Agent, resource: WaitResource, { leases, gpus }: World): string[] {
  let held: string[];
  if (resource.kind === "lease") {
    const all = leases.filter(
      (lease) => !lease.stale && isSame(lease, agent) && isLeaseOf(lease, resource),
    );
    // Without a free slot, any other emulator is in the way as well.
    const named = all.filter(({ device }) => device !== null && device === resource.device);
    held = (named.length > 0 ? named : all).map((lease) => leaseThing(lease).held);
  } else {
    const cards = gpus ?? [];
    const claimed = (workloads: readonly WorldGpuWorkload[]) =>
      workloads.filter((workload) => hasClaim(workload, agent)).map(({ name }) => name);
    held = claimed(cards.flatMap(({ workloads }) => workloads)).filter((name) => name === resource.target);
    if (held.length === 0) {
      held = claimed(cards.find(({ id }) => id === resource.pool)?.workloads ?? []);
    }
  }
  return held.length > 0 ? [...new Set(held)] : [thing(resource, null, gpus).held];
}

const hasClaim = ({ uses, change }: WorldGpuWorkload, agent: Agent) =>
  uses.some((use) => isSame(use, agent)) || (change !== null && isSame(change, agent));

const isLeaseOf = (lease: WorldLease, resource: Extract<WaitResource, { kind: "lease" }>) =>
  lease.class === resource.class && lease.scope === resource.scope;

/** The whole row for a screen reader. `now` is the time of the server. */
export function rowInWords({ links, since, place }: WaitingRow, now: number): string {
  const sentences = links.map(({ agent, wants, word, holders, free }, index) => {
    const start =
      index === 0
        ? `${holderLabel(agent)} has been waiting ${wants.goal} for ${elapsedSince(since, now)}`
        : `${holderLabel(agent)} waits ${wants.goal}`;
    return free === null ? `${start}, ${heldInWords({ word, holders })}.` : `${start}. ${free}.`;
  });
  if (place) sentences.push(`Place ${place.at} of ${place.of} in line.`);
  return sentences.join(" ");
}

const ALSO_WORDS = { waits: ", which waits too", circle: ", which is part of a circle" } as const;

/** "held by child:44 and example-batch" */
export const heldInWords = ({ word, holders }: Pick<Link, "word" | "holders">): string =>
  `${word} ${listed(
    holders.map((holder) => {
      const name = holder.isSelf ? "itself" : holderLabel(holder);
      return holder.also ? `${name}${ALSO_WORDS[holder.also]}` : name;
    }),
  )}`;

/** How many wait for what `lease` has. */
export const waitsForLease = (lease: WorldLease, waits: readonly WorldWait[]): number =>
  lease.stale
    ? 0
    : waits.filter(
        ({ resource, reason, blocked_by: blockers }) =>
          resource.kind === "lease" &&
          reason !== "turn" &&
          isLeaseOf(lease, resource) &&
          (reason !== "device" || lease.device === resource.device) &&
          blockers.some((agent) => isSame(agent, lease)),
      ).length;

/**
 * How many wait for a class, by the key of its gauge. `keys` has those of all gauges: a repo has its
 * own only while somebody holds the lock there, and the others count for the class.
 */
export const waitsForCapacity = (
  key: string,
  keys: readonly string[],
  waits: readonly WorldWait[],
): number =>
  waits.filter(({ resource }) => {
    if (resource.kind !== "lease") return false;
    const own = resource.scope === null ? resource.class : `${resource.class}:${resource.scope}`;
    return key === own || (key === resource.class && !keys.includes(own));
  }).length;

/** How many wait for a workload on the card `pool`, or for the room that it takes there. */
export const waitsForWorkload = (
  workload: WorldGpuWorkload,
  pool: string,
  waits: readonly WorldWait[],
): number =>
  waits.filter(({ resource, reason, blocked_by: blockers }) => {
    if (resource.kind !== "gpu") return false;
    if (reason !== "no-room") return resource.target === workload.name;
    return resource.pool === pool && blockers.some((agent) => hasClaim(workload, agent));
  }).length;
