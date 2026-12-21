# Train Your GUS — dataset builder + vault (v0.98.0)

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

## Dataset builder (v0.98.0, Mac)

No Terminal needed: **Settings → Brain & Models → Train Your
GUS** on the Mac. The primary path builds the dataset from what
GUS already did:

1. **Filter the index** — source (chats / Shield receipts /
   settlement receipts), use case/topic, verdict, last N days.
   Live counts: matched / resolvable / metadata-only. Receipts
   carry metadata only (verdict, topic, hash, cost) — never the
   words — so a receipt with no local exchange is counted
   metadata-only and an example is never fabricated from it.
2. **Consent** — only with the consent switch on does GUS
   resolve matches to their local chat exchanges. Identifiers
   (emails, phones, cards, IPs, URLs, known names) are replaced
   with salted placeholders — same person, same placeholder
   within the dataset, useless outside it. Secret-shaped
   exchanges are refused whole.
3. **Preview + approve the batch** — redacted, truncated
   examples on screen before anything writes.
4. **Export** — `dataset.jsonl` in Unsloth SFT format
   (`{"messages":[{role:system},{role:user},{role:assistant}]}`),
   `dataset-dpo.jsonl` in TRL conversational DPO format
   (`{"prompt":[...],"chosen":[...],"rejected":[...]}`) where a
   corrected/rejected answer exists, and `manifest.json` with
   filters, counts, redaction report, and SHA-256 hash — into
   Downloads.

Manual examples remain as a small secondary path on the same
screen (use case, question, answer, Approved + Consent switches;
secret-shaped examples refused at the door). Recent examples and
trained-model runs list below. GUS deliberately has no terminal
UI; the CLI below stays for scripting.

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
