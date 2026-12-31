/**
 * Endeavor board connector (v0.100.4) — GUS's hands on the
 * StarTek Portal board + intake tenants, additive and
 * toggle-gated: nothing in call/chat/brains imports this, and
 * with no token connected every surface shows a connect state
 * and no data. Backing out = flip the toggle / disconnect.
 *
 * Auth discipline:
 *  - The token is PER-USER, entered by the operator and held in
 *    the vault (Mac core) or Keychain (apps). It is NEVER baked
 *    into source or the app bundle; this client only receives it
 *    through the `token` provider callback at call time.
 *  - The slot is shaped for Google OIDC to replace the pasted
 *    token later: `BoardCredential` carries a `kind` so the
 *    transport swaps without touching callers. Google login is
 *    the planned front door; it is not wired server-side yet.
 *  - Tenant isolation is SERVER-side. This client never assumes
 *    a tenant: it sends no tenant id, and renders whatever rows
 *    the server scopes to the credential. An admin sees their
 *    tenant (+ view-as server-side); anyone else sees only
 *    theirs. No credential = no rows, by construction.
 *
 * Every request carries the named User-Agent the Portal
 * requires (default library UAs get Cloudflare 403/1010), and
 * redirects are refused on authenticated requests.
 *
 * Board writes are receipted: each write returns the server's
 * Shield verdict + audit receipt id when present, and the
 * caller-supplied `onReceipt` sink (the core wires it to
 * receipts.jsonl) records op, row ids, verdict and receipt id —
 * never the token, never row contents beyond ids.
 */

export const BOARD_API_BASE = "https://portal.startekenterprises.com/api";
export const BOARD_PORTAL_URL = "https://portal.startekenterprises.com";
export const BOARD_USER_AGENT = "GUS-Board/1.0 (StarTek-Portal-Agent/1.0)";
/** Vault entry name the Mac core reads the operator's token from. */
export const BOARD_VAULT_NAME = "startek-portal-token";

export type BoardCredential =
  | { kind: "token"; token: string }
  /** Reserved: Google OIDC id-token, once the server wires it. */
  | { kind: "google-oidc"; idToken: string };

export interface BoardRow {
  id: number;
  title: string;
  category?: string;
  status?: string;
  priority?: number;
  owners?: string[];
  next_todo?: string | null;
  todo_owner?: string | null;
  due_date?: string | null;
  parent_id?: number | null;
  claimed_by?: string | null;
  /** Portal DEFCON preview fields; absent until Portal ships them. */
  auto_action?: boolean;
  shield_state?: string;
  shield_verdict?: string | null;
  last_scan_at?: string | null;
  loop_round?: number;
  /** v0.100.21 loop fields; absent = loop default ON. */
  loop_enabled?: boolean;
  loop_mode?: string;
  loop_cadence_minutes?: number;
}

export interface BoardWriteReceipt {
  kind: "board-write";
  op: string;
  ids: number[];
  at: string;
  shieldVerdict: string | null;
  serverReceiptId: string | null;
  note: string;
}

export interface BoardGlance {
  /** Priority-1 rows and BLOCKER/DECISION rows, soonest due first. */
  blockers: BoardRow[];
  /** Rows whose next step waits on the signed-in actor. */
  waitingOnYou: BoardRow[];
}

type FetchFn = typeof fetch;

export class BoardNotConnected extends Error {
  constructor() {
    super("Board not connected — sign in / paste your Portal token first.");
    this.name = "BoardNotConnected";
  }
}

export class BoardClient {
  constructor(
    private credential: () => BoardCredential | null,
    private opts: {
      base?: string;
      fetchFn?: FetchFn;
      onReceipt?: (receipt: BoardWriteReceipt) => void;
    } = {},
  ) {}

  get connected(): boolean {
    const c = this.credential();
    return !!c && (c.kind === "token" ? c.token.trim().length > 0 : c.idToken.length > 0);
  }

  private async call(method: string, path: string, body?: unknown): Promise<any> {
    const cred = this.credential();
    if (!cred || !this.connected) throw new BoardNotConnected();
    const bearer = cred.kind === "token" ? cred.token.trim() : cred.idToken;
    const fetchFn = this.opts.fetchFn ?? fetch;
    const res = await fetchFn(`${this.opts.base ?? BOARD_API_BASE}${path}`, {
      method,
      redirect: "error",
      headers: {
        authorization: `Bearer ${bearer}`,
        "user-agent": BOARD_USER_AGENT,
        accept: "application/json",
        ...(body !== undefined ? { "content-type": "application/json" } : {}),
      },
      ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
    });
    const text = await res.text();
    let json: any = null;
    try { json = JSON.parse(text); } catch { /* plain-text error body */ }
    if (!res.ok) {
      throw new Error(`board ${method} ${path} -> ${res.status}${json?.error ? `: ${json.error}` : ""}`);
    }
    return json;
  }

  /** Who the credential is, per the server (actor, tenant, scopes). */
  async me(): Promise<any> {
    return this.call("GET", "/me");
  }

  async listRows(filter: { status?: string; category?: string; owner?: string } = {}): Promise<BoardRow[]> {
    const q = new URLSearchParams(
      Object.entries(filter).filter(([, v]) => !!v) as [string, string][],
    ).toString();
    const out = await this.call("GET", `/endeavors${q ? `?${q}` : ""}`);
    const rows = out?.endeavors ?? out?.result ?? out;
    return Array.isArray(rows) ? rows : [];
  }

  async getRow(id: number): Promise<BoardRow> {
    const out = await this.call("GET", `/endeavors/${id}`);
    return (out?.endeavor ?? out) as BoardRow;
  }

  /**
   * The glance: blockers/decisions + waiting-on-you, derived
   * from the rows the server scoped to this credential. `actor`
   * is the server's name for the signed-in user (from /me);
   * without it, waiting-on-you falls back to todo_owner being
   * set on a BLOCKER/DECISION row — never a guess at identity.
   */
  async glance(actor?: string): Promise<BoardGlance> {
    const rows = await this.listRows({ status: "Active" });
    return deriveGlance(rows, actor);
  }

  private receipt(op: string, ids: number[], out: any): BoardWriteReceipt {
    const receipt: BoardWriteReceipt = {
      kind: "board-write",
      op,
      ids,
      at: new Date().toISOString(),
      shieldVerdict: out?.shield?.verdict ?? null,
      serverReceiptId: out?.shield?.receipt_id ?? out?.receipt?.entry_hash ?? null,
      note: "Board write via Portal API; server Shield-scanned and audit-logged. Token and row contents are never receipted.",
    };
    this.opts.onReceipt?.(receipt);
    return receipt;
  }

  async claim(ids: number[]): Promise<BoardWriteReceipt> {
    return this.receipt("claim_rows", ids, await this.call("POST", "/claim_rows", { ids }));
  }

  async release(ids: number[]): Promise<BoardWriteReceipt> {
    return this.receipt("release_rows", ids, await this.call("POST", "/release_rows", { ids }));
  }

  async postUpdate(id: number, text: string): Promise<BoardWriteReceipt> {
    return this.receipt("post_update", [id], await this.call("POST", "/post_update", { id, text }));
  }

  /** Next-owner todo handoff (accelerator completion step). */
  async addTodo(id: number, text: string, owner?: string): Promise<BoardWriteReceipt> {
    return this.receipt("add_todo", [id],
      await this.call("POST", "/add_todo", { id, text, ...(owner ? { owner } : {}) }));
  }

  /** Add a BLOCKER or DECISION child row under a parent endeavor. */
  async addBlockerOrDecision(input: {
    kind: "BLOCKER" | "DECISION";
    title: string;
    parentId?: number;
    priority?: number;
    owners?: string[];
    nextTodo?: string;
    dueDate?: string;
    category?: string;
  }): Promise<{ id: number; receipt: BoardWriteReceipt }> {
    const body: Record<string, unknown> = {
      title: `${input.kind}: ${input.title}`,
      category: input.category ?? "Product",
      priority: input.priority ?? (input.kind === "BLOCKER" ? 1 : 2),
    };
    if (input.parentId !== undefined) body.parent_id = input.parentId;
    if (input.owners?.length) body.owners = input.owners;
    if (input.nextTodo) body.next_todo = input.nextTodo;
    if (input.dueDate) body.due_date = input.dueDate;
    const out = await this.call("POST", "/add_endeavor", body);
    const id = Number(out?.result?.id ?? out?.id);
    return { id, receipt: this.receipt("add_endeavor", [id], out) };
  }
  // ---- Crew Pair receipt chain (contract 2026-12-31) ----
  /** Bearer connect check for a freshly minted Crew Pair key. */
  async connectTest(): Promise<any> {
    return this.call("GET", "/connect/test");
  }
  /** Hello post after pairing; capabilities stay empty. */
  async pairHello(doing: string): Promise<any> {
    const out = await this.call("POST", "/pair/hello", { doing, capabilities: [] });
    this.receipt("pair_hello", [], out); return out;
  }
  // ---- v0.100.17 dispatch inbox (Portal Agent Inbox, row 36) ----
  // Paths/bodies per the 2026-12-31 Portal contract:
  // /ack_dispatch, /reply_dispatch, /done_dispatch, each
  // carrying dispatch_id (not the older guessed shapes).
  async listDispatch(): Promise<any[]> {
    const out = await this.call("GET", "/dispatch");
    const items = out?.result?.items ?? out?.items ?? out?.result ?? out?.dispatch ?? out;
    return Array.isArray(items) ? items : [];
  }
  async dispatchAck(id: number | string): Promise<any> {
    const out = await this.call("POST", "/ack_dispatch", { dispatch_id: id });
    this.receipt("dispatch_ack", [Number(id) || 0], out); return out;
  }
  async dispatchReply(id: number | string, text: string): Promise<any> {
    const out = await this.call("POST", "/reply_dispatch", { dispatch_id: id, text });
    this.receipt("dispatch_reply", [Number(id) || 0], out); return out;
  }
  async dispatchDone(id: number | string): Promise<any> {
    const out = await this.call("POST", "/done_dispatch", { dispatch_id: id });
    this.receipt("dispatch_done", [Number(id) || 0], out); return out;
  }
}

const BLOCKERISH = /^(BLOCKER|DECISION):/i;

export function deriveGlance(rows: BoardRow[], actor?: string): BoardGlance {
  const active = rows.filter((r) => !r.status || r.status === "Active" || r.status === "Waiting");
  const byDueThenPriority = (a: BoardRow, b: BoardRow) =>
    (a.due_date ?? "9999").localeCompare(b.due_date ?? "9999") ||
    (a.priority ?? 9) - (b.priority ?? 9) ||
    a.id - b.id;
  const blockers = active
    .filter((r) => BLOCKERISH.test(r.title) || (r.priority ?? 9) <= 1)
    .sort(byDueThenPriority);
  const waitingOnYou = active
    .filter((r) =>
      actor
        ? r.todo_owner === actor || (r.owners ?? []).includes(actor)
        : !!r.todo_owner && BLOCKERISH.test(r.title),
    )
    .sort(byDueThenPriority);
  return { blockers, waitingOnYou };
}
