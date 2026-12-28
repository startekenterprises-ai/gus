/**
 * Microsoft browser connect (v0.100.26, Glenn): the Gmail
 * browser-connect shape (gmail-oauth.ts) for the Microsoft
 * identity platform — OAuth 2.0 authorization-code + PKCE,
 * public client (no client secret: PKCE is the proof), tenant
 * "common" so a personal Hotmail/Outlook account and a work or
 * school Microsoft 365 account both work through one door.
 *
 * Unlike Google's Desktop client, an Entra app registration
 * needs the EXACT redirect URI registered up front, so the
 * loopback listener binds a FIXED port: register
 * http://localhost:53682/callback as a Mobile/desktop redirect
 * URI. The client ID is operator-configured in Settings
 * (Glenn registers the Entra app in a sitting); GUS ships with
 * NO client ID and says so plainly until one is pasted.
 *
 * Secrets never echoed or logged: the auth URL carries only
 * client_id/state/challenge, the callback page carries no
 * values, errors name no secrets. The refresh token goes
 * straight to the vault in main.ts.
 */
import { createHash, randomBytes } from "node:crypto";
import { createServer, type Server } from "node:http";

/** Vault entry holding {client_id, refresh_token, account}. */
export const MICROSOFT_OAUTH_SECRET = "microsoft-oauth";
export const MICROSOFT_TENANT = "common";
export const MICROSOFT_REDIRECT_PORT = 53682;
export const MICROSOFT_REDIRECT_URI =
  `http://localhost:${MICROSOFT_REDIRECT_PORT}/callback`;
export const MICROSOFT_SCOPES = [
  "openid", "profile", "offline_access", "User.Read",
  "Files.ReadWrite.All", "Sites.ReadWrite.All",
  "Mail.ReadWrite", "Mail.Send",
].join(" ");
/** Plain-English scope words for Settings (few choices up front). */
export const MICROSOFT_SCOPE_WORDS = [
  "See who you are (name and email).",
  "Read and write your OneDrive files.",
  "Read and write SharePoint sites you can reach.",
  "Read your Outlook mail and send mail as you (directed sends, receipted).",
  "Stay connected without asking every time (refresh token in the vault).",
] as const;
export const MICROSOFT_NOT_CONFIGURED =
  "Microsoft is not configured yet — paste the Entra app client ID in " +
  "Mac Settings > Connectors > Microsoft first (one-time setup, steps " +
  "are there). Nothing was sent or read.";

const b64url = (buf: Buffer) =>
  buf.toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

export function microsoftPkcePair(verifier = b64url(randomBytes(32))): {
  verifier: string; challenge: string;
} {
  return {
    verifier,
    challenge: b64url(createHash("sha256").update(verifier).digest()),
  };
}

export function microsoftAuthUrl(input: {
  clientId: string; state: string; challenge: string;
  redirectUri?: string;
}): string {
  const q = new URLSearchParams({
    client_id: input.clientId,
    response_type: "code",
    redirect_uri: input.redirectUri ?? MICROSOFT_REDIRECT_URI,
    response_mode: "query",
    scope: MICROSOFT_SCOPES,
    state: input.state,
    code_challenge: input.challenge,
    code_challenge_method: "S256",
    prompt: "select_account",
  });
  return `https://login.microsoftonline.com/${MICROSOFT_TENANT}/oauth2/v2.0/authorize?${q}`;
}

export type MicrosoftCallbackParse =
  | { ok: true; code: string }
  | { ok: false; detail: string };

/** Parse the loopback callback. State must match exactly (CSRF);
 *  Microsoft's error params are surfaced plainly, no secrets. */
export function parseMicrosoftCallback(
  url: string, expectedState: string,
): MicrosoftCallbackParse {
  let u: URL;
  try { u = new URL(url, "http://localhost"); }
  catch { return { ok: false, detail: "Microsoft sent back a callback GUS could not read. Nothing was connected." }; }
  if (u.pathname !== "/callback") {
    return { ok: false, detail: "Unexpected callback path. Nothing was connected." };
  }
  const err = u.searchParams.get("error");
  if (err) {
    return { ok: false, detail: err === "access_denied"
      ? "You declined on Microsoft's page — nothing was connected. Tap Connect to try again."
      : `Microsoft refused the sign-in (${err}). Nothing was connected.` };
  }
  if (u.searchParams.get("state") !== expectedState) {
    return { ok: false, detail: "The sign-in reply did not match the request GUS sent (state mismatch) — refused. Nothing was connected." };
  }
  const code = u.searchParams.get("code");
  if (!code) return { ok: false, detail: "Microsoft sent no authorization code. Nothing was connected." };
  return { ok: true, code };
}

/** Plain-English token-exchange failures; name the exact fix. */
export function describeMicrosoftTokenError(
  status: number, error?: string, description?: string,
): string {
  const d = description ?? "";
  if (/AADSTS700016|not found in the directory/i.test(d)) {
    return "Microsoft does not know that client ID (AADSTS700016) — check the Application (client) ID copied from the Entra app registration, and that supported account types include personal Microsoft accounts. Nothing was connected.";
  }
  if (/AADSTS50011|redirect/i.test(d)) {
    return `Microsoft rejected the redirect address (AADSTS50011). In the Entra app registration → Authentication → Mobile and desktop applications, add exactly ${MICROSOFT_REDIRECT_URI}. Nothing was connected.`;
  }
  if (error === "invalid_grant") {
    return "Microsoft rejected the sign-in code (invalid_grant) — it may have expired or already been used. Tap Connect and approve again promptly. Nothing was connected.";
  }
  if (error === "invalid_client") {
    return "Microsoft rejected the client (invalid_client). GUS is a public client — the app registration must allow public client flows (Authentication → Advanced settings → Allow public client flows: Yes), with no client secret. Nothing was connected.";
  }
  const suffix = error ? `: ${error}` : "";
  return `Microsoft token exchange failed (${status}${suffix}). Nothing was connected — tap Connect to try again.`;
}

/** A client ID is a GUID; catch pasted secrets/labels early. */
export function validateMicrosoftClientId(clientId: string): string | null {
  const s = clientId.trim();
  if (!s) return "Paste the Application (client) ID from the Entra app registration first. Nothing was stored.";
  if (/[*•·]/.test(s) || /\s/.test(s)) {
    return "That client ID contains spaces or masking characters — copy the Application (client) ID (a GUID like 00000000-0000-0000-0000-000000000000) from the app registration Overview page. Nothing was stored.";
  }
  if (!/^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/.test(s)) {
    return "That does not look like a Microsoft client ID (theirs are GUIDs: 8-4-4-4-12 hex digits). Copy the Application (client) ID from the Entra app registration Overview page — not a client secret value. Nothing was stored.";
  }
  return null;
}

export interface MicrosoftOAuthExchange {
  refreshToken: string;
  account: string;
}

type FetchLike = (url: string, init?: {
  method?: string; headers?: Record<string, string>; body?: string;
}) => Promise<{ ok: boolean; status: number; json(): Promise<any> }>;

/** Exchange the code (PKCE verifier stays server-side; public
 *  client, no secret) and read the account label via Graph /me. */
export async function exchangeMicrosoftCode(input: {
  code: string; verifier: string; clientId: string;
  redirectUri?: string; fetchImpl?: FetchLike;
}): Promise<MicrosoftOAuthExchange> {
  const fetchImpl = input.fetchImpl ?? (globalThis.fetch as unknown as FetchLike);
  const res = await fetchImpl(
    `https://login.microsoftonline.com/${MICROSOFT_TENANT}/oauth2/v2.0/token`, {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        client_id: input.clientId,
        grant_type: "authorization_code",
        code: input.code,
        redirect_uri: input.redirectUri ?? MICROSOFT_REDIRECT_URI,
        code_verifier: input.verifier,
        scope: MICROSOFT_SCOPES,
      }).toString(),
    });
  const body = await res.json().catch(() => ({}));
  if (!res.ok || !body?.access_token) {
    throw new Error(describeMicrosoftTokenError(
      res.status, body?.error, body?.error_description));
  }
  if (!body.refresh_token) {
    throw new Error("Microsoft returned no refresh token, so GUS could not stay connected (offline_access must be granted). Nothing was stored — tap Connect and approve all requested permissions.");
  }
  const me = await fetchImpl("https://graph.microsoft.com/v1.0/me", {
    headers: { authorization: `Bearer ${body.access_token}` },
  });
  const profile = await me.json().catch(() => ({}));
  const account = String(
    profile?.userPrincipalName ?? profile?.mail ?? profile?.displayName ?? "",
  ).trim();
  if (!me.ok || !account) {
    throw new Error("Connected to Microsoft but could not read which account it was. Nothing was stored.");
  }
  return { refreshToken: String(body.refresh_token), account };
}

const CALLBACK_PAGE = (title: string, line: string) =>
  `<!doctype html><meta charset="utf-8"><title>${title}</title>` +
  `<body style="font-family:-apple-system,sans-serif;padding:3rem;text-align:center">` +
  `<h2>${title}</h2><p>${line}</p></body>`;

/** One pending browser-connect flow. Binds localhost only on the
 *  FIXED registered port, serves exactly one callback, closes. */
export class MicrosoftOAuthFlow {
  readonly id = b64url(randomBytes(12));
  state: "pending" | "done" | "error" = "pending";
  detail = "Waiting for you to pick an account in the browser…";
  account?: string;
  private server: Server | null = null;
  private timer: ReturnType<typeof setTimeout> | null = null;

  constructor(private opts: {
    clientId: string;
    fetchImpl?: FetchLike;
    timeoutMs?: number;
    port?: number;
    onConnected: (x: MicrosoftOAuthExchange) => Promise<string>;
    onError?: (detail: string) => void;
  }) {}

  private fail(detail: string): void {
    this.state = "error";
    this.detail = detail;
    try { this.opts.onError?.(detail); } catch { /* receipt never blocks */ }
  }

  async start(): Promise<string> {
    const { verifier, challenge } = microsoftPkcePair();
    const state = b64url(randomBytes(24));
    const server = createServer((req, res) => {
      void this.handle(req.url ?? "/", verifier, state, res);
    });
    this.server = server;
    const port = this.opts.port ?? MICROSOFT_REDIRECT_PORT;
    try {
      await new Promise<void>((resolve, reject) => {
        server.once("error", reject);
        server.listen(port, "localhost", resolve);
      });
    } catch {
      this.fail(`Could not listen on ${MICROSOFT_REDIRECT_URI} — that local port is busy. Close whatever is using it and tap Connect again. Nothing was connected.`);
      throw new Error(this.detail);
    }
    this.timer = setTimeout(() => {
      if (this.state === "pending") {
        this.fail("Timed out waiting for the browser sign-in. Nothing was connected — tap Connect to try again.");
      }
      this.close();
    }, this.opts.timeoutMs ?? 5 * 60_000);
    this.timer.unref?.();
    return microsoftAuthUrl({
      clientId: this.opts.clientId, state, challenge,
      redirectUri: `http://localhost:${port}/callback`,
    });
  }

  private async handle(
    url: string, verifier: string, state: string,
    res: { writeHead(c: number, h: Record<string, string>): void; end(b: string): void },
  ): Promise<void> {
    if (this.state !== "pending") {
      res.writeHead(410, { "content-type": "text/html" });
      res.end(CALLBACK_PAGE("Already finished", "Return to GUS."));
      return;
    }
    const parsed = parseMicrosoftCallback(url, state);
    if (!parsed.ok) {
      this.fail(parsed.detail); this.close();
      res.writeHead(400, { "content-type": "text/html" });
      res.end(CALLBACK_PAGE("Not connected", "Return to GUS — it says what happened."));
      return;
    }
    try {
      const exchanged = await exchangeMicrosoftCode({
        code: parsed.code, verifier, clientId: this.opts.clientId,
        fetchImpl: this.opts.fetchImpl,
      });
      this.detail = await this.opts.onConnected(exchanged);
      this.account = exchanged.account;
      this.state = "done";
      res.writeHead(200, { "content-type": "text/html" });
      res.end(CALLBACK_PAGE("Connected", "That Microsoft account is connected. You can close this tab and return to GUS."));
    } catch (e) {
      this.fail(e instanceof Error ? e.message : String(e));
      res.writeHead(502, { "content-type": "text/html" });
      res.end(CALLBACK_PAGE("Not connected", "Return to GUS — it says what happened."));
    } finally {
      this.close();
    }
  }

  private close(): void {
    if (this.timer) clearTimeout(this.timer);
    this.timer = null;
    this.server?.close();
    this.server = null;
  }
}
