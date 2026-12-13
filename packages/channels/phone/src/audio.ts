/**
 * Phone audio (v0.90.0) — the μ-law codec and rate conversion
 * between Twilio's wire format and GUS's voice pipeline.
 *
 * Twilio Media Streams speak one format: 8 kHz, mono, 8-bit
 * μ-law (G.711), base64 in JSON frames, 20 ms per frame. GUS's
 * ears and mouth speak PCM16 (the voice package's segmenter and
 * the transcription endpoint) at 16 kHz in / whatever the speech
 * endpoint returns out. This module is the whole translation:
 *
 *   inbound   μ-law 8k  → PCM16 8k → resample → PCM16 16k (ears)
 *   outbound  WAV/PCM16 (mouth) → resample → PCM16 8k → μ-law 8k
 *
 * The codec is the standard G.711 μ-law companding table math —
 * no dependency, deterministic, and round-trip tested. Resampling
 * is linear interpolation: telephone audio is already band-limited
 * to ~3.4 kHz by the network, so a fancier filter would polish
 * frequencies that are not there.
 */

export const PHONE_SAMPLE_RATE = 8_000;
/** One Twilio media frame: 20 ms of 8 kHz μ-law. */
export const PHONE_FRAME_BYTES = 160;

const MULAW_BIAS = 0x84;
const MULAW_CLIP = 32635;

/** Decode μ-law bytes to PCM16 little-endian. */
export function mulawToPcm16(mulaw: Uint8Array): Uint8Array {
  const out = new Uint8Array(mulaw.length * 2);
  const view = new DataView(out.buffer);
  for (let i = 0; i < mulaw.length; i++) {
    const u = ~mulaw[i] & 0xff;
    const sign = u & 0x80;
    const exponent = (u >> 4) & 0x07;
    const mantissa = u & 0x0f;
    let sample = ((mantissa << 3) + MULAW_BIAS) << exponent;
    sample -= MULAW_BIAS;
    view.setInt16(i * 2, sign ? -sample : sample, true);
  }
  return out;
}

/** Encode PCM16 little-endian to μ-law bytes. */
export function pcm16ToMulaw(pcm: Uint8Array): Uint8Array {
  const usable = pcm.byteLength - (pcm.byteLength % 2);
  const view = new DataView(pcm.buffer, pcm.byteOffset, usable);
  const out = new Uint8Array(usable / 2);
  for (let i = 0; i < out.length; i++) {
    let sample = view.getInt16(i * 2, true);
    const sign = sample < 0 ? 0x80 : 0x00;
    if (sample < 0) sample = -sample;
    if (sample > MULAW_CLIP) sample = MULAW_CLIP;
    sample += MULAW_BIAS;
    let exponent = 7;
    for (let mask = 0x4000; exponent > 0 && (sample & mask) === 0; mask >>= 1) {
      exponent--;
    }
    const mantissa = (sample >> (exponent + 3)) & 0x0f;
    out[i] = ~(sign | (exponent << 4) | mantissa) & 0xff;
  }
  return out;
}

/** Linear-interpolation resample of PCM16 between rates. Same
 *  rate in and out returns the input untouched. */
export function resamplePcm16(pcm: Uint8Array, fromRate: number, toRate: number): Uint8Array {
  if (fromRate === toRate) return pcm;
  const usable = pcm.byteLength - (pcm.byteLength % 2);
  const inView = new DataView(pcm.buffer, pcm.byteOffset, usable);
  const inCount = usable / 2;
  if (inCount === 0) return new Uint8Array(0);
  const outCount = Math.max(1, Math.round((inCount * toRate) / fromRate));
  const out = new Uint8Array(outCount * 2);
  const outView = new DataView(out.buffer);
  for (let i = 0; i < outCount; i++) {
    const pos = (i * fromRate) / toRate;
    const lo = Math.floor(pos);
    const hi = Math.min(lo + 1, inCount - 1);
    const frac = pos - lo;
    const a = inView.getInt16(lo * 2, true);
    const b = inView.getInt16(hi * 2, true);
    outView.setInt16(i * 2, Math.round(a + (b - a) * frac), true);
  }
  return out;
}

/** Parse a WAV file (the speech endpoint's answer) down to mono
 *  PCM16 + its sample rate. Handles the container shapes real
 *  TTS servers emit: fmt/data chunks in either order of extra
 *  chunks, 16-bit PCM, mono or stereo (downmixed). Anything else
 *  returns null — the caller fails the turn loudly rather than
 *  playing noise at a caller. */
export function parseWavPcm16(
  wav: Uint8Array,
): { pcm: Uint8Array; sampleRate: number } | null {
  if (wav.length < 44) return null;
  const view = new DataView(wav.buffer, wav.byteOffset, wav.byteLength);
  const tag = (off: number) =>
    String.fromCharCode(wav[off], wav[off + 1], wav[off + 2], wav[off + 3]);
  if (tag(0) !== "RIFF" || tag(8) !== "WAVE") return null;
  let channels = 0;
  let sampleRate = 0;
  let bitsPerSample = 0;
  let audioFormat = 0;
  let dataOff = -1;
  let dataLen = 0;
  let off = 12;
  while (off + 8 <= wav.length) {
    const id = tag(off);
    const size = view.getUint32(off + 4, true);
    const body = off + 8;
    if (id === "fmt " && size >= 16 && body + 16 <= wav.length) {
      audioFormat = view.getUint16(body, true);
      channels = view.getUint16(body + 2, true);
      sampleRate = view.getUint32(body + 4, true);
      bitsPerSample = view.getUint16(body + 14, true);
    } else if (id === "data") {
      dataOff = body;
      dataLen = Math.min(size, wav.length - body);
    }
    off = body + size + (size % 2);
  }
  if (audioFormat !== 1 || bitsPerSample !== 16 || channels < 1 || sampleRate <= 0 || dataOff < 0) {
    return null;
  }
  const frameBytes = channels * 2;
  const frames = Math.floor(dataLen / frameBytes);
  const pcm = new Uint8Array(frames * 2);
  const outView = new DataView(pcm.buffer);
  for (let i = 0; i < frames; i++) {
    let sum = 0;
    for (let c = 0; c < channels; c++) {
      sum += view.getInt16(dataOff + i * frameBytes + c * 2, true);
    }
    outView.setInt16(i * 2, Math.round(sum / channels), true);
  }
  return { pcm, sampleRate };
}

/** Split μ-law audio into Twilio-sized frames (the last may be
 *  short; Twilio plays what it gets). */
export function mulawFrames(mulaw: Uint8Array): Uint8Array[] {
  const frames: Uint8Array[] = [];
  for (let off = 0; off < mulaw.length; off += PHONE_FRAME_BYTES) {
    frames.push(mulaw.subarray(off, off + PHONE_FRAME_BYTES));
  }
  return frames;
}
