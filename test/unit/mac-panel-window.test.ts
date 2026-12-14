/**
 * The in-app Mac panel pins (v0.52.0 → v0.75.0).
 *
 * The field failure (Glenn, live, 2026-11-28): the GUS
 * panel — jobs, approvals, the Shield log and receipts,
 * settings, the Front Door — was only reachable in a
 * browser, and the Mac app's own doors to it were broken.
 * AppDelegate.openPanel() opened the BARE loopback address
 * with no token on it, so he landed on the panel's raw
 * {"ok":false} refusal instead of the page. v0.52.0 moved
 * the panel into an in-app window; v0.72.0 sheeted that
 * window to the main window.
 *
 * The second field failure (Glenn, 2026-12-07): the sheet
 * had no way out — no close button he could find, no Esc,
 * no click-away — and the panel's contents duplicated
 * what Settings is for. v0.75.0 (his direction): the panel
 * lives in Settings as the Advanced section, hosted in
 * the settings pane itself; leaving is selecting anything
 * else. The core server and the panel page are untouched
 * — the pane loads that page, the phone keeps talking to
 * the same API, and the browser address remains an
 * emergency fallback, typed by hand.
 *
 * What is pinned here:
 *  - Every door to the panel (the app menu's Open Control
 *    Panel, SettingsModel.openPanelPage behind the help
 *    page button) lands on Settings → Advanced with the
 *    path set — no Mac-app code path opens the panel in
 *    an external browser, and the sheet/window presenter
 *    is gone entirely.
 *  - The Advanced pane hosts a WKWebView on the default
 *    persistent website data store, so the auth cookie
 *    the first load plants persists across visits; the
 *    Settings section list carries Advanced, and the
 *    pane renders full-bleed (no ScrollView around a
 *    web page).
 *  - The first load carries the panel token in its ?t=
 *    query, built from the same ~/.gus/state/panel-token
 *    read PanelClient makes for its API calls; the token
 *    is never printed or logged, later path changes
 *    navigate by plain path, and an unreadable token
 *    falls back to the bare URL — the page shows its own
 *    error; no token is ever invented.
 *  - The icon-only controls of the main window and the
 *    settings surfaces carry plain-words hover labels, so
 *    no icon explains itself by shape alone. Since
 *    v0.72.0 the main window's rail shows its blurbs in
 *    the app's own hover bubble, and the rail carries a
 *    Shield entry to Settings → Protection (with the
 *    DEFCON badge on the icon since v0.75.0).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const appDir = "hosts/mac-app/Sources/GusApp";
const appDelegate = read(`${appDir}/AppDelegate.swift`);
const panelWindow = read(`${appDir}/PanelWindow.swift`);
const panelClient = read(`${appDir}/PanelClient.swift`);
const settingsWindow = read(`${appDir}/SettingsWindow.swift`);
const settingsSections = read(`${appDir}/SettingsSections.swift`);
const rootView = read(`${appDir}/RootView.swift`);
const chatView = read(`${appDir}/ChatView.swift`);
const jobsView = read(`${appDir}/JobsView.swift`);
const sidebarView = read(`${appDir}/SidebarView.swift`);
const personaViews = read(`${appDir}/PersonaViews.swift`);

/** One named section of a Swift file, sliced from its
 * declaration to the next section's declaration. */
function section(src: string, startMarker: string, endMarker: string): string {
  const start = src.indexOf(startMarker);
  assert.notEqual(start, -1, `section start not found: ${startMarker}`);
  const end = src.indexOf(endMarker, start + startMarker.length);
  assert.notEqual(end, -1, `section end not found: ${endMarker}`);
  return src.slice(start, end);
}

test("the menu door lands on Settings → Advanced, never the bare browser address", () => {
  assert.ok(
    appDelegate.includes('NSMenuItem(title: "Open Control Panel", action: #selector(openPanel)'),
    "the Open Control Panel menu item still calls openPanel",
  );
  const door = section(appDelegate, "func openPanel()", "@objc private func quit()");
  assert.ok(
    door.includes('userInfo: ["section": SettingsSection.advanced.rawValue]'),
    "openPanel selects the Advanced section — the panel's home since v0.75.0",
  );
  assert.ok(door.includes("name: .gusOpenSettings"), "the door rides the Settings notification");
  assert.ok(!door.includes("NSWorkspace"), "openPanel no longer hands the panel to the browser");
  assert.ok(
    !appDelegate.includes('URL(string: "http://127.0.0.1:8731")'),
    "the bare panel address is gone from AppDelegate entirely",
  );
});

test("the sheet presenter is gone — the panel is a Settings section now", () => {
  assert.ok(!panelWindow.includes("PanelWindowPresenter"), "no presenter class remains");
  assert.ok(!panelWindow.includes("beginSheet"), "no sheet machinery remains");
  assert.ok(!panelWindow.includes("NSWindow"), "no second window remains");
  assert.ok(
    settingsWindow.includes("case protection, shield, governor, caps, provider, phone, telegram, delegates, voice, devices, watchFace, macBridge, dataControls, general, advanced, help"),
    "Advanced is a Settings section",
  );
  assert.ok(settingsWindow.includes('case .advanced: return "Advanced"'), "the section is named Advanced");
  assert.ok(
    settingsWindow.includes("if (section ?? .protection) == .advanced {"),
    "the Advanced pane renders outside the ScrollView — a web page does its own scrolling",
  );
  assert.ok(
    settingsWindow.includes("SettingsAdvancedView(model: model)"),
    "the pane hosts the panel view",
  );
});

test("the Advanced pane hosts a WKWebView on the default store", () => {
  assert.ok(panelWindow.includes("struct SettingsAdvancedView: View"));
  assert.ok(panelWindow.includes("struct PanelWebView: NSViewRepresentable"));
  assert.ok(panelWindow.includes("import WebKit"));
  assert.ok(panelWindow.includes("WKWebViewConfiguration()"));
  assert.ok(
    panelWindow.includes("config.websiteDataStore = .default()"),
    "the default persistent website data store — the planted auth cookie persists across visits",
  );
  assert.ok(
    panelWindow.includes("PanelWebView(path: model.panelPath)"),
    "the pane shows the model's requested panel path",
  );
});

test("the first load carries the token; path changes navigate by plain path; the token is never printed", () => {
  const create = section(panelWindow, "func makeNSView", "func updateNSView");
  assert.ok(
    create.includes("PanelClient().panelWindowURL(path)"),
    "the webview's first load is the token-carrying URL",
  );
  const update = section(panelWindow, "func updateNSView", "func makeCoordinator");
  assert.ok(
    update.includes("PanelClient().panelPlainURL(path)"),
    "a path change navigates by plain path — the cookie carries the auth, the token does not ride again",
  );
  assert.ok(!/print\(|NSLog\(/.test(panelWindow), "the pane never prints or logs (the token stays out of logs)");
  assert.ok(!/print\(|NSLog\(/.test(panelClient.slice(panelClient.indexOf("func panelWindowURL"))), "the URL builders never print or log");
});

test("panelWindowURL is built from PanelClient's own token read, with a bare-URL fallback", () => {
  assert.ok(
    panelClient.includes('NSHomeDirectory() + "/.gus/state/panel-token"'),
    "the token still reads from ~/.gus/state/panel-token — the same read the API calls use",
  );
  const builder = section(panelClient, "func panelWindowURL(_ path: String) -> URL {", "func panelPlainURL");
  assert.ok(builder.includes("token.isEmpty"), "an unreadable token (empty read) takes the fallback");
  assert.ok(
    builder.includes("return baseURL.appendingPathComponent(path)"),
    "the fallback is the bare URL — the page shows its own error; no token is invented",
  );
  assert.ok(builder.includes("return panelURL(path)"), "with a token, the window URL is the panelURL");
  const authed = section(panelClient, "func panelURL(_ path: String) -> URL {", "func panelWindowURL");
  assert.ok(
    authed.includes('URLQueryItem(name: "t", value: token)'),
    "the token rides in the ?t= query, exactly as the panel's cookie plant expects",
  );
});

test("the Settings doors select Advanced at the requested path", () => {
  const door = section(settingsWindow, "func openPanelPage(_ path: String)", "}\n}");
  assert.ok(door.includes("panelPath = path"), "openPanelPage sets the Advanced pane's path");
  assert.ok(
    door.includes('userInfo: ["section": SettingsSection.advanced.rawValue]'),
    "openPanelPage selects the Advanced section",
  );
  assert.ok(!door.includes("NSWorkspace"), "openPanelPage no longer opens the browser");
  assert.ok(
    !settingsSections.includes('Button("Open control panel")') && !settingsSections.includes('Button("Open the control panel")'),
    "the popup-opening buttons are gone — the panel is a section now, not a popup",
  );
  assert.ok(
    settingsSections.includes('Button("Open the full help page") { model.openPanelPage("/help") }'),
    "the help-page button still routes to /help — through the Advanced section now",
  );
  assert.ok(
    !settingsSections.includes("in the browser"),
    "no button promises a browser the app no longer opens",
  );
});

test("no Mac-app code path opens the panel in an external browser", () => {
  for (const name of readdirSync(join(root, appDir))) {
    if (!name.endsWith(".swift") || name === "PanelClient.swift") continue;
    const src = read(`${appDir}/${name}`);
    assert.ok(!src.includes(".panelURL("), `${name} must not build a browser-bound panel URL`);
    assert.ok(
      !src.includes('URL(string: "http://127.0.0.1:8731")'),
      `${name} must not hardcode the bare panel address`,
    );
  }
});

test("the rail carries a Shield entry to the protection home, with the DEFCON badge (v0.72.0, v0.75.0)", () => {
  assert.ok(
    rootView.includes('railButton(symbol: "shield.fill", label: "Shield"'),
    "the rail's Shield button wears the shield symbol",
  );
  assert.ok(
    rootView.includes('"Shield — the protection home: Governor enforcement, the Shield gate, budget'),
    "the Shield blurb says what the protection home holds",
  );
  const shield = section(rootView, 'railButton(symbol: "shield.fill"', 'label: "New chat"');
  assert.ok(
    shield.includes("model.settingsSection = .protection"),
    "the Shield button preselects the Protection pane",
  );
  assert.ok(shield.includes("model.section = .settings"), "the Shield button opens Settings");
  assert.ok(
    shield.includes("defcon: model.status.map { ProtectionStatus.current(status: $0) }"),
    "the Shield entry carries this Mac's DEFCON level, from the same status the top bar reads",
  );
  assert.ok(
    rootView.includes('Text("D\\(defcon.level)")'),
    "the badge reads D<level> on the icon, the way the iPhone's Shield shows it",
  );
});

test("the icon-only controls carry plain-words hover labels", () => {
  // The main window's rail: every rail button's blurb
  // rides the app's own hover bubble — the name in bold
  // over the blurb, beside the button — and the
  // standalone icons carry their own labels. Since
  // v0.75.0 the Search entry wears a bubble too (it was
  // the one icon with no words).
  const rail = section(rootView, "private func railButton(", "\n}\n");
  assert.ok(rail.includes(".onHover"), "rail buttons watch the hover");
  assert.ok(
    rail.includes("hoverBubble(label: label, blurb: help)"),
    "rail buttons show their blurb in the hover bubble",
  );
  assert.ok(rootView.includes("deadline: .now() + 0.4"), "the bubble waits a beat, so a sweep shows nothing");
  assert.ok(
    rootView.includes('hoverBubble(label: "Search"'),
    "the Search icon names itself in a bubble now",
  );
  assert.ok(rootView.includes('.help("Chats — slide out the conversation list.'), "the Chats icon names itself");
  assert.ok(rootView.includes('blurb: "Menu — Check for updates and Settings."'));
  assert.ok(rootView.includes('.help("Close the chat list")'));
  assert.ok(rootView.includes('.help("New chat — a fresh turn in the same durable conversation'));
  // The sidebar tabs and persona cells wear their help too.
  const tab = section(sidebarView, "private func tabButton(", "\n}\n");
  assert.ok(tab.includes(".help(help)"), "sidebar tab buttons show their help string on hover");
  assert.ok(personaViews.includes(".help(help)"), "persona cells show their help string on hover");
  // Chat's icon-only composer controls.
  assert.ok(chatView.includes('.help("Send — the message goes through the same scan, caps, and receipts as any channel")'));
  assert.ok(chatView.includes('"Dictate — talk and the words land in the composer'), "the mic icon names itself");
  assert.ok(chatView.includes('.help("End the call — the microphone closes with it")'));
  // The Jobs log's icon-only controls.
  assert.ok(jobsView.includes('.help("Export the secure log as a text file'), "the export icon names itself");
  assert.ok(jobsView.includes('.help(collapsed ? "Expand the secure log"'), "the log collapse chevron names itself");
  // The settings surfaces' help marks.
  assert.ok(settingsWindow.includes('.help("What this does")'), "the ? help marks name themselves");
});
