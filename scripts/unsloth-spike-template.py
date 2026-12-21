#!/usr/bin/env python3
"""TEMPLATE — run on your own GPU machine (e.g. OMEN, RTX 3060 Ti 8GB).
Not run by GUS itself. QLoRA fine-tune a 4B-class open model on a
Training Data Vault export, export GGUF, register with Ollama.

  pip install unsloth datasets trl
  python3 unsloth-spike-template.py ./training-export/dataset.jsonl gus-support-v1

Then record the run (with held-out eval scores) via:
  node scripts/train-your-gus.mjs record-run --use-case support-inbox \
    --dataset-hash <manifest hash> --base <base> --output gus-support-v1 \
    --eval <score> --base-score <score>
"""
import sys

DATASET = sys.argv[1] if len(sys.argv) > 1 else "dataset.jsonl"
OUTPUT = sys.argv[2] if len(sys.argv) > 2 else "gus-trained-v1"
BASE_MODEL = "unsloth/Llama-3.2-3B-Instruct"  # swap: Gemma / Phi / Llama 4 later

from unsloth import FastLanguageModel
from datasets import load_dataset
from trl import SFTTrainer, SFTConfig

model, tokenizer = FastLanguageModel.from_pretrained(
    BASE_MODEL, max_seq_length=2048, load_in_4bit=True)
model = FastLanguageModel.get_peft_model(
    model, r=16, lora_alpha=16, lora_dropout=0,
    target_modules=["q_proj", "k_proj", "v_proj", "o_proj",
                    "gate_proj", "up_proj", "down_proj"])

dataset = load_dataset("json", data_files=DATASET, split="train")
def to_text(row):
    return {"text": tokenizer.apply_chat_template(
        row["messages"], tokenize=False)}
dataset = dataset.map(to_text)

trainer = SFTTrainer(
    model=model, tokenizer=tokenizer, train_dataset=dataset,
    args=SFTConfig(per_device_train_batch_size=2, gradient_accumulation_steps=4,
                   num_train_epochs=3, learning_rate=2e-4, logging_steps=5,
                   output_dir="./unsloth-out", report_to=[]))
trainer.train()

# Merge + GGUF for Ollama (q4_k_m is the size/quality sweet spot).
model.save_pretrained_gguf(f"./{OUTPUT}", tokenizer, quantization_method="q4_k_m")
print(f"GGUF written to ./{OUTPUT}. Register it:")
print(f"  printf 'FROM ./{OUTPUT}/unsloth.Q4_K_M.gguf\\n' > Modelfile")
print(f"  ollama create {OUTPUT} -f Modelfile && ollama run {OUTPUT}")
