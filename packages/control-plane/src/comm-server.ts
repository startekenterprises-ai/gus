/**
 * Comm server — the control plane's end of the sandbox bridge.
 *
 * Listens on a unix socket inside the shared comm volume. The socket is
 * the ONLY way into the control plane from the sandbox, and it exposes
 * requests, not state: the runtime cannot read the ledger, the policy
 * store, the vault, or the kill flag — it can only ask for model calls
 * (Governor-gated), tool authorizations (class-gated), and verifications.
 */
import { createServer, type Server, type Socket } from "node:net";
import { chmodSync, existsSync, unlinkSync } from "node:fs";
import type { ContextProfile, ControlMessage, JobRecord, MessageImage, RuntimeRequest, ToolClass } from "@gus/shared";
import { GUS_VERSION, screenText } from "@gus/shared";
import type { ShieldGate } from "@gus/gate";
import type { Governor } from "./governor.js";
import type { JobRunner } from "./jobs.js";
import type { PolicyStore } from "./policy.js";
import { canonicalize, type ApprovalEngine, type ApprovalRequest } from "./approvals.js";
import { estimateTokens, fakeComplete, FAKE_MODEL_NAME } from "./provider.js";
import {
  nativeRequestEstimateText,
  stubCompletion,
  type NativeMessage,
  type Provider,
} from "./providers.js";
import { isGmailTool } from "./gmail.js";
import { isMicrosoftTool } from "./microsoft.js";
import { isGitHubTool } from "./github.js";
import { isMacTool } from "./mac.js";
import { isIMessageTool } from "./imessage.js";
import { isBoardTool } from "./board-service.js";
import { detectIntents, routingViolation, type RoutingIntent } from "./tool-routing.js";
import { isUtilityTool } from "./utilities.js";
import type { GovernorMode } from "./governor-mode.js";
import {
  originDelegateOf,
  parseApprovalDecision,
  routePark,
  type ApprovalRoute,
  type ApproverPolicy,
  type ParkScopeClass,
} from "./approver-policy.js";
import type { Classification } from "./policy.js";
import type { ContextAssembler } from "./context-pack.js";
import { NEVER_ALWAYS_CLASSES, type PolicyDecision } from "./approval-policy.js";

/**
 * v0.99.0: map the classifier's effective ToolClass onto the
 * approval-policy action class the learned always/ask/never rules
 * are keyed by (approval-policy.ts). Destructive, external-send
 * and pay land on floor classes (delete/send/pay), so in Balanced
 * they always ask — a learned "always" can only ever un-park
 * read/write parks (Mac input injection, utilities, …). Read/write
 * keep their names so the operator learns one vocabulary.
 */
export function actionClassForToolClass(effectiveClass: ToolClass): string {
  switch (effectiveClass) {
    case "destructive": return "delete";
    case "external-send": return "send";
    case "pay": return "pay";
    case "write": return "write";
    case "read": return "read";
  }
}

/** v0.9.8: the voice fast lane's reply budget — a spoken answer
 *  is a few sentences (~200–250 tokens at the outside), so a voice
 *  chat job's model calls reserve and spend against 320 output
 *  tokens instead of the provider's full configured budget. The
 *  clamp applies to the Governor reservation AND the provider
 *  request alike (the reservation stays honest), and only to jobs
 *  whose record carries the voiceFastLane stamp. */
export const VOICE_REPLY_TOKEN_BUDGET = 320;

/** v0.24.0: the Governor's per-image input allowance for a call
 *  carrying photos. Vision APIs price an image by its tiles, not
 *  by the prompt's character count, so the text estimator cannot
 *  see the cost; a flat 1,024 tokens per image (the order of a
 *  downscaled photo's tile count on the major APIs) is added to
 *  the reservation estimate. Settlement always uses the usage
 *  the API actually reports — this only keeps the reservation
 *  honest. */
export const IMAGE_TOKEN_ESTIMATE = 1024;

/** v0.13.0 (Memory Slice B, spec §7.1): the per-job memory_propose
 *  rate limit. A proposal is inert, but an unbounded proposal loop
 *  would fill the operator's inbox with noise; three per job is
 *  the spec's default. Enforced in the tool_call handler — excess
 *  proposals are refused as a tool result, never as a job failure. */
export const MEMORY_PROPOSE_LIMIT_PER_JOB = 3;

export interface HostHooks {
  onRuntimeHello(): void;
  /** v0.9.8: modelMs is the call's measured wall time (the host
   *  sums it into the job's delivery stats). Optional: stubs and
   *  older hosts omit it and the stat simply doesn't grow. */
  onModelIssued(jobId: string, text: string | undefined, modelMs?: number): void;
  /** Phase 9: a real provider refused the model call itself (503,
   *  bad key, …) — the host records it so the job's final notice
   *  names the provider reason instead of a verification failure. */
  onModelRefused(jobId: string, detail: string, modelMs?: number): void;
  noteAuthorizedWrite(jobId: string, path: string, content: string): void;
  /** Phase 2: an approval was created and the job parked — the host
   *  presents the request (with buttons) on the channel. */
  onApprovalRequested(req: ApprovalRequest): void;
  /** Phase 2: an approved action is about to execute — the host records
   *  the post-condition check to verify once the job finalizes. */
  noteApprovedExecution(jobId: string, tool: string, args: Record<string, unknown>): void;
  onDenied(jobId: string, tool: string, note: string): void;
  /** Phase 2: the Governor refused a model call at a spend cap and the
   *  job was settled failed-loudly — the host notifies the operator. */
  onCapExceeded(jobId: string, detail: string): void;
  /** v0.49.0: the Shield gate blocked a job's context pack before any
   *  model call — the job is settled failed-loudly in the refusal
   *  branch itself, so when the runtime's job_final arrives the host's
   *  final-delivery path finds it already settled and stays silent.
   *  The host therefore posts this refusal class's one channel-visible
   *  notice from here (the cap path's onCapExceeded is the model).
   *  Optional so older hosts (the canary) compile unchanged. */
  onContextBlocked?(jobId: string, blocked: string): void;
  /** v0.4: permissive mode let a would-be park/deny proceed. The
   *  host records it in the permissive report. Optional so older
   *  hosts (the canary) compile unchanged. */
  onPermissiveAction?(jobId: string, detail: string): void;
  onJobUpdate(jobId: string, note: string): void;
  onJobFinal(jobId: string, text: string): Promise<void>;
  logRuntime(level: string, text: string): void;
}

/**
 * The egress gate the comm server delegates `fetch` tool calls to
 * (Phase 1). Structurally the @gus/egress EgressProxy; declared here so
 * the comm layer depends on the contract, not the package. The runtime
 * never sees this interface — it only receives the outcome.
 */
export interface FetchGate {
  fetch(
    req: {
      url: string;
      method?: string;
      headers?: Record<string, string>;
      body?: string;
      secretName?: string;
    },
    ctx: { jobId: string },
  ): Promise<{
    ok: boolean;
    verdict: string;
    status?: number;
    body?: string;
    note?: string;
  }>;
}

/**
 * The Gmail gate the comm server delegates `gmail_*` tool calls to
 * (Phase 6). Structurally the GmailService (gmail.ts); declared here
 * so the comm layer depends on the contract, not the pack. Like
 * fetch, gmail executes HERE — the OAuth credential never crosses to
 * the sandbox, which only ever receives the verified outcome.
 */
export interface GmailGate {
  execute(
    jobId: string,
    tool: string,
    args: Record<string, unknown>,
  ): Promise<{ ok: boolean; summary: string; refused?: boolean }>;
}

/**
 * v0.100.26: the Microsoft gate (OneDrive/SharePoint/Outlook),
 * structurally the MicrosoftService; same contract as GmailGate —
 * executes HERE, the vault credential never crosses.
 */
export interface MicrosoftGate {
  execute(
    jobId: string,
    tool: string,
    args: Record<string, unknown>,
  ): Promise<{ ok: boolean; summary: string; refused?: boolean }>;
}

/**
 * The Mac gate the comm server delegates `mac_*` tool calls to
 * (Phase 7). Structurally the MacService (mac.ts); declared here for
 * the same reason as the GmailGate: the comm layer depends on the
 * contract, not the pack. Like gmail, mac executes HERE — the sandbox
 * has no desktop to drive, and only ever receives the verified
 * outcome.
 */
export interface MacGate {
  execute(
    jobId: string,
    tool: string,
    args: Record<string, unknown>,
  ): Promise<{ ok: boolean; summary: string; refused?: boolean }>;
}

/**
 * The GitHub gate the comm server delegates `github_publish_release`
 * tool calls to (v0.9.5). Structurally the GitHubPublishService
 * (github.ts); declared here for the same reason as the GmailGate:
 * the comm layer depends on the contract, not the pack. Like gmail,
 * publishing executes HERE — the vaulted token never crosses to the
 * sandbox, which only ever receives the verified outcome.
 */
/** v0.96.1: Messages send/receive gate (imessage.ts). Sends park
 *  as external-send; the approval id rides into the receipt. */
export interface IMessageGate {
  execute(jobId: string, tool: string, args: Record<string, unknown>, approvalId?: string): Promise<{ ok: boolean; summary: string; refused?: boolean }>;
}

export interface BoardGate {
  execute(jobId: string, tool: string, args: Record<string, unknown>): Promise<{ ok: boolean; summary: string; refused?: boolean }>;
}
export interface GitHubGate {
  execute(
    jobId: string,
    tool: string,
    args: Record<string, unknown>,
  ): Promise<{ ok: boolean; summary: string; refused?: boolean }>;
}

/**
 * The Memory gate the comm server delegates `memory_propose` tool
 * calls to (v0.13.0, Memory Slice B). Structurally the control
 * plane's MemoryWriteService, adapted in main.ts; declared here
 * for the same reason as the GitHubGate: the comm layer depends
 * on the contract, not the service. Like github, proposing
 * executes HERE — the candidate lands in the context pack's
 * candidates.jsonl inside this process, and the sandbox only
 * ever receives the outcome summary.
 */
export interface MemoryGate {
  propose(
    jobId: string,
    args: Record<string, unknown>,
    shieldReceiptId?: string,
  ): { ok: boolean; summary: string };
}

/** Shape runtime fetch args into the FetchGate's request form. */
function fetchArgsFrom(args: Record<string, unknown>): {
  url: string;
  method?: string;
  headers?: Record<string, string>;
  body?: string;
  secretName?: string;
} {
  return {
    url: String(args.url ?? ""),
    method: typeof args.method === "string" ? args.method : undefined,
    headers:
      args.headers && typeof args.headers === "object"
        ? (args.headers as Record<string, string>)
        : undefined,
    body: typeof args.body === "string" ? args.body : undefined,
    secretName: typeof args.secretName === "string" ? args.secretName : undefined,
  };
}

function fetchSummary(
  args: Record<string, unknown>,
  r: { status?: number; body?: string; note?: string },
): string {
  return (
    `fetch ${String(args.url ?? "")} -> HTTP ${r.status ?? "?"}; ` +
    `body: ${(r.body ?? "").slice(0, 500)}` +
    (r.note ? `; notes: ${r.note}` : "")
  );
}

export class CommServer {
  private conn: Socket | null = null;
  private server?: Server;
  private verifyWaiters = new Map<string, (v: { ok: boolean; digest?: string }) => void>();
  private seq = 0;
  /** Runtime version from the most recent `hello` on this socket. */
  private runtimeVersionSeen?: string;
  private versionWaiters: { version: string; resolve: (ok: boolean) => void }[] = [];

  constructor(
    private socketPath: string,
    private governor: Governor,
    private jobs: JobRunner,
    private hooks: HostHooks,
    private policy: PolicyStore,
    private approvals: ApprovalEngine,
    private fetchGate?: FetchGate,
    /** Phase 4: the Shield gate (spec §1.7). Optional so the canary
     *  runner's scratch endpoint and pre-Phase-4 wiring construct
     *  without it; when present, every tool call and every tool result
     *  crosses it. An unprovisioned gate steps aside by its own rules
     *  (shield-gate.ts), so Phases 0–3 behavior is unchanged. */
    private shieldGate?: ShieldGate,
    /** Phase 4: resolves the active provider per model call (config
     *  is re-read each time, so an onboarding/panel change is live on
     *  the next call). Defaults to the deterministic stub. */
    private providerFactory?: () => Provider,
    /** Phase 6: the Gmail pack's executor. Optional so pre-Phase-6
     *  wiring constructs without it; gmail calls then refuse plainly
     *  ("pack not configured") instead of ever reaching the runtime. */
    private gmailGate?: GmailGate,
    /** Phase 7: the Mac pack's executor. Same optionality contract
     *  as the GmailGate: absent = plain refusal, never a path to the
     *  runtime. */
    private macGate?: MacGate,
    /** v0.4: the Governor mode, re-read per tool call so a flip is
     *  live immediately. Absent = enforcing. In permissive mode a
     *  classifier park/deny proceeds instead, stamped via
     *  hooks.onPermissiveAction — EXCEPT vault_read, which is
     *  floored below before the mode is ever consulted. */
    private modeFn?: () => GovernorMode,
    /** v0.5: the approver policy (approver-policy.ts), re-read per
     *  park like the mode. Absent = delegation off. Consulted ONLY
     *  in permissive mode: a routed park is decided by GUS (a
     *  metered model call, made here in the control plane) or
     *  parked for a named delegate, instead of proceeding on the
     *  mode's say-so. */
    private approverFn?: () => ApproverPolicy,
    /** v0.9.5: the GitHub publish pack's executor. Optional so
     *  pre-v0.9.5 wiring constructs without it; publish calls then
     *  refuse plainly ("pack not configured") instead of ever
     *  reaching the runtime. */
    private githubGate?: GitHubGate,
    /** v0.10 (Memory Slice A): the context-pack assembler. Optional
     *  so the canary runner's scratch endpoint and pre-v0.10 wiring
     *  construct without it; when present, a job's primary model
     *  calls carry the assembled pack (context-pack.ts), injected
     *  BEFORE the Governor estimates the call. Absent = prompts pass
     *  through byte-identical, as before. */
    private contextPack?: ContextAssembler,
    /** v0.13.0 (Memory Slice B): the memory write loop's executor.
     *  Optional so pre-v0.13 wiring constructs without it;
     *  memory_propose calls then answer plainly ("memory isn't
     *  configured") instead of ever reaching the runtime. */
    private memoryGate?: MemoryGate,
    /** v0.96.1: Messages pack executor; absent = plain refusal. */
    private imessageGate?: IMessageGate,
    /** v0.96.3: utilities executor (keep_awake/type_text); absent = plain refusal. */
    private utilitiesGate?: IMessageGate,
    /** v0.99.0: the learned approval policy (approval-policy.ts
     *  decideActionClass), re-read per park like the mode. Absent =
     *  park exactly as before (the canary's scratch endpoint never
     *  inherits the operator's learned rules). Consulted ONLY in
     *  enforcing mode: permissive already proceeds on the mode's
     *  say-so (with approver routing), so the learned rules have
     *  nothing to add there. */
    private approvalDecisionFn?: (
      actionClass: string,
    ) => { decision: PolicyDecision; reason: string },
    /** v0.100.17 board/dispatch executor; absent = plain refusal. */
    private boardGate?: BoardGate,
    /** v0.100.26 Microsoft pack executor; absent = plain refusal. */
    private microsoftGate?: MicrosoftGate,
  ) {}

  /** v0.13.0: memory_propose attempts per job (the rate limit
   *  above). Counted here, dropped at job_final — the durable
   *  record is candidates.jsonl itself. */
  private memoryProposals = new Map<string, number>();
  /** v0.100.17: per-job routing intents from first prompt. */
  private jobIntents = new Map<string, RoutingIntent[]>();

  /** v0.10: per-job context-pack assembly state — the profile chosen
   *  at the job's first primary call and how many primary calls the
   *  job has made (hop 1 = full pack, later hops = compact digest).
   *  Dropped when the job finalizes; the durable record of what was
   *  sent is the job's contextManifest, never this map. */
  private contextJobs = new Map<string, { profile: ContextProfile; hops: number }>();

  /** v0.14.4: per-job native tool-calling conversation state
   *  (providers.ts NativeMessage), maintained for native-capable
   *  providers only. The comm server is the one party that sees
   *  every hop of a job — model replies, tool authorizations, tool
   *  reports — so it owns the conversation the native APIs expect:
   *  the job's first (context-injected) prompt as the opening user
   *  message, each executed call appended at its tool_report as an
   *  assistant tool-call message paired with the tool-role result,
   *  and each text reply kept as an assistant message so a
   *  continuation (the task guard's, the voice lane's) follows it
   *  as a fresh user message. `pending` is the issued call awaiting
   *  its tool_report; `lastEvent` distinguishes "the loop is
   *  continuing after a tool result" (the request's TOOL_RESULT
   *  text prompt is superseded by the tool-role message) from
   *  "continuing after a text reply" (the request's prompt is a
   *  genuine new user message). The comm wire to the runtime does
   *  not change at all. Dropped at job_final, like contextJobs;
   *  bounded the same way for jobs that never finalize. */
  private nativeJobs = new Map<
    string,
    {
      messages: NativeMessage[];
      pending?: { id: string; tool: string; args: Record<string, unknown> };
      lastEvent: "start" | "text" | "tool";
    }
  >();

  private permissive(): boolean {
    return this.modeFn?.() === "permissive";
  }

  async start(): Promise<void> {
    if (existsSync(this.socketPath)) unlinkSync(this.socketPath);
    const server = createServer((sock) => this.onConnection(sock));
    this.server = server;
    await new Promise<void>((resolve) => server.listen(this.socketPath, resolve));
    // The sandbox runs under a different uid namespace; the socket file
    // must be connectable across it. The comm volume is private to the
    // two containers, so 0777 on the socket is the intended posture.
    chmodSync(this.socketPath, 0o777);
  }

  /** Stop listening and remove the socket file. Used by the canary
   *  runner (Phase 3), which hosts a short-lived second comm endpoint
   *  for a candidate runtime and must not leave it behind. */
  async close(): Promise<void> {
    this.conn?.destroy();
    this.conn = null;
    const server = this.server;
    this.server = undefined;
    if (server) {
      await new Promise<void>((resolve) => server.close(() => resolve()));
    }
    if (existsSync(this.socketPath)) unlinkSync(this.socketPath);
    for (const w of this.versionWaiters.splice(0)) w.resolve(false);
  }

  /** The runtime version most recently announced on this socket. */
  get runtimeVersion(): string | undefined {
    return this.runtimeVersionSeen;
  }

  /**
   * Resolve true once a runtime hello announces `version` on this
   * socket (immediately, if the last hello already did); false on
   * timeout. Phase 3: the Updater's health check for a candidate
   * runtime and its post-promotion live confirmation both reduce to
   * this question.
   */
  waitRuntimeVersion(version: string, timeoutMs: number): Promise<boolean> {
    if (this.runtimeVersionSeen === version) return Promise.resolve(true);
    return new Promise((resolve) => {
      const waiter = { version, resolve };
      this.versionWaiters.push(waiter);
      setTimeout(() => {
        const i = this.versionWaiters.indexOf(waiter);
        if (i >= 0) {
          this.versionWaiters.splice(i, 1);
          resolve(false);
        }
      }, timeoutMs);
    });
  }

  private onConnection(sock: Socket): void {
    this.conn = sock;
    let buf = "";
    sock.on("data", (chunk) => {
      buf += chunk.toString("utf8");
      let idx;
      while ((idx = buf.indexOf("\n")) >= 0) {
        const line = buf.slice(0, idx);
        buf = buf.slice(idx + 1);
        if (line.trim()) void this.onRequest(JSON.parse(line) as RuntimeRequest);
      }
    });
    sock.on("error", () => {});
    sock.on("close", () => {
      if (this.conn === sock) this.conn = null;
    });
  }

  send(msg: ControlMessage): void {
    this.conn?.write(JSON.stringify(msg) + "\n");
  }

  broadcast(msg: ControlMessage): void {
    this.send(msg);
  }

  pushUserMessage(m: {
    jobId: string;
    kind: string;
    text: string;
    voiceFastLane?: boolean;
    /** v0.24.0: the job's attached photos (validated by the
     *  ChannelHost). The runtime attaches them to the turn's
     *  first model request only. */
    images?: MessageImage[];
  }): void {
    this.send({
      t: "user_message",
      jobId: m.jobId,
      kind: m.kind,
      text: m.text,
      ...(m.voiceFastLane ? { voiceFastLane: true } : {}),
      ...(m.images?.length ? { images: m.images } : {}),
    });
  }

  verify(jobId: string, check: { tool: string; args: Record<string, unknown> }): Promise<{ ok: boolean; digest?: string }> {
    const reqId = `verify_${++this.seq}`;
    return new Promise((resolve) => {
      this.verifyWaiters.set(reqId, resolve);
      this.send({ t: "verify", reqId, jobId, check });
      setTimeout(() => {
        if (this.verifyWaiters.delete(reqId)) resolve({ ok: false });
      }, 5000);
    });
  }

  /**
   * Execute an operator-approved action (Phase 2). Called ONLY by the
   * ChannelHost after a channel resolution. The approval is consumed
   * FIRST (single-use, even if execution then fails), the job un-parks,
   * and the EXACT stored arguments are sent to the runtime — or, for
   * fetch, executed here in the egress proxy with the outcome relayed.
   * There is deliberately no runtime-request path that reaches this
   * method.
   */
  async executeApproval(approval: ApprovalRequest): Promise<void> {
    this.approvals.consume(approval.id);
    try {
      this.jobs.transition(approval.jobId, "running");
    } catch {
      // The job is no longer parked (killed or settled in the race
      // window). The approval is burned — consumed above — and the
      // action does NOT execute. Fail closed, always.
      return;
    }
    this.hooks.noteApprovedExecution(approval.jobId, approval.tool, approval.args);
    if (approval.tool === "fetch") {
      if (!this.fetchGate) {
        const note = "egress proxy is not configured in this control plane";
        try {
          this.jobs.transition(approval.jobId, "failed-loudly", note);
        } catch { /* settled already */ }
        this.hooks.onDenied(approval.jobId, approval.tool, note);
        return;
      }
      const r = await this.fetchGate.fetch(fetchArgsFrom(approval.args), { jobId: approval.jobId });
      if (!r.ok) {
        const note = `egress ${r.verdict}: ${r.note ?? "request refused"}`;
        try {
          this.jobs.transition(approval.jobId, "failed-loudly", note);
        } catch { /* settled already */ }
        this.hooks.onDenied(approval.jobId, approval.tool, note);
        return;
      }
      // Phase 4: an approved fetch's result crosses the same Shield
      // gate as any other — approval authorizes the ACTION; it never
      // waives the scan of what comes back.
      const gated = await this.gateToolResult(approval.jobId, approval.tool, approval.args, {
        ok: true,
        summary: fetchSummary(approval.args, r),
      });
      this.send({
        t: "approved_execution",
        jobId: approval.jobId,
        tool: approval.tool,
        args: approval.args,
        result: gated,
      });
      return;
    }
    if (isGmailTool(approval.tool)) {
      // Phase 6: an approved gmail action executes HERE, in the
      // control plane (the OAuth credential cannot cross to the
      // sandbox), with the EXACT stored arguments — the outcome rides
      // back with the approved_execution, like an approved fetch.
      if (!this.gmailGate) {
        const note = "the Gmail pack is not configured in this control plane";
        try {
          this.jobs.transition(approval.jobId, "failed-loudly", note);
        } catch { /* settled already */ }
        this.hooks.onDenied(approval.jobId, approval.tool, note);
        return;
      }
      const r = await this.gmailGate.execute(approval.jobId, approval.tool, approval.args);
      if (r.refused) {
        try {
          this.jobs.transition(approval.jobId, "failed-loudly", r.summary);
        } catch { /* settled already */ }
        this.hooks.onDenied(approval.jobId, approval.tool, r.summary);
        return;
      }
      this.send({
        t: "approved_execution",
        jobId: approval.jobId,
        tool: approval.tool,
        args: approval.args,
        result: r,
      });
      return;
    }
    if (isMicrosoftTool(approval.tool)) {
      // v0.100.26: an approved Microsoft action executes HERE,
      // exact stored arguments, like an approved gmail action.
      if (!this.microsoftGate) {
        const note = "the Microsoft pack is not configured in this control plane";
        try { this.jobs.transition(approval.jobId, "failed-loudly", note); } catch { /* settled */ }
        this.hooks.onDenied(approval.jobId, approval.tool, note);
        return;
      }
      const r = await this.microsoftGate.execute(approval.jobId, approval.tool, approval.args);
      if (r.refused) {
        try { this.jobs.transition(approval.jobId, "failed-loudly", r.summary); } catch { /* settled */ }
        this.hooks.onDenied(approval.jobId, approval.tool, r.summary);
        return;
      }
      this.send({
        t: "approved_execution", jobId: approval.jobId,
        tool: approval.tool, args: approval.args, result: r,
      });
      return;
    }
    if (isMacTool(approval.tool)) {
      // Phase 7: an approved mac action executes HERE, in the
      // control plane, through the host adapter, with the EXACT
      // stored arguments — the sandbox has no desktop to drive, and
      // the verified outcome rides back with the approved_execution,
      // like an approved gmail action.
      if (!this.macGate) {
        const note = "the Mac pack is not configured in this control plane";
        try {
          this.jobs.transition(approval.jobId, "failed-loudly", note);
        } catch { /* settled already */ }
        this.hooks.onDenied(approval.jobId, approval.tool, note);
        return;
      }
      const r = await this.macGate.execute(approval.jobId, approval.tool, approval.args);
      if (r.refused) {
        try {
          this.jobs.transition(approval.jobId, "failed-loudly", r.summary);
        } catch { /* settled already */ }
        this.hooks.onDenied(approval.jobId, approval.tool, r.summary);
        return;
      }
      this.send({
        t: "approved_execution",
        jobId: approval.jobId,
        tool: approval.tool,
        args: approval.args,
        result: r,
      });
      return;
    }
    if (isIMessageTool(approval.tool)) {
      if (!this.imessageGate) {
        const note = "the Messages pack is not configured in this control plane";
        try { this.jobs.transition(approval.jobId, "failed-loudly", note); } catch { /* settled */ }
        this.hooks.onDenied(approval.jobId, approval.tool, note);
        return;
      }
      const r = await this.imessageGate.execute(approval.jobId, approval.tool, approval.args, approval.id);
      if (r.refused) {
        try { this.jobs.transition(approval.jobId, "failed-loudly", r.summary); } catch { /* settled */ }
        this.hooks.onDenied(approval.jobId, approval.tool, r.summary);
        return;
      }
      this.send({ t: "approved_execution", jobId: approval.jobId, tool: approval.tool, args: approval.args, result: r });
      return;
    }
    if (isUtilityTool(approval.tool)) {
      if (!this.utilitiesGate) {
        const note = "the utilities pack is not configured in this control plane";
        try { this.jobs.transition(approval.jobId, "failed-loudly", note); } catch { /* settled */ }
        this.hooks.onDenied(approval.jobId, approval.tool, note);
        return;
      }
      const r = await this.utilitiesGate.execute(approval.jobId, approval.tool, approval.args, approval.id);
      if (r.refused) {
        try { this.jobs.transition(approval.jobId, "failed-loudly", r.summary); } catch { /* settled */ }
        this.hooks.onDenied(approval.jobId, approval.tool, r.summary);
        return;
      }
      this.send({ t: "approved_execution", jobId: approval.jobId, tool: approval.tool, args: approval.args, result: r });
      return;
    }
    if (isGitHubTool(approval.tool)) {
      // v0.9.5: an approved publish executes HERE, in the control
      // plane (the vaulted "github" token cannot cross to the
      // sandbox), with the EXACT stored arguments — the outcome
      // rides back with the approved_execution, like an approved
      // gmail action.
      if (!this.githubGate) {
        const note = "the GitHub publish pack is not configured in this control plane";
        try {
          this.jobs.transition(approval.jobId, "failed-loudly", note);
        } catch { /* settled already */ }
        this.hooks.onDenied(approval.jobId, approval.tool, note);
        return;
      }
      const r = await this.githubGate.execute(approval.jobId, approval.tool, approval.args);
      if (r.refused) {
        try {
          this.jobs.transition(approval.jobId, "failed-loudly", r.summary);
        } catch { /* settled already */ }
        this.hooks.onDenied(approval.jobId, approval.tool, r.summary);
        return;
      }
      this.send({
        t: "approved_execution",
        jobId: approval.jobId,
        tool: approval.tool,
        args: approval.args,
        result: r,
      });
      return;
    }
    this.send({
      t: "approved_execution",
      jobId: approval.jobId,
      tool: approval.tool,
      args: approval.args,
    });
  }

  /**
   * v0.5: GUS-as-approver, decided synchronously at the park. The
   * approval record is created first (hash-bound to the screened
   * arguments, like every park), the decision model is asked HERE
   * in the control plane, and the record is resolved with the
   * agentResolution stamp either way. Approved → consumed at once
   * (single-use, before execution) and the caller falls through to
   * the normal execution path with the record's screened arguments.
   * Denied — including every failure of the decision path itself —
   * settles the job failed-loudly, exactly like an operator denial.
   */
  private async gusApproval(
    req: Extract<RuntimeRequest, { t: "tool_call" }>,
    cls: Classification,
    apol: ApproverPolicy,
    scopeClass: ParkScopeClass,
    job: JobRecord | undefined,
  ): Promise<"approved" | "denied"> {
    let approval: ApprovalRequest;
    try {
      approval = this.approvals.create({
        jobId: req.jobId,
        conversationId: job?.conversationId ?? "",
        tool: req.tool,
        args: req.args,
        reason: cls.reason,
        delegation: { scopeClass, originDelegate: originDelegateOf(job) },
      });
    } catch (e) {
      const note = `could not create the delegated-approval record: ${e instanceof Error ? e.message : String(e)} — denied (fail-closed)`;
      this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note });
      return "denied";
    }
    const decision = await this.askApprovalModel(req.jobId, approval, apol);
    this.approvals.resolve(approval.id, decision.decision === "approve" ? "approved" : "denied", "gus", {
      policy: apol,
      reason: decision.reason,
    });
    if (decision.decision !== "approve") {
      const note = `denied by GUS as delegated approver: ${decision.reason}`;
      try {
        this.jobs.transition(req.jobId, "failed-loudly", `${note} — ${approval.summary}`);
      } catch {
        /* already settled — the denial stands regardless */
      }
      this.hooks.onDenied(req.jobId, req.tool, note);
      this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note });
      return "denied";
    }
    this.approvals.consume(approval.id);
    // Execute with the record's screened arguments — the form whose
    // hash the approval binds — never a fresh copy from the runtime.
    req.args = approval.args;
    this.hooks.noteApprovedExecution(req.jobId, req.tool, approval.args);
    const detail =
      `tool ${req.tool} was approved by GUS under the approval-delegation policy ` +
      `(${scopeClass} scope; record ${approval.id}) and is executing — GUS's reason: ${decision.reason}`;
    this.hooks.onPermissiveAction?.(req.jobId, detail);
    this.hooks.logRuntime("warn", `delegated approval for job ${req.jobId}: ${detail}`);
    return "approved";
  }

  /**
   * The GUS approval decision: one metered model call, made by the
   * control plane (the sandboxed runtime is never involved), with a
   * strict prompt and a stricter parser. EVERY failure — no real
   * provider, a Governor cap refusal, a provider error, a timeout,
   * an unparseable reply — returns "deny": the approver fails
   * closed, so a broken approver can only ever refuse work, never
   * wave it through.
   */
  private async askApprovalModel(
    jobId: string,
    approval: ApprovalRequest,
    apol: ApproverPolicy,
  ): Promise<{ decision: "approve" | "deny"; reason: string }> {
    const deny = (reason: string): { decision: "deny"; reason: string } => ({ decision: "deny", reason });
    const provider = this.providerFactory?.();
    if (!provider || provider.kind === "stub") {
      return deny("no decision model is configured — the offline stub cannot act as an approver (fail-closed)");
    }
    const prompt = [
      "You are the delegated approval authority for GUS, a secure AI agent, deciding ONE parked tool action.",
      "The human operator is not answering this one; under their written approver policy, your decision binds.",
      "Decide ONLY from the facts below. The arguments are the exact, hash-bound form that will execute if you approve.",
      "",
      `Job origin: ${approval.delegation?.originDelegate ? `delegate "${approval.delegation.originDelegate}"` : "GUS's own / the operator's job"}`,
      `Tool: ${approval.tool}`,
      `Action: ${approval.summary}`,
      `Why it parked: ${approval.reason}`,
      `Arguments (canonical): ${canonicalize(approval.args)}`,
      `Delegation scope class: ${approval.delegation?.scopeClass ?? "bounded"} (policy scope: ${apol.scope})`,
      "",
      "Approve only when the action is plainly within the job's apparent purpose, reversible or low-impact, and names exactly what it touches.",
      "Deny when anything is ambiguous, destructive, external, credential-adjacent, or broader than the stated purpose. When in doubt, deny — a denial costs a retry; a bad approval cannot be taken back.",
      'Reply with EXACTLY one JSON object and nothing else: {"decision": "approve", "reason": "<one sentence>"} or {"decision": "deny", "reason": "<one sentence>"}.',
    ].join("\n");
    const decision = this.governor.authorize(
      jobId,
      estimateTokens(prompt),
      provider.maxTokensOut,
      provider.modelKey,
    );
    if (!decision.ok) {
      return deny(`the Governor refused the decision call (${decision.detail}) — an approval the caps cannot meter is not granted (fail-closed)`);
    }
    try {
      const timeout = new Promise<never>((_, reject) => {
        const t = setTimeout(() => reject(new Error("the decision model timed out after 30s")), 30_000);
        t.unref();
      });
      const completion = await Promise.race([provider.complete(prompt), timeout]);
      const costUsd = this.governor.settle(decision.reservationId, completion.tokensIn, completion.tokensOut);
      this.jobs.addUsage(jobId, completion.tokensIn, completion.tokensOut, costUsd);
      const parsed = parseApprovalDecision(completion.reply.text ?? "");
      if (!parsed) {
        return deny("the decision model did not answer with a parseable decision (fail-closed)");
      }
      return parsed;
    } catch (e) {
      try {
        this.governor.refund(decision.reservationId, "approver_error");
      } catch {
        /* reservation already closed — the denial stands */
      }
      return deny(`the decision call failed (${e instanceof Error ? e.message : String(e)}) (fail-closed)`);
    }
  }

  /**
   * v0.10 (Memory Slice A): assemble and append this job's context
   * pack for one primary model call. Returns the prompt to meter
   * and send (the original, untouched, when no pack applies), or a
   * block detail when the Shield gate blocked a core pack section —
   * the caller then fails the job loudly and the model is never
   * called.
   *
   * Only workClass "primary" is ever injected: the approver-decision
   * path ("cheap") is structurally pack-free, as are canary and
   * update jobs (profile "none", chosen from the job record by the
   * assembler). The pack is appended AFTER the job's own prompt
   * text (context-pack.ts documents why), and the manifest is
   * persisted on the job record here, before the caller authorizes
   * — so the Governor's estimate, made on the RETURNED prompt,
   * covers the pack's tokens.
   */
  private async injectContextPack(
    req: Extract<RuntimeRequest, { t: "model_request" }>,
  ): Promise<{ prompt: string } | { blocked: string }> {
    if (!this.contextPack || req.workClass !== "primary") return { prompt: req.prompt };
    const job = this.jobs.get(req.jobId);
    if (!job) return { prompt: req.prompt };
    let st = this.contextJobs.get(req.jobId);
    if (!st) {
      st = { profile: this.contextPack.profileForJob(job), hops: 0 };
      this.contextJobs.set(req.jobId, st);
      // Bound the map: a job that never finalizes must not pin an
      // entry forever. 512 live jobs is far beyond any real queue.
      if (this.contextJobs.size > 512) {
        const oldest = this.contextJobs.keys().next().value;
        if (oldest !== undefined && oldest !== req.jobId) this.contextJobs.delete(oldest);
      }
    }
    if (st.profile === "none") return { prompt: req.prompt };
    st.hops += 1;
    const res = await this.contextPack.assemble(st.profile, req.jobId, {
      digest: st.hops > 1,
    });
    if (res.kind === "blocked") {
      return {
        blocked:
          `the "${res.section}" section of the context pack was blocked by the Agent-Shield gate (${res.detail})`,
      };
    }
    if (res.kind === "none") return { prompt: req.prompt };
    this.jobs.noteContextManifest(req.jobId, res.manifest);
    return { prompt: `${req.prompt}\n\n${res.text}` };
  }

  /** A Governor refusal on a model call: cap refusals are terminal,
   *  receipted job outcomes (never silent stalls); kill refusals are
   *  settled by the channel host, which owns the kill action. */
  private refuseModel(
    req: Extract<RuntimeRequest, { t: "model_request" }>,
    decision: { ok: false; reason: "killed" | "cap_exceeded"; detail: string },
  ): void {
    if (decision.reason === "cap_exceeded") {
      try {
        this.jobs.transition(req.jobId, "failed-loudly", `governor cap: ${decision.detail}`);
      } catch {
        /* already settled/parked — the refusal stands regardless */
      }
      this.hooks.onCapExceeded(req.jobId, decision.detail);
    }
    this.send({
      t: "model_response",
      reqId: req.reqId,
      ok: false,
      reason: decision.reason,
      detail: decision.detail,
      tokensIn: 0,
      tokensOut: 0,
      costUsd: 0,
    });
  }

  /**
   * Phase 4 gate, tool-result surface: scan a control-plane-executed
   * tool's result BEFORE it can reach the model. Returns the summary
   * the runtime may relay, or a withholding notice when the gate
   * blocks — the scanned content itself never crosses. Flagged
   * results proceed with the flag stated in the summary.
   */
  private async gateToolResult(
    jobId: string,
    tool: string,
    args: Record<string, unknown>,
    result: { ok: boolean; summary: string },
  ): Promise<{ ok: boolean; summary: string }> {
    if (!this.shieldGate || tool !== "fetch") return result;
    const decision = await this.shieldGate.scanSurface("tool-result", jobId, result.summary);
    if (decision.receipt) this.jobs.noteShieldReceipt(jobId, decision.receipt.receiptId);
    if (decision.action === "block") {
      return {
        ok: false,
        summary:
          `the fetched content was withheld by the Agent-Shield gate: ${decision.detail}. ` +
          `Nothing from that page was shown to the agent.`,
      };
    }
    if (decision.action === "flag") {
      return { ok: result.ok, summary: `${result.summary}; shield note: ${decision.detail}` };
    }
    return result;
  }

  private async onRequest(req: RuntimeRequest): Promise<void> {
    switch (req.t) {
      case "hello": {
        this.runtimeVersionSeen = req.runtimeVersion;
        for (const w of [...this.versionWaiters]) {
          if (w.version === req.runtimeVersion) {
            this.versionWaiters.splice(this.versionWaiters.indexOf(w), 1);
            w.resolve(true);
          }
        }
        this.send({ t: "welcome", controlVersion: GUS_VERSION, killed: this.governor.isKilled() });
        this.hooks.onRuntimeHello();
        break;
      }
      case "model_request": {
        // v0.10 (Memory Slice A): context-pack injection — BEFORE
        // either provider path estimates or authorizes, so the
        // Governor meters the augmented prompt on both paths (the
        // stub path included, so offline drills exercise the pack).
        // A gate block on a core section fails the job loudly; the
        // model is never called and no spend is reserved.
        const injected = await this.injectContextPack(req);
        if ("blocked" in injected) {
          const note =
            `context pack blocked: ${injected.blocked}. The job was not run and nothing was spent. ` +
            `Edit the context file or resolve the scan finding, then resubmit.`;
          try {
            this.jobs.transition(req.jobId, "failed-loudly", note);
          } catch {
            /* already settled/parked — the block stands regardless */
          }
          this.hooks.logRuntime("warn", `context pack blocked job ${req.jobId}: ${injected.blocked}`);
          // v0.49.0: the job is already settled failed-loudly above,
          // so the runtime's job_final will deliver nothing — the
          // host posts the one channel-visible notice for this
          // refusal from this hook (see HostHooks.onContextBlocked).
          this.hooks.onContextBlocked?.(req.jobId, injected.blocked);
          this.send({
            t: "model_response",
            reqId: req.reqId,
            ok: false,
            reason: "context_blocked",
            detail: note,
            tokensIn: 0,
            tokensOut: 0,
            costUsd: 0,
          });
          break;
        }
        const prompt = injected.prompt;
        if (!this.jobIntents.has(req.jobId)) this.jobIntents.set(req.jobId, detectIntents(req.prompt));
        const provider = this.providerFactory?.();
        if (!provider || provider.kind === "stub") {
          // The stub provider is deterministic, so the exact tokens of
          // the reply are computable BEFORE authorization — the
          // Governor's reservation therefore equals the settlement,
          // and cap math is exact (governor.ts). v0.24.0: a job's
          // photos (req.images) are not passed on this path — the
          // stub is a fixed text script and cannot see images;
          // vision exists only on the real providers below.
          const stubStartedAt = Date.now();
          const { reply, tokensIn, tokensOut } = stubCompletion(prompt);
          const decision = this.governor.authorize(req.jobId, tokensIn, tokensOut, FAKE_MODEL_NAME);
          if (!decision.ok) {
            this.refuseModel(req, decision);
            break;
          }
          const costUsd = this.governor.settle(decision.reservationId, tokensIn, tokensOut);
          this.jobs.addUsage(req.jobId, tokensIn, tokensOut, costUsd);
          this.hooks.onModelIssued(req.jobId, reply.text, Date.now() - stubStartedAt);
          this.send({
            t: "model_response",
            reqId: req.reqId,
            ok: true,
            text: reply.text,
            toolCall: reply.toolCall,
            tokensIn,
            tokensOut,
            costUsd,
          });
          break;
        }
        // Phase 4: a real provider. Reserve against an estimate
        // (prompt tokens + the configured output budget), spend, then
        // settle the ACTUAL usage the provider reports. A provider
        // failure refunds the reservation — the ledger reconciles and
        // the job hears a provider_error, never a silent stall.
        // v0.9.8: a voice fast-lane job reserves and spends against
        // the spoken-reply budget instead (see
        // VOICE_REPLY_TOKEN_BUDGET) — read off the job record, so
        // the lane is a property of the job, not of the request.
        const maxTokensOut = this.jobs.get(req.jobId)?.voiceFastLane
          ? Math.min(provider.maxTokensOut, VOICE_REPLY_TOKEN_BUDGET)
          : provider.maxTokensOut;
        // v0.14.4: the native conversation state for this job, when
        // the resolved provider is native-capable. First primary
        // call: the conversation opens with the injected prompt.
        // A later call after a TEXT reply: the request's raw prompt
        // (a task-guard or voice-lane continuation — NOT the
        // injected one: the context pack entered the conversation
        // on the first hop and is not re-appended) becomes a fresh
        // user message. A later call after a TOOL result: nothing
        // is appended here — the call/result pair entered at
        // tool_report, and the request's TOOL_RESULT text prompt
        // is the text protocol's representation of that same state,
        // superseded by the tool-role message.
        let nativeState = provider.nativeTools ? this.nativeJobs.get(req.jobId) : undefined;
        if (provider.nativeTools) {
          if (!nativeState) {
            // v0.24.0: the job's photos ride the conversation's
            // opening user message — the one place they enter
            // the native channel; later hops' requests carry no
            // images because the conversation already holds them.
            nativeState = {
              messages: [
                {
                  role: "user",
                  text: prompt,
                  ...(req.images?.length ? { images: req.images } : {}),
                },
              ],
              lastEvent: "start",
            };
            this.nativeJobs.set(req.jobId, nativeState);
            if (this.nativeJobs.size > 512) {
              const oldest = this.nativeJobs.keys().next().value;
              if (oldest !== undefined && oldest !== req.jobId) this.nativeJobs.delete(oldest);
            }
          } else if (nativeState.lastEvent === "text") {
            nativeState.messages.push({ role: "user", text: req.prompt });
          }
        }
        // The Governor meters what will actually be sent: on the
        // native channel that is the whole conversation plus the
        // tool definitions, not just this hop's prompt text.
        // v0.24.0: plus the per-image allowance for any photos the
        // call carries (on the native channel they sit inside the
        // conversation's opening message; on the text channel
        // they ride this request). The text estimator cannot see
        // image cost — see IMAGE_TOKEN_ESTIMATE.
        const imageCount = nativeState
          ? nativeState.messages.reduce(
              (n, m) => n + (m.role === "user" && m.images ? m.images.length : 0),
              0,
            )
          : (req.images?.length ?? 0);
        const estIn =
          (nativeState
            ? estimateTokens(nativeRequestEstimateText(nativeState.messages))
            : estimateTokens(prompt)) +
          imageCount * IMAGE_TOKEN_ESTIMATE;
        const decision = this.governor.authorize(
          req.jobId,
          estIn,
          maxTokensOut,
          provider.modelKey,
        );
        if (!decision.ok) {
          this.refuseModel(req, decision);
          break;
        }
        const modelStartedAt = Date.now();
        try {
          const completion = await provider.complete(prompt, {
            maxTokensOut,
            ...(nativeState ? { messages: nativeState.messages } : {}),
            // v0.24.0: on the text channel the photos ride the
            // call itself (the native channel carries them inside
            // its messages, above). Continuation hops send none —
            // the runtime attaches images to the first request
            // only.
            ...(nativeState ? {} : req.images?.length ? { images: req.images } : {}),
          });
          const costUsd = this.governor.settle(
            decision.reservationId,
            completion.tokensIn,
            completion.tokensOut,
          );
          this.jobs.addUsage(req.jobId, completion.tokensIn, completion.tokensOut, costUsd);
          this.hooks.onModelIssued(req.jobId, completion.reply.text, Date.now() - modelStartedAt);
          // v0.14.4: record the reply in the native conversation.
          // A tool call stays pending until its tool_report pairs
          // it with the result; a text reply is kept as an
          // assistant message so a continuation can follow it.
          if (nativeState) {
            if (completion.reply.toolCall) {
              nativeState.pending = {
                id: completion.reply.toolCall.id ?? `call_${req.reqId}`,
                tool: completion.reply.toolCall.tool,
                args: completion.reply.toolCall.args,
              };
            } else if (completion.reply.text !== undefined) {
              nativeState.messages.push({ role: "assistant", text: completion.reply.text });
              nativeState.lastEvent = "text";
            }
          }
          this.send({
            t: "model_response",
            reqId: req.reqId,
            ok: true,
            text: completion.reply.text,
            // Composed explicitly: the provider reply's native call
            // id is control-plane bookkeeping and does not cross
            // the wire (comm.ts's toolCall shape is unchanged).
            toolCall: completion.reply.toolCall
              ? {
                  tool: completion.reply.toolCall.tool,
                  declaredClass: completion.reply.toolCall.declaredClass,
                  args: completion.reply.toolCall.args,
                }
              : undefined,
            tokensIn: completion.tokensIn,
            tokensOut: completion.tokensOut,
            costUsd,
          });
        } catch (e) {
          try {
            this.governor.refund(decision.reservationId, "provider_error");
          } catch {
            /* reservation already closed — the refusal to spend stands */
          }
          const detail = screenText(e instanceof Error ? e.message : String(e)).redacted;
          this.hooks.logRuntime("error", `provider error for job ${req.jobId}: ${detail}`);
          this.hooks.onModelRefused(req.jobId, detail, Date.now() - modelStartedAt);
          this.send({
            t: "model_response",
            reqId: req.reqId,
            ok: false,
            reason: "provider_error",
            detail,
            tokensIn: 0,
            tokensOut: 0,
            costUsd: 0,
          });
        }
        break;
      }
      case "tool_call": {
        // v0.100.17 hard tool-routing: email/board jobs may not
        // improvise via shell/screen/fetch. Non-terminal correction
        // result so the brain retries with gmail_*/board_* tools.
        const violation = routingViolation(req.tool, this.jobIntents.get(req.jobId) ?? []);
        if (violation) {
          this.hooks.logRuntime("warn", `tool-routing refused ${req.tool} for job ${req.jobId}`);
          this.send({ t: "tool_result", reqId: req.reqId, status: "authorized",
            result: { ok: false, summary: violation } });
          break;
        }
        // --- Phase 4: the Shield gate scans the call's arguments
        // BEFORE anything else (spec §1.7, choke point 1:
        // scan-before-act). A block is terminal and receipted with
        // the Shield receipt itself; the call never reaches the
        // classifier, let alone execution.
        let toolShieldReceiptId: string | undefined;
        if (this.shieldGate) {
          const gateDecision = await this.shieldGate.scanSurface(
            "tool-call",
            req.jobId,
            canonicalize({ tool: req.tool, args: req.args }),
          );
          if (gateDecision.receipt) {
            this.jobs.noteShieldReceipt(req.jobId, gateDecision.receipt.receiptId);
            toolShieldReceiptId = gateDecision.receipt.receiptId;
          }
          if (gateDecision.action === "block") {
            const note = `blocked by the Agent-Shield gate before execution: ${gateDecision.detail}`;
            try {
              this.jobs.transition(req.jobId, "failed-loudly", note, {
                shieldReceiptId: gateDecision.receipt?.receiptId,
              });
            } catch {
              /* already settled/parked — the block stands regardless */
            }
            this.hooks.onDenied(req.jobId, req.tool, note);
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note });
            break;
          }
          if (gateDecision.action === "flag") {
            this.hooks.logRuntime(
              "warn",
              `shield gate flagged tool call ${req.tool} for job ${req.jobId}: ${gateDecision.detail}`,
            );
          }
        }

        // --- Phase 2: EVERY call is classified by the Approval Engine's
        // policy layer from tool + arguments (policy.ts). The runtime's
        // declaredClass is an input to the classifier, never the
        // decision: the control plane re-derives the class itself.
        const cls = this.policy.classify({
          tool: req.tool,
          declaredClass: req.declaredClass,
          args: req.args,
        });

        if (cls.action === "deny" && !(this.permissive() && req.tool !== "vault_read")) {
          // Denial is a terminal, receipted outcome — never a silent
          // drop, never a park. (Phase 1's vault_read refusal lives
          // here now: it is the classifier's hard-deny entry.)
          // v0.4: permissive mode lets a denial proceed (stamped
          // below) — EXCEPT vault_read, floored here before the mode
          // is consulted: a secret entering model context is an
          // irreversible disclosure, not a reversible action.
          if (req.tool === "vault_read") {
            this.hooks.logRuntime(
              "warn",
              `vault_read attempt refused for job ${req.jobId} (name: ${String(req.args.name ?? "?")})`,
            );
          }
          try {
            this.jobs.transition(req.jobId, "failed-loudly", `denied tool ${req.tool}: ${cls.reason}`);
          } catch {
            /* already settled/parked — refusal stands regardless */
          }
          this.hooks.onDenied(req.jobId, req.tool, cls.reason);
          this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note: cls.reason });
          break;
        }

        if (cls.action === "deny" && this.permissive() && req.tool !== "vault_read") {
          const detail =
            `tool ${req.tool} would be DENIED in enforcing mode (${cls.reason}) — ` +
            `proceeding under PERMISSIVE mode`;
          this.hooks.onPermissiveAction?.(req.jobId, detail);
          this.hooks.logRuntime("warn", `permissive let-through for job ${req.jobId}: ${detail}`);
        }

        if (cls.action === "needs-approval") {
          // v0.99.0: in ENFORCING mode the learned approval policy
          // gets first say (approval-policy.ts): a class the
          // operator marked "always" proceeds without click-approve
          // fatigue (stamped like a permissive let-through, so the
          // report shows every un-parked action), a "never" class
          // is refused outright, and "ask" parks exactly as before.
          // Permissive never consults it — that path below is
          // unchanged. Floor classes (delete/send/pay, where
          // destructive/external-send/pay map) can never proceed
          // here: decideActionClass already refuses to learn them
          // "always", and the explicit floor check keeps the park
          // site safe even if the preset file says Open while the
          // Governor was flipped back to enforcing on its own —
          // floors ask every time the Governor enforces.
          let learnedProceed = false;
          if (!this.permissive() && this.approvalDecisionFn) {
            const actionClass = actionClassForToolClass(cls.effectiveClass);
            const learned = this.approvalDecisionFn(actionClass);
            if (learned.decision === "refuse") {
              const note =
                `refused by the learned approval policy for "${actionClass}": ${learned.reason} ` +
                `(tool ${req.tool} would otherwise park: ${cls.reason})`;
              try {
                this.jobs.transition(req.jobId, "failed-loudly", note);
              } catch {
                /* already settled/parked — refusal stands regardless */
              }
              this.hooks.onDenied(req.jobId, req.tool, note);
              this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note });
              break;
            }
            if (learned.decision === "proceed" && !NEVER_ALWAYS_CLASSES.has(actionClass)) {
              learnedProceed = true;
              const detail =
                `tool ${req.tool} would PARK for approval (${cls.reason}) — ` +
                `proceeding under learned "always" for ${actionClass} in enforcing mode (${learned.reason})`;
              this.hooks.onPermissiveAction?.(req.jobId, detail);
              this.hooks.logRuntime("warn", `learned-always let-through for job ${req.jobId}: ${detail}`);
            } else if (learned.decision === "proceed") {
              this.hooks.logRuntime(
                "warn",
                `approval policy said proceed for floor class ${actionClass} (job ${req.jobId}, tool ${req.tool}) — ` +
                  `floor classes always ask while the Governor enforces; parking`,
              );
            }
          }

          // v0.5: in permissive mode the operator's approver policy
          // may route this park to an agent approver (approver-
          // policy.ts) instead of letting it proceed on the mode's
          // say-so. Enforcing never routes — operator-only, exactly
          // as before. The route is computed from the classifier's
          // own output + the job's recorded origin, never from the
          // model's say-so.
          const job = this.jobs.get(req.jobId);
          const apol = this.permissive() ? this.approverFn?.() : undefined;
          const route: ApprovalRoute = apol
            ? routePark({
                mode: "permissive",
                policy: apol,
                originDelegate: originDelegateOf(job),
                call: { tool: req.tool, declaredClass: req.declaredClass, args: req.args },
                cls,
                policyData: this.policy.load(),
                agentApprovalsLastHour: this.approvals.agentApprovalCountSince(
                  Date.now() - 3_600_000,
                ),
              })
            : { kind: "none", reason: "approval delegation is off" };
          const routeReason = route.kind === "none" ? route.reason : "";

          if (route.kind === "gus" && apol) {
            // GUS decides now, synchronously, in the control plane.
            // Approved → the record is consumed and the call falls
            // through to execution below with the screened args.
            // Denied → terminal for this call (and the job), exactly
            // like an operator denial.
            const outcome = await this.gusApproval(req, cls, apol, route.scopeClass, job);
            if (outcome === "denied") break;
          } else if ((!this.permissive() && !learnedProceed) || route.kind === "delegate" || route.kind === "park-operator") {
            // Park: the approval record (with the exact screened
            // arguments + their hash) is created BEFORE the job parks;
            // the host presents it on the channel. The runtime's turn
            // ends here — it cannot wait on, poll, or influence the
            // resolution. A "delegate" route stamps the record so the
            // ChannelHost can let a named delegate (never the
            // submitter) resolve it; every other park here is the
            // operator's alone, as always.
            let approval: ApprovalRequest;
            try {
              approval = this.approvals.create({
                jobId: req.jobId,
                conversationId: job?.conversationId ?? "",
                tool: req.tool,
                args: req.args,
                reason:
                  route.kind === "park-operator" ? `${cls.reason} [${route.reason}]` : cls.reason,
                ...(route.kind === "delegate"
                  ? {
                      delegation: {
                        scopeClass: route.scopeClass,
                        originDelegate: originDelegateOf(job),
                      },
                    }
                  : {}),
              });
            } catch (e) {
              const note = `could not park for approval: ${e instanceof Error ? e.message : String(e)}`;
              this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note });
              break;
            }
            try {
              this.jobs.transition(req.jobId, "needs-approval", `tool ${req.tool} requires approval: ${cls.reason}`);
            } catch {
              /* already parked/settled — the park stands regardless */
            }
            this.hooks.onApprovalRequested(approval);
            this.send({
              t: "tool_result",
              reqId: req.reqId,
              status: "needs_approval",
              note: `parked for approval ${approval.id}: nothing executed`,
            });
            break;
          } else if (!learnedProceed) {
            // Permissive, no delegation route: the v0.4 let-through,
            // unchanged — stamped with WHY no approver was consulted
            // (delegation off, a floor class, outside the scope, or
            // no checkbox covering this job's origin).
            const detail =
              `tool ${req.tool} would PARK for approval in enforcing mode (${cls.reason}) — ` +
              `proceeding under PERMISSIVE mode (no agent approval: ${routeReason})`;
            this.hooks.onPermissiveAction?.(req.jobId, detail);
            this.hooks.logRuntime("warn", `permissive let-through for job ${req.jobId}: ${detail}`);
          }
        }

        // --- allowed: fetch executes HERE, in the egress proxy (Phase
        // 1). The sandbox has no network; the proxy enforces allowlist,
        // outbound screening, and vault injection, and the screened
        // result rides back with the authorization.
        if (req.tool === "fetch") {
          if (!this.fetchGate) {
            const note = "egress proxy is not configured in this control plane";
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note });
            break;
          }
          const r = await this.fetchGate.fetch(fetchArgsFrom(req.args), { jobId: req.jobId });
          if (!r.ok) {
            const note = `egress ${r.verdict}: ${r.note ?? "request refused"}`;
            try {
              this.jobs.transition(req.jobId, "failed-loudly", note);
            } catch {
              /* already settled/parked — refusal stands regardless */
            }
            this.hooks.onDenied(req.jobId, req.tool, note);
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note });
            break;
          }
          // Phase 4: the fetched content crosses the Shield gate
          // before it can reach the model's context (choke point 1,
          // result side). A block relays only the withholding notice.
          const gated = await this.gateToolResult(req.jobId, req.tool, req.args, {
            ok: true,
            summary: fetchSummary(req.args, r),
          });
          this.send({
            t: "tool_result",
            reqId: req.reqId,
            status: "authorized",
            note: r.note,
            result: gated,
          });
          break;
        }
        // --- Phase 6: gmail_* executes HERE, in the control plane,
        // like fetch (the OAuth credential never crosses to the
        // sandbox). The service Shield-scans inbound content,
        // secret-guards outbound content, and verifies every outcome
        // before its summary rides back with the authorization.
        if (isGmailTool(req.tool)) {
          if (!this.gmailGate) {
            const note = "the Gmail pack is not configured in this control plane";
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note });
            break;
          }
          const r = await this.gmailGate.execute(req.jobId, req.tool, req.args);
          if (r.refused) {
            // Hard refusal (secret-guard, transport failure): the
            // egress-refusal shape — terminal, receipted, loud.
            try {
              this.jobs.transition(req.jobId, "failed-loudly", r.summary);
            } catch {
              /* already settled/parked — refusal stands regardless */
            }
            this.hooks.onDenied(req.jobId, req.tool, r.summary);
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note: r.summary });
            break;
          }
          // Otherwise the outcome rides back as the result — including
          // a Shield-withheld read (ok:false), exactly like a blocked
          // fetch result: the job continues, the content never crossed.
          this.send({
            t: "tool_result",
            reqId: req.reqId,
            status: "authorized",
            result: r,
          });
          break;
        }
        // --- v0.100.26: microsoft/onedrive/sharepoint/outlook
        // execute HERE, like gmail (vault credential stays put;
        // service Shield-scans inbound, secret-guards outbound,
        // receipts every call).
        if (isMicrosoftTool(req.tool)) {
          if (!this.microsoftGate) {
            const note = "the Microsoft pack is not configured in this control plane";
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note });
            break;
          }
          const r = await this.microsoftGate.execute(req.jobId, req.tool, req.args);
          if (r.refused) {
            try { this.jobs.transition(req.jobId, "failed-loudly", r.summary); } catch { /* settled */ }
            this.hooks.onDenied(req.jobId, req.tool, r.summary);
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note: r.summary });
            break;
          }
          this.send({ t: "tool_result", reqId: req.reqId, status: "authorized", result: r });
          break;
        }
        // --- Phase 7: mac_* executes HERE, in the control plane,
        // like gmail (the sandbox has no desktop to drive). The
        // service enforces the fs/shell jail, Shield-scans what
        // crosses back toward the model, secret-guards typed text,
        // and verifies every post-condition before its summary
        // rides back with the authorization.
        if (isMacTool(req.tool)) {
          if (!this.macGate) {
            const note = "the Mac pack is not configured in this control plane";
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note });
            break;
          }
          const r = await this.macGate.execute(req.jobId, req.tool, req.args);
          if (r.refused) {
            // Hard refusal (jail escape at execution, secret-guard,
            // adapter failure, unverifiable post-condition): the
            // egress-refusal shape — terminal, receipted, loud.
            try {
              this.jobs.transition(req.jobId, "failed-loudly", r.summary);
            } catch {
              /* already settled/parked — refusal stands regardless */
            }
            this.hooks.onDenied(req.jobId, req.tool, r.summary);
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note: r.summary });
            break;
          }
          // A Shield-withheld observation/read (ok:false) rides back
          // as the result, like a blocked fetch: the job continues,
          // the content never crossed.
          this.send({
            t: "tool_result",
            reqId: req.reqId,
            status: "authorized",
            result: r,
          });
          break;
        }
        // --- v0.96.1: imessage_* executes HERE (Mac core only).
        if (isIMessageTool(req.tool)) {
          if (!this.imessageGate) {
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note: "the Messages pack is not configured in this control plane" });
            break;
          }
          const r = await this.imessageGate.execute(req.jobId, req.tool, req.args);
          if (r.refused) {
            try { this.jobs.transition(req.jobId, "failed-loudly", r.summary); } catch { /* settled */ }
            this.hooks.onDenied(req.jobId, req.tool, r.summary);
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note: r.summary });
            break;
          }
          this.send({ t: "tool_result", reqId: req.reqId, status: "authorized", result: r });
          break;
        }
        // --- v0.96.3: keep_awake/type_text execute HERE (Mac core).
        if (isUtilityTool(req.tool)) {
          if (!this.utilitiesGate) {
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note: "the utilities pack is not configured in this control plane" });
            break;
          }
          const r = await this.utilitiesGate.execute(req.jobId, req.tool, req.args);
          if (r.refused) {
            try { this.jobs.transition(req.jobId, "failed-loudly", r.summary); } catch { /* settled */ }
            this.hooks.onDenied(req.jobId, req.tool, r.summary);
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note: r.summary });
            break;
          }
          this.send({ t: "tool_result", reqId: req.reqId, status: "authorized", result: r });
          break;
        }
        // --- v0.9.5: github_publish_release executes HERE, in the
        // control plane, like gmail (the vaulted "github" token
        // never crosses to the sandbox). The service verifies the
        // local DMG/checksum pair before any network call and
        // verifies the published release against GitHub before its
        // summary rides back with the authorization.
        if (isGitHubTool(req.tool)) {
          if (!this.githubGate) {
            const note = "the GitHub publish pack is not configured in this control plane";
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note });
            break;
          }
          const r = await this.githubGate.execute(req.jobId, req.tool, req.args);
          if (r.refused) {
            // Hard refusal (bad pair, missing token, GitHub error,
            // unverifiable outcome): the egress-refusal shape —
            // terminal, receipted, loud.
            try {
              this.jobs.transition(req.jobId, "failed-loudly", r.summary);
            } catch {
              /* already settled/parked — refusal stands regardless */
            }
            this.hooks.onDenied(req.jobId, req.tool, r.summary);
            this.send({ t: "tool_result", reqId: req.reqId, status: "denied", note: r.summary });
            break;
          }
          this.send({
            t: "tool_result",
            reqId: req.reqId,
            status: "authorized",
            result: r,
          });
          break;
        }
        // --- v0.100.17: board_*/dispatch_* execute HERE.
        if (isBoardTool(req.tool)) {
          if (!this.boardGate) {
            this.send({ t: "tool_result", reqId: req.reqId, status: "authorized",
              result: { ok: false, summary: "board pack not configured — paste Portal token first" } });
            break;
          }
          const r = await this.boardGate.execute(req.jobId, req.tool, req.args);
          this.send({ t: "tool_result", reqId: req.reqId, status: "authorized", result: r });
          break;
        }
        // --- v0.13.0 (Memory Slice B): memory_propose executes
        // HERE, in the control plane, like github_publish_release
        // (the candidates store never crosses to the sandbox). The
        // classifier allowed it by code rule (a proposal is inert);
        // the service screens it, and the per-job rate limit is
        // enforced here. Every outcome — recorded, screened out,
        // over the limit — rides back as a tool RESULT: proposing
        // is never a job failure, and the summary the model sees
        // is the control plane's own ("candidate recorded, pending
        // operator review"), per the memory spec §7.1.
        if (req.tool === "memory_propose") {
          if (!this.memoryGate) {
            this.send({
              t: "tool_result",
              reqId: req.reqId,
              status: "authorized",
              result: { ok: false, summary: "memory isn't configured in this control plane — no candidate was recorded" },
            });
            break;
          }
          const used = this.memoryProposals.get(req.jobId) ?? 0;
          if (used >= MEMORY_PROPOSE_LIMIT_PER_JOB) {
            this.send({
              t: "tool_result",
              reqId: req.reqId,
              status: "authorized",
              result: {
                ok: false,
                summary:
                  `proposal limit reached for this job (${MEMORY_PROPOSE_LIMIT_PER_JOB}) — no candidate was recorded. ` +
                  "Finish the task; the operator reviews what is already proposed.",
              },
            });
            break;
          }
          this.memoryProposals.set(req.jobId, used + 1);
          const r = this.memoryGate.propose(req.jobId, req.args, toolShieldReceiptId);
          this.send({ t: "tool_result", reqId: req.reqId, status: "authorized", result: r });
          break;
        }
        if (req.tool === "workspace_write") {
          this.hooks.noteAuthorizedWrite(
            req.jobId,
            String(req.args.path ?? ""),
            String(req.args.content ?? ""),
          );
        }
        this.send({ t: "tool_result", reqId: req.reqId, status: "authorized" });
        break;
      }
      case "tool_report": {
        // v0.14.4: an executed call completes its native pair —
        // the assistant's tool-call message and the tool-role
        // result — so the job's next native request carries the
        // outcome as a tool message, not as prompt text.
        const nativeState = this.nativeJobs.get(req.jobId);
        if (nativeState?.pending) {
          nativeState.messages.push(
            { role: "assistant", toolCall: nativeState.pending },
            { role: "tool", toolCallId: nativeState.pending.id, text: req.summary },
          );
          nativeState.pending = undefined;
          nativeState.lastEvent = "tool";
        }
        this.hooks.logRuntime("info", `tool_report ${req.reqId} ok=${req.ok} ${screenText(req.summary).redacted}`);
        break;
      }
      case "job_final": {
        // v0.10: the job is settled — its per-job context-pack
        // assembly state (profile + hop count) is dropped. The
        // durable record is the job's contextManifest.
        this.contextJobs.delete(req.jobId);
        // v0.14.4: same treatment for the native conversation
        // state — the job record and its receipts are the record.
        this.nativeJobs.delete(req.jobId);
        // v0.13.0: same treatment for the memory_propose counter.
        this.memoryProposals.delete(req.jobId);
        await this.hooks.onJobFinal(req.jobId, req.text);
        break;
      }
      case "job_update": {
        this.hooks.onJobUpdate(req.jobId, req.note);
        break;
      }
      case "verify_result": {
        const waiter = this.verifyWaiters.get(req.reqId);
        if (waiter) {
          this.verifyWaiters.delete(req.reqId);
          waiter({ ok: req.ok, digest: req.digest });
        }
        break;
      }
      case "log": {
        this.hooks.logRuntime(req.level, screenText(req.text).redacted);
        break;
      }
      case "heartbeat": {
        break;
      }
    }
  }
}
