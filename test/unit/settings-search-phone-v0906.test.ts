/**
 * v0.90.6: Settings search + the Phone line (Twilio) pane.
 *
 * The case that forced it: the Twilio phone bridge shipped in
 * v0.90.0 configured only by hand-editing phone.json, so it was
 * invisible in the app — "I cannot find the twilio". Two fixes,
 * pinned here:
 *
 *  - A search box at the top of Mac Settings filtering the
 *    section list by title + plain-words keywords. EVERY
 *    section must be searchable (a section with no keywords is
 *    a section search cannot find), and the phone line must
 *    answer to twilio / phone / call / number / receptionist.
 *  - A real "Phone line (Twilio)" settings section over
 *    GET/POST /api/phone/settings, persisting to the same
 *    phone.json the bridge reads, with the auth token itself
 *    never stored (environment-variable name only — the write
 *    drops a stray token field rather than persisting it).
 *
 * The Swift half is text-pinned (the local suite does not
 * compile Swift; the app build/archive is that gate). The
 * config write and the panel route are exercised for real.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { loadPhoneConfig, writePhoneConfig } from "@gus/phone";
import { HELP_ENTRIES } from "../../packages/panel/src/help.js";
import { PanelServer } from "../../packages/panel/src/server.js";
import type { PanelBackend, PanelPhoneSettingsData } from "../../packages/panel/src/types.js";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const settingsWindow = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");
const settingsSections = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
const panelClient = read("hosts/mac-app/Sources/GusApp/PanelClient.swift");

function sectionCases(): string[] {
  const m = settingsWindow.match(/enum SettingsSection[^{]*\{\s*case ([^\n]+)/);
  assert.ok(m, "SettingsSection enum with its case list");
  return m[1].split(",").map((c) => c.trim()).filter(Boolean);
}

test("settings search: every section is indexed with title, symbol, and keywords", () => {
  const cases = sectionCases();
  assert.ok(cases.includes("phone"), "the phone line is a settings section");
  for (const c of cases) {
    const entries = settingsWindow.match(new RegExp(`case \\.${c}: return`, "g")) ?? [];
    assert.equal(entries.length, 3, `${c} needs title + symbol + searchKeywords entries`);
  }
  // The matcher: every typed word must hit title or keywords,
  // empty query is the full list.
  assert.match(settingsWindow, /static func searchMatches\(_ query: String\) -> \[SettingsSection\]/);
  assert.match(settingsWindow, /if words\.isEmpty \{ return allCases \}/);
  assert.match(settingsWindow, /words\.allSatisfy \{ haystack\.contains\(\$0\) \}/);
});

test("settings search: the phone line answers to twilio/phone/call/number/receptionist", () => {
  const m = settingsWindow.match(/case \.phone: return "([^"]*)"/g) ?? [];
  assert.equal(m.length, 3, "phone title + symbol + keywords");
  const keywords = m.map((line) => line.toLowerCase()).join(" ");
  for (const word of ["twilio", "phone", "call", "number", "receptionist"]) {
    assert.ok(keywords.includes(word), `phone keywords must include "${word}"`);
  }
  assert.match(settingsWindow, /case \.phone: return "Phone line \(Twilio\)"/);
});

test("settings search: field, clear button, no-results state, keyboard focus, Enter opens first match", () => {
  assert.match(settingsWindow, /TextField\("Search settings", text: \$searchQuery\)/);
  assert.match(settingsWindow, /@FocusState private var searchFocused: Bool/);
  assert.match(settingsWindow, /\.focused\(\$searchFocused\)/);
  assert.match(settingsWindow, /searchFocused = true/);
  assert.match(settingsWindow, /Image\(systemName: "xmark\.circle\.fill"\)/);
  assert.match(settingsWindow, /searchQuery = ""/);
  assert.match(settingsWindow, /No settings match/);
  assert.match(settingsWindow, /\.onSubmit \{/);
  assert.match(settingsWindow, /if let first = visibleSections\.first \{\s*section = first/);
  // Picking a result is the list's own selection — the pane
  // switch carries the phone case like every other section.
  assert.match(settingsWindow, /List\(selection: \$section\) \{\s*ForEach\(SettingsGroup\.allCases\)/);
  assert.match(settingsWindow, /case \.phone: SettingsPhoneView\(model: model\)/);
});

test("phone pane: every config field has a control, status and setup steps are in words", () => {
  assert.match(settingsSections, /struct SettingsPhoneView: View/);
  for (const label of [
    "Phone line (Twilio)",
    "Answer the phone line",
    "Twilio account SID",
    "Twilio number",
    "Tunnel address",
    "Webhook for Twilio",
    "Who may call",
    "Greeting name",
    "Auth token variable",
    "Auth token",
    "Local port",
    "Save phone line",
    "Setting it up, in order",
  ]) {
    assert.ok(settingsSections.includes(label), `phone pane shows "${label}"`);
  }
  assert.match(settingsSections, /model\.help\("phone-bridge"\)/);
  assert.match(settingsSections, /\/twilio\/voice/);
  // The token itself has no field: no SecureField in the pane,
  // and the copy says where the token actually lives.
  const pane = settingsSections.slice(
    settingsSections.indexOf("struct SettingsPhoneView"),
    settingsSections.indexOf("/// Voice (v0.9)"),
  );
  assert.ok(!pane.includes("SecureField"), "no token field in the phone pane");
  assert.match(pane, /never typed or stored here/);
});

test("phone model: drafts seed from the panel read, save posts the settings endpoint", () => {
  assert.match(settingsWindow, /client\.get\("\/api\/phone\/settings", as: PanelPhoneSettings\.self\)/);
  assert.match(settingsWindow, /func savePhone\(\)/);
  assert.match(settingsWindow, /act\("\/api\/phone\/settings", body: \[/);
  for (const key of [
    "enabled", "accountSid", "authTokenEnv", "fromNumber",
    "publicBaseUrl", "allowlist", "businessName", "port",
  ]) {
    assert.ok(settingsWindow.includes(`"${key}":`), `save body carries ${key}`);
  }
  // The wire type mirrors the config, status trio optional.
  assert.match(panelClient, /struct PanelPhoneSettings: Decodable, Equatable/);
  for (const field of ["accountSid", "authTokenEnv", "fromNumber", "publicBaseUrl", "allowlist", "businessName", "port", "authTokenSet", "problem", "listening"]) {
    assert.ok(panelClient.includes(`var ${field}:`), `PanelPhoneSettings.${field}`);
  }
});

test("phone config write: round-trips through phone.json, drops a stray token, fails defensive", () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-phone-"));
  writePhoneConfig(
    dir,
    {
      enabled: true,
      accountSid: "ACtest",
      authTokenEnv: "GUS_TWILIO_AUTH_TOKEN",
      fromNumber: "+1 (555) 123-4567",
      publicBaseUrl: "https://voice.example.com/",
      allowlist: ["+15557654321", "garbage"],
      businessName: "the shop",
      port: 8733,
      // A token pasted into the wrong place must be dropped by
      // the defensive parse, never persisted.
      ...({ authToken: "should-never-land" } as object),
    } as Parameters<typeof writePhoneConfig>[1],
    "panel",
  );
  const onDisk = readFileSync(join(dir, "phone.json"), "utf8");
  assert.ok(!onDisk.includes("should-never-land"), "the token never lands in phone.json");
  assert.ok(!onDisk.includes("authToken\""), "no authToken key on disk");
  const loaded = loadPhoneConfig(dir);
  assert.equal(loaded.enabled, true);
  assert.equal(loaded.fromNumber, "+15551234567");
  assert.equal(loaded.publicBaseUrl, "https://voice.example.com");
  assert.deepEqual(loaded.allowlist, ["+15557654321"]);
});

test("panel route: /api/phone/settings is operator-gated, round-trips, 501 when unwired", async () => {
  const saved: PanelPhoneSettingsData[] = [];
  const fixture: PanelPhoneSettingsData = {
    enabled: true,
    accountSid: "ACtest",
    authTokenEnv: "GUS_TWILIO_AUTH_TOKEN",
    fromNumber: "+15551234567",
    publicBaseUrl: "https://voice.example.com",
    allowlist: ["+15557654321"],
    businessName: "the shop",
    port: 8733,
    authTokenSet: false,
    problem: "the Twilio auth token is not set",
    listening: true,
  };
  const backend = {
    phoneSettings: () => fixture,
    setPhoneSettings: async (s: PanelPhoneSettingsData) => {
      saved.push(s);
      return { ok: true, detail: "saved" };
    },
  } as unknown as PanelBackend;
  const panel = new PanelServer(backend, { token: "test-token-123", port: 0 });
  await panel.start();
  try {
    const base = `http://127.0.0.1:${panel.port}`;
    const noAuth = await fetch(`${base}/api/phone/settings`);
    assert.equal(noAuth.status, 401, "no token, no phone settings");
    const auth = { authorization: "Bearer test-token-123" };
    const got = await fetch(`${base}/api/phone/settings`, { headers: auth });
    assert.equal(got.status, 200);
    assert.deepEqual(await got.json(), fixture);
    const posted = await fetch(`${base}/api/phone/settings`, {
      method: "POST",
      headers: { ...auth, "content-type": "application/json" },
      body: JSON.stringify({ ...fixture, allowlist: ["+15557654321", 42], port: "8733" }),
    });
    assert.equal(posted.status, 200);
    assert.equal(saved.length, 1);
    assert.deepEqual(saved[0].allowlist, ["+15557654321"], "non-string allowlist entries are filtered");
    assert.equal(saved[0].port, 0, "a non-number port normalizes to 0 for the defensive parse");
  } finally {
    await panel.stop();
  }

  const unwired = new PanelServer({} as unknown as PanelBackend, { token: "test-token-123", port: 0 });
  await unwired.start();
  try {
    const base = `http://127.0.0.1:${unwired.port}`;
    const auth = { authorization: "Bearer test-token-123" };
    const got = await fetch(`${base}/api/phone/settings`, { headers: auth });
    assert.equal(got.status, 501, "unwired backend answers 501 in words, never a fake success");
  } finally {
    await unwired.stop();
  }
});

test("help registry: settings search has an entry, phone entry points at the pane", () => {
  const search = HELP_ENTRIES.find((e) => e.id === "settings-search");
  assert.ok(search, "settings-search help entry");
  assert.match(search.body, /twilio/);
  const phone = HELP_ENTRIES.find((e) => e.id === "phone-bridge");
  assert.ok(phone, "phone-bridge help entry");
  assert.match(phone.body, /Phone line \(Twilio\)/);
  assert.match(phone.body, /search box at the top of Settings/);
});
