/**
 * Crew Pair redeem (v0.100.46) — operator-pasted one-paste
 * invite -> scoped Portal key in the vault -> hello receipt.
 *
 * CONTRACT (Portal owner, received 2026-12-31):
 *   POST /api/pair/redeem  (named User-Agent, no auth)
 *     { code, agent_card: { name: "GUS", provider,
 *       capabilities: [], tools: [] } }
 *     200 { ok, invite_id, actor, role, scopes,
 *       granular_scopes, allowlist, budget, key, expires_at,
 *       tenant, hello_dispatch_id, shield,
 *       receipt: { entry_hash }, next[] }
 *     Errors: 400 code_required, 404 invalid_code,
 *       409 code_already_used, 410 code_expired,
 *       422 shield quarantined,
 *       409 agent_already_has_active_key_owner_must_revoke_first
 *     The code SURVIVES the active-key 409 and a Shield block
 *     (checks run before the burn), so the operator can fix
 *     the blocker and paste the same code again inside its
 *     15 minutes. Every other refusal burns or voids it.
 *   Then, Bearer + named User-Agent:
 *     GET  /api/connect/test
 *     POST /api/pair/hello     { doing, capabilities: [] }
 *     GET  /api/dispatch
 *     POST /api/ack_dispatch   { dispatch_id }
 *     POST /api/reply_dispatch { dispatch_id, text }
 *     POST /api/done_dispatch  { dispatch_id }
 *   Key lifetime is mint-side: the operator sets key days
 *   (365) in the Portal GUI; redeem requests no expiry.
 *
 * Discipline: the invite code and minted key are never
 * logged, receipted, echoed in summaries, or written to the
 * metadata file. Metadata (crew-pair.json) carries dates,
 * actor, role and scopes only — the Keys & connections
 * health view reads it. Refresh reminder starts 30 days
 * before expiry (a yearly FYI otherwise), never a
 * babysitting deadline: nothing breaks if it slips, the
 * key simply runs to its expiry date.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { BOARD_API_BASE, BOARD_USER_AGENT, BOARD_VAULT_NAME, BoardClient } from "./board.js";

export interface CrewPairContract {
  redeemPath: string;
  connectTestPath: string;
  helloPath: string;
  dispatchPath: string;
  ackPath: string;
  replyPath: string;
  donePath: string;
}

/** THE Portal contract, exactly as received 2026-12-31. */
export const CREW_PAIR_CONTRACT: CrewPairContract = {
  redeemPath: "/pair/redeem",
  connectTestPath: "/connect/test",
  helloPath: "/pair/hello",
  dispatchPath: "/dispatch",
  ackPath: "/ack_dispatch",
  replyPath: "/reply_dispatch",
  donePath: "/done_dispatch",
};

export const CREW_PAIR_METADATA_FILE = "crew-pair.json";
export const CREW_PAIR_REFRESH_AFTER_DAYS = 365;
/** Refresh FYI starts this many days before key expiry. */
export const CREW_PAIR_REFRESH_REMINDER_DAYS = 30;

export interface CrewPairMetadata {
  pairedAt: string;
  expiresAt: string | null;
  actor: string | null;
  role: string | null;
  scopes: string[];
  helloDispatchId: string | null;
}

export function loadCrewPairMetadata(stateDir: string): CrewPairMetadata | null {
  try {
    const raw = JSON.parse(readFileSync(`${stateDir}/${CREW_PAIR_METADATA_FILE}`, "utf8"));
    if (typeof raw?.pairedAt !== "string") return null;
    return {
      pairedAt: raw.pairedAt,
      expiresAt: typeof raw.expiresAt === "string" ? raw.expiresAt : null,
      actor: typeof raw.actor === "string" ? raw.actor : null,
      role: typeof raw.role === "string" ? raw.role : null,
      scopes: Array.isArray(raw.scopes) ? raw.scopes.map(String) : [],
      helloDispatchId: raw.helloDispatchId != null ? String(raw.helloDispatchId) : null,
    };
  } catch { return null; }
}

/**
 * Pull the invite code out of a one-paste message. Accepts a
 * bare code, or a labelled line (invite/code/pair: <code>).
 * A masked value (asterisks/dots) is the mask, not the code.
 * Returns null when nothing code-shaped is present — the
 * caller refuses in plain words and sends nothing.
 */
export function parseCrewPairPaste(paste: string): string | null {
  const text = String(paste ?? "").trim();
  if (!text || text.length > 8192) return null;
  if (/^[*•·.\s]+$/.test(text)) return null;
  const labelled = text.match(/(?:invite(?:\s*code)?|pair(?:ing)?(?:\s*code)?|code)\s*[:=]\s*([A-Za-z0-9][A-Za-z0-9._\-]{7,})/i);
  if (labelled) return labelled[1];
  if (/^\S{8,}$/.test(text)) return text;
  return null;
}

export interface MintedKey {
  key: string | null; expiresAt: string | null;
  actor: string | null; role: string | null;
  scopes: string[]; helloDispatchId: string | null;
}

/** Tolerant envelope unwrap for the minted key + metadata. */
export function extractMintedKey(out: any): MintedKey {
  const layers = [out, out?.result, out?.data, out?.result?.data].filter(
    (x) => x && typeof x === "object");
  let key: string | null = null;
  for (const layer of layers) {
    for (const field of ["key", "api_key", "apiKey", "token", "credential", "access_token"]) {
      if (typeof layer[field] === "string" && layer[field].trim().length >= 8) {
        key = layer[field].trim(); break;
      }
    }
    if (key) break;
  }
  const pick = (fields: string[]): any => {
    for (const layer of layers) for (const f of fields)
      if (layer[f] !== undefined && layer[f] !== null) return layer[f];
    return null;
  };
  const exp = pick(["expires_at", "expiresAt", "expiry", "valid_until"]);
  const asList = (v: any): string[] => Array.isArray(v) ? v.map(String)
    : typeof v === "string" ? v.split(/[,\s]+/).filter(Boolean) : [];
  const scopes = [...asList(pick(["scopes", "scope"])),
    ...asList(pick(["granular_scopes"]))];
  const hello = pick(["hello_dispatch_id", "helloDispatchId"]);
  return {
    key,
    expiresAt: typeof exp === "string" ? exp
      : typeof exp === "number" ? new Date(exp * (exp < 1e12 ? 1000 : 1)).toISOString() : null,
    actor: typeof pick(["actor", "agent", "name"]) === "string" ? pick(["actor", "agent", "name"]) : null,
    role: typeof pick(["role"]) === "string" ? pick(["role"]) : null,
    scopes: [...new Set(scopes)],
    helloDispatchId: hello != null ? String(hello) : null,
  };
}

export interface CrewPairRedeemDeps {
  stateDir: string;
  version: string;
  vaultAdd: (name: string, value: string) => void;
  contract?: CrewPairContract;
  fetchFn?: typeof fetch;
  now?: () => Date;
}

export interface CrewPairOutcome { ok: boolean; detail: string }

/** Server error text, with the code scrubbed out if echoed. */
function safeError(json: any, code: string): string {
  const raw = typeof json?.error === "string" ? json.error
    : typeof json?.code === "string" ? json.code : "";
  return raw.split(code).join("[code]").slice(0, 200);
}

export async function redeemCrewPair(
  paste: string, deps: CrewPairRedeemDeps,
): Promise<CrewPairOutcome> {
  const code = parseCrewPairPaste(paste);
  if (!code) return { ok: false, detail:
    "That paste doesn't contain an invite code I can read (a masked **** value is the mask, not the code — use the Portal's copy button). Nothing was sent." };
  const contract = deps.contract ?? CREW_PAIR_CONTRACT;
  const fetchFn = deps.fetchFn ?? fetch;

  let res: Response;
  try {
    res = await fetchFn(`${BOARD_API_BASE}${contract.redeemPath}`, {
      method: "POST", redirect: "error",
      headers: { "content-type": "application/json",
        "user-agent": BOARD_USER_AGENT, accept: "application/json" },
      body: JSON.stringify({
        code,
        agent_card: { name: "GUS", provider: "GUS", capabilities: [], tools: [] },
      }),
    });
  } catch {
    return { ok: false, detail: "Couldn't reach the Portal to redeem — check the connection and paste again while the code is still inside its 15 minutes. Nothing was stored." };
  }
  const text = await res.text();
  let json: any = null;
  try { json = JSON.parse(text); } catch { /* plain-text body */ }
  if (!res.ok) {
    const err = safeError(json, code);
    if (err.includes("agent_already_has_active_key"))
      return { ok: false, detail:
        "The Portal refused: GUS already has an active key, so the owner must revoke it first (Portal → Agents & Access). Your invite code was NOT burned — revoke the old key, then paste this same code again within its 15 minutes. Nothing was stored." };
    if (res.status === 422 || /shield|quarantin/i.test(err))
      return { ok: false, detail:
        "Agent-Shield quarantined the pairing, so the Portal refused it. Your invite code was NOT burned — check the Shield verdict in the Portal, then paste this same code again within its 15 minutes. Nothing was stored." };
    if (res.status === 410 || err.includes("code_expired"))
      return { ok: false, detail:
        "That invite code has expired (codes live 15 minutes). Mint a fresh invite in Portal → Agents & Access and paste it here promptly. Nothing was stored." };
    if (err.includes("code_already_used"))
      return { ok: false, detail:
        "That invite code was already used — codes are single-use. Mint a fresh invite and paste it here. Nothing was stored." };
    if (res.status === 404 || err.includes("invalid_code"))
      return { ok: false, detail:
        "The Portal doesn't recognize that invite code. Copy it again with the Portal's copy button, or mint a fresh invite. Nothing was stored." };
    if (res.status === 400 || err.includes("code_required"))
      return { ok: false, detail:
        "The Portal said no code arrived. Paste the full one-paste invite again. Nothing was stored." };
    return { ok: false, detail:
      `The Portal answered ${res.status}${err ? `: ${err}` : ""}. Nothing was stored; mint a fresh invite if the code's 15 minutes have passed.` };
  }
  const minted = extractMintedKey(json);
  if (!minted.key) return { ok: false, detail:
    "The Portal accepted the invite but its reply carried no key I could recognize, so nothing was stored. The code may be burned — mint a fresh invite and tell Nova the reply shape (field names only, never values)." };

  try {
    deps.vaultAdd(BOARD_VAULT_NAME, minted.key);
  } catch {
    return { ok: false, detail:
      "The Portal minted the key but the vault refused to store it, so pairing did not complete and the code is burned. Fix the vault, mint a fresh invite, and paste again." };
  }
  const meta: CrewPairMetadata = {
    pairedAt: (deps.now?.() ?? new Date()).toISOString(),
    expiresAt: minted.expiresAt, actor: minted.actor, role: minted.role,
    scopes: minted.scopes, helloDispatchId: minted.helloDispatchId,
  };
  try {
    writeFileSync(`${deps.stateDir}/${CREW_PAIR_METADATA_FILE}`,
      JSON.stringify(meta, null, 2) + "\n", { mode: 0o600 });
  } catch { /* metadata is health-view only; key is vaulted */ }

  // Post-pairing receipt chain, each step honest on its own:
  // connect test -> hello -> dispatch ack/reply/done for the
  // hello dispatch (or dispatch #1 when that is what's queued).
  const board = new BoardClient(
    () => ({ kind: "token" as const, token: minted.key! }),
    { fetchFn });
  const steps: string[] = [];
  try {
    await board.connectTest();
    steps.push("connect test passed");
  } catch { steps.push("connect test didn't answer yet"); }
  try {
    await board.pairHello(
      `GUS online (v${deps.version}) — connected to the board, board/dispatch tools paired.`);
    steps.push("hello posted");
  } catch { steps.push("hello post didn't answer yet"); }
  try {
    const items = await board.listDispatch();
    const byId = (id: string | null) => id == null ? undefined
      : items.find((i: any) => String(i?.id ?? i?.dispatch_id) === String(id));
    const target = byId(minted.helloDispatchId) ?? byId("1");
    if (!target) {
      steps.push(minted.helloDispatchId
        ? `hello dispatch ${minted.helloDispatchId} not in the dispatch list yet — the poller will pick it up`
        : "no hello dispatch queued yet — the poller will pick it up");
    } else {
      const id = target.id ?? target.dispatch_id;
      await board.dispatchAck(id);
      await board.dispatchReply(id,
        `GUS online (v${deps.version}) — board connection hello received. Actor ${minted.actor ?? "GUS"}, scopes ${minted.scopes.join(", ") || "as minted"}${minted.expiresAt ? `, key expires ${minted.expiresAt.slice(0, 10)}` : ""}.`);
      await board.dispatchDone(id);
      steps.push(`dispatch ${id} acked, replied and done`);
    }
  } catch {
    steps.push("dispatch pickup didn't complete — the poller will retry");
  }

  const receipt = `Actor ${minted.actor ?? "?"}${minted.role ? ` (${minted.role})` : ""}, scopes ${minted.scopes.join(", ") || "as minted"}${minted.expiresAt ? `, expires ${minted.expiresAt.slice(0, 10)}` : ", no expiry returned"}${minted.helloDispatchId ? `, hello dispatch ${minted.helloDispatchId}` : ""}.`;
  return { ok: true, detail:
    `Connected to the board — scoped Portal key saved to the vault (${BOARD_VAULT_NAME}), never shown back. ${receipt} Steps: ${steps.join("; ")}. Refresh FYI starts ${CREW_PAIR_REFRESH_REMINDER_DAYS} days before expiry — no babysitting.` };
}


/**
 * Connect GUS to board (v0.100.56, Glenn: paste ritual too
 * complicated). One tap with the Google spine JWT: Portal
 * v27 already accepts spine JWT for humans; this asks the
 * Portal to mint GUS's scoped agent key for the signed-in
 * owner. Endpoint proposed to Portal owner 2027-01-02:
 * POST /pair/connect-google Bearer <spine JWT>
 * {agent_card, role:"specialist", scopes:[...], key_days:365}
 * -> same minted-key envelope as redeem. Until Portal ships
 * it, refusal is honest and Advanced paste remains fallback.
 * JWT/key never logged or echoed.
 */
export const CONNECT_GOOGLE_PATH = "/pair/connect-google";
export const CONNECT_GOOGLE_SCOPES = ["board:read","board:write","dispatch:own","presence:write","loops:read","docs:read"];
export async function connectBoardWithGoogle(jwt: string, deps: CrewPairRedeemDeps): Promise<CrewPairOutcome> {
  const token = String(jwt ?? "").trim();
  if (!token || token.split(".").length !== 3) return { ok:false, detail:"Sign in with Google first (Link this Mac above), then tap Connect GUS to board. Nothing was sent." };
  const fetchFn = deps.fetchFn ?? fetch;
  let res: Response;
  try {
    res = await fetchFn(`${BOARD_API_BASE}${CONNECT_GOOGLE_PATH}`, {
      method:"POST", redirect:"error",
      headers:{ "content-type":"application/json", "user-agent":BOARD_USER_AGENT, accept:"application/json", authorization:`Bearer ${token}` },
      body: JSON.stringify({ agent_card:{name:"GUS",provider:"GUS",capabilities:[],tools:[]}, role:"specialist", scopes:CONNECT_GOOGLE_SCOPES, key_days:365 }),
    });
  } catch { return { ok:false, detail:"Couldn't reach the Portal. Your Google sign-in is fine; try Connect again, or use Advanced paste invite." }; }
  const text = await res.text(); let json:any=null; try{json=JSON.parse(text)}catch{}
  if (!res.ok) {
    if (res.status===404||res.status===501) return { ok:false, detail:"Your Google sign-in already opens the board for you. One-tap agent connect isn't live on the Portal yet (endpoint requested) — GUS's own board tools still need Advanced paste invite below, or wait for the Portal update. Nothing stored." };
    if (res.status===401||res.status===403) return { ok:false, detail:"Portal didn't accept the Google session for agent connect. Re-link this Mac with Google and tap Connect again. Nothing stored." };
    const err=safeError(json,token);
    if (err.includes("agent_already_has_active_key")) return { ok:false, detail:"GUS already has an active board key — revoke it in Portal Agents & Access, then tap Connect again. Nothing stored." };
    return { ok:false, detail:`Portal answered ${res.status}${err?`: ${err}`:""}. Nothing stored; Advanced paste invite remains available.` };
  }
  const minted=extractMintedKey(json);
  if(!minted.key) return {ok:false,detail:"Portal accepted Google connect but returned no key I recognize; nothing stored."};
  try{deps.vaultAdd(BOARD_VAULT_NAME,minted.key)}catch{return{ok:false,detail:"Key minted but vault refused it; connect did not complete."}}
  const meta:CrewPairMetadata={pairedAt:(deps.now?.()??new Date()).toISOString(),expiresAt:minted.expiresAt,actor:minted.actor,role:minted.role,scopes:minted.scopes,helloDispatchId:minted.helloDispatchId};
  try{writeFileSync(`${deps.stateDir}/${CREW_PAIR_METADATA_FILE}`,JSON.stringify(meta,null,2)+"\n",{mode:0o600})}catch{}
  const board=new BoardClient(()=>({kind:"token" as const,token:minted.key!}),{fetchFn});
  const steps:string[]=[];
  try{await board.connectTest();steps.push("connect test passed")}catch{steps.push("connect test didn't answer yet")}
  try{await board.pairHello(`GUS online (v${deps.version}) — connected to the board with Google sign-in.`);steps.push("hello posted")}catch{steps.push("hello post didn't answer yet")}
  return {ok:true,detail:`Connected to the board with your Google sign-in — scoped key in vault, never shown. Actor ${minted.actor??"GUS"}${minted.expiresAt?`, expires ${minted.expiresAt.slice(0,10)}`:", no expiry returned"}. Steps: ${steps.join("; ")}.`};
}

export interface KeyHealthEntry {
  name: string; present: boolean; detail: string;
  pairedAt: string | null; expiresAt: string | null;
  refreshDue: boolean;
}

/** Keys & connections health — presence/dates only, never values. */
export function keysHealth(opts: {
  stateDir: string; vaultHas: (name: string) => boolean; now?: Date;
}): KeyHealthEntry[] {
  const now = opts.now ?? new Date();
  const meta = loadCrewPairMetadata(opts.stateDir);
  const portalPresent = opts.vaultHas(BOARD_VAULT_NAME);
  const pairedAt = meta?.pairedAt ?? null;
  const ageDays = pairedAt
    ? Math.floor((now.getTime() - Date.parse(pairedAt)) / 86400000) : null;
  const expiresSoon = meta?.expiresAt
    ? Date.parse(meta.expiresAt) - now.getTime()
        < CREW_PAIR_REFRESH_REMINDER_DAYS * 86400000 : false;
  const refreshDue = portalPresent && (expiresSoon
    || (ageDays !== null && ageDays >= CREW_PAIR_REFRESH_AFTER_DAYS));
  return [
    {
      name: "Board connection key (board/dispatch tools)",
      present: portalPresent,
      detail: !portalPresent
        ? "Not connected yet — sign in with Google, then Settings → Devices & identity → Connect GUS to board (one tap). Advanced paste invite is the fallback."
        : (meta
          ? `Paired ${pairedAt!.slice(0, 10)}${meta.actor ? ` as ${meta.actor}` : ""}${meta.role ? ` (${meta.role})` : ""}${meta.scopes.length ? `, scopes ${meta.scopes.join(", ")}` : ""}${meta.expiresAt ? `, expires ${meta.expiresAt.slice(0, 10)}` : ", no expiry returned"}.`
          : "Key in vault (paired before health tracking, or pasted token) — no pairing date on file.")
          + (refreshDue
            ? ` Refresh FYI due: mint a fresh invite (key days 365) and use Connect GUS to board — reminder window is ${CREW_PAIR_REFRESH_REMINDER_DAYS} days before expiry, yearly otherwise.`
            : ""),
      pairedAt, expiresAt: meta?.expiresAt ?? null,
      refreshDue,
    },
  ];
}
