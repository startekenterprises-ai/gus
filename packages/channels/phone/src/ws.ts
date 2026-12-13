/**
 * A minimal RFC 6455 WebSocket server side (v0.90.0) — just
 * enough of the protocol for Twilio Media Streams, and nothing
 * more.
 *
 * Why hand-rolled: the repo carries no WebSocket dependency, and
 * adding one for a single JSON-text socket would put a new
 * third-party package in the bundle (and in build-dmg.sh's
 * payload) for ~150 lines of well-specified framing. Twilio's
 * side is a well-behaved client: it sends masked text frames
 * (connected/start/media/dtmf/mark/stop), answers pings, and
 * closes cleanly. This module handles exactly that surface —
 * handshake, masked frame decode (including fragmentation and
 * 16/64-bit lengths), unmasked frame encode, ping→pong, close —
 * and refuses everything else by dropping the socket. It is NOT
 * a general WebSocket library and does not pretend to be.
 */
import { createHash } from "node:crypto";
import type { IncomingMessage } from "node:http";
import type { Socket } from "node:net";

const WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
/** A media frame is ~200 bytes of JSON; a megabyte of frame is a
 *  broken or hostile peer, and the socket dies rather than
 *  buffering it. */
const MAX_FRAME_BYTES = 1_048_576;

export interface WsConnection {
  sendText(text: string): void;
  close(): void;
  onText: ((text: string) => void) | null;
  onClose: (() => void) | null;
}

/** Accept an HTTP upgrade request as a WebSocket. Returns null
 *  (and destroys the socket) when the handshake is not a valid
 *  RFC 6455 opening — the caller has already decided this path
 *  is the media socket; anything malformed here is not Twilio. */
export function acceptWebSocket(req: IncomingMessage, socket: Socket): WsConnection | null {
  const key = req.headers["sec-websocket-key"];
  const upgrade = String(req.headers["upgrade"] ?? "").toLowerCase();
  if (upgrade !== "websocket" || typeof key !== "string" || !key) {
    socket.destroy();
    return null;
  }
  const accept = createHash("sha1").update(key + WS_GUID).digest("base64");
  socket.write(
    "HTTP/1.1 101 Switching Protocols\r\n" +
      "Upgrade: websocket\r\n" +
      "Connection: Upgrade\r\n" +
      `Sec-WebSocket-Accept: ${accept}\r\n` +
      "\r\n",
  );
  return new WsSocket(socket);
}

class WsSocket implements WsConnection {
  onText: ((text: string) => void) | null = null;
  onClose: (() => void) | null = null;
  private buffer: Buffer = Buffer.alloc(0);
  private fragments: Buffer[] = [];
  private closed = false;

  constructor(private socket: Socket) {
    socket.on("data", (chunk: Buffer) => this.feed(chunk));
    socket.on("close", () => this.finish());
    socket.on("error", () => this.finish());
  }

  sendText(text: string): void {
    if (this.closed) return;
    this.socket.write(encodeFrame(0x1, Buffer.from(text, "utf8")));
  }

  close(): void {
    if (this.closed) return;
    try {
      this.socket.write(encodeFrame(0x8, Buffer.alloc(0)));
    } catch { /* socket already gone */ }
    this.socket.end();
    this.finish();
  }

  private finish(): void {
    if (this.closed) return;
    this.closed = true;
    this.onClose?.();
  }

  private feed(chunk: Buffer): void {
    this.buffer = this.buffer.length ? Buffer.concat([this.buffer, chunk]) : chunk;
    for (;;) {
      const frame = this.nextFrame();
      if (!frame) return;
      if (frame === "fatal") {
        this.socket.destroy();
        this.finish();
        return;
      }
      const { fin, opcode, payload } = frame;
      if (opcode === 0x8) { // close
        this.close();
        return;
      }
      if (opcode === 0x9) { // ping → pong, same payload
        if (!this.closed) this.socket.write(encodeFrame(0xa, payload));
        continue;
      }
      if (opcode === 0xa) continue; // pong: nothing owed
      if (opcode === 0x1 || opcode === 0x2 || opcode === 0x0) {
        this.fragments.push(payload);
        if (fin) {
          const whole = Buffer.concat(this.fragments);
          this.fragments = [];
          if (whole.length > MAX_FRAME_BYTES) {
            this.socket.destroy();
            this.finish();
            return;
          }
          this.onText?.(whole.toString("utf8"));
        }
        continue;
      }
      // Unknown opcode: not a peer we speak to.
      this.socket.destroy();
      this.finish();
      return;
    }
  }

  /** Peel one frame off the buffer, or null when more bytes are
   *  needed, or "fatal" when the framing is invalid (unmasked
   *  client frames are a protocol violation — RFC 6455 §5.1 —
   *  and Twilio always masks). */
  private nextFrame():
    | { fin: boolean; opcode: number; payload: Buffer }
    | null
    | "fatal" {
    const buf = this.buffer;
    if (buf.length < 2) return null;
    const fin = (buf[0] & 0x80) !== 0;
    const opcode = buf[0] & 0x0f;
    const masked = (buf[1] & 0x80) !== 0;
    let length = buf[1] & 0x7f;
    let off = 2;
    if (length === 126) {
      if (buf.length < off + 2) return null;
      length = buf.readUInt16BE(off);
      off += 2;
    } else if (length === 127) {
      if (buf.length < off + 8) return null;
      const big = buf.readBigUInt64BE(off);
      if (big > BigInt(MAX_FRAME_BYTES)) return "fatal";
      length = Number(big);
      off += 8;
    }
    if (length > MAX_FRAME_BYTES) return "fatal";
    if (!masked) return "fatal";
    if (buf.length < off + 4 + length) return null;
    const mask = buf.subarray(off, off + 4);
    off += 4;
    const payload = Buffer.alloc(length);
    for (let i = 0; i < length; i++) {
      payload[i] = buf[off + i] ^ mask[i % 4];
    }
    this.buffer = buf.subarray(off + length);
    return { fin, opcode, payload };
  }
}

/** Server frames are never masked (RFC 6455 §5.1). */
export function encodeFrame(opcode: number, payload: Buffer): Buffer {
  const length = payload.length;
  let header: Buffer;
  if (length < 126) {
    header = Buffer.from([0x80 | opcode, length]);
  } else if (length < 65536) {
    header = Buffer.alloc(4);
    header[0] = 0x80 | opcode;
    header[1] = 126;
    header.writeUInt16BE(length, 2);
  } else {
    header = Buffer.alloc(10);
    header[0] = 0x80 | opcode;
    header[1] = 127;
    header.writeBigUInt64BE(BigInt(length), 2);
  }
  return Buffer.concat([header, payload]);
}
