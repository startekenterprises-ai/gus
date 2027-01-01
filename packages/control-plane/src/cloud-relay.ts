/**
 * Cloud relay (v0.100.50) — dedicated-Mac control without Tailscale.
 *
 * Glenn direction 2026-12-31: the old iMac becomes GUS's dedicated
 * Mac; from the car (Tailscale off) the iPhone should still reach
 * it. Path: iPhone/web sends a task to the identity spine
 * (id.startekenterprises.com) under the one Google login; this Mac
 * polls OUTBOUND (no inbound ports, no Tailscale), claims the task,
 * runs it through the ordinary chat pipeline (Shield ingress,
 * DEFCON allowance, Governor caps, receipts — permissive by
 * default on a dedicated box, hard gates secrets/spend/delete/
 * legal/bulk still stop), and posts the result back. The phone
 * reads the result from the same queue.
 *
 * Linking reuses the spine device-code flow: Mac starts, human
 * approves with Google login at /device, Mac claims a device
 * credential. The credential lives in the vault; the state file
 * carries ids/role/dates only, never the credential or a JWT.
 */
import { existsSync, readFileSync, writeFileSync } from "node:fs";

export const SPINE_BASE = "https://id.startekenterprises.com";
export const RELAY_VAULT_NAME = "spine-device-credential";
export const RELAY_STATE_FILE = "cloud-relay.json";
export const RELAY_POLL_MS = 15_000;

export interface RelayLink {
  deviceId: string;
  tenantId: string;
  userId: string;
  role: string;
  linkedAt: number;
  lastPollAt?: number;
  lastTaskAt?: number;
  lastError?: string;
}

export interface RelayDeps {
  stateDir: string;
  vaultAdd: (name: string, value: string) => void;
  vaultWith: <T>(name: string, fn: (value: string) => T) => T | undefined;
  /** Run one task through the ordinary pipeline; resolve with the
   *  reply text (or a plain parked/failed note). Never throws. */
  execute: (text: string) => Promise<{ ok: boolean; result: string }>;
  fetchFn?: typeof fetch;
  now?: () => number;
  log?: (text: string) => void;
}

export function loadRelayLink(stateDir: string): RelayLink | null {
  try {
    const raw = JSON.parse(readFileSync(`${stateDir}/${RELAY_STATE_FILE}`, "utf8"));
    if (typeof raw?.deviceId !== "string" || typeof raw?.tenantId !== "string") return null;
    return raw as RelayLink;
  } catch { return null; }
}

function saveRelayLink(stateDir: string, link: RelayLink): void {
  writeFileSync(`${stateDir}/${RELAY_STATE_FILE}`, JSON.stringify(link, null, 2), { mode: 0o600 });
}

async function spine(deps: RelayDeps, path: string, body: unknown, jwt?: string) {
  const f = deps.fetchFn ?? fetch;
  const r = await f(`${SPINE_BASE}${path}`, {
    method: "POST",
    headers: { "content-type": "application/json", ...(jwt ? { authorization: `Bearer ${jwt}` } : {}) },
    body: JSON.stringify(body ?? {}),
  });
  const data = await r.json().catch(() => null) as Record<string, unknown> | null;
  return { status: r.status, data };
}

async function freshJwt(deps: RelayDeps, link: RelayLink): Promise<string | null> {
  const credential = deps.vaultWith(RELAY_VAULT_NAME, (v) => v);
  if (!credential) return null;
  const { status, data } = await spine(deps, "/auth/refresh",
    { deviceId: link.deviceId, deviceCredential: credential });
  return status === 200 && typeof data?.jwt === "string" ? data.jwt : null;
}

/** Start device-code linking. Returns the code the human approves
 *  at id.startekenterprises.com/device with the Google login. The
 *  deviceCode stays in memory here (module state), never on disk. */
let pendingDeviceCode: string | null = null;

export async function relayLinkStart(deps: RelayDeps, deviceName = "GUS dedicated Mac") {
  const { status, data } = await spine(deps, "/auth/device/start", { deviceName });
  if (status !== 200 || typeof data?.deviceCode !== "string") {
    return { ok: false, detail: "Could not start linking — check this Mac's internet and try again." };
  }
  pendingDeviceCode = data.deviceCode;
  return {
    ok: true,
    userCode: String(data.userCode ?? ""),
    verificationUrl: `${SPINE_BASE}/device`,
    detail: `On your phone or any browser signed in with Google, open ${SPINE_BASE}/device and approve code ${String(data.userCode ?? "")}. Then tap Finish linking here. Code expires in 10 minutes.`,
  };
}

export async function relayLinkFinish(deps: RelayDeps) {
  if (!pendingDeviceCode) {
    return { ok: false, detail: "No linking in progress — tap Link this Mac first." };
  }
  const { status, data } = await spine(deps, "/auth/device/poll", { deviceCode: pendingDeviceCode });
  if (data?.status === "pending") {
    return { ok: false, pending: true, detail: "Not approved yet — approve the code at id.startekenterprises.com/device, then tap Finish linking again." };
  }
  if (status !== 200 || typeof data?.deviceCredential !== "string" || typeof data?.deviceId !== "string") {
    pendingDeviceCode = null;
    return { ok: false, detail: `Linking failed (${String(data?.error ?? `HTTP ${status}`)}) — start again.` };
  }
  deps.vaultAdd(RELAY_VAULT_NAME, data.deviceCredential);
  const link: RelayLink = {
    deviceId: data.deviceId,
    tenantId: String(data.tenantId ?? ""),
    userId: String(data.userId ?? ""),
    role: String(data.role ?? ""),
    linkedAt: (deps.now ?? Date.now)(),
  };
  saveRelayLink(deps.stateDir, link);
  pendingDeviceCode = null;
  return { ok: true, detail: "This Mac is linked. Tasks sent from your phone (Settings, Cloud account, Send task to my Mac) will run here — no Tailscale needed.", role: link.role };
}

export function relayStatus(deps: RelayDeps) {
  const link = loadRelayLink(deps.stateDir);
  if (!link) return { linked: false, detail: "Not linked yet. Link this Mac once with your Google login; after that your phone can send it tasks from anywhere." };
  return {
    linked: true, role: link.role, linkedAt: link.linkedAt,
    lastPollAt: link.lastPollAt ?? null, lastTaskAt: link.lastTaskAt ?? null,
    lastError: link.lastError ?? null,
    detail: "Linked. This Mac polls the cloud queue outbound every 15 seconds — no inbound ports, no Tailscale.",
  };
}

/** One poll tick: claim at most one task, execute, post result.
 *  Exported for tests; the loop below is a thin timer over it. */
export async function relayTick(deps: RelayDeps): Promise<"idle" | "ran" | "unlinked" | "error"> {
  const link = loadRelayLink(deps.stateDir);
  if (!link) return "unlinked";
  try {
    const jwt = await freshJwt(deps, link);
    if (!jwt) throw new Error("device credential refused — re-link this Mac");
    const claim = await spine(deps, "/api/relay/claim", {}, jwt);
    link.lastPollAt = (deps.now ?? Date.now)();
    delete link.lastError;
    const task = claim.data?.task as { id: string; text: string } | null | undefined;
    if (!task) { saveRelayLink(deps.stateDir, link); return "idle"; }
    const outcome = await deps.execute(
      `[cloud relay task from your phone — you are on your dedicated Mac, away-from-desk executive assistant mode. Do the task with your Mac tools; hard gates (secrets, spend, delete, legal, bulk) still stop and say so plainly.]\n${task.text}`);
    const jwt2 = await freshJwt(deps, link) ?? jwt;
    await spine(deps, `/api/relay/tasks/${encodeURIComponent(task.id)}/result`,
      { ok: outcome.ok, result: outcome.result.slice(0, 8000) }, jwt2);
    link.lastTaskAt = (deps.now ?? Date.now)();
    saveRelayLink(deps.stateDir, link);
    deps.log?.(`cloud relay: task ${task.id} ${outcome.ok ? "done" : "failed"}`);
    return "ran";
  } catch (e) {
    link.lastError = String((e as Error)?.message ?? e).slice(0, 200);
    try { saveRelayLink(deps.stateDir, link); } catch { /* state dir gone */ }
    deps.log?.(`cloud relay: ${link.lastError}`);
    return "error";
  }
}

export function startCloudRelay(deps: RelayDeps): { stop: () => void } {
  let stopped = false;
  let timer: ReturnType<typeof setTimeout> | undefined;
  const loop = async () => {
    if (stopped) return;
    await relayTick(deps).catch(() => "error");
    if (!stopped) timer = setTimeout(loop, RELAY_POLL_MS);
  };
  timer = setTimeout(loop, 5_000);
  return { stop: () => { stopped = true; if (timer) clearTimeout(timer); } };
}

export const relayStateExists = (stateDir: string) =>
  existsSync(`${stateDir}/${RELAY_STATE_FILE}`);
