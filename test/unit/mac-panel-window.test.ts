/**
 * v0.52.0: the in-app Mac panel window pins.
 *
 * The field failure (Glenn, live, 2026-11-28): the GUS
 * panel — jobs, approvals, the Shield log and receipts,
 * settings, the Front Door — was only reachable in a
 * browser, and the Mac app's own doors to it were broken.
 * AppDelegate.openPanel() opened the BARE loopback address
 * with no token on it, so he landed on the panel's raw
 * {"ok":false} refusal instead of the page. His direction:
 * the panel experience moves into the Mac app; the browser
 * stops being the way he uses it. The core server and the
 * panel page are untouched — the window loads that page,
 * the phone keeps talking to the same API, and the browser
 * address remains an emergency fallback, typed by hand.
 *
 * What is pinned here:
 *  - The menu door (AppDelegate's "Open Setup Panel") and
 *    every Settings door (openPanelPage, behind the "Open
 *    web panel" and help-page buttons) present the in-app
 *    panel window — no Mac-app code path opens the panel
 *    in an external browser anymore.
 *  - The window is one reusable NSWindow titled "GUS
 *    Panel" hosting a WKWebView on the default persistent
 *    website data store, so the auth cookie the first load
 *    plants persists across opens.
 *  - The first load carries the panel token in its ?t=
 *    query, built from the same ~/.gus/state/panel-token
 *    read PanelClient makes for its API calls; the token
 *    is never printed or logged, later opens navigate by
 *    plain path, and an unreadable token falls back to
 *    the bare URL — the page shows its own error; no
 *    token is ever invented.
 *  - The icon-only controls of the main window and the
 *    settings surfaces carry plain-words hover labels
 *    (.help), so no icon explains itself by shape alone.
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

test("the menu door presents the in-app panel window, never the bare browser address", () => {
  assert.ok(
    appDelegate.includes('NSMenuItem(title: "Open Setup Panel", action: #selector(openPanel)'),
    "the Open Setup Panel menu item still calls openPanel",
  );
  const door = section(appDelegate, "func openPanel()", "@objc private func quit()");
  assert.ok(
    door.includes('PanelWindowPresenter.shared.present(path: "/")'),
    "openPanel presents the in-app panel window at the panel home",
  );
  assert.ok(!door.includes("NSWorkspace"), "openPanel no longer hands the panel to the browser");
  assert.ok(
    !appDelegate.includes('URL(string: "http://127.0.0.1:8731")'),
    "the bare panel address is gone from AppDelegate entirely",
  );
});

test("the panel window is one reusable NSWindow holding a WKWebView on the default store", () => {
  assert.ok(panelWindow.includes("final class PanelWindowPresenter"));
  assert.ok(panelWindow.includes("static let shared = PanelWindowPresenter()"));
  assert.ok(panelWindow.includes("import WebKit"));
  assert.ok(panelWindow.includes("WKWebViewConfiguration()"));
  assert.ok(
    panelWindow.includes("config.websiteDataStore = .default()"),
    "the default persistent website data store — the planted auth cookie persists across opens",
  );
  assert.ok(panelWindow.includes('window.title = "GUS Panel"'));
  assert.ok(panelWindow.includes("width: 1100, height: 800"), "the ~1100×800 default size");
  assert.ok(panelWindow.includes("window.center()"));
  assert.ok(
    panelWindow.includes("window.isReleasedWhenClosed = false"),
    "closing keeps the window (and its webview) alive for the next open",
  );
  assert.ok(panelWindow.includes("window.makeKeyAndOrderFront(nil)"));
});

test("the first load carries the token; later opens navigate by plain path; the token is never printed", () => {
  const create = section(panelWindow, "let config = WKWebViewConfiguration()", "window.makeKeyAndOrderFront(nil)");
  assert.ok(
    create.includes("client.panelWindowURL(path)"),
    "the window's first load is the token-carrying URL",
  );
  const reuse = section(panelWindow, "if let window, let webView {", "let config = WKWebViewConfiguration()");
  assert.ok(
    reuse.includes("client.panelPlainURL(path)"),
    "a later open navigates by plain path — the cookie carries the auth, the token does not ride again",
  );
  assert.ok(!/print\(|NSLog\(/.test(panelWindow), "the presenter never prints or logs (the token stays out of logs)");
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

test("the Settings doors present the in-app window at the requested path", () => {
  const door = section(settingsWindow, "func openPanelPage(_ path: String)", "}\n}");
  assert.ok(
    door.includes("PanelWindowPresenter.shared.present(path: path)"),
    "openPanelPage presents the in-app window at the requested path",
  );
  assert.ok(!door.includes("NSWorkspace"), "openPanelPage no longer opens the browser");
  assert.ok(settingsSections.includes('Button("Open web panel") { model.openPanelPage("/") }'));
  assert.ok(settingsSections.includes('Button("Open the web panel") { model.openPanelPage("/") }'));
  assert.ok(
    settingsSections.includes('Button("Open the full help page") { model.openPanelPage("/help") }'),
    "the help-page button still routes to /help — through the window now",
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

test("the icon-only controls carry plain-words hover labels", () => {
  // The main window's rail: every rail button's help rides
  // the shared .help(help), and the standalone icons carry
  // their own.
  const rail = section(rootView, "private func railButton(", "\n}\n");
  assert.ok(rail.includes(".help(help)"), "rail buttons show their help string on hover");
  assert.ok(rootView.includes('.help("Search — find a past message or job.'), "the Search icon names itself");
  assert.ok(rootView.includes('.help("Chats — slide out the conversation list.'), "the Chats icon names itself");
  assert.ok(rootView.includes('.help("Menu — New chat, the setup guide, Check for updates, and Settings.")'));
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
