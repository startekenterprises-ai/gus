/**
 * The phone bridge's ears and mouth (v0.90.0) — backed by the
 * operator's own speech endpoints from voice.json, the same
 * services the in-app call uses when endpoint engines are
 * chosen. Twilio never transcribes or speaks; that is the whole
 * point of Media Streams over ConversationRelay.
 *
 * Honest limits, stated where they bite:
 *  - Ears: transcription needs the endpoint engine. The Mac
 *    app's built-in recognizer lives in the app, not the core,
 *    so a phone call cannot borrow it. No endpoint configured
 *    (or unreachable) = the call fails loudly per turn, exactly
 *    like the voice channel's no-silent-fallback rule.
 *  - Mouth: synthesis asks the endpoint for WAV (the voice
 *    channel asks for MP3 for the app's player; the phone wire
 *    needs raw samples to μ-law encode, and there is no MP3
 *    decoder in the bundle). The bundled Kokoro engine and
 *    Kokoro-FastAPI both answer response_format "wav". A
 *    non-WAV answer fails the turn in words.
 */
import {
  loadVoiceConfig,
  transcribe,
  type FetchFn,
  type VoiceConfig,
} from "@gus/voice";
import { PHONE_SAMPLE_RATE, parseWavPcm16, pcm16ToMulaw, resamplePcm16 } from "./audio.js";
import type { PhoneSpeech } from "./call.js";

export interface PhoneSpeechOptions {
  stateDir: string;
  fetchFn?: FetchFn;
  /** The bundled Kokoro engine's base URL + ensure-running, as
   *  the control plane wires it for voice sessions. When the
   *  voice config's TTS engine is "bundled", synthesis goes
   *  there; "endpoint" goes to the configured URL; "local"
   *  (the Mac app's synthesizer) cannot serve a phone call and
   *  says so. */
  bundledTts?: {
    baseUrl: string;
    ensureRunning: () => Promise<{ serverUp: boolean; detail?: string }>;
  };
  /** Test seam: a fixed voice config instead of voice.json. */
  voiceConfig?: VoiceConfig;
}

export function createPhoneSpeech(opts: PhoneSpeechOptions): PhoneSpeech {
  const fetchFn = opts.fetchFn ?? fetch;
  const config = () => opts.voiceConfig ?? loadVoiceConfig(opts.stateDir);
  return {
    async transcribe(wav: Uint8Array): Promise<string> {
      const cfg = config();
      if (cfg.sttEngine !== "endpoint") {
        throw new Error(
          "phone transcription needs a speech-to-text endpoint (Settings → Voice, endpoint engine) — the built-in recognizer lives in the Mac app and cannot hear phone calls",
        );
      }
      return transcribe(fetchFn, { baseUrl: cfg.sttBaseUrl, model: cfg.sttModel }, wav, "audio/wav");
    },
    async synthesize(text: string): Promise<Uint8Array> {
      const cfg = config();
      let baseUrl: string;
      if (cfg.ttsEngine === "bundled") {
        if (!opts.bundledTts) {
          throw new Error("the bundled voice engine is not wired into the phone bridge");
        }
        const status = await opts.bundledTts.ensureRunning();
        if (!status.serverUp) {
          throw new Error(
            `the bundled voice engine is not up${status.detail ? ` (${status.detail})` : ""}`,
          );
        }
        baseUrl = opts.bundledTts.baseUrl;
      } else if (cfg.ttsEngine === "endpoint") {
        baseUrl = cfg.ttsBaseUrl;
      } else {
        throw new Error(
          "phone speech needs the bundled Kokoro voice or a speech endpoint (Settings → Voice) — the Mac app's built-in voice cannot speak on phone calls",
        );
      }
      const res = await fetchFn(`${baseUrl}/audio/speech`, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          model: cfg.ttsModel,
          input: text,
          voice: cfg.ttsVoice,
          response_format: "wav",
        }),
        signal: AbortSignal.timeout(30_000),
      });
      if (!res.ok) {
        throw new Error(`the speech service at ${baseUrl} answered HTTP ${res.status}`);
      }
      const wav = new Uint8Array(await res.arrayBuffer());
      const parsed = parseWavPcm16(wav);
      if (!parsed) {
        throw new Error(
          `the speech service at ${baseUrl} did not return WAV audio the phone bridge can encode`,
        );
      }
      return pcm16ToMulaw(resamplePcm16(parsed.pcm, parsed.sampleRate, PHONE_SAMPLE_RATE));
    },
  };
}
