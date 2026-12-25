// GUSVisionShim — implementation. See the header for why
// this file exists and the containment rules it lives by.
// Everything below is the mtmd reference flow (llama.cpp's
// own mtmd-cli at the pinned b10068) reduced to one call:
// template the prompt with the media marker first, tokenize
// text + image into chunks, evaluate the chunks, then a
// decode loop sampling through a sampler CHAIN built the
// way mtmd-cli's common sampler builds it (penalties,
// top-k, top-p, min-p, temperature, dist — v0.60.2; the
// bare greedy sampler baby step 1 started with is gone:
// it has no escape from an argmax attractor and no
// repetition penalty, and the field showed exactly that
// failure — one token, repeated to the cap).
//
// Pinned surface: every symbol used here is exported by the
// llama.framework inside the xcframework LLM.swift 3.0.3
// already pins (official ggml-org llama.cpp b10068) — its
// Headers carry mtmd.h / mtmd-helper.h and its binary
// exports the mtmd_* entry points below (verified against
// the artifact itself, 2026-11-28). If a future LLM.swift
// bump changes that pin, this file is the only place that
// has to move.

#import "GUSVisionShim.h"
// Foundation for exactly one thing: the exported door
// below wraps its call in @try/@catch (NSException *).
// The header stays pure C (it rides the bridging header),
// so the import lives here and nowhere else.
#import <Foundation/Foundation.h>

#include <llama/llama.h>
#include <llama/mtmd.h>
#include <llama/mtmd-helper.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace {

// Hard caps — the stability budget of baby step 1. A 768px
// photo costs well under 1,000 image tokens on the curated
// brain; 4,096 of context leaves the whole answer's room
// several times over, and 256 answer tokens is a short
// spoken-style reply, not an essay.
constexpr int32_t kContextSize = 3072; // v0.100.13: vision beside avatar/voice/camera — smaller KV, same gist
constexpr int32_t kBatchSize = 256;
constexpr int kMaxAnswerTokens = 192;
constexpr int kThreads = 4;

// Where vision computes (v0.60.3) — CPU, BOTH halves,
// each half named so it can be flipped back on its own.
// The field failure this answers: v0.60.2's sampler fix
// held mechanically (the turn reached engine-answered),
// but the answer was random token soup — mixed-language
// fragments and code-like tokens, different every token.
// That is the signature of sampling from near-noise
// logits: the pipeline ran end to end, but the model
// state it read was garbage. The same shim code and the
// same hash-verified pair files answer cleanly and stop
// at EOS on CPU in the lab harness, so code and files
// are exonerated and the difference is the on-device
// execution environment. The language model was already
// CPU (zero GPU layers since baby step 1) — but the
// projector was never pinned: mtmd's own default is
// use_gpu = true, so on the phone the clip encoder ran
// on Metal while the lab's CPU-only build never could.
// Qwen2.5-VL on llama.cpp's Metal path has a rough
// history, and the image embeddings are exactly the
// input whose corruption produces this signature —
// coherent plumbing, meaningless semantics. Pinning
// both halves to CPU is the decisive experiment: a
// coherent answer on CPU convicts the Metal path (the
// follow-up refinement flips one pin at a time to learn
// which half), while soup on CPU clears the device and
// indicts the app path instead. CPU is slower — a 3B
// look takes longer — and that is an acceptable price
// for a right answer, in the test and, if it comes to
// it, in the shipping configuration.
constexpr int32_t kVisionModelGpuLayers = 0;
constexpr bool kVisionProjectorUseGpu = false;

void setError(char *buffer, size_t length, const char *message) {
    if (buffer == nullptr || length == 0) { return; }
    std::snprintf(buffer, length, "%s", message);
}

// The formatted sibling (v0.60.1): a failure that carries
// its llama.cpp return code says WHICH check refused, not
// just that one did — the code is the difference between a
// field report that diagnoses itself and one that shrugs.
void setErrorCode(char *buffer, size_t length, const char *message, int32_t code) {
    if (buffer == nullptr || length == 0) { return; }
    std::snprintf(buffer, length, "%s (code %d)", message, (int)code);
}

struct ModelDeleter   { void operator()(llama_model *p)     const { if (p) { llama_model_free(p); } } };
struct ContextDeleter { void operator()(llama_context *p)   const { if (p) { llama_free(p); } } };
struct MtmdDeleter    { void operator()(mtmd_context *p)    const { if (p) { mtmd_free(p); } } };
struct BitmapDeleter  { void operator()(mtmd_bitmap *p)     const { if (p) { mtmd_bitmap_free(p); } } };
struct ChunksDeleter  { void operator()(mtmd_input_chunks *p) const { if (p) { mtmd_input_chunks_free(p); } } };
struct SamplerDeleter { void operator()(llama_sampler *p)   const { if (p) { llama_sampler_free(p); } } };

void ensureBackend() {
    static std::once_flag once;
    std::call_once(once, [] { llama_backend_init(); });
}

char *describeImpl(const char *modelPath,
                   const char *mmprojPath,
                   const unsigned char *jpegData,
                   size_t jpegLength,
                   const char *prompt,
                   char *errorBuffer,
                   size_t errorBufferLength) {
    try {
        ensureBackend();

        // Load the language model on the device the
        // v0.60.3 pins name (CPU: zero GPU layers, stated
        // rather than left to a default). Baby step 1's
        // reason still holds — a CPU context can never
        // fight the text engine's runtime over the GPU —
        // and v0.60.3 extends the same pin to the
        // projector below.
        llama_model_params modelParams = llama_model_default_params();
        modelParams.n_gpu_layers = kVisionModelGpuLayers;
        std::unique_ptr<llama_model, ModelDeleter> model(
            llama_model_load_from_file(modelPath, modelParams));
        if (!model) {
            setError(errorBuffer, errorBufferLength, "the vision brain wouldn't load");
            return nullptr;
        }

        llama_context_params contextParams = llama_context_default_params();
        contextParams.n_ctx = kContextSize;
        contextParams.n_batch = kBatchSize;
        contextParams.n_threads = kThreads;
        contextParams.n_threads_batch = kThreads;
        std::unique_ptr<llama_context, ContextDeleter> context(
            llama_init_from_model(model.get(), contextParams));
        if (!context) {
            setError(errorBuffer, errorBufferLength, "the vision brain wouldn't start");
            return nullptr;
        }

        // Load the projector against the model. No warmup
        // pass: the engine loads per use and unloads after,
        // so a warmup encode would be pure overhead on
        // every photo.
        mtmd_context_params visionParams = mtmd_context_params_default();
        // The projector's device, pinned (v0.60.3): the
        // default this replaces is use_gpu = true — the
        // one unpinned device choice the engine had, and
        // the prime suspect in the field's token soup.
        visionParams.use_gpu = kVisionProjectorUseGpu;
        visionParams.n_threads = kThreads;
        visionParams.print_timings = false;
        visionParams.warmup = false;
        std::unique_ptr<mtmd_context, MtmdDeleter> vision(
            mtmd_init_from_file(mmprojPath, model.get(), visionParams));
        if (!vision) {
            setError(errorBuffer, errorBufferLength, "the vision part of the brain wouldn't load");
            return nullptr;
        }
        if (!mtmd_support_vision(vision.get())) {
            setError(errorBuffer, errorBufferLength, "this brain's projector can't actually see");
            return nullptr;
        }

        // Format the turn with the model's own chat
        // template, the media marker first in the person's
        // message — the placement mtmd's own CLI uses
        // ("most models require the marker before each
        // image").
        const char *tmpl = llama_model_chat_template(model.get(), nullptr);
        if (tmpl == nullptr) {
            setError(errorBuffer, errorBufferLength, "the vision brain has no chat template GUS can use yet");
            return nullptr;
        }
        const std::string userContent =
            std::string(mtmd_default_marker()) + "\n" + (prompt != nullptr ? prompt : "");
        llama_chat_message message{"user", userContent.c_str()};
        const int32_t needed = llama_chat_apply_template(tmpl, &message, 1, true, nullptr, 0);
        if (needed < 0 || needed > 1024 * 1024) {
            setError(errorBuffer, errorBufferLength, "the vision brain's chat template isn't supported yet");
            return nullptr;
        }
        std::vector<char> formatted((size_t)needed + 1, 0);
        const int32_t written = llama_chat_apply_template(
            tmpl, &message, 1, true, formatted.data(), (int32_t)formatted.size());
        if (written < 0) {
            setError(errorBuffer, errorBufferLength, "the vision brain's chat template isn't supported yet");
            return nullptr;
        }
        const std::string promptText(formatted.data(), (size_t)written);

        // Decode the image into a bitmap (stb_image inside
        // mtmd reads the caller's downscaled JPEG).
        mtmd_helper_bitmap_wrapper wrapper =
            mtmd_helper_bitmap_init_from_buf(vision.get(), jpegData, jpegLength, false);
        std::unique_ptr<mtmd_bitmap, BitmapDeleter> bitmap(wrapper.bitmap);
        if (!bitmap) {
            setError(errorBuffer, errorBufferLength, "that photo couldn't be read");
            return nullptr;
        }

        // Tokenize text + image into chunks. parse_special
        // so the template's own special tokens land as
        // themselves; add_special for the model's BOS, as
        // the first (and only) turn of this fresh context.
        std::unique_ptr<mtmd_input_chunks, ChunksDeleter> chunks(mtmd_input_chunks_init());
        if (!chunks) {
            setError(errorBuffer, errorBufferLength, "the photo and question couldn't be prepared");
            return nullptr;
        }
        mtmd_input_text inputText;
        inputText.text = promptText.data();
        inputText.text_len = promptText.size();
        inputText.add_special = true;
        inputText.parse_special = true;
        const mtmd_bitmap *bitmaps[1] = {bitmap.get()};
        if (mtmd_tokenize(vision.get(), chunks.get(), &inputText, bitmaps, 1) != 0) {
            setError(errorBuffer, errorBufferLength, "the photo and question couldn't be prepared");
            return nullptr;
        }
        const size_t nPromptTokens = mtmd_helper_get_n_tokens(chunks.get());
        if (nPromptTokens == 0 ||
            nPromptTokens > (size_t)(kContextSize - kMaxAnswerTokens)) {
            setError(errorBuffer, errorBufferLength, "that photo is too detailed to take in at once");
            return nullptr;
        }

        // Evaluate the whole prompt — text and image chunks
        // in order — with logits on the final position.
        llama_pos nPast = 0;
        const int32_t evalRc = mtmd_helper_eval_chunks(
            vision.get(), context.get(), chunks.get(), 0, 0, kBatchSize, true, &nPast);
        if (evalRc != 0) {
            setErrorCode(errorBuffer, errorBufferLength,
                         "looking at the photo failed partway", evalRc);
            return nullptr;
        }

        // The answer: sampled one token at a time through
        // a sampler chain, positions continuing from where
        // the helper left nPast (its count is already
        // M-RoPE-aware for the prompt; generated text
        // tokens advance it by one).
        //
        // The chain mirrors mtmd-cli's common sampler in
        // composition and order — penalties first, dist
        // last — with the app's own engine defaults for
        // the values (temperature 0.7, top-p 0.95, repeat
        // penalty 1.2: the same defaults the text brain
        // ships with) and common's defaults for the rest
        // (top-k 40, min-p 0.05, penalty window 64). The
        // bare greedy sampler that stood here through
        // v0.60.1 has NO repetition penalty and no way out
        // of an argmax attractor: in the field (v0.60.1)
        // it answered a photo with a single token repeated
        // to the cap, no EOS. The batch, position, and EOS
        // mechanics around the sampler were audited line
        // by line against mtmd-cli and the helper at
        // b10068 and match; the sampler was the one
        // divergence left. llama_sampler_sample accepts
        // each sampled token into the chain itself (the
        // penalties sampler's history), so no separate
        // accept call belongs here.
        const llama_vocab *vocab = llama_model_get_vocab(model.get());
        std::unique_ptr<llama_sampler, SamplerDeleter> sampler(
            llama_sampler_chain_init(llama_sampler_chain_default_params()));
        if (!sampler) {
            setError(errorBuffer, errorBufferLength, "answering couldn't start");
            return nullptr;
        }
        llama_sampler_chain_add(sampler.get(), llama_sampler_init_penalties(64, 1.2f, 0.0f, 0.0f));
        llama_sampler_chain_add(sampler.get(), llama_sampler_init_top_k(40));
        llama_sampler_chain_add(sampler.get(), llama_sampler_init_top_p(0.95f, 1));
        llama_sampler_chain_add(sampler.get(), llama_sampler_init_min_p(0.05f, 1));
        llama_sampler_chain_add(sampler.get(), llama_sampler_init_temp(0.7f));
        llama_sampler_chain_add(sampler.get(), llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
        std::string answer;
        for (int generated = 0; generated < kMaxAnswerTokens; generated++) {
            const llama_token token = llama_sampler_sample(sampler.get(), context.get(), -1);
            if (llama_vocab_is_eog(vocab, token)) { break; }
            char piece[256];
            int32_t n = llama_token_to_piece(vocab, token, piece, (int32_t)sizeof(piece), 0, false);
            if (n < 0) {
                std::vector<char> big((size_t)(-n), 0);
                n = llama_token_to_piece(vocab, token, big.data(), (int32_t)big.size(), 0, false);
                if (n > 0) { answer.append(big.data(), (size_t)n); }
            } else if (n > 0) {
                answer.append(piece, (size_t)n);
            }
            llama_batch batch = llama_batch_init(1, 0, 1);
            // llama_batch_init ALLOCATES the arrays and
            // leaves the count at ZERO — the count is the
            // caller's to state (every llama.cpp consumer
            // sets or increments it; llama_batch_add does
            // batch.n_tokens++). Through v0.60.0 this loop
            // filled slot 0 but never said the batch held a
            // token, so llama_decode was handed an EMPTY
            // batch and refused it: every photo turn died
            // here, on the first generated token, after the
            // look itself had fully succeeded — the field's
            // "answering failed partway" (v0.60.1).
            batch.n_tokens = 1;
            batch.token[0] = token;
            batch.pos[0] = nPast;
            batch.n_seq_id[0] = 1;
            batch.seq_id[0][0] = 0;
            batch.logits[0] = 1;
            const int32_t rc = llama_decode(context.get(), batch);
            llama_batch_free(batch);
            if (rc != 0) {
                setErrorCode(errorBuffer, errorBufferLength,
                             "answering failed partway", rc);
                return nullptr;
            }
            nPast++;
        }
        if (answer.empty()) {
            setError(errorBuffer, errorBufferLength, "the vision brain looked but didn't answer");
            return nullptr;
        }
        return strdup(answer.c_str());
    } catch (const std::exception &) {
        setError(errorBuffer, errorBufferLength, "the vision engine hit an internal error");
        return nullptr;
    } catch (...) {
        setError(errorBuffer, errorBufferLength, "the vision engine hit an internal error");
        return nullptr;
    }
}

} // namespace

char *GUSVisionDescribe(const char *modelPath,
                        const char *mmprojPath,
                        const unsigned char *jpegData,
                        size_t jpegLength,
                        const char *prompt,
                        char *errorBuffer,
                        size_t errorBufferLength) {
    @try {
        return describeImpl(modelPath, mmprojPath, jpegData, jpegLength,
                            prompt, errorBuffer, errorBufferLength);
    } @catch (NSException *exception) {
        setError(errorBuffer, errorBufferLength, "the vision engine hit an internal error");
        return nullptr;
    }
}

void GUSVisionFree(char *text) {
    std::free(text);
}
