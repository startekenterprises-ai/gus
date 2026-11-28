/**
 * Front Door upstreams (Front Door spec §3b) — step 1.
 *
 * The operator registers upstream MCP servers in a state file,
 * `<state>/front-door.json`:
 *
 *   { "upstreams": [
 *       { "id": "docs", "command": "npx", "args": ["-y", "some-mcp-server"],
 *         "env": { "SOME_KEY": "…" } } ] }
 *
 * Step 1 proxies exactly ONE upstream (the first registration);
 * further registrations are reported in status, not connected.
 * Upstreams are local stdio servers — the shape local MCP servers
 * ship in. The gateway connects as an MCP client over stdio using
 * the official SDK (@modelcontextprotocol/sdk, pinned; protocol
 * revision negotiated at initialize — the SDK's current revision
 * is 2025-11-25).
 *
 * Registration scanning: when a registration's args point at a
 * directory on this machine, that tree is skill-scanned with the
 * existing scanner (packages/gate/src/scanner) before the upstream
 * is ever connected; a do_not_install verdict refuses the
 * registration. The upstream's env values are the operator's own
 * on-device config — they are passed to the child process and
 * nowhere else: never logged, never receipted, never in a snippet.
 *
 * The SDK is loaded LAZILY (dynamic import inside connect), the
 * bundled-Kokoro pattern: a deployment whose payload lacks the
 * SDK (the sandbox pack) loads this module fine and reports the
 * Front Door unavailable instead of crashing the control plane.
 */
import { existsSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { scanSkillTree, type SkillScanResult } from "@gus/gate";
import { GUS_VERSION } from "@gus/shared";

export interface UpstreamConfig {
  id: string;
  command: string;
  args: string[];
  env: Record<string, string>;
}

export interface UpstreamRegistration {
  config: UpstreamConfig;
  /** Skill-scan results for any arg that is a directory on disk. */
  scans: { path: string; result: SkillScanResult }[];
  /** Set when the registration itself is refused (bad shape, or a
   *  do_not_install scan verdict) — the upstream is never connected. */
  refused?: string;
}

/** Tool shape the gateway mediates — the subset of the MCP Tool
 *  type the Front Door reads (name, schema, annotations). */
export interface McpToolDef {
  name: string;
  description?: string;
  inputSchema: Record<string, unknown>;
  annotations?: {
    readOnlyHint?: boolean;
    destructiveHint?: boolean;
    idempotentHint?: boolean;
    openWorldHint?: boolean;
  };
}

export interface McpCallResult {
  content?: unknown[];
  isError?: boolean;
  [k: string]: unknown;
}

const ID_SHAPE = /^[a-zA-Z0-9][a-zA-Z0-9_-]*$/;

export function loadUpstreamRegistrations(stateDir: string): UpstreamRegistration[] {
  let parsed: { upstreams?: unknown } | null = null;
  try {
    const raw = readFileSync(join(stateDir, "front-door.json"), "utf8");
    parsed = JSON.parse(raw) as { upstreams?: unknown };
  } catch {
    /* absent or malformed → no upstreams registered */
    return [];
  }
  const list = Array.isArray(parsed?.upstreams) ? parsed.upstreams : [];
  const out: UpstreamRegistration[] = [];
  for (const item of list) {
    const u = item as Partial<UpstreamConfig> | null;
    if (!u || typeof u.command !== "string" || !u.command) continue;
    const id = typeof u.id === "string" ? u.id : "";
    const config: UpstreamConfig = {
      id,
      command: u.command,
      args: Array.isArray(u.args) ? u.args.filter((a): a is string => typeof a === "string") : [],
      env:
        u.env && typeof u.env === "object"
          ? Object.fromEntries(
              Object.entries(u.env).filter(([, v]) => typeof v === "string") as [string, string][],
            )
          : {},
    };
    const reg: UpstreamRegistration = { config, scans: [] };
    // "__" is the namespacing separator (gateway.ts) — an id that
    // carried it would make tool names ambiguous, so it is refused
    // at registration rather than mis-parsed at call time.
    if (!ID_SHAPE.test(id) || id.includes("__")) {
      reg.refused = `upstream id "${id}" is not usable (letters, digits, "-" and "_" only, no "__")`;
      out.push(reg);
      continue;
    }
    for (const arg of config.args) {
      try {
        if (existsSync(arg) && statSync(arg).isDirectory()) {
          const result = scanSkillTree(arg);
          reg.scans.push({ path: arg, result });
          if (result.verdict === "do_not_install") {
            reg.refused =
              `the skill scan of ${arg} says do_not_install (${result.findings.length} finding(s)) — ` +
              `this upstream is refused until the operator reviews it`;
          }
        }
      } catch {
        /* an unreadable arg path is the upstream's problem at spawn
           time, not a registration verdict */
      }
    }
    out.push(reg);
  }
  return out;
}

/** Structural minimum of the SDK client surface the gateway uses —
 *  the real objects come from the lazily loaded SDK. */
interface SdkClientLike {
  connect(transport: unknown): Promise<void>;
  listTools(): Promise<{ tools: McpToolDef[] }>;
  callTool(params: { name: string; arguments: Record<string, unknown> }): Promise<McpCallResult>;
  close(): Promise<void>;
}

export class UpstreamConnection {
  private client?: SdkClientLike;
  private connecting?: Promise<void>;
  private toolsCache?: McpToolDef[];
  /** Why the last connect failed, in plain words (no env, no args
   *  beyond the command name — safe for status surfaces). */
  lastError?: string;

  constructor(private config: UpstreamConfig) {}

  get id(): string {
    return this.config.id;
  }

  get connected(): boolean {
    return this.client !== undefined;
  }

  async ensureConnected(): Promise<void> {
    if (this.client) return;
    if (!this.connecting) {
      this.connecting = this.connect().finally(() => {
        this.connecting = undefined;
      });
    }
    return this.connecting;
  }

  private async connect(): Promise<void> {
    let ClientCtor: new (
      info: { name: string; version: string },
      opts: { capabilities: Record<string, unknown> },
    ) => SdkClientLike;
    let StdioTransportCtor: new (opts: {
      command: string;
      args: string[];
      env: Record<string, string>;
    }) => unknown;
    let defaultEnv: () => Record<string, string>;
    try {
      const clientMod = (await import("@modelcontextprotocol/sdk/client/index.js")) as {
        Client: typeof ClientCtor;
      };
      const stdioMod = (await import("@modelcontextprotocol/sdk/client/stdio.js")) as {
        StdioClientTransport: typeof StdioTransportCtor;
        getDefaultEnvironment: () => Record<string, string>;
      };
      ClientCtor = clientMod.Client;
      StdioTransportCtor = stdioMod.StdioClientTransport;
      defaultEnv = stdioMod.getDefaultEnvironment;
    } catch (e) {
      this.lastError = `the MCP SDK is not available in this deployment (${e instanceof Error ? e.message : String(e)})`;
      throw new Error(this.lastError);
    }
    const transport = new StdioTransportCtor({
      command: this.config.command,
      args: this.config.args,
      // The upstream's env rides on top of the safe default
      // environment — and goes to the child process only.
      env: { ...defaultEnv(), ...this.config.env },
    });
    const client = new ClientCtor(
      { name: "gus-front-door", version: GUS_VERSION },
      { capabilities: {} },
    );
    try {
      await client.connect(transport);
    } catch (e) {
      this.lastError = `could not start or reach the upstream "${this.config.id}" (${e instanceof Error ? e.message : String(e)})`;
      throw new Error(this.lastError);
    }
    this.client = client;
    this.lastError = undefined;
  }

  async listTools(): Promise<McpToolDef[]> {
    await this.ensureConnected();
    if (!this.toolsCache) {
      const res = await this.client!.listTools();
      this.toolsCache = res.tools;
    }
    return this.toolsCache;
  }

  async callTool(name: string, args: Record<string, unknown>): Promise<McpCallResult> {
    await this.ensureConnected();
    return this.client!.callTool({ name, arguments: args });
  }

  async close(): Promise<void> {
    try {
      await this.client?.close();
    } catch {
      /* a dead child is already closed for our purposes */
    }
    this.client = undefined;
    this.toolsCache = undefined;
  }
}
