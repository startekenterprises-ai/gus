#!/usr/bin/env node
/**
 * Train Your GUS CLI (v0.97.0). Build first: npm run build
 * Vault dir: $GUS_TRAINING_DIR or ~/.gus/training
 *
 *   node scripts/train-your-gus.mjs add --use-case support-inbox \
 *     --user "What are your hours?" --assistant "Mon-Fri 9-5." --approved --consent
 *   node scripts/train-your-gus.mjs list [--use-case X] [--tag Y] [--method sft]
 *   node scripts/train-your-gus.mjs export ./out [--use-case X] [--method sft]
 *   node scripts/train-your-gus.mjs import ./dataset.jsonl --use-case support-inbox
 *   node scripts/train-your-gus.mjs record-run --use-case support-inbox \
 *     --dataset-hash <sha256> --base llama3.2:3b --output gus-support-v1 \
 *     --eval 0.91 --base-score 0.78 --promoted
 *   node scripts/train-your-gus.mjs compare --use-case support-inbox
 */
import { homedir } from "node:os";
import { join } from "node:path";
import { readFileSync } from "node:fs";
import { TrainingVault } from "../packages/training/dist/index.js";

const args = process.argv.slice(2);
const cmd = args[0];
const flag = (name, fallback) => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 && args[i + 1] && !args[i + 1].startsWith("--") ? args[i + 1] : fallback;
};
const has = (name) => args.includes(`--${name}`);
const vault = new TrainingVault(process.env.GUS_TRAINING_DIR || join(homedir(), ".gus", "training"));
const filter = () => ({
  useCase: flag("use-case"), tag: flag("tag"), source: flag("source"),
  method: flag("method"), from: flag("from"), to: flag("to"),
  approvedOnly: has("all") ? false : undefined,
});

switch (cmd) {
  case "add": {
    const ex = vault.addExample({
      source: flag("source", "manual"), useCase: flag("use-case", "general"),
      tags: (flag("tags", "") || "").split(",").filter(Boolean),
      methods: (flag("methods", "sft") || "sft").split(","),
      messages: [
        ...(flag("system") ? [{ role: "system", content: flag("system") }] : []),
        { role: "user", content: flag("user", "") },
        { role: "assistant", content: flag("assistant", "") },
      ],
      approved: has("approved"), consent: has("consent"),
      baseModel: flag("base-model"),
    });
    console.log(JSON.stringify(ex, null, 2));
    break;
  }
  case "list":
    for (const ex of vault.listExamples(filter()))
      console.log(`${ex.id} ${ex.created} ${ex.useCase} [${ex.methods}] approved=${ex.approved} consent=${ex.consent} shield=${ex.shieldScan}`);
    break;
  case "export": {
    const out = args[1] && !args[1].startsWith("--") ? args[1] : "./training-export";
    console.log(JSON.stringify(vault.writeExport(out, filter()), null, 2));
    break;
  }
  case "import": {
    const added = vault.importJsonl(readFileSync(args[1], "utf8"),
      { useCase: flag("use-case"), approved: has("approved"), consent: has("consent") });
    console.log(`imported ${added.length} examples (approved=${has("approved")})`);
    break;
  }
  case "record-run":
    console.log(JSON.stringify(vault.recordRun({
      useCase: flag("use-case", "general"), datasetHash: flag("dataset-hash", ""),
      baseModel: flag("base", ""), method: flag("method", "sft"),
      tool: flag("tool", "Unsloth"), outputModel: flag("output", ""),
      evalScore: flag("eval") ? Number(flag("eval")) : undefined,
      baseScore: flag("base-score") ? Number(flag("base-score")) : undefined,
      promoted: has("promoted"),
    }), null, 2));
    break;
  case "compare":
    for (const r of vault.compareRuns(flag("use-case", "general")))
      console.log(`${r.outputModel} base=${r.baseModel} eval=${r.evalScore ?? "-"} baseScore=${r.baseScore ?? "-"} improvement=${r.improvement ?? "-"} promoted=${r.promoted} dataset=${r.datasetHash.slice(0, 12)}`);
    break;
  default:
    console.error("usage: add|list|export|import|record-run|compare (see header)");
    process.exit(1);
}
