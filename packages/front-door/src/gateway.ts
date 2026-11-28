/**
 * The Front Door mediation pipeline (Front Door spec §3b) — step 1.
 *
 * One upstream, read-only tools only, everything scanned both ways:
 *
 *   agent → [token auth] → [Shield scan: arguments, "tool-call"]
 *         → [policy classification] → [read-only rule]
 *         → upstream → [Shield scan: result, "tool-result"] → agent
 *
 * Every step that decides anything writes the record: the gate's own
 * log (gate.jsonl, via ShieldGate, carrying the Shield receipt) plus
 * one front-door entry in receipts.jsonl per mediated call — who
 * asked (delegate), which upstream and tool, what was decided, and
 * the local receipt binding the entry. Blocked content never reaches
 * the upstream; a blocked result never reaches the agent. A refusal
 * is always DELIVERED to the requester as a plain-words MCP error
 * result with the receipt id — never silently dropped (the v0.49.0
 * lesson, applied to a new surface).
 *
 * Step 1's decision set is run / refuse. There is no parking yet
 * (step 2 adds allowances): a call the classifier says needs
 * approval is refused in plain words that say exactly that.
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

export type FrontDoorDecision =
  | "allowed"
  | "allowed-flagged"
  | "blocked-arguments"
  | "blocked-result"
  | "refused-not-read-only"
  | "refused-policy"
  | "refused-needs-approval"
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
  /** Shield receipt ids of the scans that decided this call, in
   *  order (arguments scan, then result scan when one ran). */
  shieldReceiptIds: string[];
  receipt: ReturnType<LocalReceiptIssuer["issue"]>;
}

export interface FrontDoorStatus {
  upstream: {
    id: string;
    refused?: string;
    connected: boolean;
    lastError?: string;
    scans: { path: string; verdict: string }[];
  } | null;
  /** Registrations beyond the first — step 1 proxies one. */
  extraUpstreams: string[];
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

export class FrontDoor {
  readonly tokens: GatewayTokenStore;
  private registrations: UpstreamRegistration[];
  private upstream?: UpstreamConnection;
  private issuer: LocalReceiptIssuer;
  private counter = 0;

  constructor(
    private deps: {
      stateDir: string;
      gate: ShieldGate;
      classify: ClassifyFn;
      tokens?: GatewayTokenStore;
      issuer?: LocalReceiptIssuer;
    },
  ) {
    this.tokens = deps.tokens ?? new GatewayTokenStore(join(deps.stateDir, "front-door-tokens.json"));
    this.issuer = deps.issuer ?? new LocalReceiptIssuer(join(deps.stateDir, "receipt-stub.key"));
    this.registrations = loadUpstreamRegistrations(deps.stateDir);
    const first = this.registrations[0];
    if (first && !first.refused) {
      this.upstream = new UpstreamConnection(first.config);
    }
  }

  /** Token → delegate identity, or null (refused before any tool
   *  list is served — server.ts enforces this at the door). */
  authenticate(token: string): { name: string } | null {
    return this.tokens.authenticate(token);
  }

  status(): FrontDoorStatus {
    const first = this.registrations[0];
    return {
      upstream: first
        ? {
            id: first.config.id,
            refused: first.refused,
            connected: this.upstream?.connected ?? false,
            lastError: this.upstream?.lastError,
            scans: first.scans.map((s) => ({ path: s.path, verdict: s.result.verdict })),
          }
        : null,
      extraUpstreams: this.registrations.slice(1).map((r) => r.config.id),
      delegates: this.tokens.list(),
    };
  }

  private prefix(): string | null {
    const first = this.registrations[0];
    return first && !first.refused ? `${first.config.id}__` : null;
  }

  /** The proxied tool list, namespaced by upstream so collisions
   *  are visible rather than silent (spec §3b). Tools are listed
   *  whether or not step 1 will run them — a non-read-only tool is
   *  refused at CALL time, in plain words and on the receipt, so
   *  the agent learns why instead of guessing at a missing tool. */
  async listTools(): Promise<McpToolDef[]> {
    const prefix = this.prefix();
    if (!prefix || !this.upstream) return [];
    const tools = await this.upstream.listTools();
    return tools.map((t) => ({ ...t, name: `${prefix}${t.name}` }));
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
    base: { id: string; delegate: string; upstream: string; tool: string; argsForHash: string },
    decision: FrontDoorDecision,
    detail: string,
    shieldReceiptIds: string[],
    message: string,
  ): McpCallResult {
    const entry = this.writeReceipt({ ...base, decision, detail, shieldReceiptIds });
    return textResult(`${message} (Front Door receipt ${entry.receipt.receiptId})`, true);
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
    const prefix = this.prefix();
    const base = {
      id,
      delegate,
      upstream: this.registrations[0]?.config.id ?? "",
      tool: namespacedName,
      argsForHash: argsJson,
    };

    if (!prefix || !this.upstream) {
      return this.refuse(base, "refused-unknown-tool",
        "no upstream is registered (or the registration was refused), so no tool can run",
        [], `GUS can't run "${namespacedName}": no tool server is connected through the Front Door right now.`);
    }
    if (!namespacedName.startsWith(prefix)) {
      return this.refuse(base, "refused-unknown-tool",
        `"${namespacedName}" is not a tool the Front Door serves`,
        [], `GUS doesn't know a tool called "${namespacedName}".`);
    }
    const rawName = namespacedName.slice(prefix.length);

    let tool: McpToolDef | undefined;
    try {
      tool = (await this.upstream.listTools()).find((t) => t.name === rawName);
    } catch (e) {
      return this.refuse(base, "upstream-error",
        `the upstream could not be reached to list its tools (${e instanceof Error ? e.message : String(e)})`,
        [], `GUS couldn't reach the tool's server to run "${namespacedName}".`);
    }
    if (!tool) {
      return this.refuse(base, "refused-unknown-tool",
        `the upstream "${base.upstream}" has no tool "${rawName}"`,
        [], `GUS doesn't know a tool called "${namespacedName}".`);
    }

    // 1. Scan the arguments BEFORE classification and before
    //    anything reaches the upstream (scan-before-act).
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
    //    classifier, but the read-only rule below still refuses it —
    //    step 1 runs only tools PROVEN read-only).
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
    if (!readOnly) {
      return this.refuse(base, "refused-not-read-only",
        `tool is not marked read-only by its server (annotations: ${JSON.stringify(ann)}) — step 1 is read-only`,
        shieldIds,
        `GUS won't run "${namespacedName}" yet: the Front Door only runs read-only tools for now, and this tool isn't marked read-only by its server.`);
    }
    if (classification.action === "needs-approval") {
      return this.refuse(base, "refused-needs-approval",
        `policy classification parked the call: ${classification.reason} — step 1 has no parking, so it is refused`,
        shieldIds,
        `GUS won't run "${namespacedName}" yet: it needs the operator's approval (${classification.reason}), and the Front Door doesn't park calls for approval yet.`);
    }

    // 3. Forward to the upstream.
    let result: McpCallResult;
    try {
      result = await this.upstream.callTool(rawName, args);
    } catch (e) {
      return this.refuse(base, "upstream-error",
        `the upstream failed to answer (${e instanceof Error ? e.message : String(e)})`,
        shieldIds, `GUS couldn't get an answer from the tool's server for "${namespacedName}".`);
    }

    // 4. Scan the result BEFORE it can reach the calling agent.
    const resultScan: GateDecision = await this.deps.gate.scanSurface(
      "tool-result",
      id,
      resultTextForScan(result),
    );
    if (resultScan.receipt) shieldIds.push(resultScan.receipt.receiptId);
    if (resultScan.action === "block") {
      return this.refuse(base, "blocked-result",
        `result scan blocked the answer: ${resultScan.detail}`, shieldIds,
        `GUS stopped this tool's answer on its way back to you. ${resultScan.detail} The answer itself was not passed on.`);
    }

    const flagged = argScan.action === "flag" || resultScan.action === "flag";
    this.writeReceipt({
      ...base,
      decision: flagged ? "allowed-flagged" : "allowed",
      detail: flagged
        ? `call ran; a scan flagged it (${argScan.action === "flag" ? argScan.detail : resultScan.detail})`
        : "call ran; arguments and result scanned, no block",
      shieldReceiptIds: shieldIds,
    });
    return result;
  }

  async close(): Promise<void> {
    await this.upstream?.close();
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
