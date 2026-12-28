/**
 * v0.100.17 tool-routing force (Glenn loop/accelerate, 2026-12-25).
 * Field failure: multi-step checklist -> brain improvised
 * mac.shell.run (cat docs/...) instead of gmail/board tools, shell
 * denied, job died. Prompt hints were not enough.
 *
 * Hard routing, enforced in the comm server BEFORE classification:
 * a job whose opening prompt is about email/Gmail/drafts may only
 * act through gmail_* (plus memory_propose); a job about the
 * Endeavor board / Portal dispatch may only act through
 * board/dispatch tools (plus gmail_* when the same job also names
 * email, memory_propose). Screen/shell/fetch/workspace improvisation
 * for those intents is refused as a NON-TERMINAL tool result naming
 * the right tool, so the brain retries correctly instead of the job
 * dying. Security unchanged: correct tools still classify, park,
 * Shield-scan and receipt exactly as before.
 */
export type RoutingIntent = "email" | "board" | "microsoft";

const EMAIL_RE = /\b(e-?mail|gmail|inbox|drafts?|send (?:it|the|a|an|my)|reply to)\b/i;
const BOARD_RE = /\b(endeavor board|portal|dispatch|board row|row \d+|blocker|decision row|nudg\w+)\b/i;
// v0.100.26: Microsoft stack intent routes to the Microsoft
// pack tools, never shell/screen/browser improvisation.
const MICROSOFT_RE = /\b(microsoft|onedrive|sharepoint|outlook|copilot)\b/i;

export function detectIntents(prompt: string): RoutingIntent[] {
  const out: RoutingIntent[] = [];
  if (EMAIL_RE.test(prompt)) out.push("email");
  if (BOARD_RE.test(prompt)) out.push("board");
  if (MICROSOFT_RE.test(prompt)) out.push("microsoft");
  return out;
}

const IMPROVISE_TOOLS = new Set([
  "mac.shell.run", "mac.observe", "mac.click", "mac.type", "mac.key",
  "mac.scroll", "mac.open_app", "mac.focus_window", "fetch",
  "workspace_read", "workspace_write", "mac.fs.read", "mac.fs.write",
]);

/** Returns the correction summary when `tool` violates routing for
 *  the job's intents, else null. */
export function routingViolation(tool: string, intents: RoutingIntent[]): string | null {
  if (!intents.length || !IMPROVISE_TOOLS.has(tool)) return null;
  const parts: string[] = [];
  if (intents.includes("microsoft")) {
    parts.push("microsoft_status/onedrive_*/sharepoint_*/outlook_* tools (microsoft_status first, onedrive_list/sharepoint_list_sites to find files, outlook_search/outlook_send for Outlook mail)");
  }
  if (intents.includes("email") && !intents.includes("microsoft")) {
    parts.push("gmail_* tools (gmail_list_drafts first for an existing draft, gmail_update_draft to edit, gmail_send_draft/gmail_send to send)");
  }
  if (intents.includes("board")) {
    parts.push("board_*/dispatch_* tools (board_me, board_list, dispatch_list, dispatch_ack, dispatch_reply, dispatch_done)");
  }
  const right = parts.join(" and ");
  return (
    `tool-routing: "${tool}" is refused for this job — it is about ${intents.join(" + ")}, ` +
    `so act ONLY through ${right}. Never shell/screen/browser improvisation for these intents. ` +
    `Nothing ran. Call the right tool next, one step at a time.`
  );
}

/** One-step decomposition framing appended to multi-step jobs. */
export const ONE_STEP_RULE =
  "ONE STEP AT A TIME (hard rule): break multi-step jobs into single tool calls. " +
  "Do step 1, read its TOOL_RESULT, then step 2. Never explore the filesystem/shell " +
  "to figure out how a connector works — the gmail/board/dispatch tools tools ARE the connector. " +
  "Keep each reply to one tool call or a short final report; do not spend the reply budget planning in prose.";
