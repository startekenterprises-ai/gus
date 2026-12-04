/**
 * Front Door allowance profiles (Front Door spec §4 step 2) — the
 * approval-fatigue fix.
 *
 * Step 1's rule was global and blunt: read-only tools run, everything
 * else is refused. Step 2 makes the decision PER DELEGATE, the way
 * the operator actually thinks about it: for each AI app they have
 * connected, which classes of call may run without bothering them?
 *
 * A profile answers per tool class (the policy classifier's
 * ToolClass vocabulary — read / write / destructive / external-send
 * / pay) with one of three rules:
 *
 *   allow — run it, no tap. The profile IS the operator's standing
 *           answer for this delegate (layered over policy.ts: a
 *           classifier "deny" still refuses before the profile is
 *           ever consulted, and a classifier park is exactly what an
 *           "allow" answers).
 *   ask   — park it for the operator's one-time, hash-bound
 *           approval (the core ApprovalEngine — the same queue GUS's
 *           own jobs park in).
 *   never — refuse it, in plain words, on the receipt.
 *
 * Resolution order for a call: a rule naming the exact (namespaced)
 * tool → the delegate's rule for the call's effective class → the
 * delegate's default → the built-in default. Built-ins preserve
 * step 1's posture and the house's hard lines: reads run; every
 * other class asks. Nothing built-in ever auto-runs a write.
 *
 * FLOOR CLASSES: destructive and external-send are never
 * auto-approved by ANY profile — an "allow" rule for a floor class
 * is clamped by the gateway to a refusal (the approver-policy.ts
 * floor doctrine, applied to gateway classes: deletes and sends are
 * the classes the Yue rules grew from). A floor class may still
 * PARK under "ask": a one-time operator approval, hash-bound to the
 * exact call, is not an auto-approval.
 *
 * Storage discipline mirrors the token store: operator state
 * (`front-door-allowances.json`, 0600), re-read on every decision
 * so a panel edit lands on the very next call — no restart. A
 * missing or malformed file means NO profiles: built-in defaults
 * for everyone, never a looser reading. Parsing is defensive in
 * the approver-policy pattern: only the literal rule words count;
 * an unknown word is dropped, never interpreted.
 */
import { chmodSync, existsSync, readFileSync, writeFileSync } from "node:fs";
import type { ToolClass } from "@gus/shared";

export type AllowanceRule = "allow" | "ask" | "never";

/** Where the deciding rule came from — recorded on the receipt so
 *  the operator can see WHY a call ran (or didn't). */
export type AllowanceSource = "tool" | "class" | "delegate-default" | "builtin";

export interface DelegateAllowanceProfile {
  /** The delegate's fallback rule, when no class/tool rule matches. */
  default?: AllowanceRule;
  /** Per-class rules, keyed by the classifier's ToolClass. */
  classes?: Partial<Record<ToolClass, AllowanceRule>>;
  /** Per-tool rules, keyed by the NAMESPACED tool name
   *  ("<upstream>__<tool>") — the exact name the agent calls. */
  tools?: Record<string, AllowanceRule>;
}

export interface AllowanceResolution {
  rule: AllowanceRule;
  source: AllowanceSource;
  /** The classifier's effective class the rule was resolved for. */
  toolClass: ToolClass;
}

export const TOOL_CLASSES: readonly ToolClass[] = [
  "read",
  "write",
  "destructive",
  "external-send",
  "pay",
];

const RULES: readonly AllowanceRule[] = ["allow", "ask", "never"];

/** Classes no profile may auto-approve. An "allow" here is clamped
 *  to a refusal by the gateway; "ask" still parks. */
export const FLOOR_CLASSES: ReadonlySet<ToolClass> = new Set(["destructive", "external-send"]);

export function isFloorClass(toolClass: ToolClass): boolean {
  return FLOOR_CLASSES.has(toolClass);
}

/** Built-in defaults — step 1's posture, per class: reads run,
 *  everything else asks the operator first. */
const BUILTIN_RULES: Record<ToolClass, AllowanceRule> = {
  read: "allow",
  write: "ask",
  destructive: "ask",
  "external-send": "ask",
  pay: "ask",
};

function asRule(raw: unknown): AllowanceRule | undefined {
  return typeof raw === "string" && (RULES as readonly string[]).includes(raw)
    ? (raw as AllowanceRule)
    : undefined;
}

/** Parse one delegate's profile defensively: unknown rule words and
 *  unknown class keys are dropped, never read loosely — a typo in
 *  the operator's file must fail toward the built-in defaults. */
export function parseAllowanceProfile(raw: unknown): DelegateAllowanceProfile {
  if (!raw || typeof raw !== "object") return {};
  const r = raw as { default?: unknown; classes?: unknown; tools?: unknown };
  const out: DelegateAllowanceProfile = {};
  const def = asRule(r.default);
  if (def) out.default = def;
  if (r.classes && typeof r.classes === "object") {
    const classes: Partial<Record<ToolClass, AllowanceRule>> = {};
    for (const c of TOOL_CLASSES) {
      const rule = asRule((r.classes as Record<string, unknown>)[c]);
      if (rule) classes[c] = rule;
    }
    if (Object.keys(classes).length) out.classes = classes;
  }
  if (r.tools && typeof r.tools === "object") {
    const tools: Record<string, AllowanceRule> = {};
    for (const [name, rawRule] of Object.entries(r.tools as Record<string, unknown>)) {
      const rule = asRule(rawRule);
      if (rule) tools[name] = rule;
    }
    if (Object.keys(tools).length) out.tools = tools;
  }
  return out;
}

interface AllowanceFile {
  delegates: Record<string, DelegateAllowanceProfile>;
}

export class AllowanceStore {
  constructor(private filePath: string) {}

  private load(): AllowanceFile {
    try {
      if (existsSync(this.filePath)) {
        const raw = JSON.parse(readFileSync(this.filePath, "utf8")) as {
          delegates?: Record<string, unknown>;
        } | null;
        if (raw && raw.delegates && typeof raw.delegates === "object") {
          const delegates: Record<string, DelegateAllowanceProfile> = {};
          for (const [name, profile] of Object.entries(raw.delegates)) {
            delegates[name] = parseAllowanceProfile(profile);
          }
          return { delegates };
        }
      }
    } catch {
      /* malformed → no profiles; built-in defaults for everyone */
    }
    return { delegates: {} };
  }

  private save(file: AllowanceFile): void {
    writeFileSync(this.filePath, JSON.stringify(file, null, 2) + "\n", { mode: 0o600 });
    try {
      chmodSync(this.filePath, 0o600);
    } catch {
      /* mode was set at creation; a chmod race must not lose the write */
    }
  }

  /** The delegate's parsed profile ({} when they have none). */
  profileFor(delegate: string): DelegateAllowanceProfile {
    return this.load().delegates[delegate] ?? {};
  }

  /** Every delegate with a profile on file, parsed. */
  allProfiles(): Record<string, DelegateAllowanceProfile> {
    return this.load().delegates;
  }

  /**
   * Replace one delegate's profile (the panel's save path). The
   * profile is re-parsed on the way in, so what lands on disk is
   * only ever literal rule words. An empty profile removes the
   * delegate's entry — built-in defaults apply again.
   */
  setProfile(delegate: string, profile: DelegateAllowanceProfile): void {
    const clean = delegate.trim();
    if (!clean) throw new Error("a delegate name is required");
    const file = this.load();
    const parsed = parseAllowanceProfile(profile);
    if (!parsed.default && !parsed.classes && !parsed.tools) {
      delete file.delegates[clean];
    } else {
      file.delegates[clean] = parsed;
    }
    this.save(file);
  }

  /**
   * Resolve the rule for one call: exact tool rule → class rule →
   * the delegate's default → the built-in default for the class.
   */
  ruleFor(delegate: string, namespacedTool: string, toolClass: ToolClass): AllowanceResolution {
    const profile = this.profileFor(delegate);
    const toolRule = profile.tools?.[namespacedTool];
    if (toolRule) return { rule: toolRule, source: "tool", toolClass };
    const classRule = profile.classes?.[toolClass];
    if (classRule) return { rule: classRule, source: "class", toolClass };
    if (profile.default) return { rule: profile.default, source: "delegate-default", toolClass };
    return { rule: BUILTIN_RULES[toolClass], source: "builtin", toolClass };
  }
}
