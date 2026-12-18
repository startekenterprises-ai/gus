# Local models on this Mac + Mac cluster

Since v0.90.9, running GUS's brain on your own Mac is a
first-class choice in Settings → Provider & model ("Local on
this Mac"), the same way the iPhone's on-device brains are
first-class there. Newer Mac minis run local models very
well; nothing you type leaves your machines, and local brains
cost $0. No key is needed for any of these doors — they are
your hardware.

GUS does not implement model serving, RDMA, or cluster
sharding. It detects what is running, guides the setup in
plain words, and connects to the finished OpenAI-compatible
endpoint through the ordinary provider plumbing (provider
`ollama` for Ollama, provider `local` for MLX / cluster /
exo). Detection is real: the core asks the endpoint
(Ollama `/api/tags` + `/api/ps`; `/v1/models` for the rest),
and an endpoint that does not answer reads "not running",
never a guessed model list.

## The Basics, on the Mac

The same four plain names as the iPhone, the actual model
in small print — the model behind a name can differ per
platform, and the card says which one it is:

| Basics | Ollama tag | MLX id | Size |
|---|---|---|---|
| Everyday vision (chats + sees) | `qwen2.5vl:3b` | `mlx-community/Qwen2.5-VL-3B-Instruct-4bit` | ~3.2 GB |
| Smarter vision (chats + sees, bigger) | `qwen2.5vl:7b` | `mlx-community/Qwen2.5-VL-7B-Instruct-4bit` | ~6 GB |
| Smarter uncensored vision (uncensored; text only on Mac) | `dolphin3` | `mlx-community/dolphin-2.9.4-llama3.1-8b-4bit` | ~5 GB |
| Smartest (text only) | `llama3.1:8b` | `mlx-community/Meta-Llama-3.1-8B-Instruct-4bit` | ~5 GB |

On the iPhone (v0.93.0), Everyday vision is Qwen3-VL 2B
(about 1.55 GB), Smarter vision and Smarter uncensored
vision are Qwen3-VL 4B pairs (about 2.95 GB each with the
vision projector), and Smartest (text only) is Qwen3 4B
at Q5_K_M — all sized to run well on a phone. The bigger
8B brains live under Advanced on the iPhone, slower and
warmer, not recommended for most people. On the Mac,
Smarter vision stays the 7B above, and Smarter uncensored
vision is Dolphin, the well-known uncensored line; the
iPhone's abliterated Qwen3-VL 4B has no Ollama/MLX twin
yet, and the card says so rather than pretending otherwise. Any other model
either engine carries can be typed in under Advanced.
On the iPhone, Settings → Advanced — download other
models leads with Downloaded brains: every downloaded
brain with its size and the total space, sortable by size
or name, deletable except Everyday vision (which always
stays), with the not-downloaded brains listed below.

## Ollama (the easy door)

1. Install Ollama from ollama.com and open it once — it then
   runs quietly in the background.
2. In Settings → Provider & model, press **Download** on a
   Basics card (or in Terminal: `ollama pull qwen2.5vl:3b`).
   The download happens once; after that it works offline.
3. **Check again** shows what is downloaded (with sizes) and
   what is loaded in memory right now. **Use this brain**,
   then **Save provider**.

## MLX on this Mac

Apple's own model framework — usually the fastest way to run
a model on Apple silicon, and the same engine a cluster
uses.

1. In Terminal: `pip install mlx-lm` (Python 3.10+).
2. Start the server:
   `mlx_lm.server --model mlx-community/Qwen2.5-VL-3B-Instruct-4bit`
   The first start downloads the model from Hugging Face;
   later starts are instant.
3. Leave that Terminal window open, press **Check again** in
   Settings → Provider & model, **Use this brain**, **Save**.

MLX listens on `http://127.0.0.1:8080/v1` by default.

## Mac cluster — two or more Macs, one big brain

Two or more Mac minis (or other Macs) pool their memory over
Thunderbolt and run one model too big for any single Mac —
Apple's RDMA over Thunderbolt 5 with MLX distributed
(JACCL). GUS guides and connects; the pooling is Apple's.

1. **What you need:** every Mac on macOS 26.2 or newer, every
   Mac with Thunderbolt 5, and Thunderbolt cables connecting
   every Mac to every other Mac (fully connected; with two
   Macs, one cable).
2. **On each Mac, once:** restart into Recovery, open
   Terminal there, and run `rdma_ctl enable` — this switches
   on the fast Mac-to-Mac link (RDMA over Thunderbolt 5).
   Restart normally after.
3. **On each Mac:** `pip install mlx-lm`, then build the
   cluster file once with `mlx.distributed_config` (it writes
   the hostfile naming every Mac).
4. **Start the brain from the head Mac**, wrapping the server
   in the cluster launcher:
   `MLX_METAL_FAST_SYNCH=1 mlx.launch mlx_lm.server --model <the big model>`
   The model is split across the Macs, so their memory adds
   up.
5. In Settings → Provider & model → **Mac cluster**, type
   the head Mac's address (like `http://192.168.1.20:8080/v1`),
   press **Test connection**, pick the model it lists,
   **Use this brain**, **Save provider**.

### No Thunderbolt 5? exo

exo pools Macs over your ordinary network instead — slower,
works on more hardware. Run exo on each Mac, then point the
cluster address at `http://<head-mac>:52415/v1` and test the
same way.

## Honest limits

- A local brain is only as smart and fast as the model and
  the Mac(s) running it. Everyday/Smarter see photos; Most
  open is text only.
- If the endpoint stops (Terminal closed, head Mac asleep),
  GUS jobs fail loudly with the endpoint named — there is no
  silent fallback to a cloud model.
- Local calls are metered at $0 under `ollama/<model>` or
  `local/<model>` unless you price them in `governor.json`;
  spend caps still bind everything else exactly as before.
