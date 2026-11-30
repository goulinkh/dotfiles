import { execFile } from "node:child_process";
import { join } from "node:path";
import { promisify } from "node:util";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const run = promisify(execFile);

// Rex preview.23+ sets only REX_BLOCK, but rex-sdk reads REX_SESSION while it loads. Local
// extensions load before packages, so resolve it here, then drop it once everything has loaded:
// the rex CLI prefers REX_SESSION over REX_BLOCK, and a moved pane would make it stale.
export default async function (pi: ExtensionAPI) {
  const { REX_BLOCK, REX_BIN_DIR, REX_SESSION, PI_REX_CODEMODE } = process.env;
  if (!REX_BLOCK || REX_SESSION || PI_REX_CODEMODE === "0") return;

  try {
    const rex = REX_BIN_DIR ? join(REX_BIN_DIR, "rex") : "rex";
    const { stdout } = await run(rex, ["session", "inspect", REX_BLOCK, "--json"], {
      timeout: 2000,
    });
    const sessionId: unknown = JSON.parse(stdout).session_id;
    if (typeof sessionId !== "string") return;
    process.env.REX_SESSION = sessionId;
    pi.on("session_start", () => {
      if (process.env.REX_SESSION === sessionId) delete process.env.REX_SESSION;
    });
  } catch {
    // Without a session ID, rex_search reports here.sessionId as null; everything else works.
  }
}
