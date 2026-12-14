/**
 * Local models on this Mac + Mac cluster (v0.90.9).
 *
 * The iPhone has had first-class on-device brains for a long
 * time; the Mac had Ollama buried in the provider list. This
 * module is the core half of making local a first-class Mac
 * choice, especially on newer Mac minis that run local models
 * very well:
 *
 *   - Two local engines on one Mac: Ollama (the easy door —
 *     install the app, pull a model, done) and MLX
 *     (mlx_lm.server — Apple's own framework, faster on Apple
 *     silicon, a Terminal install).
 *   - One cluster door: two or more Macs sharing their memory
 *     to run a model too big for any one of them — MLX
 *     distributed over Thunderbolt 5 RDMA (macOS 26.2+), or
 *     exo over the ordinary network. GUS does NOT implement
 *     RDMA/JACCL or exo's sharding: it guides the setup in
 *     plain words and connects to the finished endpoint.
 *
 * Every door ends at the same place: an OpenAI-compatible
 * endpoint on the operator's own machine(s), no key, $0,
 * through the existing provider plumbing — provider "ollama"
 * for Ollama itself, provider "local" for MLX / cluster / exo
 * (same OpenAI-compatible class, honest label, key not
 * required, native tools off unless the operator pins them).
 *
 * Detection is never faked: probeLocalEndpoint asks the real
 * endpoint (Ollama /api/tags + /api/ps; the OpenAI-compatible
 * /v1/models for MLX/exo/cluster) and an unreachable endpoint
 * answers "not running" in plain words, with no guessed
 * model list.
 */
import type { ProviderConfig } from "./providers.js";

export type LocalEngineKind = "ollama" | "mlx" | "cluster" | "exo";

export interface LocalEnginePreset {
  kind: LocalEngineKind;
  /** Plain-words name for the pane. */
  name: string;
  /** The OpenAI-compatible base GUS talks to by default. For
   *  the cluster there is no default host — the head Mac's
   *  address is the operator's to type — so this is the shape
   *  of the address, shown as the field's prompt. */
  defaultBaseUrl: string;
  /** One plain sentence: what this door is. */
  line: string;
  /** Guided setup, plain words, one step per line. The Mac
   *  pane and the help registry carry the same steps; the
   *  promise suite pins the load-bearing phrases in all
   *  three places so they cannot drift apart silently. */
  setupSteps: string[];
}

export const LOCAL_ENGINES: LocalEnginePreset[] = [
  {
    kind: "ollama",
    name: "Ollama on this Mac",
    defaultBaseUrl: "http://127.0.0.1:11434/v1",
    line: "The easy door: a free app that downloads models and runs them on this Mac. Nothing you type leaves the machine, and it costs $0.",
    setupSteps: [
      "Install Ollama from ollama.com and open it once — it then runs quietly in the background.",
      "Download a brain below (or in Terminal: ollama pull qwen2.5vl:3b). The download happens once; after that it works offline.",
      "Press Check again — GUS asks Ollama what it has downloaded and what is running right now, then Use this brain and Save.",
    ],
  },
  {
    kind: "mlx",
    name: "MLX on this Mac",
    defaultBaseUrl: "http://127.0.0.1:8080/v1",
    line: "Apple's own model framework — usually the fastest way to run a model on Apple silicon, and the same engine a Mac cluster uses. A Terminal install.",
    setupSteps: [
      "In Terminal: pip install mlx-lm (needs Python 3.10 or newer).",
      "Start the server: mlx_lm.server --model mlx-community/Qwen2.5-VL-3B-Instruct-4bit — the first start downloads the model from Hugging Face, later starts are instant.",
      "Leave that Terminal window open while you use it, press Check again, then Use this brain and Save. No key: it only listens on this Mac.",
    ],
  },
  {
    kind: "cluster",
    name: "Mac cluster — two or more Macs, one big brain",
    defaultBaseUrl: "http://<head-mac>:8080/v1",
    line: "Two or more Mac minis (or other Macs) pool their memory over a Thunderbolt cable and run one model too big for any single Mac. GUS guides the setup and connects to the result — the pooling itself is Apple's MLX, not GUS.",
    setupSteps: [
      "What you need: every Mac on macOS 26.2 or newer, every Mac with Thunderbolt 5, and Thunderbolt cables connecting every Mac to every other Mac (with two Macs, one cable).",
      "On each Mac, once: restart into Recovery, open Terminal there, and run: rdma_ctl enable — this switches on the fast Mac-to-Mac link (RDMA over Thunderbolt 5). Restart normally after.",
      "On each Mac: pip install mlx-lm, then build the cluster file once with mlx.distributed_config (it writes the hostfile naming every Mac).",
      "Start the brain from the head Mac, wrapping the server in the cluster launcher: MLX_METAL_FAST_SYNCH=1 mlx.launch mlx_lm.server --model <the big model> — the model is split across the Macs, so their memory adds up.",
      "Type the head Mac's address below (it looks like http://192.168.1.20:8080/v1, or the Mac's name), press Test connection, pick the model it lists, then Use this brain and Save. No key — it is your own machines.",
      "No Thunderbolt 5? exo is the network alternative: it pools Macs over your ordinary network instead (slower, works on more hardware). Run exo on each Mac, then point the address below at http://<head-mac>:52415/v1 and test the same way.",
    ],
  },
  {
    kind: "exo",
    name: "exo — Macs pooled over the network",
    defaultBaseUrl: "http://127.0.0.1:52415/v1",
    line: "Pools Macs over your ordinary network — no Thunderbolt 5 needed, slower than the cable. GUS connects to exo's endpoint the same way it connects to a cluster.",
    setupSteps: [
      "Install and start exo on each Mac (exo runs the model split across them).",
      "Point the cluster address at the head Mac: http://<head-mac>:52415/v1, press Test connection, pick the model, Use this brain, Save.",
    ],
  },
];

export function localEnginePreset(kind: LocalEngineKind): LocalEnginePreset {
  return LOCAL_ENGINES.find((e) => e.kind === kind) ?? LOCAL_ENGINES[0];
}

export interface CuratedLocalModel {
  /** The Basics plain name this is the Mac twin of. */
  basics: "Everyday vision" | "Smarter vision" | "Smarter uncensored vision" | "Smartest (text only)";
  line: string;
  /** Ollama tag (ollama pull <tag>). */
  ollamaTag: string;
  /** MLX / Hugging Face model id (mlx_lm.server --model <id>). */
  mlxId: string;
  /** Approximate download size, plain words. */
  sizeNote: string;
  sees: boolean;
  /** False = the tag/id follows the publisher's naming pattern
   *  but was not verified against the live registry from this
   *  build environment; the pane still offers it, and a wrong
   *  name fails loudly at pull/load time, never silently. */
  verified: boolean;
}

/** The Basics lineup as Mac local models — the same four
 *  plain names as the iPhone, the actual model in small print.
 *  Everyday/Smarter are the v0.90.8 Ollama tags; the MLX ids
 *  are mlx-community's 4-bit conversions of the same Qwen2.5-VL
 *  models; the iPhone's Smarter vision is a different model
 *  behind the same plain name (Qwen3-VL 8B at IQ3_M since
 *  v0.92.11, sized to fit a phone). Smarter uncensored
 *  vision on the Mac is Dolphin (the well-known uncensored
 *  line, text only) — the iPhone's abliterated Qwen3-VL 8B
 *  pair has no verified Ollama/MLX twin pinned yet, and
 *  the card says so. */
export const CURATED_LOCAL_MODELS: CuratedLocalModel[] = [
  {
    basics: "Everyday vision",
    line: "The everyday brain — chats with you and can see. Start here.",
    ollamaTag: "qwen2.5vl:3b",
    mlxId: "mlx-community/Qwen2.5-VL-3B-Instruct-4bit",
    sizeNote: "about 3.2 GB",
    sees: true,
    verified: false,
  },
  {
    basics: "Smarter vision",
    line: "The bigger brain — chats and sees, thinks harder, slower. Requires download. On this Mac it runs the 7B; the iPhone\u2019s same-named card is the 8B squeezed to fit a phone. A Mac mini with 24 GB or more runs it comfortably.",
    ollamaTag: "qwen2.5vl:7b",
    mlxId: "mlx-community/Qwen2.5-VL-7B-Instruct-4bit",
    sizeNote: "about 6 GB",
    sees: true,
    verified: false,
  },
  {
    basics: "Smarter uncensored vision",
    line: "The uncensored one — tuned to almost never refuse a topic. On the iPhone this slot is Qwen3-VL 8B abliterated and sees photos; on the Mac the card runs Dolphin, text only, until a verified Mac twin is pinned.",
    ollamaTag: "dolphin3",
    mlxId: "mlx-community/dolphin-2.9.4-llama3.1-8b-4bit",
    sizeNote: "about 5 GB",
    sees: false,
    verified: false,
  },
  {
    basics: "Smartest (text only)",
    line: "The larger brain — thinks harder, slower. You lose vision to get more smartness — text only, cannot see photos. Requires download.",
    ollamaTag: "llama3.1:8b",
    mlxId: "mlx-community/Meta-Llama-3.1-8B-Instruct-4bit",
    sizeNote: "about 5 GB",
    sees: false,
    verified: false,
  },
];

/** Normalize an operator-typed local endpoint into the
 *  OpenAI-compatible base GUS stores: scheme required (http
 *  assumed when the operator typed a bare host:port — these
 *  are the operator's own machines), no trailing slash, and
 *  the /v1 suffix the OpenAI-compatible shape expects when no
 *  path was given. Returns null for anything that is not an
 *  http(s) address — a bad address is refused in words by the
 *  caller, never stored half-parsed. */
export function normalizeLocalBaseUrl(raw: string): string | null {
  let s = raw.trim();
  if (!s) return null;
  if (!/^[a-z][a-z0-9+.-]*:\/\//i.test(s)) s = `http://${s}`;
  let url: URL;
  try {
    url = new URL(s);
  } catch {
    return null;
  }
  if (url.protocol !== "http:" && url.protocol !== "https:") return null;
  if (!url.hostname) return null;
  const path = url.pathname.replace(/\/+$/, "");
  url.pathname = path === "" ? "/v1" : path;
  url.search = "";
  url.hash = "";
  return url.toString().replace(/\/+$/, "");
}

/** The provider config a local choice saves. Ollama keeps its
 *  own provider id (existing installs, honest label); MLX,
 *  cluster, and exo ride the "local" class — the same
 *  OpenAI-compatible plumbing, no key required, $0. A default
 *  endpoint is stored as no baseUrl at all for Ollama (the
 *  class default), so provider.json stays minimal; a cluster
 *  address is always the operator's own and always stored. */
export function localProviderConfig(
  kind: LocalEngineKind,
  model: string,
  baseUrlRaw?: string,
): ProviderConfig | null {
  const name = model.trim();
  if (!name) return null;
  const preset = localEnginePreset(kind);
  const base = baseUrlRaw ? normalizeLocalBaseUrl(baseUrlRaw) : null;
  if (baseUrlRaw && !base) return null;
  if (kind === "ollama") {
    return {
      provider: "ollama",
      model: name,
      baseUrl: base && base !== preset.defaultBaseUrl ? base : undefined,
    };
  }
  const effective = base ?? (kind === "cluster" ? null : preset.defaultBaseUrl);
  if (!effective) return null;
  return { provider: "local", model: name, baseUrl: effective };
}

export interface LocalModelInfo {
  name: string;
  /** Downloaded size on disk, when the engine reports it. */
  sizeBytes?: number;
  /** Memory it is holding while loaded/running, when reported. */
  memoryBytes?: number;
  /** Loaded and answering right now (Ollama /api/ps). */
  running?: boolean;
}

export interface LocalProbeResult {
  kind: LocalEngineKind;
  /** The normalized OpenAI-compatible base that was asked. */
  baseUrl: string;
  reachable: boolean;
  /** Downloaded (Ollama) or listed (MLX/exo/cluster) models. */
  models: LocalModelInfo[];
  /** The same answer in plain words — the pane shows this
   *  verbatim, so an unreachable endpoint reads as "not
   *  running", never as a spinner or a guess. */
  detail: string;
}

type FetchLike = (
  url: string,
  init?: { method?: string; headers?: Record<string, string>; body?: string; signal?: AbortSignal },
) => Promise<{ status: number; json: () => Promise<unknown> }>;

/** Ollama GET /api/tags — what is downloaded, with sizes. */
export function parseOllamaTags(json: unknown): LocalModelInfo[] {
  const models = (json as { models?: unknown })?.models;
  if (!Array.isArray(models)) return [];
  const out: LocalModelInfo[] = [];
  for (const m of models) {
    const name = (m as { name?: unknown })?.name;
    if (typeof name !== "string" || !name) continue;
    const size = (m as { size?: unknown })?.size;
    out.push({ name, sizeBytes: typeof size === "number" && size > 0 ? size : undefined });
  }
  return out;
}

/** Ollama GET /api/ps — what is loaded in memory right now. */
export function parseOllamaPs(json: unknown): LocalModelInfo[] {
  const models = (json as { models?: unknown })?.models;
  if (!Array.isArray(models)) return [];
  const out: LocalModelInfo[] = [];
  for (const m of models) {
    const name = (m as { name?: unknown })?.name;
    if (typeof name !== "string" || !name) continue;
    const size = (m as { size?: unknown })?.size;
    const vram = (m as { size_vram?: unknown })?.size_vram;
    out.push({
      name,
      running: true,
      memoryBytes:
        typeof vram === "number" && vram > 0 ? vram : typeof size === "number" && size > 0 ? size : undefined,
    });
  }
  return out;
}

/** OpenAI-compatible GET /v1/models — MLX, exo, and cluster
 *  endpoints list their model(s) this way. No sizes: the shape
 *  carries none, and GUS does not invent them. */
export function parseOpenAiModels(json: unknown): LocalModelInfo[] {
  const data = (json as { data?: unknown })?.data;
  if (!Array.isArray(data)) return [];
  const out: LocalModelInfo[] = [];
  for (const m of data) {
    const id = (m as { id?: unknown })?.id;
    if (typeof id === "string" && id) out.push({ name: id });
  }
  return out;
}

/** "3.2 GB" / "640 MB" — the size words the cards show. */
export function formatBytes(bytes: number | undefined): string | undefined {
  if (!bytes || bytes <= 0) return undefined;
  const gb = bytes / 1e9;
  if (gb >= 1) return `${gb.toFixed(1)} GB`;
  const mb = bytes / 1e6;
  if (mb >= 1) return `${Math.round(mb)} MB`;
  return `${Math.round(bytes / 1e3)} KB`;
}

const NOT_RUNNING: Record<LocalEngineKind, string> = {
  ollama:
    "Ollama is not running on this Mac — nothing answered. Install it from ollama.com (or open the Ollama app if it is installed), then check again.",
  mlx:
    "MLX is not running on this Mac — nothing answered. Start it in Terminal with mlx_lm.server (the steps above), leave that window open, then check again.",
  cluster:
    "The cluster did not answer at that address. Check the head Mac is awake, the cluster server is still running there (mlx.launch mlx_lm.server), and the address is the head Mac's — then test again.",
  exo:
    "exo did not answer at that address. Check exo is running on the head Mac and the address ends in :52415/v1, then test again.",
};

/** Ask a local endpoint what it has — the detection the pane
 *  renders. Ollama is asked both questions (downloaded +
 *  running, merged by name); MLX/exo/cluster list their
 *  models. Any failure — refused, timeout, a non-200, junk —
 *  is "not running" in plain words with an empty list: the
 *  pane never shows a model the endpoint did not name. */
export async function probeLocalEndpoint(
  kind: LocalEngineKind,
  baseUrlRaw: string,
  fetchFn: FetchLike = fetch as FetchLike,
  timeoutMs = 4_000,
): Promise<LocalProbeResult> {
  const base = normalizeLocalBaseUrl(baseUrlRaw);
  if (!base) {
    return {
      kind,
      baseUrl: baseUrlRaw.trim(),
      reachable: false,
      models: [],
      detail: "That doesn't look like an address — nothing was tested. Local addresses look like http://127.0.0.1:11434/v1, or the head Mac's name or number for a cluster.",
    };
  }
  const get = async (url: string): Promise<unknown | null> => {
    try {
      const res = await fetchFn(url, { signal: AbortSignal.timeout(timeoutMs) });
      if (res.status !== 200) return null;
      return await res.json().catch(() => null);
    } catch {
      return null;
    }
  };
  if (kind === "ollama") {
    const root = base.replace(/\/v1$/, "");
    const tags = await get(`${root}/api/tags`);
    if (tags === null) {
      return { kind, baseUrl: base, reachable: false, models: [], detail: NOT_RUNNING.ollama };
    }
    const downloaded = parseOllamaTags(tags);
    const ps = await get(`${root}/api/ps`);
    const running = ps === null ? [] : parseOllamaPs(ps);
    const byName = new Map(downloaded.map((m) => [m.name, m]));
    for (const r of running) {
      const existing = byName.get(r.name);
      if (existing) {
        existing.running = true;
        existing.memoryBytes = r.memoryBytes;
      } else {
        byName.set(r.name, r);
      }
    }
    const models = [...byName.values()];
    const runningCount = models.filter((m) => m.running).length;
    return {
      kind,
      baseUrl: base,
      reachable: true,
      models,
      detail:
        models.length === 0
          ? "Ollama is running on this Mac, but no brain is downloaded yet — download one below."
          : `Ollama is running on this Mac: ${models.length} model${models.length === 1 ? "" : "s"} downloaded${runningCount ? `, ${runningCount} loaded in memory now` : ""}.`,
    };
  }
  const listed = await get(`${base}/models`);
  if (listed === null) {
    return { kind, baseUrl: base, reachable: false, models: [], detail: NOT_RUNNING[kind] };
  }
  const models = parseOpenAiModels(listed);
  const who = kind === "cluster" ? "The cluster" : kind === "exo" ? "exo" : "MLX";
  return {
    kind,
    baseUrl: base,
    reachable: true,
    models,
    detail:
      models.length === 0
        ? `${who} answered, but lists no model yet — start it with a model (the steps above), then test again.`
        : `${who} is answering with ${models.length} model${models.length === 1 ? "" : "s"}: ${models.map((m) => m.name).join(", ")}.`,
  };
}
