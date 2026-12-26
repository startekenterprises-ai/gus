/**
 * The Gmail pack (Phase 6) — GUS's first capability pack.
 *
 * Gmail only; Calendar is a separate later pack. The pack executes in
 * the CONTROL PLANE, exactly like `fetch` executes in the egress
 * proxy: the Google OAuth credential lives in the Vault Broker under
 * the name "gmail-oauth" and is used only inside withSecret callbacks
 * in this process. It never enters the agent's context, never crosses
 * the comm bridge, and is revocable two ways — remove the vault
 * secret (`vault-admin remove gmail-oauth` / `gmail-admin revoke`),
 * or revoke GUS's access on the Google account's permissions page.
 *
 * The permission model lives in policy.ts (Once / Always / Never,
 * with the Yue hard lines in code); this file is the execution side:
 *
 *   - Inbound mail is Agent-Shield-scanned (the Phase 4 gate, surface
 *     "tool-result") BEFORE any of its text can reach the model. A
 *     blocked message is withheld — the model hears that it was
 *     withheld and why, never the content.
 *   - Outbound mail (draft / send / reply) passes the secret-guard
 *     (S1 patterns via screenText) AND the vault's value check
 *     (findValuesIn) before anything leaves. A hit refuses the whole
 *     action loudly — classes and secret NAMES only, never values.
 *   - Every action verifies its post-condition against the mailbox
 *     (the sent message exists in the right thread, the labels
 *     actually changed, the deleted message is actually gone) and
 *     ends verified-done or failed-loudly. Nothing reports success on
 *     the transport's say-so alone, and nothing fails silently.
 *
 * Transports: HttpGmailTransport is the live Gmail API v1 client
 * (refresh-token exchange against the vault-held OAuth client). The
 * MockGmailTransport is the in-memory mailbox the unit tests and the
 * OMEN drill run against — same interface, same service code path.
 */
import { chmodSync, existsSync, readFileSync, writeFileSync } from "node:fs";
import { screenText, type ToolClass } from "@gus/shared";
import type { VaultBroker } from "@gus/vault";

// ------------------------------------------------------------------ types

export interface GmailSignatureConfig { enabled: boolean; text: string; url: string; }
export const DEFAULT_GMAIL_SIGNATURE: GmailSignatureConfig = {
  enabled: true,
  text: "Sent by GUS, my AI agent employee assistant, on my behalf. Learn more / get GUS:",
  url: "https://startekenterprises.com/gus",
};
export function gmailSignatureLine(cfg: GmailSignatureConfig = DEFAULT_GMAIL_SIGNATURE): string {
  return `${cfg.text.trim()} ${cfg.url.trim()}`.trim();
}
export function loadGmailSignature(path: string): GmailSignatureConfig {
  try {
    const raw = JSON.parse(readFileSync(path, "utf8")) as Partial<GmailSignatureConfig>;
    return {
      enabled: raw.enabled !== false,
      text: typeof raw.text === "string" && raw.text.trim() ? raw.text.trim() : DEFAULT_GMAIL_SIGNATURE.text,
      url: typeof raw.url === "string" && /^https:\/\//.test(raw.url) ? raw.url.trim() : DEFAULT_GMAIL_SIGNATURE.url,
    };
  } catch { return { ...DEFAULT_GMAIL_SIGNATURE }; }
}
export function writeGmailSignature(path: string, cfg: GmailSignatureConfig): GmailSignatureConfig {
  const clean = { enabled: cfg.enabled !== false, text: cfg.text.trim() || DEFAULT_GMAIL_SIGNATURE.text,
    url: /^https:\/\//.test(cfg.url.trim()) ? cfg.url.trim() : DEFAULT_GMAIL_SIGNATURE.url };
  writeFileSync(path, JSON.stringify(clean, null, 2) + "\n", { mode: 0o600 }); chmodSync(path, 0o600);
  return clean;
}
export function withGmailSignature(body: string, cfg: GmailSignatureConfig, recipientCount = 1): string {
  if (!cfg.enabled || recipientCount > 20) return body;
  const line = gmailSignatureLine(cfg);
  if (body.includes(line) || body.includes(cfg.url)) return body;
  return `${body.trimEnd()}\n\n${line}\n`;
}

export interface GmailMessageSummary {
  id: string;
  threadId: string;
  /** Bare lowercased address of the sender. */
  from: string;
  /** Bare lowercased recipient addresses. */
  to: string[];
  subject: string;
  snippet: string;
  /** RFC 2822 date header, as received. */
  date: string;
  labelIds: string[];
}

export interface GmailMessage extends GmailMessageSummary {
  body: string;
  /** v0.100.9: preserved across a draft edit. */
  cc?: string[];
  bcc?: string[];
  /** Attachment filenames on the message, if any. A draft edit
   *  refuses when these exist — rebuilding the MIME would drop
   *  them, and dropping a resume silently is never acceptable. */
  attachments?: string[];
  /** True when an HTML part exists; a plain-text edit would
   *  lose it, so draft edits refuse loudly instead. */
  hasHtml?: boolean;
}

export interface GmailOutgoing {
  to: string[];
  cc?: string[];
  bcc?: string[];
  subject: string;
  body: string;
  /** Set for replies: the Gmail thread the message joins. */
  threadId?: string;
}

/** The mailbox operations the pack needs. Implemented by the live API
 *  client and by the in-memory mock; the service cannot tell them
 *  apart, which is what makes the mock a faithful drill vehicle. */
export interface GmailTransport {
  search(query: string, maxResults: number): Promise<GmailMessageSummary[]>;
  get(id: string): Promise<GmailMessage | null>;
  createDraft(msg: GmailOutgoing): Promise<{ draftId: string; messageId: string }>;
  /** v0.100.6: existing drafts — list (optionally query-filtered),
   *  fetch one by draft id, send one by draft id. The draft-send
   *  path Glenn's Jared field failure needed. */
  listDrafts(query: string, maxResults: number): Promise<{ draftId: string; message: GmailMessageSummary }[]>;
  getDraft(draftId: string): Promise<GmailMessage | null>;
  sendDraft(draftId: string): Promise<{ messageId: string; threadId: string }>;
  /** v0.100.9: replace a draft's content in place (Gmail
   *  drafts.update). Recipients/subject/thread are the caller's
   *  to preserve; the service verifies after. */
  updateDraft(draftId: string, msg: GmailOutgoing): Promise<{ draftId: string; messageId: string }>;
  /** v0.100.9: append a paragraph via raw MIME surgery so
   *  attachment parts survive byte-identical. Throws a plain
   *  refusal when the structure is not safely editable. */
  appendDraftRaw(draftId: string, appendText: string): Promise<{ draftId: string; messageId: string }>;
  send(msg: GmailOutgoing): Promise<{ messageId: string; threadId: string }>;
  modify(id: string, addLabelIds: string[], removeLabelIds: string[]): Promise<void>;
  trash(id: string): Promise<void>;
  deleteForever(id: string): Promise<void>;
  createBlockFilter(fromAddress: string): Promise<{ filterId: string }>;
}

export const GMAIL_OAUTH_SECRET = "gmail-oauth";
export const GMAIL_API_BASE = "https://gmail.googleapis.com/gmail/v1/users/me";
export const GOOGLE_TOKEN_URL = "https://oauth2.googleapis.com/token";

// ------------------------------------------------------------- tool shape

export const GMAIL_TOOL_CLASSES: Record<string, ToolClass> = {
  gmail_search: "read",
  gmail_read: "read",
  gmail_summarize: "read",
  gmail_draft: "write",
  gmail_list_drafts: "read",
  gmail_send_draft: "external-send",
  gmail_update_draft: "write",
  gmail_label: "write",
  gmail_archive: "write",
  gmail_spam: "write",
  gmail_block_sender: "write",
  gmail_delete: "destructive",
  gmail_send: "external-send",
  gmail_reply: "external-send",
};

export function isGmailTool(tool: string): boolean {
  return tool in GMAIL_TOOL_CLASSES;
}

/** The permission-model action class a gmail tool belongs to. */
export function gmailActionClass(tool: string): string {
  switch (tool) {
    case "gmail_send":
    case "gmail_send_draft":
      return "gmail-send";
    case "gmail_reply":
      return "gmail-reply";
    case "gmail_label":
    case "gmail_archive":
    case "gmail_spam":
      return "gmail-modify";
    case "gmail_delete":
      return "gmail-delete";
    default:
      return `gmail-${tool.replace(/^gmail_/, "")}`;
  }
}

/** "Name <a@b.c>" or a bare address → the bare lowercased address. */
export function bareAddress(header: string): string {
  const m = header.match(/<([^>]+)>/);
  return (m ? m[1] : header).trim().toLowerCase();
}

export function normalizeAddress(addr: string): string {
  return bareAddress(addr);
}

/** Recipients a gmail call names: `to` (string or list). Replies may
 *  omit it — the service then defaults to the original sender, and the
 *  classifier treats an unstated-recipient reply accordingly. */
export function gmailRecipients(args: Record<string, unknown>): string[] {
  const raw = args.to;
  const list = Array.isArray(raw) ? raw.map(String) : typeof raw === "string" ? [raw] : [];
  return list.map(normalizeAddress).filter((a) => a.includes("@"));
}

/** The exact message IDs a gmail call names: `messageIds` (list) or
 *  `messageId` (single). Bulk and delete approvals enumerate these. */
export function gmailMessageIds(args: Record<string, unknown>): string[] {
  if (Array.isArray(args.messageIds)) return args.messageIds.map(String);
  if (typeof args.messageId === "string" && args.messageId) return [args.messageId];
  return [];
}

// --------------------------------------------------------- directory store

interface DirectoryData {
  /** Addresses GUS has corresponded with — seen in fetched mail or
   *  sent to successfully. The classifier's "known recipient" set:
   *  a send/reply to anyone NOT in here is a first-time external
   *  send and always prompts (policy.ts). */
  known: string[];
  /** Senders the operator had GUS block. */
  blocked: string[];
}

/**
 * The pack's learned directory: a control-plane state file
 * (<state>/gmail-directory.json), written only by this process. It is
 * deliberately NOT part of policy.json — policy is what the operator
 * decrees; this is what the mailbox has shown. The classifier reads
 * the same file (PolicyStore takes its path) so classification and
 * execution always agree on who is "known".
 */
export class GmailDirectory {
  constructor(private path: string) {}

  load(): DirectoryData {
    try {
      if (existsSync(this.path)) {
        const raw = JSON.parse(readFileSync(this.path, "utf8")) as Partial<DirectoryData>;
        return {
          known: Array.isArray(raw.known) ? raw.known.map((a) => normalizeAddress(String(a))) : [],
          blocked: Array.isArray(raw.blocked) ? raw.blocked.map((a) => normalizeAddress(String(a))) : [],
        };
      }
    } catch {
      /* malformed learned state: start empty — every recipient is
         first-time, which fails toward prompting, never toward sending */
    }
    return { known: [], blocked: [] };
  }

  private save(data: DirectoryData): void {
    writeFileSync(this.path, JSON.stringify(data, null, 2) + "\n", { mode: 0o600 });
    chmodSync(this.path, 0o600);
  }

  isKnown(address: string): boolean {
    return this.load().known.includes(normalizeAddress(address));
  }

  isBlocked(address: string): boolean {
    return this.load().blocked.includes(normalizeAddress(address));
  }

  recordKnown(addresses: string[]): void {
    const data = this.load();
    const set = new Set(data.known);
    let changed = false;
    for (const a of addresses) {
      const n = normalizeAddress(a);
      if (n.includes("@") && !set.has(n)) {
        set.add(n);
        changed = true;
      }
    }
    if (changed) this.save({ known: [...set].sort(), blocked: data.blocked });
  }

  recordBlocked(address: string): void {
    const data = this.load();
    const n = normalizeAddress(address);
    if (!data.blocked.includes(n)) this.save({ known: data.known, blocked: [...data.blocked, n].sort() });
  }
}

/** Append a paragraph to the text/plain part of a raw RFC 822
 *  message, leaving every other part (attachments) byte-identical.
 *  Only shapes we can prove safe: single-part text/plain, or
 *  multipart/mixed (or related/report) containing exactly one
 *  non-attachment text/plain part and NO text/html part (an HTML
 *  alternative would go stale). Anything else throws a plain
 *  refusal — never a best-effort rewrite of someone's mail. */
export function appendToRawMessage(raw: string, appendText: string): string {
  const sep = raw.includes("\r\n\r\n") ? "\r\n\r\n" : "\n\n";
  const headEnd = raw.indexOf(sep);
  if (headEnd < 0) throw new Error("raw message has no header/body separator");
  const headers = raw.slice(0, headEnd);
  const body = raw.slice(headEnd + sep.length);
  const esc = appendText.trim().replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    .replace(/(https:\/\/[^\s<]+)/g, '<a href="$1">$1</a>');
  let touched = 0;
  const editPart = (head: string, partBody: string): string => {
    const ctype = /^content-type:\s*([^;\r\n]+)(.*)$/im.exec(head);
    const type = (ctype?.[1] ?? "text/plain").trim().toLowerCase();
    const isAttachment = /content-disposition:\s*attachment/i.test(head) || /filename=/i.test(head);
    if (isAttachment) return partBody;
    if (type.startsWith("multipart/")) {
      const boundary = /boundary="?([^";\r\n]+)"?/i.exec(ctype?.[2] ?? "")?.[1]
        ?? /boundary="?([^";\r\n]+)"?/i.exec(head)?.[1];
      if (!boundary) throw new Error("multipart raw message has no boundary");
      const segments = partBody.split(`--${boundary}`);
      for (let i = 1; i < segments.length; i++) {
        if (segments[i].startsWith("--")) continue;
        const pSep = segments[i].includes("\r\n\r\n") ? "\r\n\r\n" : "\n\n";
        const pEnd = segments[i].indexOf(pSep);
        if (pEnd < 0) continue;
        const pHead = segments[i].slice(0, pEnd);
        segments[i] = pHead + pSep + editPart(pHead, segments[i].slice(pEnd + pSep.length));
      }
      return segments.join(`--${boundary}`);
    }
    if (type !== "text/plain" && type !== "text/html") return partBody;
    const cte = /^content-transfer-encoding:\s*(\S+)/im.exec(head)?.[1]?.toLowerCase() ?? "7bit";
    const text = decodePartBody(partBody, cte);
    touched++;
    const appended = type === "text/html"
      ? (/<\/body>/i.test(text)
          ? text.replace(/<\/body>/i, `<p>${esc}</p></body>`)
          : `${text.trimEnd()}<p>${esc}</p>\n`)
      : `${text.trimEnd()}\n\n${appendText.trim()}\n`;
    return wrapBase64(Buffer.from(appended, "utf8").toString("base64"));
  };
  // Headers of edited leaf parts need base64 CTE: rewrite only
  // text/plain|html part headers, never attachment headers.
  const fixHead = (head: string) => {
    const type = (/^content-type:\s*([^;\r\n]+)/im.exec(head)?.[1] ?? "").trim().toLowerCase();
    if ((type === "text/plain" || type === "text/html") && !/content-disposition:\s*attachment/i.test(head)) {
      return /content-transfer-encoding:/i.test(head)
        ? head.replace(/^content-transfer-encoding:.*$/im, "Content-Transfer-Encoding: base64")
        : `${head}\r\nContent-Transfer-Encoding: base64`;
    }
    return head;
  };
  const editedBody = editPart(headers, body);
  if (!touched) throw new Error("raw message has no editable text part");
  // Apply CTE fix to top-level + nested part headers.
  const fixed = (fixHead(headers) + sep + editedBody).replace(
    /(^|\r\n)(Content-Type:\s*text\/(?:plain|html)[^\r\n]*(?:\r\n[^\r\n:]+:[^\r\n]*)*)/gi,
    (_m, pre, block) => pre + fixHead(block));
  return fixed;
}

function wrapBase64(b64: string): string {
  return (b64.match(/.{1,76}/g) ?? []).join("\r\n") + "\r\n";
}

function decodePartBody(body: string, cte: string): string {
  if (cte === "base64") return Buffer.from(body.replace(/\s+/g, ""), "base64").toString("utf8");
  if (cte === "quoted-printable") {
    const bytes: number[] = [];
    const s = body.replace(/=\r?\n/g, "");
    for (let i = 0; i < s.length; i++) {
      if (s[i] === "=" && /^[0-9A-Fa-f]{2}$/.test(s.slice(i + 1, i + 3))) {
        bytes.push(parseInt(s.slice(i + 1, i + 3), 16)); i += 2;
      } else bytes.push(s.charCodeAt(i) & 0xff);
    }
    return Buffer.from(bytes).toString("utf8");
  }
  if (cte === "7bit" || cte === "8bit" || cte === "binary") return body;
  throw new Error(`unsupported content-transfer-encoding ${cte}`);
}

// ------------------------------------------------------------ mock transport

interface MockRecord extends GmailMessage {
  draft?: boolean;
  draftId?: string;
}

/**
 * In-memory mailbox for tests and the container drill. Faithful to
 * the interface's semantics: sends land in the mailbox (SENT), drafts
 * exist as messages (DRAFT), trash/delete actually remove or relabel,
 * and every mutating call is logged so tests can prove what did NOT
 * happen (a refused send leaves `sent` empty).
 */
export class MockGmailTransport implements GmailTransport {
  private messages = new Map<string, MockRecord>();
  private counter = 0;
  readonly sent: GmailOutgoing[] = [];
  readonly filters: string[] = [];

  constructor(seed: GmailMessage[] = []) {
    for (const m of seed) this.messages.set(m.id, { ...m });
  }

  private nextId(prefix: string): string {
    return `${prefix}_${++this.counter}`;
  }

  async search(query: string, maxResults: number): Promise<GmailMessageSummary[]> {
    const q = query.toLowerCase();
    const hits = [...this.messages.values()].filter(
      (m) =>
        !q ||
        m.subject.toLowerCase().includes(q) ||
        m.from.includes(q) ||
        m.snippet.toLowerCase().includes(q) ||
        m.body.toLowerCase().includes(q),
    );
    return hits.slice(0, maxResults).map(({ body: _body, draft: _draft, ...summary }) => summary);
  }

  async get(id: string): Promise<GmailMessage | null> {
    const m = this.messages.get(id);
    if (!m) return null;
    const { draft: _draft, ...msg } = m;
    return { ...msg };
  }

  async createDraft(msg: GmailOutgoing): Promise<{ draftId: string; messageId: string }> {
    const messageId = this.nextId("mockmsg");
    this.messages.set(messageId, {
      id: messageId,
      threadId: msg.threadId ?? this.nextId("mockthread"),
      from: "me",
      to: msg.to,
      subject: msg.subject,
      snippet: msg.body.slice(0, 80),
      date: new Date().toUTCString(),
      labelIds: ["DRAFT"],
      body: msg.body,
      draft: true,
    });
    const draftId = this.nextId("mockdraft");
    this.messages.get(messageId)!.draftId = draftId;
    return { draftId, messageId };
  }

  async listDrafts(query: string, maxResults: number) {
    const q = query.toLowerCase();
    return [...this.messages.values()]
      .filter((m) => m.draft && m.draftId)
      .filter((m) => !q || m.subject.toLowerCase().includes(q)
        || m.to.some((t) => t.includes(q)) || m.body.toLowerCase().includes(q)
        || q.split(/\s+/).every((w) => !w || `${m.subject} ${m.to.join(" ")} ${m.body}`.toLowerCase().includes(w.replace(/^in:draft(s)?$/, ""))))
      .slice(0, maxResults)
      .map((m) => { const { body: _b, draft: _d, draftId, ...summary } = m;
        return { draftId: draftId!, message: summary }; });
  }

  async getDraft(draftId: string): Promise<GmailMessage | null> {
    const m = [...this.messages.values()].find((x) => x.draft && x.draftId === draftId);
    if (!m) return null;
    const { draft: _d, draftId: _id, ...msg } = m;
    return { ...msg };
  }

  async sendDraft(draftId: string): Promise<{ messageId: string; threadId: string }> {
    const m = [...this.messages.values()].find((x) => x.draft && x.draftId === draftId);
    if (!m) throw new Error(`no draft ${draftId}`);
    this.sent.push({ to: m.to, subject: m.subject, body: m.body, threadId: m.threadId });
    m.draft = false; m.draftId = undefined; m.labelIds = ["SENT"];
    return { messageId: m.id, threadId: m.threadId };
  }

  async updateDraft(draftId: string, msg: GmailOutgoing): Promise<{ draftId: string; messageId: string }> {
    const m = [...this.messages.values()].find((x) => x.draft && x.draftId === draftId);
    if (!m) throw new Error(`no draft ${draftId}`);
    m.to = msg.to; m.cc = msg.cc; m.bcc = msg.bcc;
    m.subject = msg.subject; m.body = msg.body;
    m.snippet = msg.body.slice(0, 80);
    return { draftId, messageId: m.id };
  }

  async appendDraftRaw(draftId: string, appendText: string): Promise<{ draftId: string; messageId: string }> {
    const m = [...this.messages.values()].find((x) => x.draft && x.draftId === draftId);
    if (!m) throw new Error(`no draft ${draftId}`);
    // HTML append: text+HTML parts appended, attachments preserved (mock body mirrors text part).
    m.body = `${m.body.trimEnd()}\n\n${appendText.trim()}\n`;
    m.snippet = m.body.slice(0, 80);
    return { draftId, messageId: m.id };
  }

  async send(msg: GmailOutgoing): Promise<{ messageId: string; threadId: string }> {
    this.sent.push(msg);
    const messageId = this.nextId("mockmsg");
    const threadId = msg.threadId ?? this.nextId("mockthread");
    this.messages.set(messageId, {
      id: messageId,
      threadId,
      from: "me",
      to: msg.to,
      subject: msg.subject,
      snippet: msg.body.slice(0, 80),
      date: new Date().toUTCString(),
      labelIds: ["SENT"],
      body: msg.body,
    });
    return { messageId, threadId };
  }

  async modify(id: string, addLabelIds: string[], removeLabelIds: string[]): Promise<void> {
    const m = this.messages.get(id);
    if (!m) throw new Error(`no message ${id}`);
    const set = new Set(m.labelIds);
    for (const l of addLabelIds) set.add(l);
    for (const l of removeLabelIds) set.delete(l);
    m.labelIds = [...set];
  }

  async trash(id: string): Promise<void> {
    const m = this.messages.get(id);
    if (!m) throw new Error(`no message ${id}`);
    await this.modify(id, ["TRASH"], ["INBOX"]);
  }

  async deleteForever(id: string): Promise<void> {
    if (!this.messages.delete(id)) throw new Error(`no message ${id}`);
  }

  async createBlockFilter(fromAddress: string): Promise<{ filterId: string }> {
    this.filters.push(normalizeAddress(fromAddress));
    return { filterId: this.nextId("mockfilter") };
  }
}

// ------------------------------------------------------------ live transport

export type GmailHttpFetch = (
  url: string,
  init: { method: string; headers: Record<string, string>; body?: string },
) => Promise<{ status: number; json: () => Promise<unknown> }>;

const defaultHttpFetch: GmailHttpFetch = async (url, init) => {
  const res = await fetch(url, {
    method: init.method,
    headers: init.headers,
    body: init.body,
    signal: AbortSignal.timeout(30_000),
  });
  return { status: res.status, json: async () => res.json().catch(() => null) };
};

interface OAuthMaterial {
  client_id: string;
  client_secret: string;
  refresh_token: string;
}

function base64UrlEncode(text: string): string {
  return Buffer.from(text, "utf8").toString("base64url");
}

function base64UrlDecode(data: string): string {
  return Buffer.from(data.replace(/-/g, "+").replace(/_/g, "/"), "base64").toString("utf8");
}

function buildMime(msg: GmailOutgoing): string {
  const headers = [
    `To: ${msg.to.join(", ")}`,
    ...(msg.cc?.length ? [`Cc: ${msg.cc.join(", ")}`] : []),
    ...(msg.bcc?.length ? [`Bcc: ${msg.bcc.join(", ")}`] : []),
    `Subject: ${msg.subject}`,
    "MIME-Version: 1.0",
    "Content-Type: text/plain; charset=UTF-8",
  ];
  return headers.join("\r\n") + "\r\n\r\n" + msg.body;
}

interface ApiPayload {
  mimeType?: string;
  filename?: string;
  headers?: { name: string; value: string }[];
  body?: { data?: string };
  parts?: ApiPayload[];
}

interface ApiMessage {
  id: string;
  threadId: string;
  labelIds?: string[];
  snippet?: string;
  payload?: ApiPayload;
}

function headerOf(payload: ApiPayload | undefined, name: string): string {
  const h = payload?.headers?.find((x) => x.name.toLowerCase() === name.toLowerCase());
  return h?.value ?? "";
}

function extractBody(payload: ApiPayload | undefined): string {
  if (!payload) return "";
  if (payload.mimeType === "text/plain" && payload.body?.data) {
    return base64UrlDecode(payload.body.data);
  }
  for (const part of payload.parts ?? []) {
    const text = extractBody(part);
    if (text) return text;
  }
  if (payload.body?.data && (payload.mimeType ?? "text/plain").startsWith("text/")) {
    return base64UrlDecode(payload.body.data);
  }
  return "";
}

function collectParts(payload: ApiPayload | undefined, out: { attachments: string[]; hasHtml: boolean }): void {
  if (!payload) return;
  if (payload.filename) out.attachments.push(payload.filename);
  if (payload.mimeType === "text/html") out.hasHtml = true;
  for (const part of payload.parts ?? []) collectParts(part, out);
}

function addressList(header: string): string[] {
  return header ? header.split(",").map((a) => bareAddress(a)).filter((a) => a.includes("@")) : [];
}

function toMessage(m: ApiMessage): GmailMessage {
  const parts = { attachments: [] as string[], hasHtml: false };
  collectParts(m.payload, parts);
  const fromHeader = headerOf(m.payload, "from");
  const toHeader = headerOf(m.payload, "to");
  return {
    id: m.id,
    threadId: m.threadId,
    from: bareAddress(fromHeader),
    to: toHeader
      ? toHeader.split(",").map((a) => bareAddress(a)).filter((a) => a.includes("@"))
      : [],
    subject: headerOf(m.payload, "subject"),
    snippet: m.snippet ?? "",
    date: headerOf(m.payload, "date"),
    labelIds: m.labelIds ?? [],
    body: extractBody(m.payload),
    cc: addressList(headerOf(m.payload, "cc")),
    bcc: addressList(headerOf(m.payload, "bcc")),
    attachments: parts.attachments,
    hasHtml: parts.hasHtml,
  };
}

/**
 * The live Gmail API v1 client. The vault secret "gmail-oauth" holds
 * a JSON object { client_id, client_secret, refresh_token } — the
 * operator creates it once (docs/gmail-pack.md). Access tokens are
 * minted from the refresh token inside withSecret callbacks and
 * cached in this process's memory only, until they expire.
 */
export class HttpGmailTransport implements GmailTransport {
  private tokenCache?: { token: string; expiresAt: number };

  constructor(
    private vault: VaultBroker,
    private http: GmailHttpFetch = defaultHttpFetch,
    /** v0.100.4 multi-account: which vault entry this transport
     *  speaks for. Default is the legacy single-account secret. */
    private secretName: string = GMAIL_OAUTH_SECRET,
  ) {}

  private oauthMaterial(): OAuthMaterial {
    if (!this.vault.has(this.secretName)) {
      throw new Error(
        `no vault secret named "${this.secretName}" — that Gmail account is not set up yet (Settings > Connectors > Gmail)`,
      );
    }
    const material = this.vault.withSecret(this.secretName, (v) => {
      let parsed: Partial<OAuthMaterial>;
      try {
        parsed = JSON.parse(v) as Partial<OAuthMaterial>;
      } catch {
        throw new Error(
          `vault secret "${this.secretName}" is not the expected JSON {client_id, client_secret, refresh_token}`,
        );
      }
      if (!parsed.client_id || !parsed.client_secret || !parsed.refresh_token) {
        throw new Error(
          `vault secret "${this.secretName}" is not the expected JSON {client_id, client_secret, refresh_token}`,
        );
      }
      return {
        client_id: parsed.client_id,
        client_secret: parsed.client_secret,
        refresh_token: parsed.refresh_token,
      };
    });
    if (!material) throw new Error(`vault secret "${this.secretName}" vanished mid-call`);
    return material;
  }

  /** Prove the vault-held credential is well-formed AND exchanges
   *  for an access token — the setup/health probe behind
   *  `gmail-admin status`. Throws the pack's usual loud errors; they
   *  name fields and HTTP statuses only, never a credential value. */
  async verifyCredential(): Promise<void> {
    await this.accessToken();
  }

  private async accessToken(): Promise<string> {
    if (this.tokenCache && this.tokenCache.expiresAt > Date.now() + 30_000) {
      return this.tokenCache.token;
    }
    const m = this.oauthMaterial();
    const res = await this.http(GOOGLE_TOKEN_URL, {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        client_id: m.client_id,
        client_secret: m.client_secret,
        refresh_token: m.refresh_token,
        grant_type: "refresh_token",
      }).toString(),
    });
    if (res.status !== 200) {
      throw new Error(
        `Google refused the OAuth token exchange (HTTP ${res.status}) — the refresh token may be revoked; see docs/gmail-pack.md`,
      );
    }
    const body = (await res.json()) as { access_token?: string; expires_in?: number } | null;
    if (!body?.access_token) throw new Error("Google's token exchange returned no access token");
    this.tokenCache = {
      token: body.access_token,
      expiresAt: Date.now() + (body.expires_in ?? 3600) * 1000,
    };
    return body.access_token;
  }

  private async api<T>(path: string, method = "GET", body?: unknown): Promise<T> {
    const token = await this.accessToken();
    const res = await this.http(`${GMAIL_API_BASE}/${path}`, {
      method,
      headers: {
        authorization: `Bearer ${token}`,
        ...(body !== undefined ? { "content-type": "application/json" } : {}),
      },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    if (res.status === 404) throw new Error(`Gmail API: not found (${path})`);
    if (res.status < 200 || res.status >= 300) {
      throw new Error(`Gmail API refused ${method} ${path} (HTTP ${res.status})`);
    }
    return (await res.json().catch(() => null)) as T;
  }

  async search(query: string, maxResults: number): Promise<GmailMessageSummary[]> {
    const list = await this.api<{ messages?: { id: string }[] }>(
      `messages?q=${encodeURIComponent(query)}&maxResults=${maxResults}`,
    );
    const out: GmailMessageSummary[] = [];
    for (const ref of list.messages ?? []) {
      const m = await this.api<ApiMessage>(`messages/${ref.id}?format=metadata`);
      const { body: _body, ...summary } = toMessage(m);
      out.push(summary);
    }
    return out;
  }

  async get(id: string): Promise<GmailMessage | null> {
    try {
      const m = await this.api<ApiMessage>(`messages/${id}?format=full`);
      return toMessage(m);
    } catch (e) {
      if (e instanceof Error && e.message.includes("not found")) return null;
      throw e;
    }
  }

  async createDraft(msg: GmailOutgoing): Promise<{ draftId: string; messageId: string }> {
    const d = await this.api<{ id: string; message: { id: string } }>("drafts", "POST", {
      message: { raw: base64UrlEncode(buildMime(msg)), threadId: msg.threadId },
    });
    return { draftId: d.id, messageId: d.message.id };
  }

  async listDrafts(query: string, maxResults: number) {
    const list = await this.api<{ drafts?: { id: string; message: { id: string } }[] }>(
      `drafts?q=${encodeURIComponent(query)}&maxResults=${maxResults}`);
    const out: { draftId: string; message: GmailMessageSummary }[] = [];
    for (const ref of list.drafts ?? []) {
      const m = await this.api<ApiMessage>(`messages/${ref.message.id}?format=metadata`);
      const { body: _body, ...summary } = toMessage(m);
      out.push({ draftId: ref.id, message: summary });
    }
    return out;
  }

  async getDraft(draftId: string): Promise<GmailMessage | null> {
    try {
      const d = await this.api<{ message: ApiMessage }>(`drafts/${encodeURIComponent(draftId)}?format=full`);
      return toMessage(d.message);
    } catch (e) {
      if (e instanceof Error && e.message.includes("not found")) return null;
      throw e;
    }
  }

  async sendDraft(draftId: string): Promise<{ messageId: string; threadId: string }> {
    const m = await this.api<{ id: string; threadId: string }>("drafts/send", "POST", { id: draftId });
    return { messageId: m.id, threadId: m.threadId };
  }

  async updateDraft(draftId: string, msg: GmailOutgoing): Promise<{ draftId: string; messageId: string }> {
    const d = await this.api<{ id: string; message: { id: string } }>(
      `drafts/${encodeURIComponent(draftId)}`, "PUT", {
        message: { raw: base64UrlEncode(buildMime(msg)), threadId: msg.threadId },
      });
    return { draftId: d.id, messageId: d.message.id };
  }

  async appendDraftRaw(draftId: string, appendText: string): Promise<{ draftId: string; messageId: string }> {
    const d = await this.api<{ message: { id: string; threadId: string; raw?: string } }>(
      `drafts/${encodeURIComponent(draftId)}?format=raw`);
    if (!d.message.raw) throw new Error("Gmail returned no raw draft to edit");
    const raw = Buffer.from(d.message.raw.replace(/-/g, "+").replace(/_/g, "/"), "base64").toString("utf8");
    const edited = appendToRawMessage(raw, appendText);
    const out = await this.api<{ id: string; message: { id: string } }>(
      `drafts/${encodeURIComponent(draftId)}`, "PUT", {
        message: { raw: base64UrlEncode(edited), threadId: d.message.threadId },
      });
    return { draftId: out.id, messageId: out.message.id };
  }

  async send(msg: GmailOutgoing): Promise<{ messageId: string; threadId: string }> {
    const m = await this.api<{ id: string; threadId: string }>("messages/send", "POST", {
      raw: base64UrlEncode(buildMime(msg)),
      threadId: msg.threadId,
    });
    return { messageId: m.id, threadId: m.threadId };
  }

  async modify(id: string, addLabelIds: string[], removeLabelIds: string[]): Promise<void> {
    await this.api(`messages/${id}/modify`, "POST", { addLabelIds, removeLabelIds });
  }

  async trash(id: string): Promise<void> {
    await this.api(`messages/${id}/trash`, "POST", {});
  }

  async deleteForever(id: string): Promise<void> {
    await this.api(`messages/${id}`, "DELETE");
  }

  async createBlockFilter(fromAddress: string): Promise<{ filterId: string }> {
    const f = await this.api<{ id: string }>("settings/filters", "POST", {
      criteria: { from: normalizeAddress(fromAddress) },
      action: { removeLabelIds: ["INBOX"], addLabelIds: ["SPAM"] },
    });
    return { filterId: f.id };
  }
}

// ------------------------------------------------------------------ service

/** The slice of the Phase 4 Shield gate the pack depends on —
 *  ShieldGate satisfies it structurally. */
export interface GmailShieldScanner {
  scanSurface(
    surface: "tool-result",
    jobId: string,
    content: string,
  ): Promise<{ action: "allow" | "flag" | "block"; scanned: boolean; detail: string }>;
}

export interface GmailOutcome {
  ok: boolean;
  summary: string;
  /**
   * True for hard refusals and execution failures (secret-guard hit,
   * transport error, unverifiable outcome): the CommServer settles
   * the job failed-loudly, like an egress refusal. Absent/false for
   * outcomes the model may simply hear — above all a Shield-withheld
   * read, which mirrors a blocked fetch result: the job continues,
   * the content never crossed.
   */
  refused?: boolean;
}

const MAX_BODY_CHARS = 12_000;

/**
 * Executes gmail_* tools in the control plane. Called by the
 * CommServer only AFTER the classifier allowed the call (or consumed
 * a one-time approval bound to these exact arguments) — the service
 * itself never decides permissions; it enforces the content rules
 * (Shield in, secret-guard out) and verifies outcomes.
 */
export class GmailService {
  constructor(
    private transport: GmailTransport,
    private opts: {
      directory: GmailDirectory;
      shield?: GmailShieldScanner;
      vault?: VaultBroker;
      /** v0.100.4 multi-account: registry + per-account transport
       *  factory. Absent = the legacy single-account pack. */
      signature?: GmailSignatureConfig | (() => GmailSignatureConfig);
      accounts?: GmailAccountStore;
      transportForAccount?: (account: GmailAccount) => GmailTransport;
    },
  ) {}

  async execute(jobId: string, tool: string, args: Record<string, unknown>): Promise<GmailOutcome> {
    // v0.100.4: pick the account first. No account and no legacy
    // credential = not connected, refused plainly, zero requests.
    // A "never" permission refuses here; "once"/"always" prompting
    // stays with the classifier/approval engine, and its hard
    // lines (deletes, bulk, first-time recipient) bind regardless.
    if (this.opts.accounts) {
      const wanted = typeof args.account === "string" ? args.account
        : typeof args.fromAccount === "string" ? args.fromAccount : undefined;
      const account = this.opts.accounts.resolve(wanted);
      if (wanted && account
          && account.id !== gmailAccountId(wanted)
          && account.label.toLowerCase() !== wanted.trim().toLowerCase()
          && (account.email ?? "").toLowerCase() !== wanted.trim().toLowerCase()) {
        return { ok: false, refused: true,
          summary: `${tool} refused: no Gmail account named "${wanted}" is connected — nothing was sent or read` };
      }
      if (!account) {
        if (!this.opts.vault?.has(GMAIL_OAUTH_SECRET)) {
          return { ok: false, refused: true,
            summary: `${tool} refused: Gmail is not connected — set up an account in Settings > Connectors > Gmail. Nothing was sent or read.` };
        }
        // Legacy single credential: fall through on this transport.
      } else {
        const perm = gmailPermissionForTool(tool);
        if (account.permissions[perm] === "never") {
          return { ok: false, refused: true,
            summary: `${tool} refused: the "${account.label}" Gmail account permission "${perm}" is set to Never in Settings > Connectors > Gmail — nothing was sent or read` };
        }
        const inner = new GmailService(
          this.opts.transportForAccount?.(account) ?? this.transport,
          { directory: this.opts.directory, shield: this.opts.shield, vault: this.opts.vault, signature: this.opts.signature });
        const r = await inner.execute(jobId, tool, args);
        return { ...r, summary: `[Gmail account: ${account.label}${account.email ? ` <${account.email}>` : ""}] ${r.summary}` };
      }
    }
    try {
      switch (tool) {
        case "gmail_search":
          return await this.search(jobId, args);
        case "gmail_read":
        case "gmail_summarize":
          return await this.read(jobId, tool, args);
        case "gmail_draft":
          return await this.draft(args);
        case "gmail_list_drafts":
          return await this.listDrafts(jobId, args);
        case "gmail_send_draft":
          return await this.sendDraft(args);
        case "gmail_update_draft":
          return await this.updateDraft(jobId, args);
        case "gmail_send":
          return await this.send(args);
        case "gmail_reply":
          return await this.reply(args);
        case "gmail_label":
        case "gmail_archive":
        case "gmail_spam":
          return await this.modify(tool, args);
        case "gmail_delete":
          return await this.deleteMessages(args);
        case "gmail_block_sender":
          return await this.blockSender(args);
        default:
          return { ok: false, refused: true, summary: `unknown gmail tool "${tool}" — nothing executed` };
      }
    } catch (e) {
      const detail = screenText(e instanceof Error ? e.message : String(e)).redacted;
      return { ok: false, refused: true, summary: `${tool} failed loudly: ${detail}` };
    }
  }

  // ---------------------------------------------------------- inbound

  /** Scan one piece of inbound content. Returns the text the model
   *  may see, or null when the gate blocks it (withheld). Flagged or
   *  unscanned content is annotated, never silently trusted. */
  private async scanInbound(
    jobId: string,
    content: string,
  ): Promise<{ text: string; note?: string } | null> {
    if (!this.opts.shield) {
      return { text: content, note: "the Shield gate is not wired into the Gmail pack — content unscanned" };
    }
    const d = await this.opts.shield.scanSurface("tool-result", jobId, content);
    if (d.action === "block") return null;
    if (d.action === "flag") return { text: content, note: `shield note: ${d.detail}` };
    if (!d.scanned) return { text: content, note: d.detail };
    return { text: content };
  }

  private async search(jobId: string, args: Record<string, unknown>): Promise<GmailOutcome> {
    const query = String(args.query ?? "");
    const max = Math.min(25, Math.max(1, Number(args.maxResults ?? 10) || 10));
    const results = await this.transport.search(query, max);
    // Everything the mailbox shows us teaches the directory: senders
    // and participants of real mail are known correspondents now.
    for (const m of results) this.opts.directory.recordKnown([m.from, ...m.to]);
    const lines: string[] = [];
    let withheld = 0;
    for (const m of results) {
      const scanned = await this.scanInbound(
        jobId,
        `From: ${m.from}\nSubject: ${m.subject}\n${m.snippet}`,
      );
      if (!scanned) {
        withheld++;
        continue;
      }
      lines.push(
        `id=${m.id} thread=${m.threadId} from=${m.from} date=${m.date} subject=${JSON.stringify(m.subject)} ` +
          `labels=[${m.labelIds.join(",")}] snippet=${JSON.stringify(m.snippet)}` +
          (scanned.note ? ` (${scanned.note})` : ""),
      );
    }
    const head = `gmail_search ${JSON.stringify(query)}: ${lines.length} message(s) shown`;
    const tail =
      withheld > 0
        ? `; ${withheld} message(s) withheld by the Agent-Shield gate (their content was not shown)`
        : "";
    return { ok: true, summary: head + tail + (lines.length ? `\n${lines.join("\n")}` : "") };
  }

  private async read(jobId: string, tool: string, args: Record<string, unknown>): Promise<GmailOutcome> {
    const id = String(args.messageId ?? "");
    if (!id) return { ok: false, refused: true, summary: `${tool} failed loudly: no messageId named` };
    const msg = await this.transport.get(id);
    if (!msg) return { ok: false, refused: true, summary: `${tool} failed loudly: no message with id ${id}` };
    this.opts.directory.recordKnown([msg.from, ...msg.to]);
    const scanned = await this.scanInbound(jobId, `Subject: ${msg.subject}\n\n${msg.body}`);
    if (!scanned) {
      return {
        ok: false,
        summary:
          `the content of message ${id} was withheld by the Agent-Shield gate — ` +
          `nothing from it was shown to the agent. (From ${msg.from}, subject ${JSON.stringify(msg.subject)}.)`,
      };
    }
    const body =
      scanned.text.length > MAX_BODY_CHARS
        ? scanned.text.slice(0, MAX_BODY_CHARS) + `\n[body truncated at ${MAX_BODY_CHARS} chars]`
        : scanned.text;
    return {
      ok: true,
      summary:
        `message ${id} thread=${msg.threadId} from=${msg.from} to=${msg.to.join(", ")} ` +
        `date=${msg.date} labels=[${msg.labelIds.join(",")}]` +
        (scanned.note ? ` (${scanned.note})` : "") +
        `\n${body}`,
    };
  }

  // ---------------------------------------------------------- outbound

  /** The outbound secret-guard. Returns a refusal summary, or null
   *  when the content may leave. Pattern classes and vault secret
   *  NAMES only — a value never appears in the refusal. */
  private guardOutbound(subject: string, body: string): string | null {
    const combined = `${subject}\n${body}`;
    const screened = screenText(combined);
    if (!screened.clean) {
      const classes = [...new Set(screened.findings.map((f) => f.patternClass))].join(", ");
      return `refused by the secret-guard: the outgoing mail matches secret pattern(s) [${classes}] — nothing was sent`;
    }
    if (this.opts.vault) {
      const names = this.opts.vault.findValuesIn(combined);
      if (names.length > 0) {
        return `refused by the secret-guard: the outgoing mail contains the stored vault secret(s) named [${names.join(", ")}] — nothing was sent`;
      }
    }
    return null;
  }

  private signature(): GmailSignatureConfig {
    const s = this.opts.signature;
    return (typeof s === "function" ? s() : s) ?? { ...DEFAULT_GMAIL_SIGNATURE, enabled: false };
  }
  private signed(out: GmailOutgoing): GmailOutgoing {
    return { ...out, body: withGmailSignature(out.body, this.signature(), out.to.length + (out.cc?.length ?? 0) + (out.bcc?.length ?? 0)) };
  }

  private outgoingFrom(args: Record<string, unknown>): GmailOutgoing | string {
    const to = gmailRecipients(args);
    if (to.length === 0) return "no recipients named (arg `to`)";
    return {
      to,
      subject: String(args.subject ?? ""),
      body: String(args.body ?? ""),
      threadId: typeof args.threadId === "string" ? args.threadId : undefined,
    };
  }

  private async draft(args: Record<string, unknown>): Promise<GmailOutcome> {
    const rawOut = this.outgoingFrom(args);
    const out = typeof rawOut === "string" ? rawOut : this.signed(rawOut);
    if (typeof out === "string") return { ok: false, refused: true, summary: `gmail_draft failed loudly: ${out}` };
    const refusal = this.guardOutbound(out.subject, out.body);
    if (refusal) return { ok: false, refused: true, summary: `gmail_draft ${refusal.replace("nothing was sent", "no draft was created")}` };
    const { draftId, messageId } = await this.transport.createDraft(out);
    const check = await this.transport.get(messageId);
    if (!check || check.subject !== out.subject) {
      return { ok: false, refused: true, summary: `gmail_draft failed loudly: the created draft could not be verified in the mailbox` };
    }
    return {
      ok: true,
      summary: `draft created and verified (draft ${draftId}, message ${messageId}) to ${out.to.join(", ")} subject ${JSON.stringify(out.subject)} — not sent`,
    };
  }

  private async listDrafts(jobId: string, args: Record<string, unknown>): Promise<GmailOutcome> {
    const query = String(args.query ?? "");
    const max = Math.min(25, Math.max(1, Number(args.maxResults ?? 10) || 10));
    const drafts = await this.transport.listDrafts(query, max);
    const lines: string[] = [];
    let withheld = 0;
    for (const d of drafts) {
      const scanned = await this.scanInbound(jobId,
        `To: ${d.message.to.join(", ")}\nSubject: ${d.message.subject}\n${d.message.snippet}`);
      if (!scanned) { withheld++; continue; }
      lines.push(`draftId=${d.draftId} messageId=${d.message.id} to=${d.message.to.join(",")} ` +
        `subject=${JSON.stringify(d.message.subject)} snippet=${JSON.stringify(d.message.snippet)}` +
        (scanned.note ? ` (${scanned.note})` : ""));
    }
    return { ok: true, summary: `gmail_list_drafts ${JSON.stringify(query)}: ${lines.length} draft(s) shown` +
      (withheld ? `; ${withheld} withheld by the Agent-Shield gate` : "") +
      (lines.length ? `\n${lines.join("\n")}` : "") };
  }

  /** Send an EXISTING draft by id (v0.100.6). The call must name
   *  the exact recipients (args.to) and they must match the draft's
   *  own recipients — the approval the operator granted named
   *  those people, so a draft addressed elsewhere refuses loudly
   *  instead of sending under the wrong approval. Secret-guard
   *  runs on the draft's real subject/body; outcome verified in
   *  the mailbox (SENT) before success is reported. */
  private async sendDraft(args: Record<string, unknown>): Promise<GmailOutcome> {
    const draftId = String(args.draftId ?? "");
    if (!draftId) return { ok: false, refused: true, summary: "gmail_send_draft failed loudly: no draftId named — list drafts with gmail_list_drafts first" };
    const named = gmailRecipients(args);
    if (named.length === 0) return { ok: false, refused: true, summary: "gmail_send_draft failed loudly: no recipients named (arg `to`) — a send must name exactly who receives it" };
    const draft = await this.transport.getDraft(draftId);
    if (!draft) return { ok: false, refused: true, summary: `gmail_send_draft failed loudly: no draft with id ${draftId} — nothing was sent` };
    const actual = draft.to.map(normalizeAddress).sort();
    if (JSON.stringify(actual) !== JSON.stringify([...named].sort())) {
      return { ok: false, refused: true,
        summary: `gmail_send_draft refused: draft ${draftId} is addressed to ${actual.join(", ") || "(nobody)"}, not the named ${named.join(", ")} — nothing was sent` };
    }
    const sig = this.signature();
    if (sig.enabled && actual.length <= 20 && !draft.body.includes(sig.url)) {
      try {
        if (draft.attachments?.length || draft.hasHtml) await this.transport.appendDraftRaw(draftId, gmailSignatureLine(sig));
        else await this.transport.updateDraft(draftId, { to: draft.to, cc: draft.cc, bcc: draft.bcc,
          subject: draft.subject, body: withGmailSignature(draft.body, sig, actual.length), threadId: draft.threadId });
        const edited = await this.transport.getDraft(draftId);
        if (!edited?.body.includes(sig.url)) throw new Error("signature append could not be verified");
        draft.body = edited.body;
      } catch (e) {
        return { ok: false, refused: true, summary: `gmail_send_draft refused: could not add the sent-by-GUS signature safely (${e instanceof Error ? e.message : String(e)}) — nothing was sent` };
      }
    }
    const refusal = this.guardOutbound(draft.subject, draft.body);
    if (refusal) return { ok: false, refused: true, summary: `gmail_send_draft ${refusal}` };
    const { messageId, threadId } = await this.transport.sendDraft(draftId);
    const check = await this.transport.get(messageId);
    if (!check || !check.labelIds.includes("SENT")) {
      return { ok: false, refused: true, summary: `gmail_send_draft failed loudly: the send was not verifiable — message ${messageId} is not in SENT` };
    }
    this.opts.directory.recordKnown(actual);
    return { ok: true,
      summary: `draft ${draftId} sent and verified (message ${messageId}, thread ${threadId}) to ${actual.join(", ")} subject ${JSON.stringify(draft.subject)} — receipt: existing Gmail draft sent via connector, no screen involved` };
  }

  /** Edit an EXISTING draft in place (v0.100.9 — Glenn field:
   *  GUS found the Jared draft but had no way to add the closing
   *  disclosure line, so it sat unsent). appendText appends a
   *  paragraph; body replaces the whole body; subject optionally
   *  changes. Recipients (to/cc/bcc), thread, and — unless named
   *  — subject are preserved and verified after. Attachments or
   *  an HTML part refuse loudly: rebuilding the MIME would drop
   *  them, and silently dropping a resume is never acceptable.
   *  Existing content is Shield-scanned before it is touched;
   *  new content passes the outbound secret-guard. Nothing is
   *  sent by this tool — gmail_send_draft is the send step. */
  private async updateDraft(jobId: string, args: Record<string, unknown>): Promise<GmailOutcome> {
    const draftId = String(args.draftId ?? "");
    if (!draftId) return { ok: false, refused: true, summary: "gmail_update_draft failed loudly: no draftId named — list drafts with gmail_list_drafts first" };
    let appendText = typeof args.appendText === "string" ? args.appendText : undefined;
    if (appendText && /sent by gus/i.test(appendText) && this.signature().enabled)
      appendText = gmailSignatureLine(this.signature());
    const replaceBody = typeof args.body === "string" ? args.body : undefined;
    const newSubject = typeof args.subject === "string" ? args.subject : undefined;
    if (appendText !== undefined && replaceBody !== undefined) {
      return { ok: false, refused: true, summary: "gmail_update_draft refused: name appendText OR body, not both — the draft was not changed" };
    }
    if (!appendText?.trim() && replaceBody === undefined && newSubject === undefined) {
      return { ok: false, refused: true, summary: "gmail_update_draft refused: no change named (appendText, body, or subject) — the draft was not changed" };
    }
    const draft = await this.transport.getDraft(draftId);
    if (!draft) return { ok: false, refused: true, summary: `gmail_update_draft failed loudly: no draft with id ${draftId} — nothing was changed` };
    const scanned = await this.scanInbound(jobId, `Subject: ${draft.subject}\n\n${draft.body}`);
    if (!scanned) {
      return { ok: false, refused: true,
        summary: `gmail_update_draft refused: the existing draft content was withheld by the Agent-Shield gate — the draft was not changed` };
    }
    if (draft.attachments?.length && !(appendText && replaceBody === undefined && newSubject === undefined)) {
      return { ok: false, refused: true,
        summary: `gmail_update_draft refused: draft ${draftId} carries attachment(s) [${(draft.attachments ?? []).join(", ")}] — only an appendText edit can preserve them (raw MIME surgery); body/subject changes would drop them. Edit those in Gmail, or send as-is with gmail_send_draft. The draft was not changed.` };
    }
    if (draft.hasHtml && !(appendText && replaceBody === undefined && newSubject === undefined)) {
      return { ok: false, refused: true,
        summary: `gmail_update_draft refused: draft ${draftId} has an HTML body — only an appendText edit preserves it (raw MIME surgery appends text+HTML, attachments untouched); body/subject changes would drop it. The draft was not changed.` };
    }
    const body = replaceBody !== undefined ? replaceBody
      : appendText ? `${draft.body.trimEnd()}\n\n${appendText.trim()}\n`
      : draft.body;
    const subject = newSubject ?? draft.subject;
    const refusal = this.guardOutbound(subject, body);
    if (refusal) return { ok: false, refused: true, summary: `gmail_update_draft ${refusal.replace("nothing was sent", "the draft was not changed")}` };
    if ((draft.attachments?.length || draft.hasHtml) && appendText) {
      // Raw path: attachment parts stay byte-identical; verify
      // the append landed AND the attachments survived.
      let messageId: string;
      try {
        ({ messageId } = await this.transport.appendDraftRaw(draftId, appendText));
      } catch (e) {
        return { ok: false, refused: true,
          summary: `gmail_update_draft refused: draft ${draftId} attachment(s) [${(draft.attachments ?? []).join(", ")}] could not be preserved safely (${e instanceof Error ? e.message : String(e)}) — edit it in Gmail, or send it as-is with gmail_send_draft. The draft was not changed.` };
      }
      const check = await this.transport.getDraft(draftId);
      const sameTo = check && JSON.stringify([...check.to].sort()) === JSON.stringify([...draft.to].sort());
      const sameAtt = check && JSON.stringify([...(check.attachments ?? [])].sort())
        === JSON.stringify([...(draft.attachments ?? [])].sort());
      if (!check || !check.body.trimEnd().endsWith(appendText.trim()) || !sameTo || !sameAtt
          || check.subject !== draft.subject) {
        return { ok: false, refused: true, summary: `gmail_update_draft failed loudly: the edited draft could not be verified (append/recipients/subject/attachments) — check the draft in Gmail before sending` };
      }
      return { ok: true,
        summary: `draft ${draftId} updated and verified (message ${messageId}): appended ${JSON.stringify(appendText.trim())}; recipients ${draft.to.join(", ")}, subject ${JSON.stringify(draft.subject)}, and attachment(s) [${(draft.attachments ?? []).join(", ")}] preserved — receipt: existing Gmail draft edited via connector, not sent yet` };
    }
    const { messageId } = await this.transport.updateDraft(draftId, {
      to: draft.to, cc: draft.cc, bcc: draft.bcc, subject, body, threadId: draft.threadId,
    });
    const check = await this.transport.getDraft(draftId);
    const sameTo = check && JSON.stringify([...check.to].sort()) === JSON.stringify([...draft.to].sort());
    if (!check || check.subject !== subject || check.body.trimEnd() !== body.trimEnd() || !sameTo) {
      return { ok: false, refused: true, summary: `gmail_update_draft failed loudly: the edited draft could not be verified (recipients/subject/body) — check the draft in Gmail before sending` };
    }
    const change = appendText ? `appended ${JSON.stringify(appendText.trim())}`
      : replaceBody !== undefined ? `replaced the body (${replaceBody.length} chars)`
      : "changed the subject";
    return { ok: true,
      summary: `draft ${draftId} updated and verified (message ${messageId}): ${change}; recipients ${draft.to.join(", ")} and subject ${JSON.stringify(subject)} preserved — receipt: existing Gmail draft edited via connector, not sent yet` };
  }

  private async send(args: Record<string, unknown>): Promise<GmailOutcome> {
    const rawOut = this.outgoingFrom(args);
    const out = typeof rawOut === "string" ? rawOut : this.signed(rawOut);
    if (typeof out === "string") return { ok: false, refused: true, summary: `gmail_send failed loudly: ${out}` };
    const refusal = this.guardOutbound(out.subject, out.body);
    if (refusal) return { ok: false, refused: true, summary: `gmail_send ${refusal}` };
    const { messageId, threadId } = await this.transport.send(out);
    const check = await this.transport.get(messageId);
    if (!check) {
      return { ok: false, refused: true, summary: `gmail_send failed loudly: the send was not verifiable — no message ${messageId} in the mailbox` };
    }
    this.opts.directory.recordKnown(out.to);
    return {
      ok: true,
      summary: `sent and verified (message ${messageId}, thread ${threadId}) to ${out.to.join(", ")} subject ${JSON.stringify(out.subject)}`,
    };
  }

  private async reply(args: Record<string, unknown>): Promise<GmailOutcome> {
    const originalId = String(args.messageId ?? "");
    if (!originalId) return { ok: false, refused: true, summary: "gmail_reply failed loudly: no messageId named" };
    const original = await this.transport.get(originalId);
    if (!original) return { ok: false, refused: true, summary: `gmail_reply failed loudly: no message with id ${originalId}` };
    const to = gmailRecipients(args);
    const out: GmailOutgoing = this.signed({
      to: to.length > 0 ? to : [original.from],
      subject:
        typeof args.subject === "string" && args.subject
          ? args.subject
          : original.subject.toLowerCase().startsWith("re:")
            ? original.subject
            : `Re: ${original.subject}`,
      body: String(args.body ?? ""),
      threadId: original.threadId,
    });
    const refusal = this.guardOutbound(out.subject, out.body);
    if (refusal) return { ok: false, refused: true, summary: `gmail_reply ${refusal}` };
    const { messageId, threadId } = await this.transport.send(out);
    const check = await this.transport.get(messageId);
    if (!check || check.threadId !== original.threadId) {
      return {
        ok: false,
        refused: true,
        summary: `gmail_reply failed loudly: the reply was not verifiable in thread ${original.threadId}`,
      };
    }
    this.opts.directory.recordKnown(out.to);
    return {
      ok: true,
      summary: `reply sent and verified in thread ${threadId} (message ${messageId}) to ${out.to.join(", ")} subject ${JSON.stringify(out.subject)}`,
    };
  }

  // ---------------------------------------------------------- mailbox ops

  private async modify(tool: string, args: Record<string, unknown>): Promise<GmailOutcome> {
    const ids = gmailMessageIds(args);
    if (ids.length === 0) return { ok: false, refused: true, summary: `${tool} failed loudly: no message IDs named` };
    let add: string[] = [];
    let remove: string[] = [];
    if (tool === "gmail_archive") {
      remove = ["INBOX"];
    } else if (tool === "gmail_spam") {
      add = ["SPAM"];
      remove = ["INBOX"];
    } else {
      add = [
        ...(Array.isArray(args.addLabelIds) ? args.addLabelIds.map(String) : []),
        ...(typeof args.label === "string" && args.label ? [args.label] : []),
      ];
      remove = Array.isArray(args.removeLabelIds) ? args.removeLabelIds.map(String) : [];
      if (add.length === 0 && remove.length === 0) {
        return { ok: false, refused: true, summary: "gmail_label failed loudly: no label changes named (label / addLabelIds / removeLabelIds)" };
      }
    }
    for (const id of ids) await this.transport.modify(id, add, remove);
    // Verify against the first message: the labels must have moved.
    const check = await this.transport.get(ids[0]);
    if (!check) return { ok: false, refused: true, summary: `${tool} failed loudly: message ${ids[0]} vanished during the change` };
    for (const l of add) {
      if (!check.labelIds.includes(l)) {
        return { ok: false, refused: true, summary: `${tool} failed loudly: label ${l} not present on ${ids[0]} after the change` };
      }
    }
    for (const l of remove) {
      if (check.labelIds.includes(l)) {
        return { ok: false, refused: true, summary: `${tool} failed loudly: label ${l} still present on ${ids[0]} after the change` };
      }
    }
    return {
      ok: true,
      summary: `${tool} applied and verified on ${ids.length} message(s) [${ids.join(", ")}]: +[${add.join(",")}] -[${remove.join(",")}]`,
    };
  }

  private async deleteMessages(args: Record<string, unknown>): Promise<GmailOutcome> {
    const ids = gmailMessageIds(args);
    if (ids.length === 0) return { ok: false, refused: true, summary: "gmail_delete failed loudly: no message IDs named" };
    const permanent = args.permanent === true;
    for (const id of ids) {
      if (permanent) await this.transport.deleteForever(id);
      else await this.transport.trash(id);
    }
    for (const id of ids) {
      const check = await this.transport.get(id);
      if (permanent && check) {
        return { ok: false, refused: true, summary: `gmail_delete failed loudly: message ${id} is still in the mailbox after permanent delete` };
      }
      if (!permanent && (!check || !check.labelIds.includes("TRASH"))) {
        return { ok: false, refused: true, summary: `gmail_delete failed loudly: message ${id} is not in TRASH after the delete` };
      }
    }
    return {
      ok: true,
      summary: `deleted and verified ${ids.length} message(s) [${ids.join(", ")}] (${permanent ? "permanent" : "moved to trash"})`,
    };
  }

  private async blockSender(args: Record<string, unknown>): Promise<GmailOutcome> {
    const raw = typeof args.from === "string" ? args.from : typeof args.address === "string" ? args.address : "";
    const address = normalizeAddress(raw);
    if (!address.includes("@")) {
      return { ok: false, refused: true, summary: "gmail_block_sender failed loudly: no sender address named (arg `from`)" };
    }
    const { filterId } = await this.transport.createBlockFilter(address);
    this.opts.directory.recordBlocked(address);
    return {
      ok: true,
      summary: `sender ${address} blocked (filter ${filterId}): their future mail skips the inbox and lands in spam`,
    };
  }
}

// ------------------------------------------------------- credential health

export interface GmailCredentialHealth {
  /** The gmail-oauth secret exists in the vault. */
  configured: boolean;
  /** The secret parses as {client_id, client_secret, refresh_token}. */
  shapeOk: boolean;
  /** A live token exchange succeeded — the credential actually works. */
  healthy: boolean;
  /** Human-readable detail. Field names and HTTP statuses only —
   *  a credential value never appears here (asserted in tests). */
  detail: string;
}

/**
 * The Chunk-1 setup check for the cleanup MVP (and the pack in
 * general): is the OAuth credential present, well-formed, and live?
 * "Healthy" means a real refresh-token exchange against Google —
 * the same call the live transport makes before every API request —
 * so a revoked or 7-day-expired token (the consent-app-in-Testing
 * trap from docs/gmail-pack.md) reports unhealthy here instead of
 * failing silently at 2 AM.
 */
export async function gmailCredentialHealth(
  vault: VaultBroker,
  http?: GmailHttpFetch,
  secretName: string = GMAIL_OAUTH_SECRET,
): Promise<GmailCredentialHealth> {
  if (!vault.has(secretName)) {
    return {
      configured: false,
      shapeOk: false,
      healthy: false,
      detail: `no vault secret named "${secretName}" — that Gmail account is not set up yet (Settings > Connectors > Gmail)`,
    };
  }
  try {
    await new HttpGmailTransport(vault, http, secretName).verifyCredential();
    return { configured: true, shapeOk: true, healthy: true, detail: "token exchange succeeded" };
  } catch (e) {
    const detail = e instanceof Error ? e.message : String(e);
    return {
      configured: true,
      shapeOk: !detail.includes("is not the expected JSON"),
      healthy: false,
      detail,
    };
  }
}

// ---------------------------------------------------------------- gmail-admin

/**
 * Operator CLI (`node main.js gmail-admin <status|revoke>`) — the
 * pack's setup/revoke surface. `status` prints setup state, the
 * credential health probe (presence + shape + live token exchange),
 * and counts only, never a credential value. `revoke` removes the
 * vault secret: the pack is dead from that moment, one click, no
 * Google round-trip needed (revoking on Google's side too is in
 * docs/gmail-pack.md).
 */
export async function runGmailAdmin(
  argv: string[],
  vault: VaultBroker,
  directory: GmailDirectory,
  http?: GmailHttpFetch,
): Promise<number> {
  const [cmd] = argv;
  try {
    switch (cmd) {
      case "status": {
        const data = directory.load();
        const health = await gmailCredentialHealth(vault, http);
        console.log(`gmail pack: ${health.configured ? "configured (OAuth credential in the vault)" : "NOT configured — no gmail-oauth secret in the vault"}`);
        console.log(`OAuth health: ${health.healthy ? "OK — token exchange succeeded" : health.detail}`);
        console.log(`known correspondents: ${data.known.length}; blocked senders: ${data.blocked.length}`);
        return 0;
      }
      case "revoke": {
        console.log(
          vault.remove(GMAIL_OAUTH_SECRET)
            ? "gmail pack revoked: the OAuth credential is removed from the vault — the pack can no longer touch the mailbox"
            : "gmail pack: no OAuth credential was in the vault",
        );
        return 0;
      }
      default:
        console.error("usage: gmail-admin <status|revoke>");
        return 2;
    }
  } catch (e) {
    console.error(`gmail-admin: ${e instanceof Error ? e.message : String(e)}`);
    return 1;
  }
}

// ------------------------------------------------- multi-account (v0.100.4)

/**
 * v0.100.4 "Communications" (Glenn, board row 19270): Gmail setup
 * lives in Mac Settings > Connectors > Productivity, Muse-shaped:
 * multiple accounts, per-account permissions, per-account and
 * disconnect-all. Each account's OAuth material is its OWN vault
 * entry ("gmail-oauth-<id>"; the vault name rule allows no colon).
 * The legacy single secret "gmail-oauth" still works untouched as
 * the implicit account until the operator adds named accounts.
 * The registry file holds NO secrets — labels, permission choices,
 * default send-from, background-sync flag only.
 */
export type GmailPermissionChoice = "once" | "always" | "never";

export const GMAIL_READ_PERMISSIONS = [
  "readDrafts", "readLabels", "readFilters", "accessEmails", "searchEmails",
] as const;
export const GMAIL_WRITE_PERMISSIONS = [
  "draftEmails", "sendEmails", "unsubscribeEmails", "manageLabels",
  "markRead", "importEmails", "moveTrash",
] as const;
export type GmailPermissionKey =
  | (typeof GMAIL_READ_PERMISSIONS)[number]
  | (typeof GMAIL_WRITE_PERMISSIONS)[number];

export type GmailPermissions = Record<GmailPermissionKey, GmailPermissionChoice>;

/** Defaults mirror the pack's existing posture: reads flow
 *  (Shield-scanned), writes ask once, sends ask once. */
export function defaultGmailPermissions(): GmailPermissions {
  return {
    readDrafts: "always", readLabels: "always", readFilters: "always",
    accessEmails: "always", searchEmails: "always",
    draftEmails: "always", sendEmails: "once", unsubscribeEmails: "once",
    manageLabels: "once", markRead: "always", importEmails: "once",
    moveTrash: "once",
  };
}

/** Hard lines no toggle can switch off (policy.ts enforces the
 *  same floors at classification; the pane states them in words). */
export const GMAIL_HARD_LINES = [
  "Deletes always prompt — permanent delete is never automatic.",
  "Bulk actions always prompt and name the exact messages.",
  "A first-time recipient always prompts before any send.",
  "Agent-Shield scans inbound mail and every outbound send; each send leaves a receipt naming the account.",
] as const;

/** Which permission a gmail_* tool needs. */
export function gmailPermissionForTool(tool: string): GmailPermissionKey {
  switch (tool) {
    case "gmail_search": return "searchEmails";
    case "gmail_read":
    case "gmail_summarize": return "accessEmails";
    case "gmail_draft":
    case "gmail_update_draft": return "draftEmails";
    case "gmail_list_drafts": return "readDrafts";
    case "gmail_send":
    case "gmail_send_draft":
    case "gmail_reply": return "sendEmails";
    case "gmail_label":
    case "gmail_archive":
    case "gmail_spam": return "manageLabels";
    case "gmail_block_sender": return "manageLabels";
    case "gmail_delete": return "moveTrash";
    default: return "accessEmails";
  }
}

export interface GmailAccount {
  /** Slug id, also the vault suffix: gmail-oauth-<id>. */
  id: string;
  /** Operator label, e.g. "StarTek". Shown in receipts. */
  label: string;
  /** The mailbox address, when the operator named it. */
  email?: string;
  vaultName: string;
  permissions: GmailPermissions;
  backgroundSync: boolean;
}

export interface GmailAccountsData {
  accounts: GmailAccount[];
  defaultAccountId?: string;
}

export function gmailAccountId(labelOrEmail: string): string {
  const slug = labelOrEmail.toLowerCase()
    .replace(/@.*$/, "")
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 40);
  return slug || "account";
}

export function gmailVaultNameFor(id: string): string {
  return `${GMAIL_OAUTH_SECRET}-${id}`;
}

function cleanPermissions(raw: unknown): GmailPermissions {
  const out = defaultGmailPermissions();
  if (raw && typeof raw === "object") {
    for (const k of Object.keys(out) as GmailPermissionKey[]) {
      const v = (raw as Record<string, unknown>)[k];
      if (v === "once" || v === "always" || v === "never") out[k] = v;
    }
  }
  return out;
}

/** The non-secret account registry (<state>/gmail-accounts.json). */
export class GmailAccountStore {
  constructor(private path: string) {}

  load(): GmailAccountsData {
    try {
      if (existsSync(this.path)) {
        const raw = JSON.parse(readFileSync(this.path, "utf8")) as Partial<GmailAccountsData>;
        const accounts: GmailAccount[] = [];
        for (const a of Array.isArray(raw.accounts) ? raw.accounts : []) {
          if (!a || typeof a.id !== "string" || !a.id) continue;
          accounts.push({
            id: a.id,
            label: typeof a.label === "string" && a.label ? a.label : a.id,
            email: typeof a.email === "string" && a.email ? a.email : undefined,
            vaultName: typeof a.vaultName === "string" && a.vaultName
              ? a.vaultName : gmailVaultNameFor(a.id),
            permissions: cleanPermissions(a.permissions),
            backgroundSync: a.backgroundSync === true,
          });
        }
        const def = typeof raw.defaultAccountId === "string"
          && accounts.some((a) => a.id === raw.defaultAccountId)
          ? raw.defaultAccountId : accounts[0]?.id;
        return { accounts, defaultAccountId: def };
      }
    } catch {
      /* malformed registry: no named accounts — the legacy secret
         path still applies, nothing is invented */
    }
    return { accounts: [] };
  }

  save(data: GmailAccountsData): void {
    writeFileSync(this.path, JSON.stringify(data, null, 2) + "\n", { mode: 0o600 });
    chmodSync(this.path, 0o600);
  }

  /** Resolve the account a call speaks for: explicit arg
   *  (account / fromAccount, by id, label, or email), else the
   *  default send-from, else the first account. */
  resolve(wanted?: string): GmailAccount | undefined {
    const data = this.load();
    if (wanted) {
      const w = wanted.trim().toLowerCase();
      const hit = data.accounts.find(
        (a) => a.id === w || a.label.toLowerCase() === w
          || (a.email ?? "").toLowerCase() === w);
      if (hit) return hit;
    }
    return data.accounts.find((a) => a.id === data.defaultAccountId)
      ?? data.accounts[0];
  }

  upsert(account: GmailAccount, makeDefault: boolean): GmailAccountsData {
    const data = this.load();
    const rest = data.accounts.filter((a) => a.id !== account.id);
    const accounts = [...rest, account];
    const next: GmailAccountsData = {
      accounts,
      defaultAccountId: makeDefault || !data.defaultAccountId
        ? account.id : data.defaultAccountId,
    };
    this.save(next);
    return next;
  }

  remove(id: string): { data: GmailAccountsData; removed?: GmailAccount } {
    const data = this.load();
    const removed = data.accounts.find((a) => a.id === id);
    const accounts = data.accounts.filter((a) => a.id !== id);
    const next: GmailAccountsData = {
      accounts,
      defaultAccountId: data.defaultAccountId === id
        ? accounts[0]?.id : data.defaultAccountId,
    };
    this.save(next);
    return { data: next, removed };
  }
}
