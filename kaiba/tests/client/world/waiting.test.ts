import { describe, expect, test } from "bun:test";
import {
  circles,
  rowInWords,
  thing,
  waitingRows,
  waitsForCapacity,
  waitsForLease,
  waitsForWorkload,
} from "../../../src/client/world/waiting.ts";
import type { WaitResource, WorldSnapshot, WorldWait } from "../../../src/shared/contracts.ts";
import { FIXTURES, readJson } from "../../fixtures.ts";
import {
  agent,
  aGpu,
  aLease,
  CARD,
  circleWorld,
  emulator,
  gateWait,
  GIB,
  graphicsCard,
  heldLease,
  hostWorld,
  minutesAgo,
  NOW,
  workload,
} from "../gate.ts";

const golden = (await readJson(`${FIXTURES}/world.json`)) as WorldSnapshot;
const rowsOf = (waits: WorldWait[], change: Partial<WorldSnapshot> = {}) =>
  waitingRows(hostWorld({ waits, ...change }));
/** `a > lock > b` for a chain: who waits, for what, and who has it. */
const chains = (waits: WorldWait[]) =>
  rowsOf(waits).map(({ links }) =>
    links
      .map(({ agent: { owner }, holders }) => `${owner} > ${holders.map((holder) => holder.owner).join("+")}`)
      .join(", "),
  );
const migration = aLease({ class: "repo-migration" });

describe("the rows", () => {
  test("are one for each wait, the oldest first", () => {
    const waits = [
      gateWait("late", emulator(), ["x"], { since: minutesAgo(1) }),
      gateWait("early", aLease(), ["y"], { since: minutesAgo(9) }),
      gateWait("middle", migration, ["z"], { since: minutesAgo(5) }),
    ];
    expect(rowsOf(waits).map(({ id }) => id)).toEqual(["early", "middle", "late"]);
    expect(waits[0]?.id).toBe("late");
  });

  test("of the same moment keep one order", () => {
    const waits = [gateWait("b", emulator(), ["x"]), gateWait("a", emulator(), ["x"])];
    expect(rowsOf(waits).map(({ id }) => id)).toEqual(["a", "b"]);
    expect(rowsOf(waits.toReversed()).map(({ id }) => id)).toEqual(["a", "b"]);
  });

  test("leave out the waits of a circle, which has a block of its own", () => {
    const world = circleWorld();
    world.waits.push(gateWait("c", emulator(), ["x"]));
    expect(waitingRows(world).map(({ id }) => id)).toEqual(["c"]);
  });
});

describe("a chain", () => {
  test("goes on with what the holder waits for", () => {
    expect(
      chains([
        gateWait("a", emulator(), ["b"], { since: minutesAgo(3) }),
        gateWait("b", aLease(), ["c"], { since: minutesAgo(2) }),
        gateWait("c", migration, ["d"], { since: minutesAgo(1) }),
      ]),
    ).toEqual(["a > b, b > c, c > d", "b > c, c > d", "c > d"]);
  });

  test("names the holder last that it goes on with, and says that others wait too", () => {
    const [row] = rowsOf([
      gateWait("a", emulator(), ["b", "busy", "c"], { since: minutesAgo(9) }),
      gateWait("b", aLease(), ["x"], { since: minutesAgo(2) }),
      gateWait("c", migration, ["y"], { since: minutesAgo(3) }),
    ]);
    // The one that waits for the longest time.
    expect(row?.links[0]?.holders.map(({ owner, also }) => [owner, also])).toEqual([
      ["b", "waits"],
      ["busy", null],
      ["c", null],
    ]);
    expect(row?.links[1]?.agent.owner).toBe("c");
  });

  test("of an agent that has one of the emulators itself never follows that agent", () => {
    const [row] = rowsOf([gateWait("a", emulator(), ["a", "b"])]);
    expect(row?.links).toHaveLength(1);
    expect(row?.links[0]?.holders).toMatchObject([
      { owner: "a", isSelf: true, also: null },
      { owner: "b", isSelf: false, also: null },
    ]);
  });

  test("ends when it comes back to an agent", () => {
    // Both could be stuck for a moment, before the gate says so.
    const waits = [
      gateWait("a", emulator(), ["b"], { since: minutesAgo(3) }),
      gateWait("b", aLease(), ["a"], { since: minutesAgo(2) }),
    ];
    expect(chains(waits)).toEqual(["a > b, b > a", "b > a, a > b"]);
  });

  test("ends at a circle, and says so", () => {
    const world = circleWorld();
    world.waits.push(gateWait("c", aLease(), ["b"]));
    const [row] = waitingRows(world);
    expect(row?.links).toHaveLength(1);
    expect(row?.links[0]?.holders).toMatchObject([{ owner: "b", also: "circle" }]);
  });

  test("is not drawn again for the next one who waits for the same agent", () => {
    const waits = [
      gateWait("a", emulator(), ["b"], { since: minutesAgo(9) }),
      gateWait("c", emulator(), ["b"], { since: minutesAgo(8) }),
      gateWait("b", aLease(), ["x"], { since: minutesAgo(1) }),
    ];
    expect(chains(waits)).toEqual(["a > b, b > x", "c > b", "b > x"]);
    expect(rowsOf(waits)[1]?.links[0]?.holders[0]?.also).toBe("waits");
  });

  test("has a limit", () => {
    const names = [..."abcdefghij"];
    const waits = names.map((name, index) =>
      gateWait(name, aLease({ scope: `example/${name}` }), [names[index + 1] ?? "end"], {
        since: minutesAgo(30 - index),
      }),
    );
    const [first] = rowsOf(waits);
    expect(first?.links).toHaveLength(4);
    expect(first?.links.at(-1)?.holders[0]?.also).toBe("waits");
  });

  test("tells agents with the same name in two epics apart", () => {
    const waits = [
      gateWait("a", emulator(), [], { blocked_by: [{ owner: "child:1", epic_id: "example-app-1" }] }),
      gateWait("child:1", aLease(), ["x"], { epic_id: "example-app-2" }),
    ];
    expect(rowsOf(waits).find(({ id }) => id === "a")?.links).toHaveLength(1);
  });
});

describe("the place in the line", () => {
  test("is there when several wait for the same thing", () => {
    const places = rowsOf([
      gateWait("a", emulator(), ["x"], { since: minutesAgo(9) }),
      gateWait("b", aLease(), ["x"], { since: minutesAgo(8) }),
      gateWait("c", emulator(), ["x"], { since: minutesAgo(7) }),
      gateWait("d", aLease({ scope: "example/other" }), ["x"], { since: minutesAgo(6) }),
    ]).map(({ id, place }) => [id, place]);
    expect(places).toEqual([
      ["a", { at: 1, of: 2 }],
      ["b", null],
      ["c", { at: 2, of: 2 }],
      ["d", null],
    ]);
  });

  test("is one line for using and for changing a workload, on any card", () => {
    const rows = rowsOf([
      gateWait("a", aGpu("example-chat"), ["x"], { since: minutesAgo(9), reason: "change" }),
      gateWait("b", aGpu("example-chat", { type: "change", pool: "0000:02:00.0" }), ["x"]),
      gateWait("c", aGpu("example-render"), ["x"]),
    ]);
    expect(rows.map(({ place }) => place)).toEqual([{ at: 1, of: 2 }, { at: 2, of: 2 }, null]);
  });

  test("is one line for the memory of a card", () => {
    const room = { reason: "no-room" } as const;
    const rows = rowsOf([
      gateWait("a", aGpu("example-1"), ["x"], { ...room, since: minutesAgo(9) }),
      gateWait("b", aGpu("example-2"), ["x"], room),
      gateWait("c", aGpu("example-3", { pool: "0000:02:00.0" }), ["x"], room),
    ]);
    expect(rows.map(({ place }) => place)).toEqual([{ at: 1, of: 2 }, { at: 2, of: 2 }, null]);
  });
});

describe("words", () => {
  const sentence = (wait: WorldWait, more: WorldWait[] = []) => {
    const row = rowsOf([wait, ...more]).find(({ id }) => id === wait.id);
    return row && rowInWords(row, NOW);
  };

  test("say the whole chain, how long, and the place", () => {
    const first = gateWait("a", emulator(), ["b", "c"], { since: minutesAgo(25) });
    const more = [
      gateWait("c", aLease(), ["d"]),
      gateWait("e", emulator(), ["b"], { since: minutesAgo(1) }),
    ];
    expect(sentence(first, more)).toBe(
      "a has been waiting for an Android emulator for 25m, held by b and c. c waits for the release lock of example/app, held by d. Place 1 of 2 in line.",
    );
  });

  test("name the epic of an agent", () => {
    const wait = gateWait("child:1", aLease(), [], {
      epic_id: "example-app-42",
      blocked_by: [{ owner: "child:2", epic_id: "example-app-42" }],
    });
    expect(sentence(wait)).toBe(
      "child:1 (example-app-42) has been waiting for the release lock of example/app for 5m, held by child:2 (example-app-42).",
    );
  });

  test("say that it is free, and that the agent will ask again", () => {
    expect(rowsOf([gateWait("a", aLease(), [])])[0]?.links[0]?.free).toBe("Free now, the agent will ask again");
    expect(sentence(gateWait("a", aLease(), []))).toBe(
      "a has been waiting for the release lock of example/app for 5m. Free now, the agent will ask again.",
    );
  });

  test("never call it free when there is only no room", () => {
    for (const [resource, reason] of [
      [aLease({ class: "heavy-tmp-db", scope: null, need_bytes: 2 * GIB }), "space"],
      [aGpu("example-render", { need_bytes: 12 * GIB }), "no-room"],
    ] as const) {
      const [row] = rowsOf([gateWait("a", resource, [], { reason })]);
      expect(row?.links[0]?.free).toBe("No agent is in the way, but there may be too little room");
    }
  });

  test("say who waits too, and who is in a circle", () => {
    const world = circleWorld();
    world.waits.push(gateWait("c", emulator(), ["b", "c"]));
    const [row] = waitingRows(world);
    expect(row && rowInWords(row, NOW)).toBe(
      "c has been waiting for an Android emulator for 5m, held by b, which is part of a circle and itself.",
    );
  });

  test("never call a turn free, as the agent before it may have it now", () => {
    const [row] = rowsOf([gateWait("a", emulator(), [], { reason: "turn" })]);
    expect(row?.links[0]?.free).toBe("Nobody is before it any more, the agent will ask again");
  });

  test("say who asked first when it is only a turn", () => {
    const [row] = rowsOf([
      gateWait("a", emulator(), ["b"], { reason: "turn", since: minutesAgo(1) }),
      gateWait("b", emulator(), []),
    ]).filter(({ id }) => id === "a");
    expect(row?.links).toHaveLength(1);
    expect(row?.links[0]).toMatchObject({ word: "after", holders: [{ owner: "b", also: null }] });
  });

  test("have a name for everything that one can wait for", () => {
    const gpus = [graphicsCard([])];
    const of = (resource: WaitResource, reason: WorldWait["reason"]) => {
      const { name, detail, goal, held } = thing(resource, reason, gpus);
      return [name, detail, goal, held];
    };
    expect(of(emulator(), "full")).toEqual([
      "Android emulator", "any", "for an Android emulator", "an Android emulator",
    ]);
    expect(of(emulator("emulator-5554"), "device")).toEqual([
      "Android emulator", "emulator-5554", "for the Android emulator emulator-5554", "the Android emulator emulator-5554",
    ]);
    expect(of(aLease({ class: "heavy-tmp-db", scope: null, need_bytes: 2 * GIB }), "space")).toEqual([
      "Temp database", "2.0 GiB", "for a temp database of 2.0 GiB", "a temp database of 2.0 GiB",
    ]);
    expect(of(migration, "full")).toEqual([
      "Migration lock", "example/app", "for the migration lock of example/app", "the migration lock of example/app",
    ]);
    expect(of(aGpu("example-chat"), "change")).toEqual([
      "example-chat", "on Example GPU", "for example-chat", "example-chat",
    ]);
    expect(of(aGpu("example-chat", { type: "change" }), "in-use")).toEqual([
      "example-chat", "to change it", "to change example-chat", "example-chat",
    ]);
    expect(of(aGpu("example-chat", { need_bytes: 12 * GIB }), "no-room")).toEqual([
      "example-chat", "12.0 GiB on Example GPU", "for 12.0 GiB on Example GPU for example-chat", "example-chat",
    ]);
  });
});

describe("a circle", () => {
  test("has each agent with what it holds and wants, and who has to release what", () => {
    const [circle, ...others] = circles(circleWorld({ a: 3, b: 4 }));
    expect(others).toEqual([]);
    expect(circle).toMatchObject({
      id: "a",
      since: minutesAgo(3),
      steps: [
        { agent: { owner: "a" }, holds: ["example-chat"], wants: { name: "Release lock" }, since: minutesAgo(3) },
        {
          agent: { owner: "b" },
          holds: ["the release lock of example/app"],
          wants: { name: "example-chat", detail: "to change it" },
          since: minutesAgo(4),
        },
      ],
      release: "a has to release example-chat",
    });
  });

  test("is as old as the last wait that it needs", () => {
    expect(circles(circleWorld({ a: 40, b: 2 }))[0]?.since).toBe(minutesAgo(2));
  });

  test("that two agents report is one", () => {
    const world = circleWorld();
    const [b, a] = world.waits as [WorldWait, WorldWait];
    b.deadlock = { cycle: a.deadlock?.cycle.toReversed() ?? [], release: [aLease()] };
    expect(circles(world)).toHaveLength(1);
  });

  test("also has an agent of which the gate knows no wait", () => {
    const world = circleWorld();
    world.waits = world.waits.filter(({ id }) => id === "a");
    expect(circles(world)[0]?.steps[1]).toMatchObject({ agent: { owner: "b" }, since: null });
  });

  test("names the workloads that take the room", () => {
    const world = circleWorld();
    const [, a] = world.waits as [WorldWait, WorldWait];
    const room = aGpu("example-upscale", { need_bytes: 12 * GIB });
    a.resource = room;
    a.reason = "no-room";
    if (a.deadlock?.cycle[0]) a.deadlock.cycle[0].resource = room;
    world.gpus = [graphicsCard([workload("example-chat", ["a"]), workload("example-render", ["b"])])];
    const [circle] = circles(world);
    expect(circle?.steps[0]?.wants.detail).toBe("12.0 GiB on Example GPU");
    expect(circle?.steps[1]?.holds).toEqual(["example-render"]);
  });

  test("can ask for several releases", () => {
    const world = circleWorld();
    world.waits[1]?.deadlock?.release.push(emulator("emulator-5554"));
    expect(circles(world)[0]?.release).toBe(
      "a has to release example-chat and the Android emulator emulator-5554",
    );
  });

  test("says which emulator an agent has, and not the one that was asked for", () => {
    const wanted = emulator("emulator-5556");
    const held = emulator("emulator-5554");
    const cycle = [
      { ...agent("a"), resource: wanted },
      { ...agent("b"), resource: aLease() },
    ];
    const world = hostWorld({
      leases: [
        heldLease("b", { class: "emulators", scope: null, device: held.device }),
        heldLease("a"),
      ],
      waits: [
        gateWait("b", aLease(), ["a"]),
        gateWait("a", wanted, ["b"], { deadlock: { cycle, release: [aLease()] } }),
      ],
    });
    expect(circles(world)[0]?.steps[1]?.holds).toEqual(["the Android emulator emulator-5554"]);
    // Once it has both, only the named one is in the way.
    world.leases.push(heldLease("b", { class: "emulators", scope: null, slot: 1, device: wanted.device }));
    expect(circles(world)[0]?.steps[1]?.holds).toEqual(["the Android emulator emulator-5556"]);
  });

  test("of one agent alone is one, too", () => {
    const resource = emulator();
    const deadlock = { cycle: [{ ...agent("a"), resource }], release: [emulator("emulator-5554")] };
    const world = hostWorld({
      leases: [heldLease("a", { class: "emulators", scope: null, device: "emulator-5554" })],
      waits: [gateWait("a", resource, ["a"], { deadlock })],
    });
    expect(circles(world)[0]?.steps).toMatchObject([
      { agent: { owner: "a" }, holds: ["the Android emulator emulator-5554"] },
    ]);
  });

  test("says everything in one sentence", () => {
    expect(circles(circleWorld())[0]?.sentence).toBe(
      "These agents wait for each other: a holds example-chat and waits for the release lock of example/app. b holds the release lock of example/app and waits to change example-chat. a has to release example-chat.",
    );
  });

  test("of the contract reads well", () => {
    const [circle] = circles(golden);
    expect(circle?.release).toBe("child:44 (example-app-42) has to release Example-Chat-35B");
    const [row, ...others] = waitingRows(golden);
    expect(others).toEqual([]);
    expect(row && rowInWords(row, NOW)).toBe(
      "child:43 (example-app-42) has been waiting for 12.0 GiB on Example Dedicated GPU for example-upscale for 35m, VRAM held by child:45 (example-app-42) and example-batch.",
    );
  });
});

describe("how many wait", () => {
  const phone = { class: "emulators", scope: null } as const;

  test("for a lease", () => {
    const leases = [
      heldLease("x", { ...phone, slot: 0, device: "emulator-5554" }),
      heldLease("y", { ...phone, slot: 1, device: "emulator-5556" }),
      heldLease("gone", { ...phone, slot: 2, stale: true }),
      heldLease("x"),
    ];
    const waits = [
      gateWait("a", emulator(), ["x", "y"]),
      gateWait("b", emulator("emulator-5554"), ["x"], { reason: "device" }),
      gateWait("c", emulator(), ["a"], { reason: "turn" }),
    ];
    expect(leases.map((lease) => waitsForLease(lease, waits))).toEqual([2, 1, 0, 0]);
  });

  test("for every lease of a full class, also when one emulator was named", () => {
    const leases = ["x", "y", "z"].map((owner, slot) =>
      heldLease(owner, { ...phone, slot, device: `emulator-${5554 + 2 * slot}` }),
    );
    const waits = [gateWait("a", emulator("emulator-5560"), ["x", "y", "z"])];
    expect(leases.map((lease) => waitsForLease(lease, waits))).toEqual([1, 1, 1]);
  });

  test("for a class that has something free", () => {
    const waits = [
      gateWait("a", emulator(), []),
      gateWait("b", aLease(), []),
      gateWait("c", aLease({ scope: "example/other" }), ["x"]),
    ];
    const taken = ["emulators", "repo-release:example/other"];
    expect(waitsForCapacity("emulators", taken, waits)).toBe(1);
    expect(waitsForCapacity("repo-release:example/other", taken, waits)).toBe(1);
    // The gate lists a repo only while it holds the lock, so a free lock is in no row of its own.
    expect(waitsForCapacity("repo-release", [], waits)).toBe(2);
    expect(waitsForCapacity("repo-migration", taken, waits)).toBe(0);
  });

  test("for a workload, by its name or for the room that it takes", () => {
    const chat = workload("example-chat", ["x"]);
    const render = workload("example-render", ["y"]);
    const waits = [
      gateWait("a", aGpu("example-chat", { type: "change", pool: "0000:02:00.0" }), ["x"]),
      gateWait("b", aGpu("example-upscale"), ["y"], { reason: "no-room" }),
      gateWait("c", aGpu("example-chat"), ["x"], { reason: "no-room", ...agent("c") }),
    ];
    expect(waitsForWorkload(chat, CARD, waits)).toBe(2);
    expect(waitsForWorkload(render, CARD, waits)).toBe(1);
    expect(waitsForWorkload(render, "0000:02:00.0", waits)).toBe(0);
    expect(waitsForWorkload(workload("example-idle"), CARD, waits)).toBe(0);
  });
});
