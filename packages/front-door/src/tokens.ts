/**
 * Front Door gateway tokens (Front Door spec §3a).
 *
 * The delegates model (control-plane/src/delegates.ts) knows WHO a
 * principal is by channel sender id. The Front Door needs the same
 * idea for MCP clients, which have no channel: each connecting agent
 * gets its own token, issued by the operator, and a token maps to
 * exactly one delegate identity (a name — the client it belongs to).
 * Same roles, new credential type: a gateway token is a DELEGATE
 * credential. It can ask GUS to mediate tool calls; it is not the
 * operator, and nothing about it widens what a delegate may do.
 *
 * Storage discipline mirrors the rest of the control plane:
 *   - the file is operator state (`front-door-tokens.json`, 0600);
 *   - only the sha256 HASH of each token is stored — a leaked state
 *     file does not leak a usable credential;
 *   - the raw token exists exactly once: in the return value of
 *     issue(), handed to the operator through the panel so they can
 *     put it in the client's environment. It is never logged, never
 *     placed in a receipt, never rendered into a config snippet
 *     (snippets reference the env var, §3e);
 *   - the file is re-read on every authenticate(), so an issue or
 *     revocation from the panel lands on the very next request —
 *     no restart, same as delegates.json.
 */
import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import { chmodSync, existsSync, readFileSync, writeFileSync } from "node:fs";

export interface GatewayDelegateRecord {
  name: string;
  /** sha256 hex of the token. The token itself is never stored. */
  tokenHash: string;
  createdAt: number;
  revoked?: boolean;
}

interface TokenFile {
  delegates: GatewayDelegateRecord[];
}

const TOKEN_PREFIX = "gus_fd_";

function sha256Hex(text: string): string {
  return createHash("sha256").update(text, "utf8").digest("hex");
}

export class GatewayTokenStore {
  constructor(private filePath: string) {}

  private load(): TokenFile {
    try {
      if (existsSync(this.filePath)) {
        const raw = JSON.parse(readFileSync(this.filePath, "utf8")) as Partial<TokenFile> | null;
        if (raw && Array.isArray(raw.delegates)) {
          return {
            delegates: raw.delegates.filter(
              (d): d is GatewayDelegateRecord =>
                !!d && typeof d.name === "string" && typeof d.tokenHash === "string",
            ),
          };
        }
      }
    } catch {
      /* malformed → no delegates; every token is refused */
    }
    return { delegates: [] };
  }

  private save(file: TokenFile): void {
    writeFileSync(this.filePath, JSON.stringify(file, null, 2) + "\n", { mode: 0o600 });
    try {
      chmodSync(this.filePath, 0o600);
    } catch {
      /* mode was set at creation; a chmod race must not lose the write */
    }
  }

  /**
   * Issue a token for a delegate name. Returns the raw token ONCE —
   * the caller (the panel, for the operator's eyes) is the only
   * place it ever appears. Re-issuing for a name that already has a
   * live token refuses: revoke first, so a name never has two live
   * credentials and an accidental re-issue can't orphan the old one
   * in some client's env.
   */
  issue(name: string): { token: string; record: GatewayDelegateRecord } {
    const clean = name.trim();
    if (!clean) throw new Error("a delegate name is required");
    const file = this.load();
    const live = file.delegates.find((d) => d.name === clean && !d.revoked);
    if (live) {
      throw new Error(
        `"${clean}" already has a live gateway token — revoke it before issuing a new one`,
      );
    }
    const token = TOKEN_PREFIX + randomBytes(24).toString("hex");
    const record: GatewayDelegateRecord = {
      name: clean,
      tokenHash: sha256Hex(token),
      createdAt: Date.now(),
    };
    file.delegates.push(record);
    this.save(file);
    return { token, record };
  }

  /** Revoke by delegate name. Returns true when a live record moved. */
  revoke(name: string): boolean {
    const file = this.load();
    const rec = file.delegates.find((d) => d.name === name && !d.revoked);
    if (!rec) return false;
    rec.revoked = true;
    this.save(file);
    return true;
  }

  /**
   * Resolve a presented token to its delegate identity, or null.
   * Unknown, malformed, and revoked tokens all resolve to null —
   * the caller refuses before any tool list is served, and the
   * refusal does not say which case it was.
   */
  authenticate(token: string): { name: string } | null {
    if (typeof token !== "string" || !token.startsWith(TOKEN_PREFIX)) return null;
    const presented = Buffer.from(sha256Hex(token), "hex");
    for (const rec of this.load().delegates) {
      if (rec.revoked) continue;
      const stored = Buffer.from(rec.tokenHash, "hex");
      if (stored.length === presented.length && timingSafeEqual(stored, presented)) {
        return { name: rec.name };
      }
    }
    return null;
  }

  /** Names and metadata only — hashes never leave the store. */
  list(): { name: string; createdAt: number; revoked: boolean }[] {
    return this.load().delegates.map((d) => ({
      name: d.name,
      createdAt: d.createdAt,
      revoked: d.revoked === true,
    }));
  }
}
