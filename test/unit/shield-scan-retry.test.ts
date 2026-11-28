/**
 * v0.49.0 — Shield scan transport retry.
 *
 * Field (2026-11-28): a single dropped fetch to the Shield API made
 * ShieldClient.scan() report "unavailable" on the spot; the gate's
 * fail-closed policy then blocked a bridge job cold. A transient
 * transport failure is not a verdict — scan() now retries ONLY the
 * transport branch: 3 attempts total, 250ms then 750ms backoff.
 * HTTP-status outcomes (401/403/429/other non-200) are answers, not
 * transport failures, and still return after exactly one attempt,
 * as do successful scans. If every attempt fails, the outcome is
 * the same { status: "unavailable", detail: "scan request failed: …" }
 * shape as before, with the final attempt's error in the detail.
 * The key discipline is unchanged: the key exists only inside the
 * withSecret callback, on every attempt.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { ShieldClient, type ShieldTransport } from "../../packages/gate/src/index.js";
import type { VaultBroker } from "../../packages/vault/src/index.js";

const FAKE_KEY = "as_live_UNITTESTKEY_do_not_leak";

/** A vault stub holding one key. Scan only ever calls has() and
 *  withSecret(); the key is handed to the callback and nowhere else. */
function stubVault(): VaultBroker {
  return {
    has: () => true,
    withSecret: (_name: string, fn: (value: string) => unknown) => fn(FAKE_KEY),
  } as unknown as VaultBroker;
}

const OK_BODY = {
  verdict: "no_signals",
  action: "allow",
  findings: [],
  receipt: {
    receipt_id: "rcpt_retry_1",
    verdict: "no_signals",
    content_hash: "ab12",
    scanned_at: "2026-11-28T00:00:00Z",
    analyzer: "heuristic_v5",
  },
};

function makeClient(transport: ShieldTransport): ShieldClient {
  return new ShieldClient({ vault: stubVault(), baseUrl: "https://shield.example", transport });
}

test("scan retry: a transport failure that recovers returns the scan result", async () => {
  let attempts = 0;
  const keysSeen: (string | undefined)[] = [];
  const transport: ShieldTransport = async (_url, init) => {
    attempts++;
    keysSeen.push(init.headers["x-api-key"]);
    if (attempts === 1) throw new Error("fetch failed");
    return { status: 200, json: async () => OK_BODY };
  };
  const outcome = await makeClient(transport).scan("an ordinary message", "prompt");
  assert.equal(outcome.status, "ok", "one dropped fetch no longer reads as Shield unavailable");
  if (outcome.status === "ok") {
    assert.equal(outcome.verdict, "no_signals");
    assert.equal(outcome.receipt?.receiptId, "rcpt_retry_1");
  }
  assert.equal(attempts, 2, "exactly one retry was needed");
  assert.deepEqual(
    keysSeen,
    [FAKE_KEY, FAKE_KEY],
    "the key rode inside the withSecret callback on every attempt",
  );
  assert.ok(!JSON.stringify(outcome).includes(FAKE_KEY), "the outcome never carries the key");
});

test("scan retry: persistent transport failure returns unavailable after exactly 3 attempts", async () => {
  let attempts = 0;
  const transport: ShieldTransport = async () => {
    attempts++;
    throw new Error("fetch failed");
  };
  const outcome = await makeClient(transport).scan("an ordinary message", "prompt");
  assert.equal(attempts, 3, "3 attempts total — no more, no fewer");
  assert.deepEqual(outcome, {
    status: "unavailable",
    detail: "scan request failed: fetch failed",
  });
});

test("scan retry: the unavailable detail carries the FINAL attempt's error", async () => {
  let attempts = 0;
  const transport: ShieldTransport = async () => {
    attempts++;
    throw new Error(attempts === 3 ? "socket hang up" : "fetch failed");
  };
  const outcome = await makeClient(transport).scan("an ordinary message", "prompt");
  assert.equal(attempts, 3);
  assert.deepEqual(outcome, {
    status: "unavailable",
    detail: "scan request failed: socket hang up",
  });
});

test("scan retry: an HTTP 401 is an answer — returned after exactly 1 attempt, never retried", async () => {
  let attempts = 0;
  const transport: ShieldTransport = async () => {
    attempts++;
    return { status: 401, json: async () => ({}) };
  };
  const outcome = await makeClient(transport).scan("an ordinary message", "prompt");
  assert.equal(attempts, 1, "HTTP statuses are not transport failures and are never retried");
  assert.deepEqual(outcome, {
    status: "unavailable",
    detail: "the Shield rejected our API key (HTTP 401)",
  });
});

test("scan retry: an HTTP 429 likewise returns after exactly 1 attempt", async () => {
  let attempts = 0;
  const transport: ShieldTransport = async () => {
    attempts++;
    return { status: 429, json: async () => ({}) };
  };
  const outcome = await makeClient(transport).scan("an ordinary message", "prompt");
  assert.equal(attempts, 1);
  assert.deepEqual(outcome, {
    status: "unavailable",
    detail: "the Shield scan quota is exhausted for today (HTTP 429)",
  });
});
