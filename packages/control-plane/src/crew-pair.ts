/**
 * Crew Pair redeem (v0.100.45) — operator-pasted one-paste
 * invite -> scoped Portal key in the vault -> hello receipt.
 *
 * CONTRACT STATUS: UNVERIFIED. The Portal GUI (Agents &
 * Access) and its behaviour are known (single-use 15-minute
 * code, Shield-scanned agent card, code burns, scoped key
 * returned once, hello dispatch queued, 409 while an old
 * governor key is active), but no redeem endpoint/payload
 * contract exists in this repo or workspace docs, and the
 * live Portal sits behind Cloudflare Access. Inventing an
 * endpoint would burn Glenn's 15-minute code on a guess, so
 * the contract lives in ONE place below with redeemPath
 * null: redeem refuses plainly, sends nothing, and the code
 * is never stored. Fill CREW_PAIR_CONTRACT from the Portal
 * owner's contract and the whole flow below lights up.
 *
 * Discipline: the invite code and minted key are never
 * logged, receipted, echoed in summaries, or written to the
 * metadata file. Metadata (crew-pair.json) carries dates,
 * actor and scopes only — the Keys & connections health
 * view reads it. Long-lived by default: when the contract
 * supports an expiry request we ask for the longest the
 * Portal allows, never silently shorter; a yearly refresh
 * reminder is a friendly FYI, not a babysitting deadline.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { BOARD_API_BASE, BOARD_USER_AGENT, BOARD_VAULT_NAME, BoardClient } from "./board.js";

export interface CrewPairContract {
  /** e.g. "/crew_pair/redeem" under BOARD_API_BASE; null = unverified. */
  redeemPath: string | null;
  /** Field name carrying the invite code in the request body. */
  codeField: string;
  /** Field name carrying the agent card, or null if none sent. */
  agentCardField: string | null;
  /** Expiry request field/value for longest-lived key, or null. */
  expiryField: string | null;
  expiryValue: string | number | null;
}

/** THE one place the Portal contract lands when verified. */
export const CREW_PAIR_CONTRACT: CrewPairContract = {
  redeemPath: null,
  codeField: "code",
  agentCardField: "agent_card",
  expiryField: null,
  expiryValue: null,
};

export const CREW_PAIR_METADATA_FILE = "crew-pair.json";
export const CREW_PAIR_REFRESH_AFTER_DAYS = 365;

export interface CrewPairMetadata {
  pairedAt: string;
  expiresAt: string | null;
  actor: string | null;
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

/** Tolerant envelope unwrap for the minted key + metadata. */
export function extractMintedKey(out: any): {
  key: string | null; expiresAt: string | null;
  actor: string | null; scopes: string[]; helloDispatchId: string | null;
} {
  const layers = [out, out?.result, out?.data, out?.result?.data].filter(
    (x) => x && typeof x === "object");
  let key: string | null = null;
  for (const layer of layers) {
    for (const field of ["api_key", "apiKey", "key", "token", "credential", "access_token"]) {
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
  const scopesRaw = pick(["scopes", "scope"]);
  return {
    key,
    expiresAt: typeof exp === "string" ? exp
      : typeof exp === "number" ? new Date(exp * (exp < 1e12 ? 1000 : 1)).toISOString() : null,
    actor: typeof pick(["actor", "agent", "name"]) === "string" ? pick(["actor", "agent", "name"]) : null,
    scopes: Array.isArray(scopesRaw) ? scopesRaw.map(String)
      : typeof scopesRaw === "string" ? scopesRaw.split(/[,\s]+/).filter(Boolean) : [],
    helloDispatchId: pick(["hello_dispatch_id", "helloDispatchId", "dispatch_id", "dispatchId"]) != null
      ? String(pick(["hello_dispatch_id", "helloDispatchId", "dispatch_id", "dispatchId"])) : null,
  };
}

export interface CrewPairRedeemDeps {
  stateDir: string;
  version: string;
  vaultAdd: (name: string, value: string) => void;
  contract?: CrewPairContract;
  fetchFn?: typeof fetch;
  /** Board client factory for the minted key (hello + me). */
  boardForKey?: (key: string) => BoardClient;
  now?: () => Date;
}

export interface CrewPairOutcome { ok: boolean; detail: string }

export async function redeemCrewPair(
  paste: string, deps: CrewPairRedeemDeps,
): Promise<CrewPairOutcome> {
  const code = parseCrewPairPaste(paste);
  if (!code) return { ok: false, detail:
    "That paste doesn't contain an invite code I can read (a masked **** value is the mask, not the code — use the Portal's copy button). Nothing was sent." };
  const contract = deps.contract ?? CREW_PAIR_CONTRACT;
  if (!contract.redeemPath) return { ok: false, detail:
    "Crew Pair redeem is built and ready, but the Portal redeem contract isn't verified yet, so I sent nothing and stored nothing — your code was not burned. Once the contract lands, mint a fresh invite (codes live 15 minutes) and paste it here within that window." };

  const body: Record<string, unknown> = { [contract.codeField]: code };
  if (contract.agentCardField) body[contract.agentCardField] = {
    name: "GUS", kind: "agent", version: deps.version,
    capabilities: ["board", "dispatch", "receipts"],
  };
  if (contract.expiryField && contract.expiryValue !== null)
    body[contract.expiryField] = contract.expiryValue;

  const fetchFn = deps.fetchFn ?? fetch;
  let res: Response;
  try {
    res = await fetchFn(`${BOARD_API_BASE}${contract.redeemPath}`, {
      method: "POST", redirect: "error",
      headers: { "content-type": "application/json",
        "user-agent": BOARD_USER_AGENT, accept: "application/json" },
      body: JSON.stringify(body),
    });
  } catch {
    return { ok: false, detail: "Couldn't reach the Portal to redeem — check the connection and paste again while the code is still inside its 15 minutes. Nothing was stored." };
  }
  const text = await res.text();
  let json: any = null;
  try { json = JSON.parse(text); } catch { /* plain-text body */ }
  if (!res.ok) {
    if (res.status === 409) return { ok: false, detail:
      "The Portal refused with 409 — an old governor key is still active for GUS. Revoke it in Portal → Agents & Access first, then mint a fresh invite and paste it here. Nothing was stored." };
    if (res.status === 401 || res.status === 403 || res.status === 410) return { ok: false, detail:
      `The Portal refused the invite (${res.status}) — it may have expired (15 minutes), already been used, or been revoked. Mint a fresh invite and paste it here promptly. Nothing was stored.` };
    return { ok: false, detail:
      `The Portal answered ${res.status}${json?.error ? `: ${String(json.error).slice(0, 200)}` : ""}. Nothing was stored; mint a fresh invite if the code's 15 minutes have passed.` };
  }
  const minted = extractMintedKey(json);
  if (!minted.key) return { ok: false, detail:
    "The Portal accepted the invite but its reply carried no key I could recognize, so nothing was stored. The code may be burned — mint a fresh invite and tell Nova the reply shape (field names only, never values)." };

  deps.vaultAdd(BOARD_VAULT_NAME, minted.key);
  const meta: CrewPairMetadata = {
    pairedAt: (deps.now?.() ?? new Date()).toISOString(),
    expiresAt: minted.expiresAt, actor: minted.actor,
    scopes: minted.scopes, helloDispatchId: minted.helloDispatchId,
  };
  try {
    writeFileSync(`${deps.stateDir}/${CREW_PAIR_METADATA_FILE}`,
      JSON.stringify(meta, null, 2) + "\n", { mode: 0o600 });
  } catch { /* metadata is health-view only; key is vaulted */ }

  // Receipt check: who the key is + hello dispatch pickup.
  const board = deps.boardForKey?.(minted.key)
    ?? new BoardClient(() => ({ kind: "token" as const, token: minted.key! }));
  let receipt = "";
  try {
    const me = await board.me();
    const r = me?.result ?? me;
    receipt = ` Board identity verified: actor=${r?.actor ?? minted.actor ?? "?"} scopes=${(r?.scopes ?? minted.scopes).join(",") || "?"}.`;
    const items = await board.listDispatch();
    const hello = items.find((i: any) =>
      String(i?.id ?? i?.dispatch_id) === String(minted.helloDispatchId)
      || /hello/i.test(String(i?.title ?? i?.text ?? i?.body ?? "")));
    if (hello) {
      const id = hello.id ?? hello.dispatch_id;
      await board.dispatchAck(id);
      await board.dispatchReply(id, `GUS online (v${deps.version}) — Crew Pair hello received.`);
      await board.dispatchDone(id);
      receipt += ` Hello dispatch ${id} acked, replied and done.`;
    } else {
      receipt += " No hello dispatch was queued yet; the poller will pick it up.";
    }
  } catch {
    receipt = " Key is in the vault, but the board identity check didn't answer yet — tap board_me / reopen the board to verify.";
  }
  return { ok: true, detail:
    `Crew Pair complete — scoped Portal key saved to the vault (${BOARD_VAULT_NAME}), never shown back.${minted.expiresAt ? ` Expires ${minted.expiresAt.slice(0, 10)}; a friendly refresh reminder lands yearly, no babysitting.` : " No expiry was returned; yearly refresh FYI still applies."}${receipt}` };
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
    ? Date.parse(meta.expiresAt) - now.getTime() < 30 * 86400000 : false;
  return [
    {
      name: "Crew Pair Portal key (board/dispatch tools)",
      present: portalPresent,
      detail: !portalPresent
        ? "Not paired yet — mint an invite in Portal → Agents & Access and paste it in Settings → Cloud account → Crew Pair (15-minute code)."
        : meta
          ? `Paired ${pairedAt!.slice(0, 10)}${meta.actor ? ` as ${meta.actor}` : ""}${meta.scopes.length ? `, scopes ${meta.scopes.join(", ")}` : ""}${meta.expiresAt ? `, expires ${meta.expiresAt.slice(0, 10)}` : ", no expiry returned"}.`
          : "Key in vault (paired before health tracking, or pasted token) — no pairing date on file.",
      pairedAt, expiresAt: meta?.expiresAt ?? null,
      refreshDue: portalPresent && (expiresSoon
        || (ageDays !== null && ageDays >= CREW_PAIR_REFRESH_AFTER_DAYS)),
    },
  ];
}
