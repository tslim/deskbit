import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { randomUUID } from "node:crypto";
import { mkdirSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";

type Phase = "running" | "waiting" | "failed";
const directory = join(homedir(), "Library", "Application Support", "Deskbit", "Agents");
const swiftReferenceDate = Date.UTC(2001, 0, 1);

function publish(id: string, phase: Phase | null): void {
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

function isInteraction(data: string): boolean {
    if (!data) return false;
    if (!data.startsWith("\x1b")) return true;
    if (data === "\x1b[I" || data.startsWith("\x1b[200~")) return true;
    const mouse = /^\x1b\[<(\d+);\d+;\d+M$/.exec(data);
    if (mouse) return (Number(mouse[1]) & 32) === 0;
    return /^\x1b\[(?:\d+(?:;\d+(?::[12])?)?u|[ABCDHF]|\d+~)$/.test(data);
}

export default function deskbit(pi: ExtensionAPI): void {
    let id: string | undefined;
    let activity: "running" | "waiting" | null = null;
    let reply: "none" | "unread" | "question" | "failed" = "none";
    let stopReading: (() => void) | undefined;
    let warned = false;

    function report(ctx: ExtensionContext, phase: Phase | null): void {
        if (!id) return;
        try {
            publish(id, phase);
            warned = false;
        } catch {
            if (!warned && ctx.hasUI) {
                warned = true;
                ctx.ui.notify("Deskbit could not update the local agent status.", "warning");
            }
        }
    }

    // Fullscreen Pi consumes focus and mouse events before extension key handlers.
    function waitForRead(ctx: ExtensionContext): void {
        const onInput = (input: string | Buffer) => {
            if (!isInteraction(input.toString())) return;
            stopReading?.();
            report(ctx, null);
        };
        process.stdin.on("data", onInput);
        stopReading = () => {
            process.stdin.off("data", onInput);
            stopReading = undefined;
        };
    }

    pi.on("session_start", (_event, ctx) => {
        const project = basename(ctx.cwd).replace(/[^a-zA-Z0-9._-]+/g, "-").slice(0, 48);
        id = ["pi", project || "session", randomUUID().slice(0, 18)].join("-");
        activity = null;
        reply = "none";
    });

    pi.on("agent_start", (_event, ctx) => {
        stopReading?.();
        activity ??= "running";
        reply = "none";
        report(ctx, activity);
    });

    pi.on("ui_prompt_start", (_event, ctx) => {
        if (activity !== "running") return;
        activity = "waiting";
        report(ctx, activity);
    });

    pi.on("ui_prompt_end", (_event, ctx) => {
        if (activity !== "waiting") return;
        activity = "running";
        report(ctx, activity);
    });

    pi.on("message_end", ({ message }, ctx) => {
        if (ctx.mode !== "tui" || message.role !== "assistant") return;
        reply = "none";
        for (const part of message.content) {
            if (part.type !== "text" || !part.text.trim()) continue;
            reply = /[?？][\s*_'”"’)\]]*$/.test(part.text) ? "question" : "unread";
        }
    });

    pi.on("agent_before_settle", (event) => {
        if (event.outcome === "error") reply = "failed";
    });

    pi.on("agent_settled", (event, ctx) => {
        if (!activity) return;
        activity = null;
        if (event.aborted || reply === "none") {
            report(ctx, null);
        } else if (reply === "failed") {
            report(ctx, "failed");
        } else {
            report(ctx, "waiting");
            if (reply === "unread") waitForRead(ctx);
        }
    });

    pi.on("session_shutdown", (_event, ctx) => {
        stopReading?.();
        report(ctx, null);
        id = undefined;
    });
}
