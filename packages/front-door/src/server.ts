/**
 * The Front Door's MCP server surface (Front Door spec §3a).
 *
 * Streamable HTTP — the transport the current published MCP spec
 * (revision 2025-11-25) defines for remote servers — served the
 * panel way: loopback by default; putting it on a wider interface
 * (the operator's Tailscale address, for their own devices) is an
 * explicit operator choice via GUS_FRONT_DOOR_HOST. Nothing is
 * exposed on a public interface in the self-hosted edition.
 *
 * Authentication is at the door, before the protocol: every request
 * must carry `Authorization: Bearer <gateway token>` resolving to a
 * delegate identity. Unknown or revoked tokens are refused with a
 * plain-words 401 before any MCP message is read — no tool list, no
 * initialize, nothing.
 *
 * Stateless per request (a fresh SDK server + transport per POST),
 * the SDK's own pattern for stateless streamable HTTP: the gateway
 * holds no session state of its own, so there is nothing to leak
 * between delegates.
 *
 * The SDK is loaded lazily (see upstream.ts) — importing this
 * module never touches it.
 */
import { createServer, type IncomingMessage, type Server, type ServerResponse } from "node:http";
import { GUS_VERSION } from "@gus/shared";
import type { FrontDoor } from "./gateway.js";

const MAX_BODY_BYTES = 4 * 1024 * 1024;

export class FrontDoorServer {
  private server?: Server;
  private boundPort?: number;

  constructor(
    private door: FrontDoor,
    private opts: {
      host?: string;
      port?: number;
      onError?: (e: Error) => void;
    },
  ) {}

  get port(): number | undefined {
    return this.boundPort;
  }

  get host(): string {
    return this.opts.host ?? "127.0.0.1";
  }

  /** The MCP endpoint URL as a client config should name it. */
  get url(): string {
    return `http://${this.host}:${this.boundPort ?? this.opts.port ?? 8732}/mcp`;
  }

  async start(): Promise<void> {
    if (this.server) return;
    const server = createServer((req, res) => {
      void this.handle(req, res).catch((e) => {
        try {
          res.writeHead(500, { "content-type": "application/json" });
          res.end(
            JSON.stringify({
              jsonrpc: "2.0",
              error: { code: -32603, message: `front door error: ${e instanceof Error ? e.message : String(e)}` },
              id: null,
            }),
          );
        } catch {
          /* socket already gone */
        }
      });
    });
    this.server = server;
    await new Promise<void>((resolve) => {
      server.once("error", (e) => {
        this.opts.onError?.(e);
        resolve();
      });
      server.listen(this.opts.port ?? 8732, this.host, () => {
        const addr = server.address();
        this.boundPort = typeof addr === "object" && addr ? addr.port : undefined;
        resolve();
      });
    });
  }

  async stop(): Promise<void> {
    const server = this.server;
    this.server = undefined;
    if (server) {
      await new Promise<void>((resolve) => {
        server.close(() => resolve());
        // Force-drain keep-alive sockets (a delegate's idle
        // connection must not hold the gateway's shutdown open).
        server.closeAllConnections();
      });
    }
    await this.door.close();
  }

  private refuse401(res: ServerResponse): void {
    res.writeHead(401, { "content-type": "application/json" });
    res.end(
      JSON.stringify({
        jsonrpc: "2.0",
        error: {
          code: -32001,
          message:
            "This GUS Front Door doesn't know that token. Ask the operator for a current gateway token.",
        },
        id: null,
      }),
    );
  }

  private async readBody(req: IncomingMessage): Promise<unknown> {
    const chunks: Buffer[] = [];
    let total = 0;
    for await (const chunk of req) {
      const buf = chunk as Buffer;
      total += buf.length;
      if (total > MAX_BODY_BYTES) throw new Error("request body too large");
      chunks.push(buf);
    }
    if (total === 0) return undefined;
    return JSON.parse(Buffer.concat(chunks).toString("utf8"));
  }

  private async handle(req: IncomingMessage, res: ServerResponse): Promise<void> {
    const url = new URL(req.url ?? "/", "http://front-door.local");
    if (url.pathname !== "/mcp") {
      res.writeHead(404, { "content-type": "application/json" });
      res.end(JSON.stringify({ ok: false, detail: "the Front Door serves MCP at /mcp" }));
      return;
    }
    // Auth BEFORE the protocol: no token, no initialize, no list.
    const auth = req.headers.authorization ?? "";
    const token = auth.startsWith("Bearer ") ? auth.slice("Bearer ".length).trim() : "";
    const delegate = token ? this.door.authenticate(token) : null;
    if (!delegate) {
      this.refuse401(res);
      return;
    }

    const body = req.method === "POST" ? await this.readBody(req) : undefined;

    const { Server: SdkServer } = (await import(
      "@modelcontextprotocol/sdk/server/index.js"
    )) as unknown as {
      Server: new (
        info: { name: string; version: string },
        opts: { capabilities: Record<string, unknown> },
      ) => {
        setRequestHandler(schema: unknown, handler: (req: never) => Promise<unknown>): void;
        connect(transport: unknown): Promise<void>;
        close(): Promise<void>;
      };
    };
    const { StreamableHTTPServerTransport } = (await import(
      "@modelcontextprotocol/sdk/server/streamableHttp.js"
    )) as unknown as {
      StreamableHTTPServerTransport: new (opts: {
        sessionIdGenerator: undefined;
      }) => {
        handleRequest(req: IncomingMessage, res: ServerResponse, body: unknown): Promise<void>;
        close(): Promise<void>;
      };
    };
    const types = (await import("@modelcontextprotocol/sdk/types.js")) as unknown as {
      ListToolsRequestSchema: unknown;
      CallToolRequestSchema: unknown;
    };

    const server = new SdkServer(
      { name: "gus-front-door", version: GUS_VERSION },
      { capabilities: { tools: {} } },
    );
    server.setRequestHandler(types.ListToolsRequestSchema, async () => ({
      tools: await this.door.listTools(),
    }));
    server.setRequestHandler(types.CallToolRequestSchema, async (request: {
      params: { name: string; arguments?: Record<string, unknown> };
    }) => this.door.callTool(delegate.name, request.params.name, request.params.arguments ?? {}));

    const transport = new StreamableHTTPServerTransport({ sessionIdGenerator: undefined });
    res.on("close", () => {
      void transport.close().catch(() => {});
      void server.close().catch(() => {});
    });
    await server.connect(transport);
    await transport.handleRequest(req, res, body);
  }
}
