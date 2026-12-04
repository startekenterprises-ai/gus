/**
 * The Front Door mediation pipeline (Front Door spec §3b) —
 * step 1 (v0.51) + step 2 (v0.55).
 *
 *   agent → [token auth] → [Shield scan: arguments, "tool-call"]
 *         → [policy classification] → [allowance profile]
 *         → [park for the operator, when the profile says ask]
 *         → upstream → [Shield scan: result, "tool-result"] → agent
 *
 * Every step that decides anything writes the record: the gate's
 * own log (gate.jsonl, via ShieldGate, carrying the Shield
 * receipt) plus one front-door entry in receipts.jsonl per
 * mediated call — who asked (delegate), which upstream and tool,
 * what was decided, the allowance rule that decided it, and the
 * local receipt binding the entry. Blocked content never reaches
 * the upstream; a blocked result never reaches the agent. A
 * refusal is always DELIVERED to the requester as a plain-words
 * MCP error result with the receipt id — never silently dropped
 * (the v0.49.0 lesson, applied to a new surface).
 *
 * Step 2 changes the middle of the pipeline, nothing else:
 *   - MULTIPLE upstreams are proxied (step 1 connected only the
 *     first registration); tools stay namespaced per upstream.
 *   - The read-only rule is replaced by per-delegate ALLOWANCE
 *     PROFILES (allowances.ts): per tool class — allow / ask /
 *     never — layered over the classifier. A classifier "deny"
 *     still refuses before the profile is consulted; a classifier
 *     park is exactly what a profile "allow" answers (the
 *     operator's standing answer for this delegate). Floor classes
 *     (destructive, external-send) are never auto-approved by any
 *     profile: an "allow" there is a refusal, on the receipt.
 *   - "ask" PARKS: the call waits on the core's ApprovalEngine
 *     (injected as a port — this package never depends on the
 *     control plane), the same durable queue and panel surface
 *     GUS's own jobs park in. Approval is hash-bound and
 *     single-use: the gateway consumes it BEFORE forwarding, and
 *     forwards the approval's stored (screened) arguments, never
 *     a fresh copy. Denial and timeout (= denial) refuse the call
 *     in plain words. A deployment that wires no approval port
 *     keeps step 1's behavior for parks: a plain-words refusal.
 *   - Shield scanning is untouched and unconditional: the
 *     allowance is an ADDITIONAL gate, never a bypass — arguments
 *     are scanned before classification, results before return,
 *     parked or not, allowed-by-profile or not.
 */
import { appendFileSync } from "node:fs";
import { join } from "node:path";
import {
  LocalReceiptIssuer,
  sha256Hex,
  type GateDecision,
  type ShieldGate,
} from "@gus/gate";
import type { ToolClass } from "@gus/shared";
import {
  AllowanceStore,
  isFloorClass,
  type AllowanceResolution,
} from "./allowances.js";
import { GatewayTokenStore } from "./tokens.js";
import {
  loadUpstreamRegistrations,
  UpstreamConnection,
  type McpCallResult,
  type McpToolDef,
  type UpstreamRegistration,
} from "./upstream.js";

/** The policy classifier's shape, structurally — the control plane
 *  passes PolicyStore.classify; tests pass a stand-in. Defined here
 *  so this package never depends on the control plane. */
export interface ClassificationView {
  action: "allow" | "deny" | "needs-approval";
  effectiveClass: ToolClass;
  reason: string;
}
export type ClassifyFn = (call: {
  tool: string;
  declaredClass: ToolClass;
  args: Record<string, unknown>;
}) => ClassificationView;

/**
 * The core approval queue's shape, structurally — the control
 * plane passes an adapter over its ApprovalEngine; tests pass a
 * stand-in. The gateway's contract with it:
 *   request() creates ONE pending, hash-bound approval for the
 *     exact call and returns its id + expiry;
 *   view() reports its state — the stored (screened) arguments
 *     ride back on "approved", and execution uses THOSE;
 *   consume() burns an approved request before execution, so it
 *     can never be replayed.
 */
export interface FrontDoorApprovalPort {
  request(input: {
    callId: string;
    delegate: string;
    tool: string;
    args: Record<string, unknown>;
    reason: string;
  }): { id: string; expiresAt: number };
  view(
    id: string,
  ):
    | {
        status: "pending" | "approved" | "denied" | "expired" | "consumed";
        args?: Record<string, unknown>;
        resolvedBy?: string;
      }
    | undefined;
  consume(id: string): void;
}

export type FrontDoorDecision =
  | "allowed"
  | "allowed-flagged"
  | "allowed-after-approval"
  | "blocked-arguments"
  | "blocked-result"
  /** Step 1 only — the read-only rule step 2 replaced with
   *  allowance profiles. Kept in the vocabulary because step-1
   *  receipts on disk carry it. */
  | "refused-not-read-only"
  | "refused-policy"
  | "refused-needs-approval"
  | "refused-allowance"
  | "refused-floor"
  | "denied-approval"
  | "refused-unknown-tool"
  | "upstream-error";

export interface FrontDoorReceiptEntry {
  kind: "front-door";
  ts: number;
  id: string;
  delegate: string;
  upstream: string;
  tool: string;
  decision: FrontDoorDecision;
  detail: string;
  /** Step 2: the allowance rule that decided this call, when the
   *  allowance layer was reached (absent on pre-allowance refusals
   *  like a blocked arguments scan). */
  allowance?: AllowanceResolution;
  /** Step 2: the ApprovalEngine request id, when the call parked. */
  approvalId?: string;
  /** Shield receipt ids of the scans that decided this call, in
   *  order (arguments scan, then result scan when one ran). */
  shieldReceiptIds: string[];
  receipt: ReturnType<LocalReceiptIssuer["issue"]>;
}

export interface FrontDoorUpstreamStatus {
  id: string;
  refused?: string;
  connected: boolean;
  lastError?: string;
  scans: { path: string; verdict: string }[];
}

export interface FrontDoorStatus {
  /** The first registration (step 1's field — the panel's older
   *  copy reads it; `upstreams` below is the full picture). */
  upstream: FrontDoorUpstreamStatus | null;
  /** Registrations beyond the first (ids only). Step 2 proxies
   *  them too — this field is kept for shape compatibility. */
  extraUpstreams: string[];
  /** Step 2: every registration, proxied or refused. */
  upstreams: FrontDoorUpstreamStatus[];
  delegates: { name: string; createdAt: number; revoked: boolean }[];
}

function textResult(text: string, isError = false): McpCallResult {
  return { content: [{ type: "text", text }], isError };
}

/** The text the result scan reads: every text block verbatim; any
 *  other block JSON-serialized, so nothing rides past unscanned in
 *  a non-text shape. */
export function resultTextForScan(result: McpCallResult): string {
  if (!Array.isArray(result.content)) return JSON.stringify(result);
  return result.content
    .map((block) => {
      const b = block as { type?: string; text?: unknown } | null;
      if (b && b.type === "text" && typeof b.text === "string") return b.text;
      return JSON.stringify(block);
    })
    .join("\n");
}

const sleep = (ms: number): Promise<void> => new Promise((r) => setTimeout(r, ms));

export class FrontDoor {
  readonly tokens: GatewayTokenStore;
  readonly allowances: AllowanceStore;
  private registrations: UpstreamRegistration[];
  private connections = new Map<string, UpstreamConnection>();
  private issuer: LocalReceiptIssuer;
  private counter = 0;

  constructor(
    private deps: {
      stateDir: string;
      gate: ShieldGate;
      classify: ClassifyFn;
      tokens?: GatewayTokenStore;
      allowances?: AllowanceStore;
      /** Step 2: the core approval queue. Absent = parks refuse
       *  (step 1's behavior) — the door never invents an approval
       *  channel of its own. */
      approvals?: FrontDoorApprovalPort;
      /** How often a parked call re-checks the approval queue. */
      parkPollMs?: number;
      issuer?: LocalReceiptIssuer;
    },
  ) {
    this.tokens = deps.tokens ?? new GatewayTokenStore(join(deps.stateDir, "front-door-tokens.json"));
    this.allowances =
      deps.allowances ?? new AllowanceStore(join(deps.stateDir, "front-door-allowances.json"));
    this.issuer = deps.issuer ?? new LocalReceiptIssuer(join(deps.stateDir, "receipt-stub.key"));
    this.registrations = loadUpstreamRegistrations(deps.stateDir);
    for (const reg of this.registrations) {
      if (!reg.refused) this.connections.set(reg.config.id, new UpstreamConnection(reg.config));
    }
  }

  /** Token → delegate identity, or null (refused before any tool
   *  list is served — server.ts enforces this at the door). */
  authenticate(token: string): { name: string } | null {
    return this.tokens.authenticate(token);
  }

  private upstreamStatus(reg: UpstreamRegistration): FrontDoorUpstreamStatus {
    const conn = this.connections.get(reg.config.id);
    return {
      id: reg.config.id,
      refused: reg.refused,
      connected: conn?.connected ?? false,
      lastError: conn?.lastError,
      scans: reg.scans.map((s) => ({ path: s.path, verdict: s.result.verdict })),
    };
  }

  status(): FrontDoorStatus {
    const upstreams = this.registrations.map((r) => this.upstreamStatus(r));
    return {
      upstream: upstreams[0] ?? null,
      // Step 2 proxies EVERY registered upstream; the step-1 field
      // stays for shape compatibility and is always empty now.
      extraUpstreams: [],
      upstreams,
      delegates: this.tokens.list(),
    };
  }

  /** The registration a namespaced tool name belongs to — the
   *  "<id>__" prefix decides. Registration ids cannot contain "__"
   *  (refused at load), so a prefix match can never be ambiguous. */
  private registrationFor(namespacedName: string): UpstreamRegistration | undefined {
    return this.registrations.find((r) => namespacedName.startsWith(`${r.config.id}__`));
  }

  /** The proxied tool list: the union of every registered
   *  upstream's tools, namespaced by upstream so collisions are
   *  visible rather than silent (spec §3b). Tools are listed
   *  whether or not a given delegate's allowance will run them —
   *  a refusal happens at CALL time, in plain words and on the
   *  receipt, so the agent learns why instead of guessing at a
   *  missing tool. An upstream that cannot be reached contributes
   *  no tools this time; its status carries the reason. */
  async listTools(): Promise<McpToolDef[]> {
    const out: McpToolDef[] = [];
    for (const reg of this.registrations) {
      const conn = this.connections.get(reg.config.id);
      if (!conn) continue;
      try {
        const tools = await conn.listTools();
        for (const t of tools) out.push({ ...t, name: `${reg.config.id}__${t.name}` });
      } catch {
        /* unreachable upstream — status() carries lastError */
      }
    }
    return out;
  }

  private writeReceipt(entry: Omit<FrontDoorReceiptEntry, "kind" | "ts" | "receipt"> & {
    argsForHash: string;
  }): FrontDoorReceiptEntry {
    const receipt = this.issuer.issue({
      jobId: entry.id,
      state: entry.decision,
      contentHash: sha256Hex(entry.argsForHash),
      costUsd: 0,
    });
    const full: FrontDoorReceiptEntry = {
      kind: "front-door",
      ts: Date.now(),
      id: entry.id,
      delegate: entry.delegate,
      upstream: entry.upstream,
      tool: entry.tool,
      decision: entry.decision,
      detail: entry.detail,
      ...(entry.allowance ? { allowance: entry.allowance } : {}),
      ...(entry.approvalId ? { approvalId: entry.approvalId } : {}),
      shieldReceiptIds: entry.shieldReceiptIds,
      receipt,
    };
    try {
      appendFileSync(join(this.deps.stateDir, "receipts.jsonl"), JSON.stringify(full) + "\n");
    } catch {
      /* the receipts file is control-plane local; a write failure
         must never turn a refusal into a pass-through — the
         decision the caller applies is already made. */
    }
    return full;
  }

  private refuse(
    base: {
      id: string;
      delegate: string;
      upstream: string;
      tool: string;
      argsForHash: string;
      allowance?: AllowanceResolution;
      approvalId?: string;
    },
    decision: FrontDoorDecision,
    detail: string,
    shieldReceiptIds: string[],
    message: string,
  ): McpCallResult {
    const entry = this.writeReceipt({ ...base, decision, detail, shieldReceiptIds });
    return textResult(`${message} (Front Door receipt ${entry.receipt.receiptId})`, true);
  }

  /**
   * Park a call on the approval queue and wait for the operator.
   * Resolves to the approval's stored arguments when the operator
   * approves (already consumed — single-use, burned before
   * anything forwards), or to the refusal the gateway should
   * deliver. Timeout is a denial, inherited from the engine.
   */
  private async parkForApproval(
    base: {
      id: string;
      delegate: string;
      upstream: string;
      tool: string;
      argsForHash: string;
      allowance?: AllowanceResolution;
    },
    args: Record<string, unknown>,
    reason: string,
    shieldIds: string[],
  ): Promise<{ ok: true; args: Record<string, unknown>; approvalId: string } | { ok: false; result: McpCallResult }> {
    const port = this.deps.approvals;
    if (!port) {
      return {
        ok: false,
        result: this.refuse(base, "refused-needs-approval",
          `the call needs the operator's approval (${reason}) — this Front Door is not connected to the approval queue, so it is refused`,
          shieldIds,
          `GUS won't run "${base.tool}" yet: it needs the operator's approval (${reason}), and this Front Door isn't connected to the approval queue.`),
      };
    }
    let req: { id: string; expiresAt: number };
    try {
      req = port.request({
        callId: base.id,
        delegate: base.delegate,
        tool: base.tool,
        args,
        reason,
      });
    } catch (e) {
      return {
        ok: false,
        result: this.refuse(base, "refused-needs-approval",
          `the approval could not be created (${e instanceof Error ? e.message : String(e)}) — refused, fail-closed`,
          shieldIds,
          `GUS won't run "${base.tool}" yet: the approval for it could not be created, so nothing ran.`),
      };
    }
    const parked = { ...base, approvalId: req.id };
    const pollMs = this.deps.parkPollMs ?? 250;
    for (;;) {
      const view = port.view(req.id);
      if (!view || view.status === "consumed") {
        // The record vanished, or someone else burned the
        // approval — either way the gateway cannot prove THIS
        // approval covers THIS call. Fail closed.
        return {
          ok: false,
          result: this.refuse(parked, "denied-approval",
            "the parked approval was consumed elsewhere before the gateway could use it — the call did not run",
            shieldIds,
            `GUS won't run "${base.tool}": its approval was used up elsewhere, so nothing ran.`),
        };
      }
      if (view.status === "approved") {
        try {
          port.consume(req.id);
        } catch {
          return {
            ok: false,
            result: this.refuse(parked, "denied-approval",
              "the approval could not be consumed by the gateway (already resolved elsewhere) — the call did not run",
              shieldIds,
              `GUS won't run "${base.tool}": its approval could not be claimed, so nothing ran.`),
          };
        }
        // Execution uses the approval's stored (screened)
        // arguments — never a fresh copy from the requester.
        return { ok: true, args: view.args ?? args, approvalId: req.id };
      }
      if (view.status === "denied" || view.status === "expired") {
        const timedOut = view.status === "expired";
        return {
          ok: false,
          result: this.refuse(parked, "denied-approval",
            timedOut
              ? "the operator did not answer in time — an unanswered approval is a denial"
              : `the operator denied the call${view.resolvedBy ? ` (resolved by ${view.resolvedBy})` : ""}`,
            shieldIds,
            timedOut
              ? `GUS didn't run "${base.tool}": the operator didn't answer the approval in time, and an unanswered approval counts as no.`
              : `GUS didn't run "${base.tool}": the operator said no to this one.`),
        };
      }
      if (Date.now() >= req.expiresAt) {
        // The queue's own sweep will mark it expired; the gateway
        // stops waiting at the same deadline — timeout is a denial.
        return {
          ok: false,
          result: this.refuse(parked, "denied-approval",
            "the operator did not answer in time — an unanswered approval is a denial",
            shieldIds,
            `GUS didn't run "${base.tool}": the operator didn't answer the approval in time, and an unanswered approval counts as no.`),
        };
      }
      await sleep(pollMs);
    }
  }

  /**
   * Mediate one tools/call. `delegate` is the authenticated token
   * identity (server.ts refuses unauthenticated requests before
   * this is reachable). Always resolves to a CallToolResult —
   * refusals are error results, never thrown exceptions.
   */
  async callTool(
    delegate: string,
    namespacedName: string,
    args: Record<string, unknown>,
  ): Promise<McpCallResult> {
    const id = `fd-${Date.now().toString(36)}-${++this.counter}`;
    const argsJson = JSON.stringify({ tool: namespacedName, arguments: args });
    const reg = this.registrationFor(namespacedName);
    const conn = reg ? this.connections.get(reg.config.id) : undefined;
    const base = {
      id,
      delegate,
      upstream: reg?.config.id ?? "",
      tool: namespacedName,
      argsForHash: argsJson,
    };

    if (!reg) {
      return this.refuse(base, "refused-unknown-tool",
        `"${namespacedName}" is not a tool the Front Door serves`,
        [], `GUS doesn't know a tool called "${namespacedName}".`);
    }
    if (!conn) {
      return this.refuse(base, "refused-unknown-tool",
        `the upstream "${reg.config.id}" is not connected: ${reg.refused ?? "no connection"}`,
        [], `GUS can't run "${namespacedName}": its tool server isn't connected through the Front Door right now.`);
    }
    const rawName = namespacedName.slice(reg.config.id.length + 2);

    let tool: McpToolDef | undefined;
    try {
      tool = (await conn.listTools()).find((t) => t.name === rawName);
    } catch (e) {
      return this.refuse(base, "upstream-error",
        `the upstream could not be reached to list its tools (${e instanceof Error ? e.message : String(e)})`,
        [], `GUS couldn't reach the tool's server to run "${namespacedName}".`);
    }
    if (!tool) {
      return this.refuse(base, "refused-unknown-tool",
        `the upstream "${reg.config.id}" has no tool "${rawName}"`,
        [], `GUS doesn't know a tool called "${namespacedName}".`);
    }

    // 1. Scan the arguments BEFORE classification and before
    //    anything reaches the upstream (scan-before-act). The
    //    allowance never waives this — it is an additional gate,
    //    not a bypass.
    const argScan: GateDecision = await this.deps.gate.scanSurface("tool-call", id, argsJson);
    const shieldIds: string[] = argScan.receipt ? [argScan.receipt.receiptId] : [];
    if (argScan.action === "block") {
      return this.refuse(base, "blocked-arguments",
        `arguments scan blocked the call: ${argScan.detail}`, shieldIds,
        `GUS stopped this call before it ran. ${argScan.detail}`);
    }

    // 2. Classify with the existing policy classifier. The class
    //    comes from the tool's own MCP annotations: readOnlyHint is
    //    the protocol's read-only claim; destructiveHint floors at
    //    destructive; an explicit non-read-only is a write; no
    //    annotation at all is unclassified (declared "write" to the
    //    classifier — never presumed read-only).
    const ann = tool.annotations ?? {};
    const readOnly = ann.readOnlyHint === true;
    const declaredClass: ToolClass =
      ann.destructiveHint === true ? "destructive" : readOnly ? "read" : "write";
    const classification = this.deps.classify({ tool: namespacedName, declaredClass, args });
    if (classification.action === "deny") {
      return this.refuse(base, "refused-policy",
        `policy classification denied the call: ${classification.reason}`, shieldIds,
        `GUS won't run "${namespacedName}": ${classification.reason}.`);
    }

    // 3. The allowance layer (step 2): this delegate's profile
    //    decides allow / ask / never for the call's effective
    //    class. The classifier's park is what a profile "allow"
    //    answers; a profile "never" refuses even a classifier
    //    "allow"; floor classes are never auto-approved.
    const allowance = this.allowances.ruleFor(delegate, namespacedName, classification.effectiveClass);
    const abase = { ...base, allowance };
    const floor = isFloorClass(classification.effectiveClass);
    if (allowance.rule === "never") {
      return this.refuse(abase, "refused-allowance",
        `${delegate}'s allowance profile says never for ${classification.effectiveClass} calls (rule source: ${allowance.source})`,
        shieldIds,
        `GUS won't run "${namespacedName}": the operator's allowance for ${delegate} says never for this kind of call.`);
    }
    if (floor && allowance.rule === "allow") {
      return this.refuse(abase, "refused-floor",
        `${classification.effectiveClass} is a floor class — never auto-approved by any allowance profile, even though ${delegate}'s profile says allow (rule source: ${allowance.source})`,
        shieldIds,
        `GUS won't run "${namespacedName}" on a standing allowance: ${classification.effectiveClass} calls always need the operator's own one-time say-so, and this profile can't give it in advance.`);
    }

    let forwardArgs = args;
    let approvalId: string | undefined;
    if (allowance.rule === "ask") {
      const parked = await this.parkForApproval(
        abase,
        args,
        `Front Door: ${delegate} asked to run ${namespacedName} (${classification.effectiveClass} class) — ` +
          `its allowance says ask first (rule source: ${allowance.source}); classifier: ${classification.reason}`,
        shieldIds,
      );
      if (!parked.ok) return parked.result;
      forwardArgs = parked.args;
      approvalId = parked.approvalId;
    }
    // rule "allow": the profile is the operator's standing answer
    // for this delegate — it satisfies a classifier park as well
    // as a classifier allow (floor classes already refused above).

    // 4. Forward to the upstream.
    let result: McpCallResult;
    try {
      result = await conn.callTool(rawName, forwardArgs);
    } catch (e) {
      return this.refuse({ ...abase, approvalId }, "upstream-error",
        `the upstream failed to answer (${e instanceof Error ? e.message : String(e)})`,
        shieldIds, `GUS couldn't get an answer from the tool's server for "${namespacedName}".`);
    }

    // 5. Scan the result BEFORE it can reach the calling agent.
    const resultScan: GateDecision = await this.deps.gate.scanSurface(
      "tool-result",
      id,
      resultTextForScan(result),
    );
    if (resultScan.receipt) shieldIds.push(resultScan.receipt.receiptId);
    if (resultScan.action === "block") {
      return this.refuse({ ...abase, approvalId }, "blocked-result",
        `result scan blocked the answer: ${resultScan.detail}`, shieldIds,
        `GUS stopped this tool's answer on its way back to you. ${resultScan.detail} The answer itself was not passed on.`);
    }

    const flagged = argScan.action === "flag" || resultScan.action === "flag";
    const via = approvalId
      ? `ran after the operator approved the parked call (approval ${approvalId})`
      : allowance.source === "builtin" && classification.action === "allow"
        ? "call ran; arguments and result scanned, no block"
        : `allowed by ${delegate}'s allowance profile (${classification.effectiveClass}: ${allowance.rule} via ${allowance.source})`;
    this.writeReceipt({
      ...abase,
      approvalId,
      decision: approvalId ? "allowed-after-approval" : flagged ? "allowed-flagged" : "allowed",
      detail: flagged
        ? `${via}; a scan flagged it (${argScan.action === "flag" ? argScan.detail : resultScan.detail})`
        : via === "call ran; arguments and result scanned, no block"
          ? via
          : `${via}; arguments and result scanned, no block`,
      shieldReceiptIds: shieldIds,
    });
    return result;
  }

  async close(): Promise<void> {
    for (const conn of this.connections.values()) {
      await conn.close();
    }
    this.connections.clear();
  }
}

/**
 * The onboarding snippet (spec §3e) — Claude Code shape. The token
 * rides in an env REFERENCE, never the raw value: the operator puts
 * the token in their environment once, and the snippet is safe to
 * paste anywhere.
 */
export function claudeCodeConfigSnippet(mcpUrl: string): string {
  return JSON.stringify(
    {
      mcpServers: {
        gus: {
          type: "http",
          url: mcpUrl,
          headers: { Authorization: "Bearer ${GUS_FRONT_DOOR_TOKEN}" },
        },
      },
    },
    null,
    2,
  );
}
