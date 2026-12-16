import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { randomUUID } from "node:crypto";
import { mkdirSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";

type Phase = "running" | "waiting" | "ready" | "failed";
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
        writeFileSync(temporary, JSON.stringify({ id, phase, timestamp }), { flag: "wx", mode: 0o600 });
        renameSync(temporary, path);
    } finally {
        rmSync(temporary, { force: true });
    }
}

export default function deskbit(pi: ExtensionAPI): void {
    let id: string | undefined;
    let activity: "running" | "waiting" | null = null;
    let result: "ready" | "failed" | null = null;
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

    pi.on("session_start", (_event, ctx) => {
        const project = basename(ctx.cwd).replace(/[^a-zA-Z0-9._-]+/g, "-").slice(0, 48);
        id = ["pi", project || "session", randomUUID().slice(0, 18)].join("-");
        activity = result = null;
    });

    pi.on("agent_start", (_event, ctx) => {
        activity ??= "running";
        result = null;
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

    pi.on("agent_before_settle", (event) => {
        result = event.outcome === "completed" ? "ready" : event.outcome === "error" ? "failed" : null;
    });

    pi.on("agent_settled", (event, ctx) => {
        if (!activity) return;
        activity = null;
        report(ctx, event.aborted ? null : result);
    });

    pi.on("session_shutdown", (_event, ctx) => {
        report(ctx, null);
        id = undefined;
    });
}
