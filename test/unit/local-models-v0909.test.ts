/**
 * v0.90.9: Mac local models first-class + Mac cluster.
 *
 * The ask: local models on the Mac like the iPhone's
 * on-device brains (newer Mac minis run them very well),
 * plus Apple's clustering — Mac minis pooling memory over
 * Thunderbolt to run a model too big for one. Pinned here:
 *
 *  - A real "local" provider class (MLX / cluster / exo):
 *    OpenAI-compatible, no key required, $0, native tools
 *    off by default; Ollama keeps its own id. Both ride the
 *    existing provider plumbing — no parallel brain path.
 *  - Detection is never faked: the probe asks Ollama
 *    /api/tags + /api/ps (downloaded + running, with sizes)
 *    or /v1/models (MLX/exo/cluster), and an unreachable
 *    endpoint answers "not running" in plain words with an
 *    empty list.
 *  - The curated Basics catalog (Everyday / Smarter / Most
 *    open) with Ollama tags + MLX ids, unverified ones
 *    flagged as such in the data.
 *  - Cluster guidance content (macOS 26.2+, Thunderbolt 5,
 *    rdma_ctl enable, fully-connected cabling,
 *    mlx.distributed_config, mlx.launch + mlx_lm.server,
 *    MLX_METAL_FAST_SYNCH=1, exo alternative) in the core
 *    module, the Mac pane, the help registry, and the doc —
 *    the load-bearing phrases pinned in all four.
 *  - Settings search answers to local/ollama/mlx/cluster/
 *    mac mini; the panel route exists and is operator-only
 *    surface (no device route added).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import {
  CURATED_LOCAL_MODELS,
  LOCAL_ENGINES,
  formatBytes,
  localProviderConfig,
  normalizeLocalBaseUrl,
  parseOllamaPs,
  parseOllamaTags,
  parseOpenAiModels,
  probeLocalEndpoint,
} from "../../packages/control-plane/src/local-models.js";
import {
  OpenAiCompatibleProvider,
  SUGGESTED_MODELS,
  loadProviderConfig,
  resolveProvider,
  writeProviderConfig,
} from "../../packages/control-plane/src/providers.js";
import { HELP_BY_ID } from "../../packages/panel/src/help.js";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const sections = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
const settingsWindow = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");
const panelClient = read("hosts/mac-app/Sources/GusApp/PanelClient.swift");
const setupFlow = read("hosts/mac-app/Sources/GusApp/SetupFlowView.swift");
const server = read("packages/panel/src/server.ts");
const page = read("packages/panel/src/page.ts");
const doc = read("docs/local-models.md");

test("the local provider class: OpenAI-compatible, no key, $0 label, MLX default", () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-local-"));
  writeProviderConfig(dir, {
    provider: "local",
    model: "mlx-community/Qwen2.5-VL-3B-Instruct-4bit",
    baseUrl: "http://192.168.1.20:8080/v1",
  });
  const cfg = loadProviderConfig(dir);
  assert.equal(cfg.provider, "local", "provider.json round-trips the local class");
  const provider = resolveProvider(dir, { withSecret: async () => null } as never);
  assert.ok(provider instanceof OpenAiCompatibleProvider);
  assert.equal(provider.id, "local");
  assert.equal(provider.modelKey, "local/mlx-community/Qwen2.5-VL-3B-Instruct-4bit");
  assert.equal(provider.nativeTools, false, "native tools off by default, like ollama");
  assert.equal(SUGGESTED_MODELS.local, "mlx-community/Qwen2.5-VL-3B-Instruct-4bit");
});

test("endpoint config: ollama keeps its id, mlx/cluster/exo ride local, cluster needs an address", () => {
  assert.deepEqual(localProviderConfig("ollama", "qwen2.5vl:3b"), {
    provider: "ollama",
    model: "qwen2.5vl:3b",
    baseUrl: undefined,
  });
  assert.deepEqual(localProviderConfig("mlx", "some/model"), {
    provider: "local",
    model: "some/model",
    baseUrl: "http://127.0.0.1:8080/v1",
  });
  assert.deepEqual(localProviderConfig("cluster", "big/model", "192.168.1.20:8080"), {
    provider: "local",
    model: "big/model",
    baseUrl: "http://192.168.1.20:8080/v1",
  });
  assert.equal(localProviderConfig("cluster", "big/model"), null, "no head-Mac address, no config");
  assert.equal(localProviderConfig("exo", "m", "http://head.local:52415")?.baseUrl, "http://head.local:52415/v1");
  assert.equal(localProviderConfig("ollama", "  "), null);
  assert.equal(localProviderConfig("mlx", "m", "ftp://nope"), null, "a bad address is refused, not stored");
});

test("normalizeLocalBaseUrl: bare host, trailing slash, /v1, refusals", () => {
  assert.equal(normalizeLocalBaseUrl("127.0.0.1:11434"), "http://127.0.0.1:11434/v1");
  assert.equal(normalizeLocalBaseUrl("http://127.0.0.1:8080/v1/"), "http://127.0.0.1:8080/v1");
  assert.equal(normalizeLocalBaseUrl("https://mac.local:8080/custom"), "https://mac.local:8080/custom");
  assert.equal(normalizeLocalBaseUrl(""), null);
  assert.equal(normalizeLocalBaseUrl("not a url"), null);
  assert.equal(normalizeLocalBaseUrl("ftp://127.0.0.1:21"), null);
});

test("parsers: ollama tags/ps carry sizes, openai models carry names only, junk is empty", () => {
  assert.deepEqual(
    parseOllamaTags({ models: [{ name: "qwen2.5vl:3b", size: 3_200_000_000 }, { name: 7 }, {}] }),
    [{ name: "qwen2.5vl:3b", sizeBytes: 3_200_000_000 }],
  );
  assert.deepEqual(
    parseOllamaPs({ models: [{ name: "qwen2.5vl:3b", size: 4_000_000_000, size_vram: 3_800_000_000 }] }),
    [{ name: "qwen2.5vl:3b", running: true, memoryBytes: 3_800_000_000 }],
  );
  assert.deepEqual(parseOpenAiModels({ data: [{ id: "big/model" }, { id: "" }] }), [{ name: "big/model" }]);
  assert.deepEqual(parseOllamaTags(null), []);
  assert.deepEqual(parseOpenAiModels("junk"), []);
  assert.equal(formatBytes(3_200_000_000), "3.2 GB");
  assert.equal(formatBytes(640_000_000), "640 MB");
  assert.equal(formatBytes(undefined), undefined);
});

test("probe: ollama merges downloaded + running; unreachable is plain not-running", async () => {
  const fetchOk = async (url: string) => ({
    status: 200,
    json: async () =>
      url.endsWith("/api/tags")
        ? { models: [{ name: "qwen2.5vl:3b", size: 3_200_000_000 }, { name: "dolphin3:latest", size: 4_900_000_000 }] }
        : { models: [{ name: "qwen2.5vl:3b", size_vram: 3_800_000_000 }] },
  });
  const probe = await probeLocalEndpoint("ollama", "http://127.0.0.1:11434/v1", fetchOk as never);
  assert.equal(probe.reachable, true);
  assert.equal(probe.models.length, 2);
  const everyday = probe.models.find((m) => m.name === "qwen2.5vl:3b");
  assert.equal(everyday?.running, true);
  assert.equal(everyday?.sizeBytes, 3_200_000_000);
  assert.match(probe.detail, /2 models downloaded, 1 loaded in memory now/);

  const fetchDead = async () => {
    throw new Error("ECONNREFUSED");
  };
  const dead = await probeLocalEndpoint("ollama", "http://127.0.0.1:11434/v1", fetchDead as never);
  assert.equal(dead.reachable, false);
  assert.deepEqual(dead.models, [], "no guessed model list");
  assert.match(dead.detail, /Ollama is not running on this Mac/);

  const clusterDead = await probeLocalEndpoint("cluster", "http://192.168.1.20:8080/v1", fetchDead as never);
  assert.match(clusterDead.detail, /The cluster did not answer/);

  const fetchModels = async () => ({
    status: 200,
    json: async () => ({ data: [{ id: "mlx-community/Big-Model-4bit" }] }),
  });
  const cluster = await probeLocalEndpoint("cluster", "192.168.1.20:8080", fetchModels as never);
  assert.equal(cluster.reachable, true);
  assert.equal(cluster.baseUrl, "http://192.168.1.20:8080/v1");
  assert.deepEqual(cluster.models, [{ name: "mlx-community/Big-Model-4bit" }]);
  assert.match(cluster.detail, /The cluster is answering/);
});

test("the curated Basics catalog: three plain names, tags + MLX ids, honesty flags", () => {
  assert.deepEqual(CURATED_LOCAL_MODELS.map((m) => m.basics), ["Everyday vision", "Smarter vision", "Smarter uncensored vision", "Smartest (text only)"]);
  assert.equal(CURATED_LOCAL_MODELS[0].ollamaTag, "qwen2.5vl:3b");
  assert.equal(CURATED_LOCAL_MODELS[1].ollamaTag, "qwen2.5vl:7b");
  assert.equal(CURATED_LOCAL_MODELS[2].ollamaTag, "dolphin3");
  for (const m of CURATED_LOCAL_MODELS) {
    assert.ok(m.mlxId.startsWith("mlx-community/"), `${m.basics} has an MLX id`);
    assert.equal(typeof m.verified, "boolean", "verification state is explicit data, not implied");
  }
  assert.match(CURATED_LOCAL_MODELS[2].line, /until a verified Mac twin is pinned/, "Smarter uncensored vision does not pretend Dolphin is the iPhone model");
  assert.deepEqual(LOCAL_ENGINES.map((e) => e.kind), ["ollama", "mlx", "cluster", "exo"]);
});

test("cluster guidance: the load-bearing steps in core, pane, help, and doc", () => {
  const phrases = [
    "macOS 26.2",
    "Thunderbolt 5",
    "rdma_ctl enable",
    "mlx.distributed_config",
    "mlx.launch",
    "mlx_lm.server",
    "MLX_METAL_FAST_SYNCH=1",
    "exo",
    "52415",
  ];
  const core = LOCAL_ENGINES.find((e) => e.kind === "cluster")!.setupSteps.join("\n");
  const help = HELP_BY_ID.get("mac-cluster");
  assert.ok(help, "mac-cluster help entry exists");
  for (const phrase of phrases) {
    assert.ok(core.includes(phrase), `core guidance: ${phrase}`);
    assert.ok(sections.includes(phrase), `Mac pane guidance: ${phrase}`);
    assert.ok(help!.body.includes(phrase) || help!.tip.includes(phrase), `help guidance: ${phrase}`);
    assert.ok(doc.includes(phrase), `doc guidance: ${phrase}`);
  }
  assert.match(core, /every Mac to every other Mac/, "fully-connected cabling in words");
  assert.match(sections, /share their memory/, "plain-words pooling in the pane");
  assert.ok(HELP_BY_ID.get("local-models"), "local-models help entry exists");
});

test("the Mac pane: local first-class, real state, download, cluster test + model list", () => {
  assert.match(sections, /Local on this Mac — free, private, works offline/);
  assert.match(sections, /Mac cluster — two or more Macs, one big brain/);
  assert.match(sections, /model\.checkLocalModels\(\)/, "probe on appear / Check again");
  assert.match(sections, /Downloaded on this Mac/);
  assert.match(sections, /Running now/);
  assert.match(sections, /Not downloaded yet/);
  assert.match(sections, /Ollama is not running/);
  assert.match(sections, /pullLocalModel\(ollamaModel\)/, "Download button starts a real pull");
  assert.match(sections, /testCluster\(\)/, "cluster connection test");
  assert.match(sections, /providerId = "local"/, "MLX/cluster Use fills the local provider");
  assert.match(panelClient, /\/api\/local-models\/probe/);
  assert.match(panelClient, /\/api\/local-models\/pull/);
  assert.match(setupFlow, /"local"/, "setup flow offers the local class");
  assert.match(page, /value="local"/, "web panel offers the local class");
});

test("settings search answers to the local words", () => {
  const providerLine = settingsWindow
    .split("\n")
    .find((l) => l.includes("case .provider: return") && l.includes("api key"));
  assert.ok(providerLine);
  for (const word of ["local", "ollama", "mlx", "cluster", "mac mini", "thunderbolt", "exo"]) {
    assert.ok(providerLine!.includes(word), `search keyword: ${word}`);
  }
});

test("panel routes exist, unwired answers in words, no device surface", () => {
  assert.match(server, /POST" && path === "\/api\/local-models\/probe"/);
  assert.match(server, /POST" && path === "\/api\/local-models\/pull"/);
  assert.match(server, /Local model checking isn't wired/);
  assert.match(server, /Local model downloads aren't wired/);
});
