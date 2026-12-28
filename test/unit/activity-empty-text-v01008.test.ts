/**
 * v0.100.21 (Glenn field 2026-12-24): jump-to-latest missing on
 * iPhone, silent ~2min then "Meta returned no text", version
 * buried, last tab not restored. Pins + mocked empty-text.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { VaultBroker } from "../../packages/vault/src/index.js";
import {
  OpenAiCompatibleProvider, openAiMessageText, type ProviderTransport,
} from "../../packages/control-plane/src/providers.js";

const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");

test("version 0.100.21 build 87 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.26"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.26"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.26;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 103;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.26"').length - 1, 2);
});

function provider(transport: ProviderTransport) {
  const dir = mkdtempSync(join(tmpdir(), "gus-1008-"));
  const vault = new VaultBroker(join(dir, "vault.json"), join(dir, "vault.key"));
  vault.add("meta", "sk-unit-1234");
  return new OpenAiCompatibleProvider(vault, {
    id: "gateway", model: "muse-spark-1.3",
    baseUrl: "https://api.meta.example/v1", keyName: "meta",
    keyRequired: true, who: "Meta", transport, nativeTools: true,
  });
}

test("empty reasoning reply retries with 4x budget and succeeds", async () => {
  const budgets: number[] = [];
  const transport: ProviderTransport = async (_url, init) => {
    const body = JSON.parse(init.body ?? "{}") as { max_tokens: number };
    budgets.push(body.max_tokens);
    if (budgets.length === 1) {
      return { status: 200, json: async () => ({
        choices: [{ finish_reason: "length",
          message: { content: null, reasoning_content: "thinking…" } }],
        usage: { prompt_tokens: 10, completion_tokens: 1024 },
      }) };
    }
    return { status: 200, json: async () => ({
      choices: [{ finish_reason: "stop",
        message: { content: [{ type: "text", text: "draft sent" }] } }],
      usage: { prompt_tokens: 10, completion_tokens: 20 },
    }) };
  };
  const out = await provider(transport).complete("send it", {
    messages: [{ role: "user", text: "send it" }],
  });
  assert.equal(out.reply.text, "draft sent");
  assert.equal(budgets.length, 2);
  assert.equal(budgets[1], budgets[0] * 4);
});

test("empty-empty error names finish_reason and attempts", async () => {
  const transport: ProviderTransport = async () => ({
    status: 200, json: async () => ({
      choices: [{ finish_reason: "length", message: { content: "" } }],
      usage: { prompt_tokens: 1, completion_tokens: 1 },
    }),
  });
  await assert.rejects(
    provider(transport).complete("hi", { messages: [{ role: "user", text: "hi" }] }),
    /returned no text after 3 attempts \(finish_reason=length\)/);
});

test("openAiMessageText shapes", () => {
  assert.equal(openAiMessageText("x"), "x");
  assert.equal(openAiMessageText([{ text: "a" }, { text: "b" }]), "ab");
  assert.equal(openAiMessageText(null), "");
});

test("activity + jump + version + last-tab pins", () => {
  const ios = read("apps/ios/App/ChatView.swift");
  assert.ok(ios.includes("OUTSIDE LazyVStack"));
  assert.ok(ios.includes('Label("Latest"'));
  assert.ok(ios.includes("activityNote"));
  assert.ok(read("apps/ios/App/RootView.swift").includes("gus.lastTab"));
  const mac = read("hosts/mac-app/Sources/GusApp/ChatView.swift");
  assert.ok(mac.includes("activityStrip"));
  assert.ok(read("hosts/mac-app/Sources/GusApp/SidebarView.swift")
    .includes("version under Running"));
  assert.ok(read("hosts/mac-app/Sources/GusApp/DesktopModel.swift")
    .includes("gus.lastSection"));
  assert.ok(read("packages/runtime/src/main.ts").includes("activity:Running"));
  assert.ok(read("packages/control-plane/src/channel-host.ts")
    .includes("noteActivity"));
});
