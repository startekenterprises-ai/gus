/**
 * The Microsoft pack (v0.100.26, Glenn): OneDrive, SharePoint,
 * and Outlook through Microsoft Graph — the Gmail pack's shape
 * (gmail.ts) for the stack Ed-class firms already live in.
 * GUS collaborates with Copilot/OneDrive/SharePoint; it does
 * not replace them.
 *
 * The credential lives in the Vault Broker under
 * "microsoft-oauth" ({client_id, refresh_token, account}) and
 * is used only inside withSecret callbacks in this process.
 * The client ID alone (not a secret) is operator-configured in
 * Settings; GUS ships with none and says so plainly. Access
 * tokens are minted in memory only; a rotated refresh token
 * is written back to the vault, never logged or echoed.
 *
 * Content rules mirror Gmail: inbound file/mail text is
 * Agent-Shield-scanned before it can reach the model (blocked
 * = withheld, never shown); outbound mail/upload text passes
 * the secret-guard AND the vault value check; outlook_send
 * carries the same sent-by-GUS signature as gmail_send and
 * refuses bulk over 20 recipients outright. Every tool call
 * ends with a receipt (actor, action, target, Shield verdict)
 * through the onReceipt hook — names and targets only, never
 * a token value.
 */
import { chmodSync, readFileSync, writeFileSync } from "node:fs";
import { screenText, type ToolClass } from "@gus/shared";
import type { VaultBroker } from "@gus/vault";
import {
  withGmailSignature, type GmailShieldScanner, type GmailSignatureConfig,
} from "./gmail.js";
import {
  MICROSOFT_NOT_CONFIGURED, MICROSOFT_OAUTH_SECRET, MICROSOFT_SCOPES,
  MICROSOFT_TENANT,
} from "./microsoft-oauth.js";

export const GRAPH_BASE = "https://graph.microsoft.com/v1.0";

// ------------------------------------------------------------- tool shape

export const MICROSOFT_TOOL_CLASSES: Record<string, ToolClass> = {
  microsoft_status: "read",
  onedrive_list: "read",
  onedrive_read: "read",
  onedrive_upload: "write",
  sharepoint_list_sites: "read",
  sharepoint_list: "read",
  sharepoint_read: "read",
  outlook_search: "read",
  outlook_send: "external-send",
};

export function isMicrosoftTool(tool: string): boolean {
  return tool in MICROSOFT_TOOL_CLASSES;
}

/** Permission-model action class, mirroring gmailActionClass. */
export function microsoftActionClass(tool: string): string {
  switch (tool) {
    case "outlook_send": return "microsoft-send";
    case "onedrive_upload": return "microsoft-upload";
    default: return `microsoft-${tool.replace(/^(microsoft|onedrive|sharepoint|outlook)_/, "")}`;
  }
}

/** Recipients an outlook_send call names (`to`, string or list). */
export function microsoftRecipients(args: Record<string, unknown>): string[] {
  const raw = args.to;
  const list = Array.isArray(raw) ? raw.map(String)
    : typeof raw === "string" ? [raw] : [];
  return list.map((a) => a.trim().toLowerCase()).filter((a) => a.includes("@"));
}

export const MICROSOFT_HARD_LINES = [
  "Bulk mail over 20 recipients is refused outright — never sent, signature or not.",
  "Outlook sends name exact recipients and leave a receipt; the sent-by-GUS signature rides directed sends.",
  "Agent-Shield scans inbound file/mail text before GUS reads it; blocked content is withheld, never shown.",
  "The refresh token lives in the vault only — never shown, logged, or put in a receipt.",
] as const;

// ------------------------------------------------------- client-id config

export interface MicrosoftConfig { clientId: string; }

export function loadMicrosoftConfig(path: string): MicrosoftConfig {
  try {
    const raw = JSON.parse(readFileSync(path, "utf8")) as Partial<MicrosoftConfig>;
    return { clientId: typeof raw.clientId === "string" ? raw.clientId.trim() : "" };
  } catch { return { clientId: "" }; }
}

export function writeMicrosoftConfig(path: string, cfg: MicrosoftConfig): MicrosoftConfig {
  const clean = { clientId: cfg.clientId.trim() };
  writeFileSync(path, JSON.stringify(clean, null, 2) + "\n", { mode: 0o600 });
  chmodSync(path, 0o600);
  return clean;
}

// ------------------------------------------------------------------ types

export interface DriveItem {
  id: string;
  name: string;
  /** "file" | "folder" */
  kind: string;
  size?: number;
  modified?: string;
  mimeType?: string;
  webUrl?: string;
}

export interface DriveFileContent {
  item: DriveItem;
  /** Extracted text for txt/md/csv/json; absent otherwise. */
  text?: string;
  note?: string;
}

export interface SharePointSite {
  id: string;
  name: string;
  webUrl?: string;
}

export interface OutlookMessageSummary {
  id: string;
  from: string;
  to: string[];
  subject: string;
  snippet: string;
  date: string;
}

export interface MicrosoftTransport {
  me(): Promise<{ account: string; displayName?: string }>;
  listDrive(path: string, max: number): Promise<DriveItem[]>;
  readDrive(pathOrId: string): Promise<DriveFileContent | null>;
  uploadDrive(path: string, content: string): Promise<DriveItem>;
  listSites(query: string, max: number): Promise<SharePointSite[]>;
  listSite(siteId: string, path: string, max: number): Promise<DriveItem[]>;
  readSite(siteId: string, pathOrId: string): Promise<DriveFileContent | null>;
  searchMail(query: string, max: number): Promise<OutlookMessageSummary[]>;
  sendMail(msg: { to: string[]; subject: string; body: string }): Promise<{ verifiedInSent: boolean }>;
}

const TEXT_EXT = /\.(txt|md|markdown|csv|json|log|xml|html?|ya?ml)$/i;
const OFFICE_EXT = /\.(xlsx|xls|docx|doc|pptx|ppt|pdf)$/i;
const MAX_TEXT_CHARS = 12_000;

export function driveContentNote(name: string): string | null {
  if (TEXT_EXT.test(name)) return null;
  if (OFFICE_EXT.test(name)) {
    return "Office/PDF file: metadata only in this build — GUS does not extract spreadsheet/document text yet. Open it in OneDrive/SharePoint, or export a CSV/txt copy for GUS to read.";
  }
  return "Not a plain-text file: metadata only. GUS reads txt/md/csv/json text in this build.";
}

// ------------------------------------------------------------ mock (tests)

export class MockMicrosoftTransport implements MicrosoftTransport {
  readonly uploads: { path: string; content: string }[] = [];
  readonly sent: { to: string[]; subject: string; body: string }[] = [];
  constructor(private seed: {
    account?: string;
    files?: Record<string, string>;
    sites?: SharePointSite[];
    siteFiles?: Record<string, Record<string, string>>;
    mail?: OutlookMessageSummary[];
  } = {}) {}

  async me() { return { account: this.seed.account ?? "glenn@example.com" }; }
  async listDrive(_path: string, max: number): Promise<DriveItem[]> {
    return Object.keys(this.seed.files ?? {}).slice(0, max).map((name, i) => ({
      id: `item-${i}`, name, kind: "file",
      size: (this.seed.files?.[name] ?? "").length,
    }));
  }
  async readDrive(pathOrId: string): Promise<DriveFileContent | null> {
    const name = Object.keys(this.seed.files ?? {})
      .find((n) => n === pathOrId || n.endsWith(`/${pathOrId}`) || pathOrId.endsWith(n));
    if (!name) return null;
    const note = driveContentNote(name);
    return {
      item: { id: "item-x", name, kind: "file", size: this.seed.files![name].length },
      ...(note ? { note } : { text: this.seed.files![name] }),
    };
  }
  async uploadDrive(path: string, content: string): Promise<DriveItem> {
    this.uploads.push({ path, content });
    return { id: "item-up", name: path.split("/").pop() ?? path, kind: "file", size: content.length };
  }
  async listSites(_query: string, max: number): Promise<SharePointSite[]> {
    return (this.seed.sites ?? []).slice(0, max);
  }
  async listSite(siteId: string, _path: string, max: number): Promise<DriveItem[]> {
    return Object.keys(this.seed.siteFiles?.[siteId] ?? {}).slice(0, max)
      .map((name, i) => ({ id: `site-item-${i}`, name, kind: "file" }));
  }
  async readSite(siteId: string, pathOrId: string): Promise<DriveFileContent | null> {
    const files = this.seed.siteFiles?.[siteId] ?? {};
    const name = Object.keys(files).find((n) => n === pathOrId || pathOrId.endsWith(n));
    if (!name) return null;
    const note = driveContentNote(name);
    return {
      item: { id: "site-item-x", name, kind: "file", size: files[name].length },
      ...(note ? { note } : { text: files[name] }),
    };
  }
  async searchMail(query: string, max: number): Promise<OutlookMessageSummary[]> {
    const q = query.toLowerCase();
    return (this.seed.mail ?? [])
      .filter((m) => !q || m.subject.toLowerCase().includes(q)
        || m.snippet.toLowerCase().includes(q) || m.from.includes(q))
      .slice(0, max);
  }
  async sendMail(msg: { to: string[]; subject: string; body: string }) {
    this.sent.push(msg);
    return { verifiedInSent: true };
  }
}

// ------------------------------------------------------- live Graph client

export type MicrosoftHttpFetch = (
  url: string,
  init: { method: string; headers: Record<string, string>; body?: string },
) => Promise<{ status: number; json: () => Promise<unknown>; text: () => Promise<string> }>;

const defaultHttpFetch: MicrosoftHttpFetch = async (url, init) => {
  const res = await fetch(url, {
    method: init.method, headers: init.headers, body: init.body,
    signal: AbortSignal.timeout(30_000),
  });
  return {
    status: res.status,
    json: async () => res.json().catch(() => null),
    text: async () => res.text().catch(() => ""),
  };
};

interface MicrosoftMaterial {
  client_id: string;
  refresh_token: string;
  account?: string;
}

/**
 * Live Microsoft Graph client. The vault secret
 * "microsoft-oauth" holds {client_id, refresh_token, account}.
 * Public client: refresh exchange carries no secret. A rotated
 * refresh token is written back to the vault immediately.
 */
export class HttpMicrosoftTransport implements MicrosoftTransport {
  private tokenCache?: { token: string; expiresAt: number };

  constructor(
    private vault: VaultBroker,
    private http: MicrosoftHttpFetch = defaultHttpFetch,
    private secretName: string = MICROSOFT_OAUTH_SECRET,
  ) {}

  private material(): MicrosoftMaterial {
    if (!this.vault.has(this.secretName)) {
      throw new Error(
        `no vault secret named "${this.secretName}" — Microsoft is not connected yet (Settings > Connectors > Microsoft)`,
      );
    }
    const material = this.vault.withSecret(this.secretName, (v) => {
      let parsed: Partial<MicrosoftMaterial>;
      try { parsed = JSON.parse(v) as Partial<MicrosoftMaterial>; }
      catch {
        throw new Error(
          `vault secret "${this.secretName}" is not the expected JSON {client_id, refresh_token, account}`,
        );
      }
      if (!parsed.client_id || !parsed.refresh_token) {
        throw new Error(
          `vault secret "${this.secretName}" is not the expected JSON {client_id, refresh_token, account}`,
        );
      }
      return {
        client_id: parsed.client_id,
        refresh_token: parsed.refresh_token,
        account: parsed.account,
      };
    });
    if (!material) throw new Error(`vault secret "${this.secretName}" vanished mid-call`);
    return material;
  }

  /** Prove the vault-held credential exchanges for an access
   *  token and Graph answers /me — the Settings test probe. */
  async verifyCredential(): Promise<{ account: string }> {
    return this.me();
  }

  private async accessToken(): Promise<string> {
    if (this.tokenCache && this.tokenCache.expiresAt > Date.now() + 30_000) {
      return this.tokenCache.token;
    }
    const m = this.material();
    const res = await this.http(
      `https://login.microsoftonline.com/${MICROSOFT_TENANT}/oauth2/v2.0/token`, {
        method: "POST",
        headers: { "content-type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({
          client_id: m.client_id,
          grant_type: "refresh_token",
          refresh_token: m.refresh_token,
          scope: MICROSOFT_SCOPES,
        }).toString(),
      });
    const body = (await res.json().catch(() => null)) as {
      access_token?: string; refresh_token?: string; expires_in?: number;
    } | null;
    if (res.status !== 200 || !body?.access_token) {
      throw new Error(
        `Microsoft refused the token refresh (HTTP ${res.status}) — the connection may be revoked or expired; reconnect in Settings > Connectors > Microsoft`,
      );
    }
    if (body.refresh_token && body.refresh_token !== m.refresh_token) {
      // Rotation: the new refresh token replaces the old in the
      // vault at once; the value never touches a log or receipt.
      this.vault.add(this.secretName, JSON.stringify({
        client_id: m.client_id, refresh_token: body.refresh_token,
        account: m.account,
      }));
    }
    this.tokenCache = {
      token: body.access_token,
      expiresAt: Date.now() + (body.expires_in ?? 3600) * 1000,
    };
    return body.access_token;
  }

  private async api<T>(path: string, method = "GET", body?: unknown,
    rawBody?: string, contentType?: string): Promise<T> {
    const token = await this.accessToken();
    const res = await this.http(`${GRAPH_BASE}${path}`, {
      method,
      headers: {
        authorization: `Bearer ${token}`,
        ...(body !== undefined ? { "content-type": "application/json" } : {}),
        ...(contentType ? { "content-type": contentType } : {}),
      },
      body: rawBody ?? (body !== undefined ? JSON.stringify(body) : undefined),
    });
    if (res.status === 404) throw new Error(`Microsoft Graph: not found (${path})`);
    if (res.status < 200 || res.status >= 300) {
      throw new Error(`Microsoft Graph refused ${method} ${path} (HTTP ${res.status})`);
    }
    return (await res.json().catch(() => null)) as T;
  }

  private async apiText(path: string): Promise<string> {
    const token = await this.accessToken();
    const res = await this.http(`${GRAPH_BASE}${path}`, {
      method: "GET", headers: { authorization: `Bearer ${token}` },
    });
    if (res.status < 200 || res.status >= 300) {
      throw new Error(`Microsoft Graph refused GET ${path} (HTTP ${res.status})`);
    }
    return res.text();
  }

  async me(): Promise<{ account: string; displayName?: string }> {
    const p = await this.api<any>("/me");
    const account = String(p?.userPrincipalName ?? p?.mail ?? "").trim();
    if (!account) throw new Error("Microsoft Graph /me returned no account name");
    return { account, displayName: p?.displayName };
  }

  private toItem(raw: any): DriveItem {
    return {
      id: String(raw?.id ?? ""),
      name: String(raw?.name ?? ""),
      kind: raw?.folder ? "folder" : "file",
      size: typeof raw?.size === "number" ? raw.size : undefined,
      modified: raw?.lastModifiedDateTime,
      mimeType: raw?.file?.mimeType,
      webUrl: raw?.webUrl,
    };
  }

  private childrenPath(drivePrefix: string, path: string): string {
    const clean = path.trim().replace(/^\/+|\/+$/g, "");
    return clean
      ? `${drivePrefix}/root:/${clean.split("/").map(encodeURIComponent).join("/")}:/children`
      : `${drivePrefix}/root/children`;
  }

  async listDrive(path: string, max: number): Promise<DriveItem[]> {
    const r = await this.api<any>(
      `${this.childrenPath("/me/drive", path)}?$top=${max}&$select=id,name,size,lastModifiedDateTime,file,folder,webUrl`);
    return (r?.value ?? []).map((x: any) => this.toItem(x));
  }

  private async readItem(drivePrefix: string, pathOrId: string): Promise<DriveFileContent | null> {
    const clean = pathOrId.trim().replace(/^\/+/, "");
    const metaPath = clean.includes("/") || TEXT_EXT.test(clean) || OFFICE_EXT.test(clean)
      ? `${drivePrefix}/root:/${clean.split("/").map(encodeURIComponent).join("/")}`
      : `${drivePrefix}/items/${encodeURIComponent(clean)}`;
    let raw: any;
    try {
      raw = await this.api<any>(
        `${metaPath}?$select=id,name,size,lastModifiedDateTime,file,folder,webUrl`);
    } catch (e) {
      if (e instanceof Error && /not found/.test(e.message)) return null;
      throw e;
    }
    const item = this.toItem(raw);
    const note = driveContentNote(item.name);
    if (note) return { item, note };
    const text = await this.apiText(`${drivePrefix}/items/${encodeURIComponent(item.id)}/content`);
    return { item, text: text.slice(0, MAX_TEXT_CHARS) };
  }

  async readDrive(pathOrId: string): Promise<DriveFileContent | null> {
    return this.readItem("/me/drive", pathOrId);
  }

  async uploadDrive(path: string, content: string): Promise<DriveItem> {
    const clean = path.trim().replace(/^\/+/, "");
    if (!clean) throw new Error("onedrive_upload needs a destination path like GUS-Test/note.txt");
    const raw = await this.api<any>(
      `/me/drive/root:/${clean.split("/").map(encodeURIComponent).join("/")}:/content`,
      "PUT", undefined, content, "text/plain; charset=utf-8");
    return this.toItem(raw);
  }

  async listSites(query: string, max: number): Promise<SharePointSite[]> {
    const q = query.trim() ? encodeURIComponent(query.trim()) : "*";
    const r = await this.api<any>(`/sites?search=${q}&$top=${max}&$select=id,name,webUrl`);
    return (r?.value ?? []).map((s: any) => ({
      id: String(s?.id ?? ""), name: String(s?.name ?? s?.displayName ?? ""),
      webUrl: s?.webUrl,
    }));
  }

  async listSite(siteId: string, path: string, max: number): Promise<DriveItem[]> {
    const r = await this.api<any>(
      `${this.childrenPath(`/sites/${encodeURIComponent(siteId)}/drive`, path)}?$top=${max}&$select=id,name,size,lastModifiedDateTime,file,folder,webUrl`);
    return (r?.value ?? []).map((x: any) => this.toItem(x));
  }

  async readSite(siteId: string, pathOrId: string): Promise<DriveFileContent | null> {
    return this.readItem(`/sites/${encodeURIComponent(siteId)}/drive`, pathOrId);
  }

  async searchMail(query: string, max: number): Promise<OutlookMessageSummary[]> {
    const search = query.trim()
      ? `&$search=${encodeURIComponent(`"${query.trim()}"`)}` : "";
    const r = await this.api<any>(
      `/me/messages?$top=${max}&$select=id,subject,bodyPreview,from,toRecipients,receivedDateTime${search}`);
    return (r?.value ?? []).map((m: any) => ({
      id: String(m?.id ?? ""),
      from: String(m?.from?.emailAddress?.address ?? "").toLowerCase(),
      to: (m?.toRecipients ?? []).map((t: any) =>
        String(t?.emailAddress?.address ?? "").toLowerCase()).filter(Boolean),
      subject: String(m?.subject ?? ""),
      snippet: String(m?.bodyPreview ?? ""),
      date: String(m?.receivedDateTime ?? ""),
    }));
  }

  async sendMail(msg: { to: string[]; subject: string; body: string }) {
    await this.api("/me/sendMail", "POST", {
      message: {
        subject: msg.subject,
        body: { contentType: "Text", content: msg.body },
        toRecipients: msg.to.map((address) => ({ emailAddress: { address } })),
      },
      saveToSentItems: true,
    });
    // Verify against Sent Items, like gmail verifies in Sent.
    let verifiedInSent = false;
    try {
      const r = await this.api<any>(
        `/me/mailFolders/sentitems/messages?$top=5&$select=id,subject,toRecipients&$orderby=sentDateTime desc`);
      verifiedInSent = (r?.value ?? []).some((m: any) =>
        String(m?.subject ?? "") === msg.subject
        && (m?.toRecipients ?? []).some((t: any) =>
          msg.to.includes(String(t?.emailAddress?.address ?? "").toLowerCase())));
    } catch { /* verification read failed; report unverified, not success */ }
    return { verifiedInSent };
  }
}

// ---------------------------------------------------------------- service

export interface MicrosoftOutcome {
  ok: boolean;
  summary: string;
  refused?: boolean;
}

export interface MicrosoftReceipt {
  ts: number;
  kind: "microsoft";
  actor: "GUS";
  action: string;
  target: string;
  shield_verdict: string;
  ok: boolean;
  detail: string;
}

/**
 * Executes microsoft/onedrive/sharepoint/outlook tools in the
 * control plane, after the classifier allowed the call (or a
 * one-time approval was consumed). Enforces content rules and
 * receipts every call; never decides permissions itself.
 */
export class MicrosoftService {
  constructor(
    private transport: MicrosoftTransport,
    private opts: {
      shield?: GmailShieldScanner;
      vault?: VaultBroker;
      signature?: GmailSignatureConfig | (() => GmailSignatureConfig);
      /** Client ID configured? Absent client ID = not configured. */
      clientId?: () => string;
      /** Connected account label, when known without a call. */
      accountLabel?: () => string | undefined;
      onReceipt?: (r: MicrosoftReceipt) => void;
    } = {},
  ) {}

  private receipt(action: string, target: string, verdict: string,
    ok: boolean, detail: string): void {
    try {
      this.opts.onReceipt?.({
        ts: Date.now(), kind: "microsoft", actor: "GUS",
        action, target, shield_verdict: verdict, ok,
        detail: screenText(detail).redacted.slice(0, 300),
      });
    } catch { /* receipt never blocks the outcome */ }
  }

  private configured(): boolean {
    return !!(this.opts.clientId?.() ?? "").trim()
      || !!this.opts.vault?.has(MICROSOFT_OAUTH_SECRET);
  }

  private connected(): boolean {
    return !!this.opts.vault?.has(MICROSOFT_OAUTH_SECRET);
  }

  async execute(jobId: string, tool: string,
    args: Record<string, unknown>): Promise<MicrosoftOutcome> {
    try {
      if (tool === "microsoft_status") return await this.status();
      if (!this.configured()) {
        const summary = `${tool} refused: ${MICROSOFT_NOT_CONFIGURED}`;
        this.receipt(tool, "-", "not-configured", false, summary);
        return { ok: false, refused: true, summary };
      }
      if (!this.connected() && this.opts.vault) {
        const summary = `${tool} refused: Microsoft client ID is set but no account is connected yet — tap Connect in Mac Settings > Connectors > Microsoft. Nothing was sent or read.`;
        this.receipt(tool, "-", "not-connected", false, summary);
        return { ok: false, refused: true, summary };
      }
      switch (tool) {
        case "onedrive_list": return await this.list(jobId, tool, args);
        case "onedrive_read": return await this.read(jobId, tool, args);
        case "onedrive_upload": return await this.upload(args);
        case "sharepoint_list_sites": return await this.listSites(jobId, args);
        case "sharepoint_list": return await this.list(jobId, tool, args);
        case "sharepoint_read": return await this.read(jobId, tool, args);
        case "outlook_search": return await this.searchMail(jobId, args);
        case "outlook_send": return await this.send(args);
        default: {
          const summary = `unknown microsoft tool "${tool}" — nothing executed`;
          this.receipt(tool, "-", "unknown-tool", false, summary);
          return { ok: false, refused: true, summary };
        }
      }
    } catch (e) {
      const detail = screenText(e instanceof Error ? e.message : String(e)).redacted;
      const summary = `${tool} failed loudly: ${detail}`;
      this.receipt(tool, "-", "error", false, summary);
      return { ok: false, refused: true, summary };
    }
  }

  private async status(): Promise<MicrosoftOutcome> {
    if (!this.configured()) {
      const summary = `microsoft_status: ${MICROSOFT_NOT_CONFIGURED}`;
      this.receipt("microsoft_status", "-", "not-configured", true, summary);
      return { ok: true, summary };
    }
    if (!this.connected() && this.opts.vault) {
      const summary = "microsoft_status: client ID configured, no account connected yet — tap Connect in Mac Settings > Connectors > Microsoft.";
      this.receipt("microsoft_status", "-", "not-connected", true, summary);
      return { ok: true, summary };
    }
    const me = await this.transport.me();
    const summary = `microsoft_status: connected as ${me.account} — OneDrive, SharePoint, and Outlook via Microsoft Graph. Receipt: status read, no content shown.`;
    this.receipt("microsoft_status", me.account, "allow", true, summary);
    return { ok: true, summary };
  }

  /** Shield-scan inbound text; null = withheld (blocked). */
  private async scanInbound(jobId: string, content: string):
    Promise<{ text: string; verdict: string; note?: string } | null> {
    if (!this.opts.shield) {
      return { text: content, verdict: "unscanned",
        note: "the Shield gate is not wired into the Microsoft pack — content unscanned" };
    }
    const d = await this.opts.shield.scanSurface("tool-result", jobId, content);
    if (d.action === "block") return null;
    if (d.action === "flag") return { text: content, verdict: "flag", note: `shield note: ${d.detail}` };
    if (!d.scanned) return { text: content, verdict: "unscanned", note: d.detail };
    return { text: content, verdict: "allow" };
  }

  /** Outbound secret-guard: pattern classes + vault values. */
  private guardOutbound(combined: string): string | null {
    const screened = screenText(combined);
    if (!screened.clean) {
      const classes = [...new Set(screened.findings.map((f) => f.patternClass))].join(", ");
      return `refused by the secret-guard: the outgoing content matches secret pattern(s) [${classes}] — nothing was sent`;
    }
    if (this.opts.vault) {
      const names = this.opts.vault.findValuesIn(combined);
      if (names.length) {
        return `refused by the secret-guard: the outgoing content contains the stored vault secret(s) named [${names.join(", ")}] — nothing was sent`;
      }
    }
    return null;
  }

  private itemLine(i: DriveItem): string {
    return `- ${i.name} (${i.kind}${i.size !== undefined ? `, ${i.size} bytes` : ""}${i.modified ? `, modified ${i.modified}` : ""}) id=${i.id}`;
  }

  private async list(jobId: string, tool: string,
    args: Record<string, unknown>): Promise<MicrosoftOutcome> {
    const path = String(args.path ?? "");
    const max = Math.min(100, Math.max(1, Number(args.maxResults ?? 50) || 50));
    const items = tool === "sharepoint_list"
      ? await this.transport.listSite(String(args.siteId ?? ""), path, max)
      : await this.transport.listDrive(path, max);
    const where = tool === "sharepoint_list"
      ? `SharePoint site ${String(args.siteId ?? "")}` : "OneDrive";
    const body = items.length
      ? items.map((i) => this.itemLine(i)).join("\n")
      : "(empty)";
    const scanned = await this.scanInbound(jobId, body);
    if (!scanned) {
      const summary = `${tool}: the listing was withheld by the Agent-Shield gate — names were not shown.`;
      this.receipt(tool, path || "/", "block", false, summary);
      return { ok: false, summary };
    }
    const summary = `${tool}: ${items.length} item(s) in ${where}${path ? ` at ${path}` : " root"}:\n${scanned.text}`
      + (scanned.note ? `\n(${scanned.note})` : "")
      + `\nReceipt: ${tool} read via Microsoft Graph, Shield ${scanned.verdict}.`;
    this.receipt(tool, path || "/", scanned.verdict, true, `${items.length} items listed`);
    return { ok: true, summary };
  }

  private async read(jobId: string, tool: string,
    args: Record<string, unknown>): Promise<MicrosoftOutcome> {
    const target = String(args.path ?? args.id ?? "");
    if (!target) {
      const summary = `${tool} refused: name a path or item id (list first with ${tool === "sharepoint_read" ? "sharepoint_list" : "onedrive_list"}). Nothing was read.`;
      this.receipt(tool, "-", "refused", false, summary);
      return { ok: false, refused: true, summary };
    }
    const found = tool === "sharepoint_read"
      ? await this.transport.readSite(String(args.siteId ?? ""), target)
      : await this.transport.readDrive(target);
    if (!found) {
      const summary = `${tool}: no file found at ${target}. Nothing was read.`;
      this.receipt(tool, target, "not-found", false, summary);
      return { ok: false, summary };
    }
    const meta = `${found.item.name} (${found.item.kind}`
      + `${found.item.size !== undefined ? `, ${found.item.size} bytes` : ""}`
      + `${found.item.modified ? `, modified ${found.item.modified}` : ""})`;
    if (found.text === undefined) {
      const summary = `${tool}: ${meta}. ${found.note ?? driveContentNote(found.item.name) ?? ""} Receipt: metadata read via Microsoft Graph.`;
      this.receipt(tool, target, "allow", true, "metadata only");
      return { ok: true, summary };
    }
    const scanned = await this.scanInbound(jobId, found.text.slice(0, MAX_TEXT_CHARS));
    if (!scanned) {
      const summary = `${tool}: the content of ${found.item.name} was withheld by the Agent-Shield gate — it was not shown.`;
      this.receipt(tool, target, "block", false, summary);
      return { ok: false, summary };
    }
    const summary = `${tool}: ${meta}\n---\n${scanned.text}\n---`
      + (scanned.note ? `\n(${scanned.note})` : "")
      + `\nReceipt: ${tool} read via Microsoft Graph, Shield ${scanned.verdict}.`;
    this.receipt(tool, target, scanned.verdict, true, `${found.item.name} read`);
    return { ok: true, summary };
  }

  private async upload(args: Record<string, unknown>): Promise<MicrosoftOutcome> {
    const path = String(args.path ?? "");
    const content = String(args.content ?? "");
    if (!path || !content) {
      const summary = "onedrive_upload refused: name a destination path and text content. Nothing was uploaded.";
      this.receipt("onedrive_upload", path || "-", "refused", false, summary);
      return { ok: false, refused: true, summary };
    }
    const guard = this.guardOutbound(`${path}\n${content}`);
    if (guard) {
      const summary = `onedrive_upload ${guard.replace("nothing was sent", "nothing was uploaded")}`;
      this.receipt("onedrive_upload", path, "secret-guard", false, summary);
      return { ok: false, refused: true, summary };
    }
    const item = await this.transport.uploadDrive(path, content);
    const summary = `onedrive_upload: uploaded ${item.name} (${item.size ?? content.length} bytes) to ${path} and verified by Graph's reply (id=${item.id}). Receipt: upload via Microsoft Graph, secret-guard passed.`;
    this.receipt("onedrive_upload", path, "allow", true, summary);
    return { ok: true, summary };
  }

  private async listSites(jobId: string,
    args: Record<string, unknown>): Promise<MicrosoftOutcome> {
    const query = String(args.query ?? "");
    const max = Math.min(50, Math.max(1, Number(args.maxResults ?? 25) || 25));
    const sites = await this.transport.listSites(query, max);
    const body = sites.length
      ? sites.map((s) => `- ${s.name} id=${s.id}${s.webUrl ? ` ${s.webUrl}` : ""}`).join("\n")
      : "(no sites matched — personal accounts usually have no SharePoint sites)";
    const scanned = await this.scanInbound(jobId, body);
    if (!scanned) {
      const summary = "sharepoint_list_sites: the listing was withheld by the Agent-Shield gate.";
      this.receipt("sharepoint_list_sites", query || "*", "block", false, summary);
      return { ok: false, summary };
    }
    const summary = `sharepoint_list_sites: ${sites.length} site(s):\n${scanned.text}`
      + `\nReceipt: sites listed via Microsoft Graph, Shield ${scanned.verdict}.`;
    this.receipt("sharepoint_list_sites", query || "*", scanned.verdict, true,
      `${sites.length} sites listed`);
    return { ok: true, summary };
  }

  private async searchMail(jobId: string,
    args: Record<string, unknown>): Promise<MicrosoftOutcome> {
    const query = String(args.query ?? "");
    const max = Math.min(25, Math.max(1, Number(args.maxResults ?? 10) || 10));
    const results = await this.transport.searchMail(query, max);
    const lines: string[] = [];
    let withheld = 0;
    for (const m of results) {
      const scanned = await this.scanInbound(jobId,
        `${m.subject}\n${m.snippet}`);
      if (!scanned) { withheld++; continue; }
      lines.push(`- ${m.date} from ${m.from} subject ${JSON.stringify(m.subject)} — ${m.snippet.slice(0, 160)} (id=${m.id})`);
    }
    const summary = `outlook_search ${JSON.stringify(query)}: ${results.length} message(s)`
      + (withheld ? `; ${withheld} withheld by the Agent-Shield gate (content not shown)` : "")
      + (lines.length ? `\n${lines.join("\n")}` : "")
      + `\nReceipt: outlook_search read via Microsoft Graph, Shield-scanned.`;
    this.receipt("outlook_search", query || "(all)", withheld ? "flag" : "allow",
      true, `${results.length} messages, ${withheld} withheld`);
    return { ok: true, summary };
  }

  private signature(): GmailSignatureConfig | undefined {
    const s = this.opts.signature;
    return typeof s === "function" ? s() : s;
  }

  private async send(args: Record<string, unknown>): Promise<MicrosoftOutcome> {
    const to = microsoftRecipients(args);
    const subject = String(args.subject ?? "");
    let body = String(args.body ?? "");
    if (!to.length || !subject || !body) {
      const summary = "outlook_send refused: name exact recipients, a subject, and a body. Nothing was sent.";
      this.receipt("outlook_send", to.join(",") || "-", "refused", false, summary);
      return { ok: false, refused: true, summary };
    }
    if (to.length > 20) {
      const summary = `outlook_send refused: ${to.length} recipients is bulk mail (over 20) — GUS never sends bulk. Nothing was sent.`;
      this.receipt("outlook_send", `${to.length} recipients`, "bulk-refused", false, summary);
      return { ok: false, refused: true, summary };
    }
    const sig = this.signature();
    if (sig) body = withGmailSignature(body, sig, to.length);
    const guard = this.guardOutbound(`${to.join(",")}\n${subject}\n${body}`);
    if (guard) {
      const summary = `outlook_send ${guard}`;
      this.receipt("outlook_send", to.join(","), "secret-guard", false, summary);
      return { ok: false, refused: true, summary };
    }
    const r = await this.transport.sendMail({ to, subject, body });
    const summary = `outlook_send: sent to ${to.join(", ")} subject ${JSON.stringify(subject)}`
      + (sig?.enabled ? " with the sent-by-GUS signature" : "")
      + (r.verifiedInSent
        ? " — verified in Outlook Sent Items. Receipt: directed send via Microsoft Graph, secret-guard passed."
        : " — Graph accepted it but Sent Items verification did not confirm yet; treat as sent-unverified. Receipt: directed send via Microsoft Graph.");
    this.receipt("outlook_send", to.join(","), "allow", true, summary);
    return { ok: true, summary };
  }
}

/** Settings health probe, mirroring gmailCredentialHealth. */
export async function microsoftCredentialHealth(
  vault: VaultBroker,
  http?: MicrosoftHttpFetch,
): Promise<{ healthy: boolean; detail: string; account?: string }> {
  if (!vault.has(MICROSOFT_OAUTH_SECRET)) {
    return { healthy: false, detail: "No Microsoft account is connected yet." };
  }
  try {
    const me = await new HttpMicrosoftTransport(vault, http).verifyCredential();
    return { healthy: true, account: me.account,
      detail: `Microsoft accepted the credential (connected as ${me.account}).` };
  } catch (e) {
    return { healthy: false,
      detail: screenText(e instanceof Error ? e.message : String(e)).redacted };
  }
}
