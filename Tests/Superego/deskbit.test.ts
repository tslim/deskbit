// Tests/Superego/test.sh stages this beside daemon.ts in a disposable Superego home.
import { mkdtempSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { DaemonApi, ThreadHooks, ThreadInfo } from "superego";
import { say, testDaemon, testThread } from "superego/testing";
import { afterEach, beforeEach, expect, it, vi } from "vitest";
import deskbit from "./daemon.ts";

const originalHome = process.env.HOME;
let home: string;
let directory: string;
let close: (() => void) | undefined;

beforeEach(() => {
    home = mkdtempSync(join(tmpdir(), "deskbit-"));
    process.env.HOME = home;
    directory = join(home, "Library/Application Support/Deskbit/Agents");
});

afterEach(() => {
    close?.();
    close = undefined;
    vi.useRealTimers();
    if (originalHome === undefined) delete process.env.HOME;
    else process.env.HOME = originalHome;
    rmSync(home, { recursive: true, force: true });
});

function records() {
    return readdirSync(directory).map(file => JSON.parse(readFileSync(join(directory, file), "utf8")));
}

function phases(...expected: string[]) {
    expect(records().map(record => record.phase).sort()).toEqual(expected.sort());
}

it("loads as an installed extension; the real daemon publishes an unread answer and clears it on archive", async () => {
    const daemon = await testDaemon({ extensions: [deskbit], model: [say("Private reply")] });
    try {
        const thread = await daemon.thread("Private question");
        await vi.waitFor(() => phases("waiting"));
        await daemon.dispatch("thread.archive", { thread: thread.id });
        phases();
    } finally {
        await daemon.close();
    }
});

// Control the list and clock to cover hook/list races without waiting on wall time.
async function session(threads: ThreadInfo[] = [], machine = "local") {
    vi.useFakeTimers();
    const controller = new AbortController();
    let hooks!: ThreadHooks;
    const list = vi.fn<() => Promise<ThreadInfo[]>>().mockResolvedValue(threads);
    const entry = { name: "deskbit", on: true };
    const cleanup = await deskbit.setup!({
        machine: { id: machine },
        signal: controller.signal,
        thread: (registered: ThreadHooks) => { hooks = registered; },
        threads: { list },
        extensions: () => [entry],
    } as unknown as DaemonApi);
    close = () => {
        controller.abort();
        cleanup?.();
    };
    return { hooks, list, entry };
}

function thread(id: string, state: ThreadInfo["status"]["state"], options: Partial<ThreadInfo> = {}) {
    return testThread({ id, status: { state }, ...options });
}

const poll = () => vi.advanceTimersByTimeAsync(3000);

it("publishes private, stable reports and follows questions, permissions, auth, unblocks and seen replies", async () => {
    const id = "../private/".repeat(20);
    const working = thread(id, "working");
    const { hooks, list } = await session([working]);
    const [record] = records();
    expect(record.id).toMatch(/^superego-[a-z0-9-]{1,71}$/);
    expect(record).toEqual({ id: record.id, phase: "running", pid: process.pid,
        timestamp: (Date.now() - Date.UTC(2001, 0, 1)) / 1000 });
    const path = join(directory, record.id + ".json");
    expect(statSync(directory).mode & 0o077).toBe(0);
    expect(statSync(path).mode & 0o777).toBe(0o600);
    await poll();
    expect(records()).toEqual([record]);
    for (const kind of ["question", "permission", "auth"] as const) {
        hooks.blocked!({ ...working, status: { state: "blocked", kind, msg: "Private prompt" } });
        phases("blocked");
        await poll();
        phases("running");
    }
    hooks.turnEnd!(thread(id, "done"));
    phases("waiting");
    expect(records()[0].id).toBe(record.id);
    list.mockResolvedValue([thread(id, "idle")]);
    await poll();
    phases();
});

it("counts active lanes but not quiet results, and only counts each board once", async () => {
    const quiet = { quiet: true, parent: "board" } as const;
    const board = thread("board", "done", { facts: { waiting: 3 } });
    const { list, entry } = await session([
        board, thread("a", "working", quiet), thread("b", "blocked", quiet),
        thread("c", "error", quiet), thread("d", "done", quiet),
        thread("e", "working", { hidden: true }), thread("f", "working", { archived: true }),
        thread("g", "done", { without: ["deskbit"] }), thread("h", "working", { copy: { at: 1 } }),
        thread("i", "blocked", { movedTo: { machine: "remote", thread: "other" } }),
    ]);
    phases("running", "blocked", "blocked");
    list.mockResolvedValue([thread("board", "idle", { facts: { waiting: 1 } }),
        thread("b", "blocked", { without: ["deskbit"] })]);
    await poll();
    phases("blocked");
    entry.on = false;
    await poll();
    phases();
    entry.on = true;
    await poll();
    phases("blocked");
});

it("keeps work visible during snooze and restores pending alerts on wake", async () => {
    const ask = thread("ask", "blocked");
    const reply = thread("reply", "done");
    const threads = [thread("work", "working"), ask, reply,
        thread("failure", "error"), thread("board", "idle", { facts: { waiting: 1 } })];
    const { hooks, list } = await session(threads);
    phases("running", "blocked", "waiting", "failed", "blocked");
    const snoozed = { at: Date.now() };
    list.mockResolvedValue(threads.map(t => ({ ...t, snoozed })));
    await poll();
    phases("running");
    hooks.blocked!({ ...ask, snoozed });
    hooks.turnEnd!({ ...reply, snoozed });
    phases("running");
    list.mockResolvedValue(threads);
    await poll();
    phases("running", "blocked", "waiting", "failed", "blocked");
});

it("retains reports across a failed list and retries a failed write", async () => {
    const working = thread("a", "working");
    const warning = vi.spyOn(console, "warn").mockImplementation(() => {});
    try {
        const { list } = await session([working]);
        list.mockRejectedValueOnce(new Error("unavailable"));
        await poll();
        phases("running");
        const path = join(directory, readdirSync(directory)[0]!);
        writeFileSync(path + ".tmp", "interrupted write");
        list.mockResolvedValue([thread("a", "done")]);
        await poll();
        phases("running");
        await poll();
        phases("waiting");
        expect(warning).toHaveBeenCalledTimes(1);
    } finally {
        warning.mockRestore();
    }
});

it("restores missing unchanged reports except for dismissed failures", async () => {
    await session([thread("a", "working"), thread("b", "blocked"), thread("c", "done"), thread("d", "error")]);
    phases("running", "blocked", "waiting", "failed");
    for (const file of readdirSync(directory)) rmSync(join(directory, file));
    await poll();
    phases("running", "blocked", "waiting");
    const restored = records();
    await poll();
    expect(records()).toEqual(restored);
    close!();
    await session([thread("d", "error")]);
    phases("failed");
});

it("leaves dismissed failures alone until a new turn", async () => {
    const failed = thread("a", "error");
    const { hooks } = await session([failed]);
    phases("failed");
    rmSync(join(directory, readdirSync(directory)[0]!));
    await poll();
    phases();
    hooks.turnStart!(thread("a", "working"));
    phases("running");
    hooks.turnEnd!(failed);
    phases("failed");
});

it("does not let a late list overwrite newer hooks, resurrect archives or write after teardown", async () => {
    const running = thread("a", "working");
    const done = thread("b", "done");
    const { hooks, list } = await session([running, done]);
    let resolve!: (threads: ThreadInfo[]) => void;
    list.mockReturnValueOnce(new Promise(r => { resolve = r; }));
    await poll();
    await poll();
    expect(list).toHaveBeenCalledTimes(2);
    hooks.archived!(done);
    hooks.blocked!(thread("a", "blocked"));
    resolve([running, done]);
    await Promise.resolve();
    phases("blocked");
    list.mockReturnValueOnce(new Promise(r => { resolve = r; }));
    await poll();
    close!();
    resolve([running]);
    await poll();
    phases();
    expect(list).toHaveBeenCalledTimes(3);
});

it("removes stale files only for this machine and refreshes ownership on startup", async () => {
    const active = thread("a", "working");
    await session([active]);
    const [name] = readdirSync(directory);
    close!();
    const path = join(directory, name!);
    writeFileSync(path, "stale");
    writeFileSync(path + ".tmp", "incomplete");
    const other = join(directory, "pi-session.json");
    writeFileSync(other, "unrelated");
    await session([active], "other");
    expect(readdirSync(directory)).toHaveLength(4);
    close!();
    await session([active]);
    expect(JSON.parse(readFileSync(path, "utf8")).pid).toBe(process.pid);
    close!();
    writeFileSync(path, "stale");
    await session();
    expect(readdirSync(directory)).toEqual(["pi-session.json"]);
});
