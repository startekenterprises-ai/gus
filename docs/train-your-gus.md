# Train Your GUS — Training Data Vault (v0.97.0, in-app v0.97.1)

Most AI companies rent their intelligence from frontier labs. GUS is
built the other way: open models you run, control, and now train
yourself, on your own hardware, specialized on your own workflows.

## The vault, held separately

Training data lives in its own store (`~/.gus/training`, override with
`GUS_TRAINING_DIR`) — separate from receipts and chat. Receipts prove
what happened and carry no underlying data. The vault is opt-in:
an example only exports if a human **approved** it, **consent** is
recorded, and the Shield scan did not block it. Flagged, unapproved,
or unconsented examples never leave by default.

Each example carries: source (receipt/chat/manual/import), use case,
tags, method suitability (`sft`/`dpo`/`eval`), chat messages,
approved + consent flags, Shield verdict, and base-model provenance.

## In the app (v0.97.1, Mac)

No Terminal needed: **Settings → Train Your GUS** on the Mac.
Add an example (use case, question, answer) with the Approved
and Consent switches, watch the counts, and tap **Export
training data** — it writes `dataset.jsonl` + `manifest.json`
into a timestamped `GUS-Training-Export-…` folder in Downloads
and shows the path, count, and dataset hash. Recent examples
and trained-model runs (compared against their base model) list
on the same screen. Secret-shaped examples are refused at the
door. GUS deliberately has no terminal UI; the CLI below stays
for scripting.

## Filter, export, retrain, compare

Data outlives any one model. Filter by use case, tag, source,
method, or date; export chat-messages JSONL (Unsloth / LLaMA-Factory
ready) plus a manifest with count, filters, and a SHA-256 dataset
hash. Train Llama.x today; when Gemma, Phi, or Llama 4 lands,
re-export the same filtered set, retrain, and record the run.
`compare` ranks runs per use case by held-out improvement over the
base model — promote a trained model only if it beats the base on
examples it never saw, and the run record shows the before/after.

```sh
npm run build
node scripts/train-your-gus.mjs add --use-case support-inbox \
  --user "What are your hours?" --assistant "Mon-Fri 9-5." --approved --consent
node scripts/train-your-gus.mjs export ./out --use-case support-inbox --method sft
# on your GPU machine: scripts/unsloth-spike-template.py ./out/dataset.jsonl gus-support-v1
node scripts/train-your-gus.mjs record-run --use-case support-inbox \
  --dataset-hash <manifest hash> --base llama3.2:3b --output gus-support-v1 \
  --eval 0.91 --base-score 0.78 --promoted
node scripts/train-your-gus.mjs compare --use-case support-inbox
```

Import brings JSONL back into the vault (not auto-approved — a human
re-approves), so datasets move between machines and model
generations without lock-in.

## Frontier for heavy lifting

A trained local model handles the routine work it was specialized
for, at zero per-token cost and with data never leaving the
building. Hard, novel, or high-stakes cases still route up: frontier
models and panel checks for heavy lifting, with Shield receipts on
both paths. Training makes the local tier better; it does not
pretend the local tier is the ceiling.

## Honest limits

- v1 is the data vault, export/import, run registry, and compare
  loop, plus an Unsloth spike template you run on your own GPU
  machine (a 4B-class QLoRA fits ~6–9 GB VRAM). GUS does not train
  in-app yet — v0.97.1 puts add/export in Settings (Mac first;
  the vault lives on the Mac core), training itself still runs
  where you choose, and GUS loads the trained model back.
- Mac/Apple-Silicon training (MLX) is promising but unproven by us;
  do not promise it to customers until it has been run end to end.
- A few hundred clean, approved examples beat thousands of noisy
  ones. Never train on unapproved or flagged content.
