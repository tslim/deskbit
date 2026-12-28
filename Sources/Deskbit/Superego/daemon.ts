import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readdirSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { defineDaemonExtension, type ThreadInfo } from "superego";

type Phase = "running" | "blocked" | "waiting" | "failed";
const swiftReferenceDate = Date.UTC(2001, 0, 1);

function phase(thread: ThreadInfo): Phase | null {
    if (thread.hidden || thread.archived || thread.copy || thread.movedTo || thread.without?.includes("deskbit")) {
        return null;
    }
    const { state } = thread.status;
    if (state === "working") return "running";
    if (thread.snoozed) return null;
    if (state === "blocked") return "blocked";
    // A quiet lane's parent hears the result, but not in place of a user's answer.
    if (thread.quiet) return null;
    if (state === "error") return "failed";
    // Board questions can outlast the turn. Count the thread once, not each ask and its unread reply.
    const waiting = thread.facts?.waiting;
    if (typeof waiting === "number" && waiting > 0) return "blocked";
    return state === "done" ? "waiting" : null;
}

function hash(value: string): string {
    return createHash("sha256").update(value).digest("hex").slice(0, 16);
}

function publish(directory: string, id: string, phase: Phase | null): void {
    const path = join(directory, id + ".json");
    if (phase === null) {
        rmSync(path, { force: true });
        return;
    }

    mkdirSync(directory, { recursive: true, mode: 0o700 });
    const timestamp = (Date.now() - swiftReferenceDate) / 1000;
    const temporary = path + ".tmp";
    try {
        writeFileSync(temporary, JSON.stringify({ id, phase, timestamp, pid: process.pid }), { flag: "wx", mode: 0o600 });
        renameSync(temporary, path);
    } finally {
        rmSync(temporary, { force: true });
    }
}

export default defineDaemonExtension({
    name: "deskbit",
    title: "Deskbit",
    description: "Show local thread activity and requests for input on Deskbit.",
    version: "1.0.0",
    api: "^5.99",
    setup(superego) {
        const directory = join(homedir(), "Library", "Application Support", "Deskbit", "Agents");
        const prefix = `superego-${hash(superego.machine.id)}-`;
        const idFor = (thread: ThreadInfo) => prefix + hash(thread.id);
        const published = new Map<string, Phase | "stale">();
        let warned = false;

        function warn(): void {
            if (!warned) console.warn("Deskbit could not update the local agent status.");
            warned = true;
        }

        // Adopt only this machine's reports. Replace even matching phases to refresh the daemon PID.
        try {
            const own = new RegExp(`^(${prefix}[a-f0-9]{16})\\.json(\\.tmp)?$`);
            for (const file of readdirSync(directory, { withFileTypes: true })) {
                const match = own.exec(file.name);
                if (!file.isFile() || !match) continue;
                if (match[2]) rmSync(join(directory, file.name), { force: true });
                else published.set(match[1]!, "stale");
            }
        } catch (error) {
            if ((error as NodeJS.ErrnoException).code !== "ENOENT") warn();
        }

        function report(id: string, next: Phase | null): void {
            if ((published.get(id) ?? null) === next) {
                // Repair missing reports, but respect a dismissed failure until the next transition.
                if (!next || next === "failed" || existsSync(join(directory, id + ".json"))) return;
            }
            try {
                publish(directory, id, next);
                if (next === null) published.delete(id);
                else published.set(id, next);
                warned = false;
            } catch {
                warn(); // Leave the cache unchanged to retry on the next snapshot.
            }
        }

        function clearExcept(keep?: Set<string>): void {
            for (const id of published.keys()) {
                if (!keep?.has(id)) report(id, null);
            }
        }

        function disabled(): boolean {
            return superego.extensions().some(extension => extension.name === "deskbit" && !extension.on);
        }

        // Hooks run immediately, even during a list. Never undo them with an older snapshot.
        let duringList: Set<string> | undefined;
        function changed(thread: ThreadInfo, next = phase(thread)): void {
            if (superego.signal.aborted) return;
            const id = idFor(thread);
            duringList?.add(id);
            report(id, disabled() ? null : next);
        }
        superego.thread({
            turnStart: changed,
            blocked: changed,
            turnEnd: changed,
            archived: thread => changed(thread, null),
            unarchived: changed,
        });

        async function reconcile(): Promise<void> {
            if (duringList || superego.signal.aborted) return;
            const keep = new Set<string>();
            duringList = keep;
            try {
                if (disabled()) return clearExcept();
                const threads = await superego.threads.list();
                if (superego.signal.aborted) return;
                if (disabled()) return clearExcept();
                for (const thread of threads) {
                    const next = phase(thread);
                    if (!next) continue;
                    const id = idFor(thread);
                    if (!keep.has(id)) report(id, next);
                    keep.add(id);
                }
                clearExcept(keep);
            } catch {
                warn(); // A missed snapshot is not an empty one.
            } finally {
                duringList = undefined;
            }
        }

        // Snoozes, seen replies, answered prompts and the Settings switch have no matching thread hooks.
        void reconcile();
        const timer = setInterval(reconcile, 3000);
        timer.unref();
        return () => {
            clearInterval(timer);
            clearExcept();
        };
    },
});
