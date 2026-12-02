/**
 * memory-vault: sync pi-memory's files across machines through one private git repository.
 *
 * pi-memory keeps its memory in `~/.pi/agent/memory`. setup-pi-memory.sh makes that a
 * symlink to `<vault>/memory`, so every write lands in the vault, and this extension
 * commits, rebases, and pushes it in the background: on session start, shortly after
 * work settles, and at shutdown. A 15-minute timer runs the same script (vault-sync.sh).
 * `/vault-sync` syncs now; `/vault-sync status` reports.
 *
 * pi-memory's exit summary (an LLM recap appended to the daily log on every quit) is
 * turned off unless PI_MEMORY_EXIT_SUMMARY is set: memory writes stay deliberate (see
 * APPEND_SYSTEM.md). pi-memory reads that variable at shutdown, so setting it here is
 * enough whatever the extension load order.
 *
 * Machine setup (vault clone, memory symlink, sync timer): ~/dotfiles/setup-pi-memory.sh
 */
import { spawn } from "node:child_process";
import { existsSync, readFileSync, realpathSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { getAgentDir, type ExtensionAPI } from "@earendil-works/pi-coding-agent";

const SYNC_SCRIPT = join(dirname(fileURLToPath(import.meta.url)), "vault-sync.sh");
/** Batch the writes of one burst of work into a single commit. */
const SETTLED_SYNC_DELAY_MS = 30_000;
/** Leave other shutdown handlers time to finish writing before the last sync. */
const SHUTDOWN_SYNC_DELAY_S = 15;

process.env.PI_MEMORY_EXIT_SUMMARY ??= "off";

function vaultDir(): string {
	return process.env.PI_WIKI_VAULT || join(homedir(), "pi-wiki-vault");
}

function realpath(path: string): string | undefined {
	try {
		return realpathSync(path);
	} catch {
		return undefined;
	}
}

export default function memoryVault(pi: ExtensionAPI) {
	let settledTimer: ReturnType<typeof setTimeout> | undefined;

	function startSync(delaySeconds = 0): void {
		if (!existsSync(SYNC_SCRIPT) || !existsSync(join(vaultDir(), ".git"))) return;
		const child = spawn("bash", ["-c", 'sleep "$1"; exec bash "$2" sync', "memory-vault", String(delaySeconds), SYNC_SCRIPT], {
			detached: true,
			stdio: "ignore",
			env: { ...process.env, PI_WIKI_VAULT: vaultDir() },
		});
		child.on("error", () => {});
		child.unref();
	}

	pi.on("session_start", async (_event, ctx) => {
		const warnings: string[] = [];
		const vaultMemory = join(vaultDir(), "memory");
		if (!existsSync(join(vaultDir(), ".git"))) {
			warnings.push("vault not set up on this machine; run ~/dotfiles/setup-pi-memory.sh");
		} else if (realpath(join(getAgentDir(), "memory")) !== realpath(vaultMemory)) {
			warnings.push(`${join(getAgentDir(), "memory")} is not linked to ${vaultMemory}, so memory is not synced; run ~/dotfiles/setup-pi-memory.sh`);
		}
		const conflict = join(vaultDir(), ".git", "vault-sync-conflict");
		if (existsSync(conflict)) warnings.push(readFileSync(conflict, "utf8").trim());
		if (ctx.hasUI) for (const warning of warnings) ctx.ui.notify(`memory-vault: ${warning}`, "warning");
		startSync();
	});

	pi.on("agent_settled", async () => {
		if (settledTimer) clearTimeout(settledTimer);
		settledTimer = setTimeout(() => {
			settledTimer = undefined;
			startSync();
		}, SETTLED_SYNC_DELAY_MS);
		settledTimer.unref?.();
	});

	pi.on("session_shutdown", async () => {
		if (settledTimer) clearTimeout(settledTimer);
		settledTimer = undefined;
		startSync(SHUTDOWN_SYNC_DELAY_S);
	});

	pi.registerCommand("vault-sync", {
		description: "Sync the pi-memory vault now (argument: status)",
		handler: async (args, ctx) => {
			const mode = args.trim() === "status" ? "status" : "sync";
			const result = await pi.exec("bash", [SYNC_SCRIPT, mode], { timeout: 300_000 });
			ctx.ui.notify((result.stdout || result.stderr).trim() || `vault-sync exited ${result.code}`, result.code === 0 ? "info" : "warning");
		},
	});
}
