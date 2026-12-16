import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, test } from "node:test";

const home = mkdtempSync(join(tmpdir(), "deskbit-pi-"));
const directory = join(home, "Library/Application Support/Deskbit/Agents");
const original = process.env.HOME;
process.env.HOME = home;
const { default: deskbit } = await import("../../Sources/Deskbit/Pi/deskbit.ts");
if (original === undefined) delete process.env.HOME;
else process.env.HOME = original;
after(() => {
    process.stdin.pause();
    rmSync(home, { recursive: true, force: true });
});

function session(t, mode = "tui") {
    const handlers = new Map();
    deskbit({ on: (event, handler) => handlers.set(event, handler) });
    const ctx = { mode, cwd: home };
    const emit = (event, fields = {}) => handlers.get(event)?.({ type: event, ...fields }, ctx);
    emit("session_start");
    t.after(() => emit("session_shutdown"));
    emit("agent_start");
    function finish(text, outcome = "completed") {
        emit("message_end", { message: { role: "assistant", content: [{ type: "text", text }] } });
        emit("agent_before_settle", { outcome });
        emit("agent_settled", { aborted: outcome === "aborted" });
    }
    return { emit, finish };
}

function states(...expected) {
    const records = readdirSync(directory).map(file => JSON.parse(readFileSync(join(directory, file))));
    assert.deepEqual(records.map(record => record.phase).sort(), expected.sort());
    for (const record of records) {
        assert.deepEqual(Object.keys(record).sort(), ["id", "phase", "pid", "timestamp"]);
        assert.equal(record.pid, process.pid);
    }
}

test("new replies wait for interaction, not focus loss or terminal chatter", t => {
    const { finish, emit } = session(t);
    const listeners = process.stdin.listenerCount("data");
    finish("Task complete.");
    states("waiting");
    for (const input of ["\x1b[O", "\x1b[<35;32;24M", "\x1b[12;48R", "\x1b[97;1:3u"]) {
        process.stdin.emit("data", input);
        states("waiting");
    }
    process.stdin.emit("data", Buffer.from("\x1b[I"));
    states();
    assert.equal(process.stdin.listenerCount("data"), listeners);
    for (const input of ["x", "\x1b[<64;10;11M", "\x1b[<0;10;11M"]) {
        emit("agent_start");
        finish("Done.");
        process.stdin.emit("data", input);
        states();
    }
});

test("questions and approvals still need an answer after focus", t => {
    const { emit, finish } = session(t);
    emit("ui_prompt_start");
    process.stdin.emit("data", "\x1b[I");
    states("waiting");
    emit("ui_prompt_end");
    states("running");
    finish("**Continue?**\n");
    process.stdin.emit("data", "\x1b[I");
    process.stdin.emit("data", "y");
    states("waiting");
    emit("agent_start");
    states("running");
    finish("", "aborted");
    states();
});

test("unread cleanup cannot clear later activity, failures or other sessions", t => {
    const { emit, finish } = session(t);
    finish("Done");
    states("waiting");
    emit("agent_start");
    process.stdin.emit("data", "a");
    states("running");
    finish("", "error");
    session(t, "rpc").finish("Done.");
    session(t, "print").finish("Continue?");
    session(t).finish("");
    states("failed");
    const other = session(t);
    other.finish("Done.");
    states("failed", "waiting");
    other.emit("session_shutdown");
    states("failed");
    process.stdin.emit("data", "a");
    states("failed");
});
