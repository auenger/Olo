// Olo Hub notification extension. Only observe blocking prompts and final outcomes.
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { execFile } from "node:child_process";
import { randomUUID } from "node:crypto";
import { join } from "node:path";

export default function olo(pi: ExtensionAPI) {
    let turn = "", call = "", reply = "", failed = false, standalone = false;
    let pending = Promise.resolve();

    function send(ctx: ExtensionContext, kind: string, text?: string) {
        const event = JSON.stringify({
            hook_event_name: kind, cwd: ctx.cwd, session_id: ctx.sessionManager.getSessionId(),
            turn_id: turn, tool_use_id: call || undefined, last_assistant_message: text,
        });
        // Prompt callbacks are not awaited by Pi. Preserve start/end ordering,
        // including when the user answers immediately or closes the CLI.
        pending = pending.then(() => new Promise<void>(resolve => {
            const child = execFile("/usr/bin/python3", ["-I", join(__dirname, "relay.py"), "pi"],
                { timeout: 1400 }, () => resolve());
            child.stdin?.on("error", () => {}).end(event);
        }));
        return pending;
    }

    pi.on("agent_start", async (_, ctx) => {
        if (turn) return; // Pi may continue the same task after a retry.
        turn = randomUUID();
        reply = "";
        failed = false;
        await send(ctx, "UserPromptSubmit");
    });
    pi.on("message_end", event => {
        const m = event.message;
        if (m.role !== "assistant") return;
        failed = m.stopReason === "error";
        reply = failed ? "" : m.content.map(b => b.type === "text" ? b.text : "").join("\n");
    });
    pi.on("ui_prompt_start", (event, ctx) => {
        standalone = !turn;
        if (standalone) turn = randomUUID();
        call = randomUUID();
        void send(ctx, event.kind === "confirm" ? "PermissionRequest" : "Question");
    });
    pi.on("ui_prompt_end", (_, ctx) => {
        if (!call) return;
        void send(ctx, "PostToolUse");
        call = "";
        if (standalone) {
            void send(ctx, "SessionEnd");
            turn = "";
            standalone = false;
        }
    });
    pi.on("agent_settled", async (event, ctx) => {
        if (!turn) return;
        const kind = event.aborted ? "Interrupt" : failed ? "StopFailure" : "Stop";
        const sent = send(ctx, kind, kind === "Stop" ? reply : undefined);
        turn = call = reply = "";
        await sent;
    });
    pi.on("session_shutdown", async (_, ctx) => {
        if (turn) await send(ctx, "SessionEnd");
        else await pending;
        turn = call = reply = "";
    });
}
