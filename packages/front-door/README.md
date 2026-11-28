# @gus/front-door

The Front Door (spec: `gus-front-door-mcp-gateway-spec-2026-11-28.md`,
"Don't switch. Plug in."): GUS as a Shield-gated MCP gateway. Agents
the operator already runs connect *through* GUS; every tool call and
tool result is Shield-scanned both ways, classified by the existing
policy classifier, and receipted into the control plane's existing
record family (gate.jsonl + receipts.jsonl).

Step 1 (v0.51.0): one operator-registered upstream MCP server
(stdio, `<state>/front-door.json`) proxied end-to-end over streamable
HTTP (loopback by default), per-delegate gateway tokens
(`<state>/front-door-tokens.json`, hashed at rest, issued from the
panel), READ-ONLY tools only — anything not marked read-only by its
server is refused in plain words, on the receipt. No allowances yet
(step 2), no model gateway (step 3).

Built on the official MCP SDK (@modelcontextprotocol/sdk, pinned;
protocol revision 2025-11-25), loaded lazily so a deployment without
the SDK payload reports the Front Door unavailable instead of
failing to start.
