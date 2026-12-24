/**
 * Gmail browser connect (v0.100.4, Glenn): Muse-style
 * "Add an account" — pop the system browser to Google's
 * account chooser, pick the account, done. OAuth 2.0
 * authorization-code + PKCE with a loopback redirect
 * (127.0.0.1, ephemeral port) — Google's installed-app
 * flow. The one-time StarTek OAuth client (id/secret)
 * lives in the vault; per account there is nothing to
 * paste. Secrets never echoed or logged: the auth URL
 * carries only client_id/state/challenge, the callback
 * page carries no values, errors name no secrets.
 */
import { createHash, randomBytes } from "node:crypto";
import { createServer, type Server } from "node:http";

export const GMAIL_OAUTH_CLIENT_SECRET = "gmail-oauth-client";
export const GMAIL_OAUTH_SCOPES =
  "openid email https://www.googleapis.com/auth/gmail.modify";

const b64url = (buf: Buffer) =>
  buf.toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

export function pkcePair(verifier = b64url(randomBytes(32))): {
  verifier: string; challenge: string;
} {
  return {
    verifier,
    challenge: b64url(createHash("sha256").update(verifier).digest()),
  };
}

export function oauthState(): string {
  return b64url(randomBytes(24));
}

export function gmailAuthUrl(input: {
  clientId: string; redirectUri: string; state: string; challenge: string;
}): string {
  const q = new URLSearchParams({
    client_id: input.clientId,
    redirect_uri: input.redirectUri,
    response_type: "code",
    scope: GMAIL_OAUTH_SCOPES,
    state: input.state,
    code_challenge: input.challenge,
    code_challenge_method: "S256",
    access_type: "offline",
    // select_account = the chooser Glenn asked for;
    // consent forces a refresh token on every connect.
    prompt: "select_account consent",
  });
  return `https://accounts.google.com/o/oauth2/v2/auth?${q}`;
}

export type CallbackParse =
  | { ok: true; code: string }
  | { ok: false; detail: string };

/** Parse the loopback callback. State must match exactly
 *  (CSRF); Google's error param is surfaced plainly. */
export function parseOAuthCallback(
  url: string, expectedState: string,
): CallbackParse {
  let u: URL;
  try { u = new URL(url, "http://127.0.0.1"); }
  catch { return { ok: false, detail: "Google sent back a callback GUS could not read. Nothing was connected." }; }
  if (u.pathname !== "/callback") {
    return { ok: false, detail: "Unexpected callback path. Nothing was connected." };
  }
  const err = u.searchParams.get("error");
  if (err) {
    return { ok: false, detail: err === "access_denied"
      ? "You declined on Google's page — nothing was connected. Tap Add an account to try again."
      : `Google refused the sign-in (${err}). Nothing was connected.` };
  }
  if (u.searchParams.get("state") !== expectedState) {
    return { ok: false, detail: "The sign-in reply did not match the request GUS sent (state mismatch) — refused. Nothing was connected." };
  }
  const code = u.searchParams.get("code");
  if (!code) return { ok: false, detail: "Google sent no authorization code. Nothing was connected." };
  return { ok: true, code };
}

/** Guard the one-time paste (Glenn field test v0.100.4):
 *  Google's console masks the secret with asterisks —
 *  selecting that masked text copies the asterisks, not
 *  the secret, and the connect then dies at token
 *  exchange with invalid_client. Catch it before save.
 *  Returns a plain-English refusal, or null if plausible. */
export function validateOAuthClientSecret(secret: string): string | null {
  const s = secret.trim();
  if (/[*•·]/.test(s)) {
    return "That secret contains asterisks — the masked text from Google's console was copied, not the secret itself. In Google Cloud Console → Credentials → your OAuth client, click the copy icon beside the client secret (do not select the asterisks), then paste again. Nothing was stored.";
  }
  if (s.length < 16) {
    return "That client secret looks too short to be Google's (theirs run about 35 characters, usually starting GOCSPX-). Re-copy it with the copy icon beside the secret in Google Cloud Console → Credentials. Nothing was stored.";
  }
  if (/\s/.test(s)) {
    return "That client secret contains spaces — part of the page may have been copied with it. Re-copy it with the copy icon beside the secret in Google Cloud Console → Credentials. Nothing was stored.";
  }
  return null;
}

/** Plain-English token-exchange failures. invalid_client
 *  is the asterisk-secret case; name the exact fix. */
export function describeTokenExchangeError(
  status: number, error?: string, description?: string,
): string {
  if (error === "invalid_client") {
    return "Google rejected the one-time OAuth client (invalid_client) — the client secret on file is wrong. Most likely the masked asterisks were copied instead of the secret. Fix: Google Cloud Console → Credentials → your OAuth client → click the copy icon beside the client secret, then paste it again under Advanced below and Save. Nothing was connected.";
  }
  if (error === "invalid_grant") {
    return "Google rejected the sign-in code (invalid_grant) — it may have expired or already been used. Tap Add an account and approve again promptly. Nothing was connected.";
  }
  if (error === "redirect_uri_mismatch") {
    return "Google rejected the redirect address (redirect_uri_mismatch). The OAuth client must be type \"Desktop app\" — a Web client will not accept GUS's local callback. Create a Desktop-app client in Google Cloud Console → Credentials and paste it under Advanced. Nothing was connected.";
  }
  const suffix = error ? `: ${error}${description ? ` — ${description}` : ""}` : "";
  return `Google token exchange failed (${status}${suffix}). Nothing was connected — tap Add an account to try again.`;
}

export interface GmailOAuthExchange {
  refreshToken: string;
  email: string;
}

type FetchLike = (url: string, init?: {
  method?: string; headers?: Record<string, string>; body?: string;
}) => Promise<{ ok: boolean; status: number; json(): Promise<any> }>;

/** Exchange the code (PKCE verifier + client secret stay
 *  server-side) and read the account email for the label. */
export async function exchangeGmailCode(input: {
  code: string; verifier: string; redirectUri: string;
  clientId: string; clientSecret: string;
  fetchImpl?: FetchLike;
}): Promise<GmailOAuthExchange> {
  const fetchImpl = input.fetchImpl ?? (globalThis.fetch as unknown as FetchLike);
  const res = await fetchImpl("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      code: input.code,
      client_id: input.clientId,
      client_secret: input.clientSecret,
      redirect_uri: input.redirectUri,
      grant_type: "authorization_code",
      code_verifier: input.verifier,
    }).toString(),
  });
  const body = await res.json().catch(() => ({}));
  if (!res.ok || !body?.access_token) {
    throw new Error(describeTokenExchangeError(
      res.status, body?.error, body?.error_description));
  }
  if (!body.refresh_token) {
    throw new Error("Google returned no refresh token, so GUS could not stay connected. Nothing was stored — remove GUS at myaccount.google.com/permissions, then connect again.");
  }
  const info = await fetchImpl("https://openidconnect.googleapis.com/v1/userinfo", {
    headers: { authorization: `Bearer ${body.access_token}` },
  });
  const profile = await info.json().catch(() => ({}));
  const email = String(profile?.email ?? "").trim().toLowerCase();
  if (!info.ok || !email) {
    throw new Error("Connected to Google but could not read which account it was. Nothing was stored.");
  }
  return { refreshToken: String(body.refresh_token), email };
}

const CALLBACK_PAGE = (title: string, line: string) =>
  `<!doctype html><meta charset="utf-8"><title>${title}</title>` +
  `<body style="font-family:-apple-system,sans-serif;padding:3rem;text-align:center">` +
  `<h2>${title}</h2><p>${line}</p></body>`;

/** One pending browser-connect flow. The listener binds
 *  127.0.0.1 only, serves exactly one callback, then
 *  closes; a timeout closes it unused. */
export class GmailOAuthFlow {
  readonly id = b64url(randomBytes(12));
  state: "pending" | "done" | "error" = "pending";
  detail = "Waiting for you to pick an account in the browser…";
  email?: string;
  private server: Server | null = null;
  private timer: ReturnType<typeof setTimeout> | null = null;

  constructor(private opts: {
    clientId: string;
    clientSecret: string;
    fetchImpl?: FetchLike;
    timeoutMs?: number;
    onConnected: (x: GmailOAuthExchange) => Promise<string>;
    /** Receipt hook: every failure, plain detail, no secrets. */
    onError?: (detail: string) => void;
  }) {}

  private fail(detail: string): void {
    this.state = "error";
    this.detail = detail;
    try { this.opts.onError?.(detail); } catch { /* receipt never blocks */ }
  }

  async start(): Promise<string> {
    const { verifier, challenge } = pkcePair();
    const state = oauthState();
    const server = createServer((req, res) => {
      void this.handle(req.url ?? "/", verifier, state, res);
    });
    this.server = server;
    await new Promise<void>((resolve, reject) => {
      server.once("error", reject);
      server.listen(0, "127.0.0.1", resolve);
    });
    const addr = server.address();
    const port = typeof addr === "object" && addr ? addr.port : 0;
    this.redirectUri = `http://127.0.0.1:${port}/callback`;
    this.timer = setTimeout(() => {
      if (this.state === "pending") {
        this.fail("Timed out waiting for the browser sign-in. Nothing was connected — tap Add an account to try again.");
      }
      this.close();
    }, this.opts.timeoutMs ?? 5 * 60_000);
    this.timer.unref?.();
    return gmailAuthUrl({
      clientId: this.opts.clientId, redirectUri: this.redirectUri,
      state, challenge,
    });
  }

  private redirectUri = "";

  private async handle(
    url: string, verifier: string, state: string,
    res: { writeHead(c: number, h: Record<string, string>): void; end(b: string): void },
  ): Promise<void> {
    if (this.state !== "pending") {
      res.writeHead(410, { "content-type": "text/html" });
      res.end(CALLBACK_PAGE("Already finished", "Return to GUS."));
      return;
    }
    const parsed = parseOAuthCallback(url, state);
    if (!parsed.ok) {
      this.fail(parsed.detail); this.close();
      res.writeHead(400, { "content-type": "text/html" });
      res.end(CALLBACK_PAGE("Not connected", "Return to GUS — it says what happened."));
      return;
    }
    try {
      const exchanged = await exchangeGmailCode({
        code: parsed.code, verifier, redirectUri: this.redirectUri,
        clientId: this.opts.clientId, clientSecret: this.opts.clientSecret,
        fetchImpl: this.opts.fetchImpl,
      });
      this.detail = await this.opts.onConnected(exchanged);
      this.email = exchanged.email;
      this.state = "done";
      res.writeHead(200, { "content-type": "text/html" });
      res.end(CALLBACK_PAGE("Connected", "That Gmail account is connected. You can close this tab and return to GUS."));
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
