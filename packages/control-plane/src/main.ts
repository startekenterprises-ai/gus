/**
 * Control plane entrypoint.
 *
 * Env:
 *   GUS_STATE_DIR     durable state (ledger, jobs, receipts, kill flag)
 *   GUS_COMM_SOCKET   unix socket path inside the shared comm volume
 *   GUS_CHANNEL       "fake-file" (Phase 0 harness) | "telegram"
 *   GUS_FAKE_INBOUND / GUS_FAKE_OUTBOUND   fake transport files
 *   GUS_TELEGRAM_BOT_TOKEN                 telegram channel credential
 *   GUS_TELEGRAM_TRANSPORT "botapi" (default when channel=telegram)
 *   GUS_VAULT_KEY_FILE  host key for the Vault Broker
 *                       (default: <state>/vault.key, created 0600)
 *   GUS_EGRESS_POLICY   egress allowlist + injection bindings
 *                       (default: <state>/egress-policy.json; a missing
 *                       file is a deny-all policy, by design)
 *   GUS_POLICY          approval policy file (default:
 *                       <state>/policy.json; a missing file is the
 *                       strict built-in policy, by design)
 *   Governor caps:      <state>/governor.json (re-read per call; a
 *                       missing file is the conservative default caps)
 *   Phase 3 (Updater):  GUS_INSTALL_DIR (default /install; the slot
 *                       pointer there is what makes updates available),
 *                       GUS_RELEASES_DIR (default <state>/releases —
 *                       release bundles are read from <dir>/<version>/),
 *                       GUS_UPDATE_PUBKEY (default <state>/update-pubkey.pem;
 *                       no pinned key = updates refuse, by design)
 *
 * Operator vault admin (never reachable from the sandbox):
 *   node main.js vault-admin <add <name> <value|->|list|remove <name>>
 * runs against the state dir and exits before any server starts.
 * Phase 6 (Gmail pack): node main.js gmail-admin <status|revoke>
 * likewise; the pack's OAuth credential is the vault secret
 * "gmail-oauth" (docs/gmail-pack.md), its learned directory is
 * <state>/gmail-directory.json. The cleanup layer adds
 * gmail-admin cleanup <status|dry-run|archive|undo|show> (gmail-cleanup.ts),
 * cleanup schedule <status|enable|disable> (gmail-cleanup-scheduler.ts),
 * and cleanup proposals <list|generate|accept|reject> (gmail-cleanup-proposals.ts).
 */
import { appendFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { randomBytes } from "node:crypto";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import type { ChannelAdapter } from "@gus/shared";
import { GUS_VERSION } from "@gus/shared";
import { LocalReceiptIssuer, ShieldClient, ShieldGate } from "@gus/gate";
import { VaultBroker } from "@gus/vault";
import { EgressProxy } from "@gus/egress";
import { FrontDoor, FrontDoorServer, TOOL_CLASSES, claudeCodeConfigSnippet, type AllowanceRule } from "@gus/front-door";
import {
  PanelServer,
  type PanelBackend,
  type PanelFrontDoorData,
  type PanelJobData,
  type PanelVoiceSessionData,
} from "@gus/panel";
import type { ContextProfile, JobRecord } from "@gus/shared";
import { Governor } from "./governor.js";
import { JobRunner } from "./jobs.js";
import { CommServer } from "./comm-server.js";
import { ChannelHost } from "./channel-host.js";
import { PolicyStore } from "./policy.js";
import { ApprovalEngine } from "./approvals.js";
import { Updater } from "./updater.js";
import { runVaultAdmin } from "./vault-admin.js";
import { loadProviderConfig, resolveProvider, NATIVE_TOOLS } from "./providers.js";
import { estimateTokens } from "./provider.js";
import {
  localEnginePreset,
  probeLocalEndpoint,
  type LocalEngineKind,
} from "./local-models.js";
import {
  GmailAccountStore, GmailDirectory, GmailService, HttpGmailTransport,
  GMAIL_HARD_LINES, GMAIL_OAUTH_SECRET, defaultGmailPermissions,
  gmailAccountId, gmailCredentialHealth, gmailVaultNameFor, runGmailAdmin,
  loadGmailSignature, writeGmailSignature,
} from "./gmail.js";
import { GmailOAuthFlow, GMAIL_OAUTH_CLIENT_SECRET, validateOAuthClientSecret } from "./gmail-oauth.js";
import {
  HttpMicrosoftTransport, MICROSOFT_HARD_LINES, MicrosoftService,
  loadMicrosoftConfig, microsoftCredentialHealth, writeMicrosoftConfig,
} from "./microsoft.js";
import {
  MICROSOFT_NOT_CONFIGURED, MICROSOFT_OAUTH_SECRET, MICROSOFT_REDIRECT_URI,
  MICROSOFT_SCOPE_WORDS, MicrosoftOAuthFlow, validateMicrosoftClientId,
} from "./microsoft-oauth.js";
import { cleanupBatchRecord, GmailCleanupManifestStore, runGmailCleanupAdmin } from "./gmail-cleanup.js";
import { runGmailCleanupProposalsAdmin } from "./gmail-cleanup-proposals.js";
import { runGmailCleanupScheduleAdmin, startGmailCleanupScheduler } from "./gmail-cleanup-scheduler.js";
import { GitHubPublishService } from "./github.js";
import { MacService } from "./mac.js";
import { IMessageService, OsascriptIMessageTransport } from "./imessage.js";
import { BoardClient, BOARD_VAULT_NAME } from "./board.js";
import { BoardService, startDispatchPoller, appendPollerLog } from "./board-service.js";
import { connectBoardWithGoogle, keysHealth } from "./crew-pair.js";
import { relayLinkStart, relayLinkFinish, relayStatus, startCloudRelay, type RelayDeps } from "./cloud-relay.js";
import { aiEvidence, stampAccessReview } from "./ai-evidence.js";
import { pcShieldStatus, setPcShieldMode, pcKillSwitch } from "./pc-shield.js";
import { UtilitiesService, pbpaste } from "./utilities.js";
import { TrainingVault } from "@gus/training";
import { TrainingService } from "./training-service.js";
import { createMacHostAdapter } from "./mac-native.js";
import { Onboarding, DIGEST_PROMPT } from "./onboarding.js";
import { resolveChannelAdapter } from "./channel-setup.js";
import { BridgeInboxAdapter } from "./bridge-inbox.js";
import { PanelChatAdapter, PANEL_CHAT_CONVERSATION } from "./panel-chat.js";
import {
  VoiceAdapter,
  VoiceCallService,
  VoiceSessionService,
  loadVoiceConfig,
  probeEndpointDetailed,
  synthesize,
  SpeechServiceError,
  voiceConfigured,
  writeVoiceConfig,
  type VoiceSessionStateData,
} from "@gus/voice";
import { KokoroServerManager } from "@gus/kokoro-local";
import {
  ModelReceptionistBrain,
  PhoneBridgeServer,
  ReceptionistBrain,
  createPhoneSpeech,
  loadPhoneConfig,
  normalizeNumber,
  phoneConfigProblem,
  writePhoneConfig,
  type PhoneConfig,
} from "@gus/phone";
import { WatchFrameSource, readWatchTimeline } from "./watch.js";
import { loadDelegates } from "./delegates.js";
import {
  loadGovernorMode,
  readPermissiveActions,
  writeGovernorMode,
} from "./governor-mode.js";
import {
  BUDGET_PROFILES,
  writeBudgetProfile,
  type BudgetProfile,
} from "./budget-profile.js";
import { loadApproverPolicy, writeApproverPolicy } from "./approver-policy.js";
import {
  applyShieldPreset, decideActionClass, learnApprovalChoice, loadApprovalPolicy,
  type ShieldPreset,
} from "./approval-policy.js";
import { DEFAULT_DEFCON, defconPreset, loadDefcon, unifiedDefcon, writeDefcon, type DefconLevel } from "./defcon.js";
import { DeviceRegistry } from "./devices.js";
import { IdentityService } from "./identity.js";
import { MemoryWriteService } from "./memory-write.js";
import { resolveEntitlements } from "./entitlements.js";
import { SkillInstaller } from "./skills.js";
import { startHeartbeat } from "./heartbeat.js";
import { startLivenessBeat } from "./liveness.js";
import {
  CONTEXT_PROFILES,
  ContextAssembler,
  ContextPackStore,
} from "./context-pack.js";
import { JsonlLogCache } from "./log-cache.js";

const stateDir = process.env.GUS_STATE_DIR ?? "/state";
/** v0.90.9: Ollama downloads this core started (localPull) and
 *  is still waiting on — in-memory only; a restart forgets the
 *  tracking, never the download (Ollama owns that). */
const localPullsInFlight = new Set<string>();
const socketPath = process.env.GUS_COMM_SOCKET ?? "/comm/gus.sock";
mkdirSync(stateDir, { recursive: true });

const vault = new VaultBroker(
  `${stateDir}/vault.json`,
  process.env.GUS_VAULT_KEY_FILE ?? `${stateDir}/vault.key`,
);

if (process.argv[2] === "vault-admin") {
  process.exit(runVaultAdmin(process.argv.slice(3), vault));
}

// Phase 6: the Gmail pack's learned directory (known correspondents +
// blocked senders). Constructed before the gmail-admin branch so the
// CLI can report/revoke against the same file the service maintains.
const gmailDirectory = new GmailDirectory(`${stateDir}/gmail-directory.json`);
// v0.100.4: named Gmail accounts registry (labels/permissions only,
// never secrets — each account's OAuth material is its own vault entry).
const gmailAccounts = new GmailAccountStore(`${stateDir}/gmail-accounts.json`);
// v0.100.4: pending browser-connect flows (loopback PKCE).
const gmailOAuthFlows = new Map<string, GmailOAuthFlow>();
// v0.100.26: pending Microsoft browser-connect flows.
const microsoftOAuthFlows = new Map<string, MicrosoftOAuthFlow>();
const microsoftConfigPath = `${stateDir}/microsoft-config.json`;
const microsoftAccountLabel = (): string | undefined =>
  vault.withSecret(MICROSOFT_OAUTH_SECRET, (v) => {
    try { return (JSON.parse(v) as { account?: string }).account; }
    catch { return undefined; }
  });

if (process.argv[2] === "gmail-admin") {
  const rest = process.argv.slice(3);
  // The cleanup layer (gmail-cleanup.ts) is an operator surface of
  // the same pack: `gmail-admin cleanup <status|dry-run|archive|undo|show|verify>`.
  // It needs the state dir (rule file + manifest store), so it is
  // routed here rather than inside runGmailAdmin.
  if (rest[0] === "cleanup") {
    // The chunk-3 arming surface (`gmail-admin cleanup schedule
    // <status|enable|disable>`) lives with the scheduler; it only
    // ever reads/writes its own config file in the state dir.
    if (rest[1] === "schedule") {
      process.exit(await runGmailCleanupScheduleAdmin(rest.slice(2), { stateDir }));
    }
    // The chunk-4 proposals surface (`gmail-admin cleanup
    // proposals <list|generate|accept <id>|reject <id>>`) lives
    // with the proposals module; it reads the mailbox (generate)
    // and writes only the proposals file and — on an explicit
    // accept — the operator's rule file.
    if (rest[1] === "proposals") {
      process.exit(
        await runGmailCleanupProposalsAdmin(rest.slice(2), {
          vault,
          directory: gmailDirectory,
          stateDir,
          transport: new HttpGmailTransport(vault),
        }),
      );
    }
    process.exit(
      await runGmailCleanupAdmin(rest.slice(1), {
        vault,
        directory: gmailDirectory,
        stateDir,
        transport: new HttpGmailTransport(vault),
      }),
    );
  }
  process.exit(await runGmailAdmin(rest, vault, gmailDirectory));
}

const governor = new Governor(stateDir);
const receipts = new LocalReceiptIssuer(`${stateDir}/receipt-stub.key`);
const jobs = new JobRunner(stateDir, receipts);

// Phase 1: the egress proxy — the sandbox's only path outside, executed
// here in the control plane. The vault is handed to the proxy (injection
// happens in this process's memory) and to nothing else.
const egress = new EgressProxy({
  vault,
  policyPath: process.env.GUS_EGRESS_POLICY ?? `${stateDir}/egress-policy.json`,
  logPath: `${stateDir}/egress.jsonl`,
  receiptsPath: `${stateDir}/egress-receipts.jsonl`,
  issuer: receipts,
});

/** The control plane's runtime log: JSON lines in the state dir —
 *  the same shape the panel-binding and boot-sweep entries below use. */
function runtimeLog(level: "info" | "warn" | "error", text: string): void {
  appendFileSync(
    `${stateDir}/runtime-log.jsonl`,
    JSON.stringify({ ts: Date.now(), level, text }) + "\n",
  );
}

// Channel resolution (channel-setup.ts): telegram WITH a token — env
// first, the vault's "telegram-bot" secret (stored by the panel's
// setup wizard) as fallback — is a live TelegramAdapter, exactly as
// before. Telegram with NO token yet no longer throws: startup
// continues with an unconfigured stand-in adapter and one loud
// warning, so the setup panel binds and the first-run wizard can
// store the token. (The throw crash-looped fresh installs under the
// Mac app's launchd KeepAlive before the panel ever came up — the
// panel is the only place the token can be stored, so throwing made
// onboarding impossible without CLI knowledge.)
const channelKind = process.env.GUS_CHANNEL ?? "fake-file";
const adapter: ChannelAdapter = resolveChannelAdapter({
  channelKind,
  envToken: process.env.GUS_TELEGRAM_BOT_TOKEN,
  fakeInbound: process.env.GUS_FAKE_INBOUND,
  fakeOutbound: process.env.GUS_FAKE_OUTBOUND,
  readVaultSecret: (name) => vault.withSecret(name, (v) => v),
  log: runtimeLog,
}).adapter;

// Phase 2: the Approval Engine + policy store. Policy is re-read from
// its file on every classification; approval timeouts come from the
// same file, re-read at creation time. Expiry settles parked jobs via
// the host (timeout = deny, failed-loudly, receipted).
const policy = new PolicyStore(process.env.GUS_POLICY ?? `${stateDir}/policy.json`, {
  gmailDirectoryPath: `${stateDir}/gmail-directory.json`,
});
const approvals = new ApprovalEngine(stateDir, () => policy.load().approvalTimeoutMs);

// Phase 4: the Agent-Shield gate (spec §1.7). The API key lives in
// the vault; before onboarding provisions one, the gate is inert
// unless policy requires it — then it fails closed and says so. The
// base URL is config (GUS_SHIELD_BASE_URL) so drills can point the
// identical wiring at a stand-in when the live API is unreachable.
const shieldGate = new ShieldGate({
  client: new ShieldClient({ vault, baseUrl: process.env.GUS_SHIELD_BASE_URL }),
  policy: () => policy.shieldPolicy(),
  logPath: `${stateDir}/gate.jsonl`,
  // v0.4: the Governor mode (governor-mode.ts) — re-read per scan.
  mode: () => loadGovernorMode(stateDir),
});

// v0.51 (Front Door step 1): the Shield-gated MCP gateway — other
// agents connect THROUGH GUS ("Don't switch. Plug in."). The door
// mediates through the SAME ShieldGate and PolicyStore as GUS's own
// jobs; it forks neither. The upstream (one, from front-door.json)
// connects lazily on first use, and the HTTP surface starts beside
// the panel below — a bind failure is logged, never fatal, exactly
// like the panel's.
// v0.51 (Front Door step 1): the Shield-gated MCP gateway — other
// agents connect THROUGH GUS ("Don't switch. Plug in."). The door
// mediates through the SAME ShieldGate and PolicyStore as GUS's own
// jobs; it forks neither. Upstreams (from front-door.json) connect
// lazily on first use, and the HTTP surface starts beside the
// panel below — a bind failure is logged, never fatal, exactly
// like the panel's.
//
// v0.55 (step 2): calls outside a delegate's allowance profile
// park on the SAME ApprovalEngine GUS's own jobs park in — the
// adapter below is the whole bridge. The engine's record is the
// approval: hash-bound to the exact call, single-use, resolved
// from the panel's Approvals queue (resolveApproval branches on
// the fd- jobId — there is no job to resume; the gateway is the
// executor waiting on the record).
const frontDoor = new FrontDoor({
  stateDir,
  gate: shieldGate,
  classify: (call) => policy.classify(call),
  approvals: {
    request: ({ callId, delegate, tool, args, reason }) => {
      const rec = approvals.create({
        jobId: callId,
        conversationId: `front-door:${delegate}`,
        tool,
        args,
        reason,
      });
      return { id: rec.id, expiresAt: rec.expiresAt };
    },
    view: (id) => {
      const rec = approvals.get(id);
      return rec
        ? { status: rec.status, args: rec.args, resolvedBy: rec.resolvedBy }
        : undefined;
    },
    consume: (id) => {
      approvals.consume(id);
    },
  },
});
/** Set once the Front Door's HTTP surface is listening; the panel
 *  backend reads it per request, so the Front Door page shows the
 *  address clients should point at (and the snippet built on it). */
let frontDoorListenUrl: string | null = null;

// v0.10 (Memory Slice A): the context pack — the operator's curated
// memory files under <state>/context/, assembled by the control
// plane into jobs' primary model calls (context-pack.ts). Seeding
// creates the templates on first run and NEVER overwrites an
// operator edit; the assembler screens with the secret-guard and
// scans through the same Shield gate as every other surface. The
// pack is reference data, never authority — nothing in this wiring
// gives it a path to policy, caps, or approvals.
const contextStore = new ContextPackStore(stateDir);
contextStore.ensureSeeded();
const contextAssembler = new ContextAssembler(contextStore, shieldGate);
// v0.13.0 (Memory Slice B): the write loop over the same store —
// memory_propose candidates from jobs, the operator's /remember
// and /forget, and promotion (memory-write.ts, implemented
// against the MemoryStore interface the store now satisfies).
// Wired three ways below: the CommServer (the model's tool), the
// ChannelHost (the operator's commands), and the panel backend
// (the Memory inbox). Nothing here gives memory a path to
// policy, caps, or approvals — the pack stays data, and every
// write path is either the operator's own words or an inert
// candidate only the operator can promote.
const memoryWrite = new MemoryWriteService(contextStore);

// Phase 6: the Gmail pack. Executes in this process (like the egress
// proxy): the OAuth credential stays in the vault, inbound mail is
// Shield-scanned before it can reach the model, outbound mail passes
// the secret-guard, and the classifier reads the same directory file
// this service maintains. Until the operator stores a "gmail-oauth"
// secret, every pack call fails loudly with the setup pointer.
const gmail = new GmailService(new HttpGmailTransport(vault), {
  directory: gmailDirectory,
  shield: shieldGate,
  vault,
  signature: () => loadGmailSignature(`${stateDir}/gmail-signature.json`),
  accounts: gmailAccounts,
  transportForAccount: (account) => new HttpGmailTransport(vault, undefined, account.vaultName),
});

// v0.100.26: the Microsoft pack (OneDrive/SharePoint/Outlook
// via Graph). Same shape as Gmail: vault credential, Shield
// inbound, secret-guard outbound, signature on directed sends,
// receipt per tool call. Ships unconfigured (no client ID) and
// says so plainly until Glenn pastes the Entra client ID.
const microsoft = new MicrosoftService(new HttpMicrosoftTransport(vault), {
  shield: shieldGate,
  vault,
  signature: () => loadGmailSignature(`${stateDir}/gmail-signature.json`),
  clientId: () => loadMicrosoftConfig(microsoftConfigPath).clientId,
  accountLabel: microsoftAccountLabel,
  onReceipt: (r) => appendFileSync(
    `${stateDir}/microsoft-receipts.jsonl`, JSON.stringify(r) + "\n"),
});

// Phase 7: the Mac-control pack. Executes in this process (like the
// Gmail pack): the classifier applies the Nova Always/Once model, the
// service enforces the fs/shell jail from the policy's mac section,
// and every executed action verifies its post-condition against the
// host. Phase 8: the host adapter is the native bridge when the
// GusMacHost helper is present on this host. The wiring resolves
// lazily, per call (mac-native.ts): a helper that appears after this
// process booted is picked up on the next mac_* call, and until one
// exists the unavailable adapter refuses every mac_* execution
// plainly and loudly, exactly as before.
// The host adapter stays reachable as `macHost`: v0.6's Watch
// view asks it for observations directly (the operator watching
// is not an agent action — no job, no classification, no caps;
// the frame is served by the panel and never stored).
const macHost = createMacHostAdapter();
const mac = new MacService(macHost, {
  workDirs: () => policy.load().mac.workDirs,
  shield: shieldGate,
  vault,
});

// v0.9.5 (Step 2): the GitHub publish pack. Executes in this process
// (like the Gmail and Mac packs): the classifier parks every publish
// for a one-time approval, and the service uses the vaulted "github"
// token only inside withSecret callbacks — a shell job cannot reach
// it (child process; the vault never crosses a process boundary) and
// the egress proxy cannot carry a binary DMG, so the publish lives
// here, where the vault callback and the file bytes meet.
const github = new GitHubPublishService({ vault });

// v0.96.1: Messages send/receive (Mac core), gated by the
// app-permissions Messages level, Shield-scanned, receipted.
// v0.96.3: Easter-egg utilities (keep-awake/jiggler, type-into-
// console) over the Mac helper + clipboard, receipted.
const utilities = new UtilitiesService({
  keepAwakeStart: async (minutes, jiggle) => {
    if (!macHost.keepAwakeStart) throw new Error("keep-awake needs the GUS Mac helper — is GUS.app running on this Mac?");
    return macHost.keepAwakeStart(minutes, jiggle);
  },
  keepAwakeStop: async () => {
    if (!macHost.keepAwakeStop) throw new Error("keep-awake needs the GUS Mac helper — is GUS.app running on this Mac?");
    return macHost.keepAwakeStop();
  },
  keepAwakeStatus: async () => {
    if (!macHost.keepAwakeStatus) throw new Error("keep-awake needs the GUS Mac helper — is GUS.app running on this Mac?");
    return macHost.keepAwakeStatus();
  },
  typeText: (text) => macHost.typeText(text),
  frontApp: async () => (await macHost.probe()).frontApp,
  clipboardText: pbpaste,
}, { receiptsPath: `${stateDir}/utilities-receipts.jsonl`, vault });

// v0.97.1: Train Your GUS in-app — the same vault the CLI uses
// (~/.gus/training, GUS_TRAINING_DIR override), behind Settings
// buttons so nobody needs Terminal. Export lands in Downloads.
const training = new TrainingService(
  new TrainingVault(process.env.GUS_TRAINING_DIR ?? join(homedir(), ".gus", "training")),
  join(homedir(), "Downloads"), stateDir);

const imessage = new IMessageService(new OsascriptIMessageTransport(), {
  level: () => policy.load().mac.appPermissions?.messages ?? "off",
  receiptsPath: `${stateDir}/imessage-receipts.jsonl`,
  shield: shieldGate,
  vault,
});

// Phase 10: the Bridge Inbox — file-based delegate ingress (Telegram
// never delivers bot-to-bot messages, so Nova's requests arrive as
// files; bridge-inbox.ts). Inert without a `bridge` binding in
// delegates.json. Its outbound forwards through the primary adapter,
// and (v0.6) host deliveries route per conversation — for bridge
// conversations that still means this adapter, whose send forwards
// to Telegram as before.
// v0.6: the panel Chat adapter — the panel as a channel, its
// transcript durable in chat.jsonl (panel-chat.ts).
const bridge = new BridgeInboxAdapter(stateDir, {
  sendVia: (msg) => adapter.send(msg),
});
const panelChat = new PanelChatAdapter(stateDir);
// v0.9: the voice channel — "Call GUS". A third channel adapter
// next to the panel chat, with the same standing: transcripts
// enter as ordinary inbound messages (secret-guard, Shield
// ingress scan, classifier, caps, receipts — no bypass), kill and
// confirm/deny speech acts become the channel's existing /stop,
// /approve <id> and /deny <id> commands, and the speech services
// are the operator's own local endpoints (voice.json). The call
// service's pending-approval lookup is the Approval Engine's own
// pending list, filtered to this conversation — the park the
// operator hears read back is the record itself.
const voiceAdapter = new VoiceAdapter();
const voiceApprovals = {
  pendingFor: (conversationId: string) =>
    approvals.pending().find((r) => r.conversationId === conversationId),
};
const voiceService = new VoiceCallService(stateDir, voiceAdapter, voiceApprovals);
// v0.9.1: the live call — a session service over the SAME
// adapter and the SAME turn logic (its own VoiceCallService
// instance internally, so a session turn and a push-to-talk
// turn are the same code path into the host). Streaming ears
// (VAD-segmented PCM chunks), a streamed mouth (sentence
// segments), barge-in, idle/max-length endings, per-turn
// latency — all inside the voice package; this file only wires.
// v0.17.2: the bundled Kokoro engine's supervisor. Constructed
// here and only here; NOTHING about it runs at startup — the
// server spawns when the bundled engine is selected in Settings
// (the save below ensures it) or when a call resolves the
// bundled mouth, and it stops when the engine is switched away
// or the process shuts down. The model lives in ~/.gus/models,
// outside the state dir and outside the app bundle, so neither
// a state reset nor an app update re-downloads it.
const kokoroManager = new KokoroServerManager({
  modelDir: join(homedir(), ".gus", "models"),
});
const voiceSessions = new VoiceSessionService(stateDir, voiceAdapter, voiceApprovals, {
  // v0.84.0: a Core call's settled turns join the ONE
  // conversation (panelChat's store) — the Mac's chat shows
  // them as they land and the phone's text chat syncs them.
  // The session gates incognito calls itself; recording
  // never dispatches (the voice channel already did).
  onTurnRecorded: (direction, text, photos) =>
    panelChat.recordVoiceTurn(direction, text, photos),
  bundledTts: {
    baseUrl: kokoroManager.baseUrl,
    ensureRunning: async () => {
      const s = await kokoroManager.ensureRunning();
      return {
        serverUp: s.state === "ready" || s.state === "downloading" || s.state === "starting",
        modelReady: s.state === "ready",
        downloading: s.state === "downloading",
        progress: s.progress,
        detail: s.detail,
      };
    },
  },
});
const watchFrames = new WatchFrameSource(macHost);
// v0.9.9: the host also gets the voice Shield-scan switch,
// read live from voice.json on every voice job — off means the
// host skips the ingress scan for voice turns only
// (scan-skipped-by-operator, stamped on the turn record); the
// config's defensive parse defaults it ON.
const host = new ChannelHost(
  stateDir,
  governor,
  jobs,
  [adapter, bridge, panelChat, voiceAdapter],
  approvals,
  shieldGate,
  () => loadVoiceConfig(stateDir).shieldScan === false,
);
approvals.onExpire = (req) => {
  // v0.55 (Front Door step 2): a front-door park has no job to
  // settle and no channel conversation to notify — the gateway is
  // waiting on the record itself and delivers the timeout refusal
  // to the MCP client. The host's job machinery stays out of it.
  if (req.jobId.startsWith("fd-")) return;
  host.handleApprovalExpired(req);
};
// v0.100.17 board/dispatch: token from vault only, receipts to file.
const boardClient = new BoardClient(
  () => { try { const t = vault.withSecret(BOARD_VAULT_NAME, (v) => v); return t ? { kind: "token" as const, token: t } : null; } catch { return null; } },
  { onReceipt: (r) => appendFileSync(`${stateDir}/board-receipts.jsonl`, JSON.stringify(r) + "\n") },
);
// v0.100.20 DEFCON migration: no defcon.json = DEFCON 5 open
// alpha default (Glenn), applied once; later flips respected.
if (!existsSync(`${stateDir}/defcon.json`)) {
  writeDefcon(stateDir, DEFAULT_DEFCON, "v0.100.20-default");
  applyShieldPreset(stateDir, "open", "defcon5-default");
}
const boardService = new BoardService(boardClient, stateDir);
const comm = new CommServer(socketPath, governor, jobs, {
  onRuntimeHello: () => host.onRuntimeHello(),
  onModelIssued: (jobId, text) => host.onModelIssued(jobId, text),
  onModelRefused: (jobId, detail) => host.onModelRefused(jobId, detail),
  noteAuthorizedWrite: (jobId, path, content) => host.noteAuthorizedWrite(jobId, path, content),
  onApprovalRequested: (req) => host.onApprovalRequested(req),
  noteApprovedExecution: (jobId, tool, args) => host.noteApprovedExecution(jobId, tool, args),
  onDenied: (jobId, tool, note) => host.onDenied(jobId, tool, note),
  onCapExceeded: (jobId, detail) => host.onCapExceeded(jobId, detail),
  onContextBlocked: (jobId, blocked) => host.onContextBlocked(jobId, blocked),
  onJobUpdate: (jobId, note) => host.onJobUpdate(jobId, note),
  onJobFinal: (jobId, text) => host.onJobFinal(jobId, text),
  onPermissiveAction: (jobId, detail) => host.onPermissiveAction(jobId, detail),
  logRuntime: (level, text) =>
    appendFileSync(`${stateDir}/runtime-log.jsonl`, JSON.stringify({ ts: Date.now(), level, text }) + "\n"),
}, policy, approvals, egress, shieldGate, () => resolveProvider(stateDir, vault), gmail, mac, () => loadGovernorMode(stateDir), () => loadApproverPolicy(stateDir), github, contextAssembler, {
  // v0.13.0 (Memory Slice B): memory_propose, adapted to the
  // CommServer's MemoryGate contract. The candidate's origin is
  // the JOB's recorded origin (never the model's say-so), and the
  // tool call's Shield receipt — when the gate produced one —
  // rides into the candidate record, so a proposal carries the
  // same audit link as every other gated surface.
  propose: (jobId, args, shieldReceiptId) => {
    const job = jobs.get(jobId);
    const r = memoryWrite.propose({
      jobId,
      origin: job?.origin ?? "operator",
      category: typeof args.category === "string" ? args.category : undefined,
      text: typeof args.text === "string" ? args.text : "",
      source: typeof args.source === "string" ? args.source : undefined,
      shieldReceiptId,
    });
    return r.ok
      ? {
          ok: true,
          summary:
            `Candidate recorded (${r.candidate.id}) — pending operator review in the Memory inbox. ` +
            "It is not memory yet: only the operator can promote it.",
        }
      : { ok: false, summary: r.detail };
  },
}, imessage, utilities, (actionClass) => decideActionClass(stateDir, actionClass), boardService, microsoft);
host.attachComm(comm);
host.bindMemoryCommands(memoryWrite);

// Phase 3: the Updater. Constructed always (its queries power
// /version), but the pipeline only runs in a slots layout — with no
// install pointer (the legacy flat containers of Phases 0–2) begin()
// refuses plainly. Promotion restarts THIS process via requestSelfExit:
// the slot launcher boots whatever the pointer names.
const updater = new Updater(
  stateDir,
  process.env.GUS_INSTALL_DIR ?? "/install",
  process.env.GUS_RELEASES_DIR ?? `${stateDir}/releases`,
  process.env.GUS_UPDATE_PUBKEY ?? `${stateDir}/update-pubkey.pem`,
  dirname(socketPath),
  jobs,
  governor,
  approvals,
  policy,
  comm,
  egress,
);
updater.bindHost({
  notify: (conversationId, text) => host.notifyOperator(conversationId, text),
  requestSelfExit: () => {
    // Give the just-sent notice a beat to land, then exit cleanly;
    // the launcher starts the pointer's slot.
    setTimeout(() => process.exit(0), 300);
  },
  pushConfirmationJob: (conversationId) => host.runSystemJob(conversationId, "hello — update confirmation check"),
});
host.bindUpdateCommands({
  startUpdate: (conversationId, version) => {
    const job = jobs.create("update", conversationId, `update to ${version}`);
    jobs.transition(job.id, "running");
    return updater.begin(job.id, version, conversationId);
  },
  // v0.4: stage the latest APP release for the one-click installer.
  // Only metadata crosses here — release tag, DMG URL, and the
  // published sha256 — into pending-update.json; the app downloads
  // and verifies before it swaps anything.
  stageUpdate: async () => {
    const isNewer = (a: string, b: string): boolean => {
      const pa = a.split(".").map((n) => parseInt(n, 10) || 0);
      const pb = b.split(".").map((n) => parseInt(n, 10) || 0);
      for (let i = 0; i < Math.max(pa.length, pb.length); i++) {
        const x = pa[i] ?? 0;
        const y = pb[i] ?? 0;
        if (x !== y) return x > y;
      }
      return false;
    };
    const res = await fetch("https://api.github.com/repos/startekenterprises-ai/gus/releases/latest", {
      headers: { accept: "application/vnd.github+json", "user-agent": "gus-control-plane" },
    });
    if (!res.ok) return `Couldn't reach GitHub releases (HTTP ${res.status}). Nothing staged.`;
    const rel = (await res.json()) as {
      tag_name?: string;
      assets?: { name: string; browser_download_url: string }[];
    };
    const version = (rel.tag_name ?? "").replace(/^v/, "");
    if (!version) return "The latest release has no version tag. Nothing staged.";
    if (!isNewer(version, GUS_VERSION)) {
      return `Already current — this GUS is v${GUS_VERSION} and the latest release is v${version}. Nothing staged.`;
    }
    const dmg = rel.assets?.find((a) => a.name.endsWith(".dmg"));
    const shaAsset = rel.assets?.find((a) => a.name.endsWith(".dmg.sha256"));
    if (!dmg || !shaAsset) return `Release v${version} has no DMG + checksum attached yet. Nothing staged.`;
    const shaRes = await fetch(shaAsset.browser_download_url);
    if (!shaRes.ok) return `Couldn't fetch the release checksum (HTTP ${shaRes.status}). Nothing staged.`;
    const sha256 = (await shaRes.text()).trim().split(/\s+/)[0]?.toLowerCase() ?? "";
    if (!/^[0-9a-f]{64}$/.test(sha256)) return "The release checksum file didn't contain a sha256. Nothing staged.";
    writeFileSync(
      `${stateDir}/pending-update.json`,
      JSON.stringify(
        { version, dmgUrl: dmg.browser_download_url, sha256, stagedBy: "control-plane", ts: Date.now() },
        null,
        2,
      ) + "\n",
    );
    return (
      `📦 Update staged: GUS v${version} (this GUS is v${GUS_VERSION}). ` +
      `Install it from the GUS.app menu — "Install Staged Update" — it downloads, verifies the sha256, swaps, and relaunches. ` +
      `Vault, policy, jobs and receipts are never touched by an update.`
    );
  },
  versionText: () => {
    const { pointer, runtimeVersion } = updater.versionInfo();
    return (
      `GUS control plane v${GUS_VERSION} · agent runtime v${runtimeVersion ?? "(not connected)"}` +
      (pointer ? ` · slot ${pointer.slot} live (v${pointer.version})` : " · flat layout (no install slots)")
    );
  },
});

// Phase 4: onboarding service + skill installer + the operator
// panel. The panel backend delegates EVERYTHING to the engines above
// — approvals resolve through ChannelHost.resolveApproval (the same
// hash-bound path as Telegram buttons), the kill switch is the
// Governor's flag, secrets go vault.add() and are never read back.
const onboarding = new Onboarding(stateDir, {
  vault,
  gate: shieldGate,
  policy,
  governor,
  runFirstJob: () => host.runSystemJob("onboarding", DIGEST_PROMPT, "digest"),
});
// v0.13.0 (redo R1): the identity service — ONE GUS identity,
// minted once into identity.json, with the provider seam on it
// (identity.ts): no-login local by default, an optional local
// password, and Google/Apple/SSO as seam stubs in this build.
// The panel backend below is its only surface.
const identityService = new IdentityService(stateDir);
// The device registry (v0.12.0), re-homed in v0.13.0: devices are
// credentials OF the identity — the registry stamps the identity
// id on its file and on every record it enrolls — and the
// pairing-grant flow is deleted (devices.ts; enrollment is a
// local act now, and the redo's phone app will sign in with the
// identity itself). The panel backend below is its only surface;
// the registry file is re-read per authentication, so a
// revocation lands on the very next request.
const deviceRegistry = new DeviceRegistry(stateDir, identityService.identity().id);
const skillInstaller = new SkillInstaller(stateDir);

/** v0.14.0 (R2): the receipt→verify-URL extraction runs once
 *  per appended gate line through the incremental log cache
 *  (log-cache.ts); building the Map from the cached pairs is
 *  pointer work, not a re-parse of the whole gate log — this
 *  runs on every /api/jobs and /api/chat/history poll. */
const gateVerifyCache = new JsonlLogCache<{ receiptId: string; verifyUrl: string }>();

function shieldVerifyUrls(): Map<string, string> {
  const entries = gateVerifyCache.read(`${stateDir}/gate.jsonl`, (raw) => {
    const r = raw as { receipt?: { receiptId?: string; verifyUrl?: string } };
    return r?.receipt?.receiptId && r.receipt.verifyUrl
      ? { receiptId: r.receipt.receiptId, verifyUrl: r.receipt.verifyUrl }
      : undefined;
  });
  const map = new Map<string, string>();
  for (const e of entries) map.set(e.receiptId, e.verifyUrl);
  return map;
}

/** The panel's job read model (shared by /api/jobs and the chat
 *  history, so the two windows can never disagree about a job). */
function toPanelJob(j: JobRecord, urls: Map<string, string>): PanelJobData {
  return {
    id: j.id,
    kind: j.kind,
    state: j.state,
    createdAt: j.createdAt,
    updatedAt: j.updatedAt,
    costUsd: j.costUsd,
    tokensIn: j.tokensIn,
    tokensOut: j.tokensOut,
    outcomeNote: j.outcomeNote,
    activityNote: j.activityNote,
    activityAt: j.activityAt,
    receiptId: j.receiptId,
    receiptVerifyUrl: j.receiptId?.startsWith("rcpt_")
      ? (urls.get(j.receiptId) ?? `${shieldGate.client.baseUrl}/v/${j.receiptId}`)
      : undefined,
    shieldReceipts: (j.shieldReceiptIds ?? []).map((id) => ({
      receiptId: id,
      verifyUrl: urls.get(id),
    })),
  };
}

/** v0.9.1: the voice session state, mapped onto the panel
 *  contract field for field (turns, latency, and the hearing
 *  ledger included) — the one place the voice package's shape
 *  becomes the panel's. */
function toPanelVoiceSession(s: VoiceSessionStateData): PanelVoiceSessionData {
  return {
    ok: s.ok,
    detail: s.detail,
    active: s.active,
    sessionId: s.sessionId,
    phase: s.phase,
    startedAt: s.startedAt,
    elapsedMs: s.elapsedMs,
    endedReason: s.endedReason,
    bargeIn: s.bargeIn,
    sttMode: s.sttMode,
    ttsMode: s.ttsMode,
    speechNotice: s.speechNotice,
    watch: s.watch ? { on: s.watch.on, cameras: s.watch.cameras, screen: s.watch.screen } : undefined,
    turns: s.turns.map((t) => ({
      index: t.index,
      startedAt: t.startedAt,
      transcript: t.transcript,
      ...(t.photos !== undefined ? { photos: t.photos } : {}),
      ...(t.watch ? { watch: true } : {}),
      kind: t.kind,
      detail: t.detail,
      replyText: t.replyText,
      interrupted: t.interrupted,
      latency: t.latency,
    })),
    lastLatency: s.lastLatency,
    hearing: s.hearing
      ? {
          chunksReceived: s.hearing.chunksReceived,
          lastRms: s.hearing.lastRms,
          maxRms: s.hearing.maxRms,
          inUtteranceMs: s.hearing.inUtteranceMs,
          utterancesCompleted: s.hearing.utterancesCompleted,
        }
      : undefined,
    lastSession: s.lastSession ? toPanelVoiceSession(s.lastSession) : undefined,
  };
}

// v0.90.6: the phone bridge's lifecycle, shared by boot and by
// Settings -> Phone line (Twilio): one holder, one sync. The
// bridge re-reads phone.json per call, so a settings save only
// has to start it (enabled), stop it (disabled), or restart it
// on a changed port — every other field lands on the next call
// by itself. Through v0.90.5 the bridge started only at boot,
// which made the config file the only door; the sync is what
// lets the settings pane be a real one. Saves serialize on a
// chain so two quick saves cannot race two servers onto the
// port. Non-fatal on bind error, like the panel: the control
// plane continues without it, and the settings read says so.
let phoneBridge: PhoneBridgeServer | undefined;
let phoneBridgeSync: Promise<void> = Promise.resolve();
/** v0.92.17: the phone receptionist's brain. "model" (the
 *  default) backs the seam with the operator's configured
 *  provider — local Ollama/MLX or Muse Spark alike — through
 *  completePlain (no tool protocol: a caller is not the
 *  operator), Governor-metered exactly like the approver's
 *  decision call (authorize/settle/refund, stub refused). Any
 *  failure — no provider, cap refusal, provider error — throws
 *  into the brain, which hands the call to the script in plain
 *  words. "script" pins the deterministic receptionist. One
 *  factory call per phone call; the Governor job id is per
 *  call so the per-job cap measures one call, not the line's
 *  whole life. */
let phoneCallSeq = 0;
function phoneBrainFor(config: PhoneConfig) {
  if (config.brain === "script") return new ReceptionistBrain(config.businessName);
  const jobId = `phone-${Date.now()}-${++phoneCallSeq}`;
  return new ModelReceptionistBrain({
    businessName: config.businessName,
    priceSheet: config.priceSheet,
    timeoutMs: config.brainTimeoutMs,
    complete: async (prompt, opts) => {
      const provider = resolveProvider(stateDir, vault);
      if (provider.kind === "stub" || !provider.completePlain) {
        throw new Error("no model provider is configured for the phone receptionist");
      }
      const decision = governor.authorize(
        jobId,
        estimateTokens(prompt),
        opts.maxTokensOut,
        provider.modelKey,
      );
      if (!decision.ok) {
        throw new Error(`the Governor refused the receptionist call (${decision.detail})`);
      }
      try {
        const completion = await provider.completePlain(prompt, opts);
        governor.settle(decision.reservationId, completion.tokensIn, completion.tokensOut);
        return completion.text;
      } catch (e) {
        try {
          governor.refund(decision.reservationId, "provider_error");
        } catch {
          /* reservation already closed — the refusal stands */
        }
        throw e;
      }
    },
  });
}

function syncPhoneBridge(): Promise<void> {
  const run = async (): Promise<void> => {
    const config = loadPhoneConfig(stateDir);
    if (!config.enabled) {
      await phoneBridge?.stop();
      phoneBridge = undefined;
      return;
    }
    if (phoneBridge && phoneBridge.port === config.port) return;
    if (phoneBridge) {
      await phoneBridge.stop();
      phoneBridge = undefined;
    }
    const bridge = new PhoneBridgeServer({
      stateDir,
      brainFor: phoneBrainFor,
      speech: createPhoneSpeech({
        stateDir,
        bundledTts: {
          baseUrl: kokoroManager.baseUrl,
          ensureRunning: async () => {
            const st = await kokoroManager.ensureRunning();
            return {
              serverUp: st.state === "ready" || st.state === "downloading" || st.state === "starting",
              detail: st.detail,
            };
          },
        },
      }),
      shield: {
        scan: async (direction, text, callId) => {
          const decision = await shieldGate.scanSurface(
            "inbound-message",
            `phone-${callId}-${direction}`,
            text,
            { fastScan: true },
          );
          return {
            allowed: decision.action === "allow",
            detail: decision.detail,
            ...(decision.receipt?.receiptId ? { receiptId: decision.receipt.receiptId } : {}),
          };
        },
      },
      onReceipt: (report) => panelChat.recordVoiceTurn("out", report),
      onError: (e) =>
        appendFileSync(
          `${stateDir}/runtime-log.jsonl`,
          JSON.stringify({ ts: Date.now(), level: "warn", text: `phone bridge error: ${e.message}` }) + "\n",
        ),
    });
    phoneBridge = bridge;
    await bridge.start();
    const problem = phoneConfigProblem(loadPhoneConfig(stateDir));
    appendFileSync(
      `${stateDir}/runtime-log.jsonl`,
      JSON.stringify({
        ts: Date.now(),
        level: problem ? "warn" : "info",
        text:
          bridge.port !== undefined
            ? `phone bridge listening on 127.0.0.1:${bridge.port}` +
              (problem ? ` — refusing calls: ${problem}` : " — ready for allowlisted callers")
            : "phone bridge could not bind (control plane continues without it)",
      }) + "\n",
    );
  };
  phoneBridgeSync = phoneBridgeSync.then(run, run);
  return phoneBridgeSync;
}

/** v0.90.6: the settings read — phone.json plus the live status
 *  trio the pane shows (token present, problem sentence,
 *  listening). The token itself never rides this wire. */
function phoneSettingsRead() {
  const config = loadPhoneConfig(stateDir);
  return {
    ...config,
    authTokenSet: Boolean(process.env[config.authTokenEnv]),
    problem: phoneConfigProblem(config),
    listening: phoneBridge?.port !== undefined,
  };
}

const panelBackend: PanelBackend = {
  status: () => {
    const cfg = loadProviderConfig(stateDir);
    const spend = governor.spendSummary();
    const sp = policy.shieldPolicy();
    return {
      version: GUS_VERSION,
      edition: resolveEntitlements(stateDir).edition,
      identityId: identityService.identity().id,
      identityProvider: identityService.identity().provider,
      killed: governor.isKilled(),
      shield: {
        provisioned: shieldGate.provisioned(),
        required: sp.required,
        onUnavailable: sp.onUnavailable,
        baseUrl: shieldGate.client.baseUrl,
      },
      provider: { id: cfg.provider, model: cfg.model },
      pendingApprovals: approvals.pending().length,
      spendTodayUsd: spend.todayUsd,
      spendMonthUsd: spend.monthUsd,
      settings: (() => {
        const names = vault.listNames();
        const keyNameByProvider: Record<string, string> = {
          gemini: "gemini",
          openai: "openai",
          anthropic: "anthropic",
        };
        const keyName = keyNameByProvider[cfg.provider];
        const caps = governor.config();
        return {
          providerKey: (keyName
            ? names.includes(keyName)
              ? "stored"
              : "missing"
            : "not-required") as "stored" | "missing" | "not-required",
          telegramConfigured: names.includes("telegram-bot"),
          caps: {
            maxUsdPerTask: caps.maxUsdPerTask,
            maxUsdPerDay: caps.maxUsdPerDay,
            maxUsdPerMonth: caps.maxUsdPerMonth,
          },
          delegates: Object.values(loadDelegates(stateDir).conversations).reduce(
            (n, c) => n + c.delegates.length,
            0,
          ),
          macWorkDirs: policy.load().mac.workDirs.length,
          approverPolicy: loadApproverPolicy(stateDir),
          voice: (() => {
            const vc = loadVoiceConfig(stateDir);
            return { enabled: vc.enabled, configured: voiceConfigured(vc) };
          })(),
          // v0.100.7: device-safe connector presence (labels
          // only) so iPhone Connectors shows real Gmail state
          // instead of hardcoded "Set up on your Mac".
          // v0.100.8: live activity for device chat status.
          activity: (() => {
            const running = jobs.list(20).find((j) => j.state === "running" || j.state === "queued");
            return running ? { note: running.activityNote ?? "Working", at: running.activityAt ?? running.updatedAt, startedAt: running.createdAt } : null;
          })(),
          connectors: (() => {
            const data = gmailAccounts.load();
            const accounts = data.accounts
              .filter((a) => vault.has(a.vaultName))
              .map((a) => ({ label: a.label, email: a.email ?? "" }));
            return {
              gmail: {
                connected: accounts.length > 0 || vault.has(GMAIL_OAUTH_SECRET),
                accounts,
              },
              microsoft: {
                configured: !!loadMicrosoftConfig(microsoftConfigPath).clientId
                  || vault.has(MICROSOFT_OAUTH_SECRET),
                connected: vault.has(MICROSOFT_OAUTH_SECRET),
                account: microsoftAccountLabel(),
              },
              telegramConfigured: names.includes("telegram-bot"),
            };
          })(),
        };
      })(),
      governorMode: loadGovernorMode(stateDir),
      // v0.100.22: the ONE DEFCON number every surface reads.
      defcon: unifiedDefcon(loadDefcon(stateDir), {
        killed: governor.isKilled(), shieldProvisioned: shieldGate.provisioned(),
        governorMode: loadGovernorMode(stateDir),
        shieldRequired: sp.required, onUnavailable: sp.onUnavailable }),
      budgetProfile: governor.budgetProfile(),
      permissiveToday: (() => {
        const dayStart = new Date();
        dayStart.setHours(0, 0, 0, 0);
        const all = readPermissiveActions(stateDir, dayStart.getTime());
        return {
          count: all.length,
          recent: all.slice(-8).reverse().map((a) => ({ ts: a.ts, kind: a.kind, detail: a.detail })),
        };
      })(),
    };
  },
  ledger: () => ({
    entries: governor.recentEntries(200) as unknown as Record<string, unknown>[],
    audit: governor.audit(),
    summary: { ...governor.spendSummary(), caps: governor.config() as unknown as Record<string, unknown> },
  }),
  jobs: () => {
    const urls = shieldVerifyUrls();
    return jobs.list(50).map((j) => toPanelJob(j, urls));
  },
  approvals: () =>
    approvals.pending().map((r) => ({
      id: r.id,
      jobId: r.jobId,
      summary: r.summary,
      reason: r.reason,
      createdAt: r.createdAt,
      expiresAt: r.expiresAt,
    })),
  // v0.7: the desktop sidebar's history — resolved records from the
  // same engine, newest first. Read-only; nothing here can resolve,
  // widen, or rebind (resolution stays resolveApproval above).
  approvalsHistory: () =>
    approvals.recentResolved(25).map((r) => ({
      id: r.id,
      jobId: r.jobId,
      summary: r.summary,
      reason: r.reason,
      status: r.status,
      createdAt: r.createdAt,
      resolvedAt: r.resolvedAt,
      resolvedBy: r.resolvedBy,
    })),
  resolveApproval: async (id, approve) => {
    const req = approvals.get(id);
    if (!req || req.status !== "pending") {
      return { ok: false, detail: `Approval ${id} is not pending. Nothing was executed.` };
    }
    // v0.55 (Front Door step 2): a front-door park has no job to
    // resume — the gateway itself is waiting on this record and
    // runs (or refuses) the call when it resolves. Resolve it
    // here, in the engine; routing it through the channel host
    // would try to resume a job that does not exist and burn the
    // approval in the comm server. The kill-switch rule is the
    // host's own, mirrored: an approval cannot execute while GUS
    // is stopped.
    if (req.jobId.startsWith("fd-")) {
      if (approve && governor.isKilled()) {
        return { ok: false, detail: "Kill switch is ON — approvals cannot execute while GUS is stopped. The request stays parked until it expires." };
      }
      approvals.resolve(id, approve ? "approved" : "denied", "panel");
      return {
        ok: true,
        detail: approve
          ? "Approved — the Front Door is running exactly that call now."
          : "Denied. The call did not run.",
      };
    }
    await host.resolveApproval(adapter.name, req.conversationId, id, approve, "panel");
    const after = approvals.get(id);
    return after && after.status !== "pending"
      ? { ok: true, detail: approve ? "Approved — executing exactly that." : "Denied. Nothing ran." }
      : { ok: false, detail: "The approval could not be resolved (kill switch on, or it just expired). Nothing was executed." };
  },
  setGovernorMode: async (mode) => {
    if (mode !== "enforcing" && mode !== "permissive") {
      return { ok: false, detail: `Unknown mode "${mode}" — expected "enforcing" or "permissive". Nothing changed.` };
    }
    writeGovernorMode(stateDir, mode, "panel");
    return {
      ok: true,
      detail:
        mode === "permissive"
          ? "Governor mode: PERMISSIVE — blocks and parks are recorded, not enforced. Caps, kill switch, and scanning unchanged."
          : "Governor mode: ENFORCING — Shield verdicts and approval parks bind.",
    };
  },
  setBudgetProfile: async (profile) => {
    if (!BUDGET_PROFILES.includes(profile as BudgetProfile)) {
      return { ok: false, detail: `Unknown budget profile "${profile}" — expected one of ${BUDGET_PROFILES.join(", ")}. Nothing changed.` };
    }
    writeBudgetProfile(stateDir, profile as BudgetProfile, "panel");
    const detail: Record<BudgetProfile, string> = {
      standard: "Budget profile: STANDARD — the configured caps apply exactly.",
      generous: "Budget profile: GENEROUS — every cap is 10× the configured base. Accounting and receipts unchanged.",
      max: "Budget profile: MAX — every cap is 100× the configured base. Accounting and receipts unchanged.",
      unlimited: "Budget profile: UNLIMITED — budget enforcement is off; approvals and the kill switch still bind, and every call is still counted and receipted.",
    };
    return { ok: true, detail: detail[profile as BudgetProfile] };
  },
  setApproverPolicy: async (p) => {
    if (p.scope !== "bounded" && p.scope !== "all_except_floors") {
      return { ok: false, detail: `Unknown delegation scope "${String(p.scope)}" — expected "bounded" or "all_except_floors". Nothing changed.` };
    }
    if (
      typeof p.maxApprovalsPerHour !== "number" ||
      !Number.isFinite(p.maxApprovalsPerHour) ||
      p.maxApprovalsPerHour < 0 ||
      p.maxApprovalsPerHour > 1000
    ) {
      return { ok: false, detail: "Max agent approvals per hour must be a number from 0 to 1000. Nothing changed." };
    }
    writeApproverPolicy(
      stateDir,
      {
        gusApprovesDelegates: p.gusApprovesDelegates === true,
        gusApprovesOwn: p.gusApprovesOwn === true,
        delegatesMayApprove: p.delegatesMayApprove === true,
        scope: p.scope,
        maxApprovalsPerHour: Math.floor(p.maxApprovalsPerHour),
      },
      "panel",
    );
    const anyOn = p.gusApprovesDelegates || p.gusApprovesOwn || p.delegatesMayApprove;
    return {
      ok: true,
      detail: anyOn
        ? "Approval delegation saved. It applies only while the Governor is PERMISSIVE — in Enforcing, approvals stay with the operator. Floors (vault, deletes, installs, sends, git push, sudo-class shell, keychain) are never delegable."
        : "Approval delegation saved — all paths off. Parks are the operator's (and in Permissive they proceed stamped, as before).",
    };
  },
  // v0.8: the Shield gate's policy write for the desktop Settings
  // window — required + fail mode into the operator's policy file
  // (PolicyStore.writeShield, the same write the onboarding shield
  // step performs after provisioning). No provisioning here, no
  // endpoint change: the base URL is launch configuration
  // (GUS_SHIELD_BASE_URL), and the settings UI says so.
  setShieldPolicy: async (p) => {
    if (p.onUnavailable !== "open" && p.onUnavailable !== "closed") {
      return { ok: false, detail: `Unknown fail mode "${p.onUnavailable}" — expected "open" or "closed". Nothing changed.` };
    }
    policy.writeShield({ required: p.required === true, onUnavailable: p.onUnavailable });
    return {
      ok: true,
      detail: p.required
        ? `Agent-Shield gate is REQUIRED, fail-${p.onUnavailable}: ` +
          (p.onUnavailable === "closed"
            ? "if the Shield can't be reached, messages and actions are blocked."
            : "if the Shield can't be reached, things proceed unscanned, flagged, with no receipt.")
        : "Agent-Shield gate is NOT required — content reaches the model unscanned. Every other control (approvals, caps, receipts for what does run) is unchanged.",
    };
  },
  // v0.8: the settings detail for the desktop Settings window —
  // the Mac jail's contents and the named delegates, read from the
  // same operator files the classifier and the bridge read. No
  // write path: editing stays a file action in this release.
  settingsDetail: () => {
    const mac = policy.load().mac;
    const cfg = loadDelegates(stateDir);
    return {
      macWorkDirs: mac.workDirs,
      macShellAllowlist: mac.shellAllowlist,
      appPermissions: mac.appPermissions ?? { mail: "off", messages: "off", notes: "off", shareNewMessages: false },
      delegates: Object.entries(cfg.conversations).map(([conversationId, c]) => ({
        conversationId,
        operatorId: c.operatorId,
        delegates: c.delegates.map((d) => ({ name: d.name, senderId: d.senderId })),
      })),
      bridge: cfg.bridge,
      imessage: { ...imessage.status(), receipts: imessage.receipts(10) },
      utilities: { ...utilities.status(), receipts: utilities.receipts(10) },
      training: { ...training.status(),
        shieldPreset: loadApprovalPolicy(stateDir) },
    };
  },
  setAppPermissions: async (perms) => {
    const levels = ["off", "read", "interact"];
    for (const k of ["mail", "messages", "notes"] as const) {
      if (!levels.includes(perms[k])) return { ok: false, detail: `Unknown ${k} permission "${perms[k]}" — expected off, read, or interact. Nothing changed.` };
    }
    const clean = policy.writeAppPermissions(perms as never);
    console.log(`[app-permissions] mail=${clean.mail} messages=${clean.messages} notes=${clean.notes} shareNewMessages=${clean.shareNewMessages} (operator Settings change, receipted in policy.json)`);
    return { ok: true, detail: `App permissions saved — Mail: ${clean.mail}, Messages: ${clean.messages}, Notes: ${clean.notes}${clean.shareNewMessages ? ", new messages shared" : ""}. Live on the next action. Apps set to Off are blocked outright; Read only blocks sends and changes.` };
  },
  // v0.100.4 Gmail accounts. Operator Settings surface: setup
  // fields go straight into the vault and are never echoed,
  // logged, or shown back. Disconnect removes that account's
  // vault entry and leaves a receipt line (names only).
  gmailSignature: () => loadGmailSignature(`${stateDir}/gmail-signature.json`),
  setGmailSignature: async (input) => {
    const clean = writeGmailSignature(`${stateDir}/gmail-signature.json`, input);
    return { ok: true, detail: clean.enabled
      ? `Sent-by-GUS signature ON: ${clean.text} ${clean.url} — added on directed sends, never bulk over 20.`
      : "Sent-by-GUS signature OFF." };
  },
  gmailAccounts: () => {
    const data = gmailAccounts.load();
    return {
      accounts: data.accounts.map((a) => ({
        id: a.id, label: a.label, email: a.email,
        connected: vault.has(a.vaultName),
        isDefault: a.id === data.defaultAccountId,
        backgroundSync: a.backgroundSync,
        permissions: { ...a.permissions },
      })),
      defaultAccountId: data.defaultAccountId,
      legacyConnected: vault.has(GMAIL_OAUTH_SECRET),
      oauthClientConfigured: vault.has(GMAIL_OAUTH_CLIENT_SECRET),
      hardLines: [...GMAIL_HARD_LINES],
    };
  },
  gmailAddAccount: async (input) => {
    const label = input.label.trim();
    const email = input.email.trim().toLowerCase();
    if (!label && !email) return { ok: false, detail: "Name the account (a label like StarTek, or the mailbox address). Nothing was stored." };
    if (!input.clientId.trim() || !input.clientSecret.trim() || !input.refreshToken.trim()) {
      return { ok: false, detail: "All three fields are needed: client ID, client secret, and refresh token. Nothing was stored." };
    }
    const badSecret = validateOAuthClientSecret(input.clientSecret);
    if (badSecret) return { ok: false, detail: badSecret };
    const id = gmailAccountId(email || label);
    const vaultName = gmailVaultNameFor(id);
    try {
      vault.add(vaultName, JSON.stringify({
        client_id: input.clientId.trim(),
        client_secret: input.clientSecret.trim(),
        refresh_token: input.refreshToken.trim(),
      }));
    } catch (e) {
      return { ok: false, detail: `Could not store the credential in the vault: ${e instanceof Error ? e.message : String(e)}` };
    }
    const existing = gmailAccounts.load().accounts.find((a) => a.id === id);
    gmailAccounts.upsert({
      id, label: label || email, email: email || undefined, vaultName,
      permissions: existing?.permissions ?? defaultGmailPermissions(),
      backgroundSync: existing?.backgroundSync ?? false,
    }, input.makeDefault);
    appendFileSync(`${stateDir}/gmail-receipts.jsonl`,
      JSON.stringify({ ts: Date.now(), kind: "gmail-account", action: "connect", account: id, label: label || email }) + "\n");
    const health = await gmailCredentialHealth(vault, undefined, vaultName);
    return { ok: true, detail: health.healthy
      ? `Gmail account "${label || email}" connected and verified — Google accepted the credential. It lives in the vault and is never shown back.`
      : `Gmail account "${label || email}" saved to the vault, but the test failed: ${health.detail} Fix the Google side, then tap Test connection.` };
  },
  gmailSaveOAuthClient: async (input) => {
    if (!input.clientId.trim() || !input.clientSecret.trim()) {
      return { ok: false, detail: "Both the client ID and client secret are needed for the one-time Google setup. Nothing was stored." };
    }
    const badClientSecret = validateOAuthClientSecret(input.clientSecret);
    if (badClientSecret) return { ok: false, detail: badClientSecret };
    try {
      vault.add(GMAIL_OAUTH_CLIENT_SECRET, JSON.stringify({
        client_id: input.clientId.trim(), client_secret: input.clientSecret.trim(),
      }));
    } catch (e) {
      return { ok: false, detail: `Could not store the OAuth client in the vault: ${e instanceof Error ? e.message : String(e)}` };
    }
    return { ok: true, detail: "One-time Google setup saved to the vault. From here, Add an account just pops your browser to Google's account chooser — pick the account, done." };
  },
  gmailOAuthStart: async () => {
    const client = vault.withSecret(GMAIL_OAUTH_CLIENT_SECRET, (v) => {
      try { return JSON.parse(v) as { client_id?: string; client_secret?: string }; }
      catch { return {}; }
    });
    if (client?.client_secret) {
      const storedBad = validateOAuthClientSecret(client.client_secret);
      if (storedBad) return { ok: false, detail: storedBad.replace("Nothing was stored.", "Re-paste it under Advanced and Save, then Add an account again.") };
    }
    if (!client?.client_id || !client?.client_secret) {
      return { ok: false, detail: "One-time Google setup first: create the StarTek OAuth client in Google Cloud (steps in Advanced below) and paste its ID/secret once. After that, Add an account is just the browser account chooser." };
    }
    const flow = new GmailOAuthFlow({
      clientId: client.client_id, clientSecret: client.client_secret,
      onError: (detail) => {
        appendFileSync(`${stateDir}/gmail-receipts.jsonl`,
          JSON.stringify({ ts: Date.now(), kind: "gmail-account", action: "connect-browser-failed", detail }) + "\n");
      },
      onConnected: async ({ refreshToken, email }) => {
        const id = gmailAccountId(email);
        const vaultName = gmailVaultNameFor(id);
        vault.add(vaultName, JSON.stringify({
          client_id: client.client_id, client_secret: client.client_secret,
          refresh_token: refreshToken,
        }));
        const existing = gmailAccounts.load().accounts.find((a) => a.id === id);
        gmailAccounts.upsert({
          id, label: existing?.label ?? email, email, vaultName,
          permissions: existing?.permissions ?? defaultGmailPermissions(),
          backgroundSync: existing?.backgroundSync ?? false,
        }, !gmailAccounts.load().defaultAccountId);
        appendFileSync(`${stateDir}/gmail-receipts.jsonl`,
          JSON.stringify({ ts: Date.now(), kind: "gmail-account", action: "connect-browser", account: id, label: email }) + "\n");
        const health = await gmailCredentialHealth(vault, undefined, vaultName);
        return health.healthy
          ? `Gmail account ${email} connected and verified — Google accepted the credential. It lives in the vault and is never shown back.`
          : `Gmail account ${email} saved to the vault, but the test failed: ${health.detail} Tap Test connection on its card.`;
      },
    });
    try {
      const authUrl = await flow.start();
      gmailOAuthFlows.set(flow.id, flow);
      return { ok: true, detail: "Opening your browser to Google's account chooser…", authUrl, flowId: flow.id };
    } catch (e) {
      return { ok: false, detail: `Could not start the browser sign-in: ${e instanceof Error ? e.message : String(e)}` };
    }
  },
  gmailOAuthStatus: (flowId) => {
    const flow = gmailOAuthFlows.get(flowId);
    if (!flow) return { ok: false, detail: "That sign-in flow is gone (expired or already finished). Tap Add an account to try again.", state: "error" };
    if (flow.state !== "pending") gmailOAuthFlows.delete(flowId);
    return { ok: flow.state === "done", detail: flow.detail, state: flow.state, email: flow.email };
  },
  gmailTestAccount: async (id) => {
    const account = gmailAccounts.load().accounts.find((a) => a.id === id);
    if (!account) return { ok: false, detail: `No Gmail account "${id}" on file.` };
    const health = await gmailCredentialHealth(vault, undefined, account.vaultName);
    return { ok: health.healthy, detail: health.healthy
      ? `"${account.label}" is connected — Google accepted the credential (token exchange succeeded).`
      : `"${account.label}" test failed: ${health.detail}` };
  },
  gmailSetPermissions: async (id, permissions, backgroundSync) => {
    const data = gmailAccounts.load();
    const account = data.accounts.find((a) => a.id === id);
    if (!account) return { ok: false, detail: `No Gmail account "${id}" on file. Nothing changed.` };
    const merged = { ...account.permissions };
    for (const [k, v] of Object.entries(permissions)) {
      if (k in merged && (v === "once" || v === "always" || v === "never")) {
        (merged as Record<string, string>)[k] = v;
      }
    }
    gmailAccounts.upsert({ ...account, permissions: merged, backgroundSync }, false);
    return { ok: true, detail: `Permissions saved for "${account.label}". Hard lines still bind: deletes, bulk, and first-time recipients always prompt.` };
  },
  gmailSetDefault: async (id) => {
    const data = gmailAccounts.load();
    const account = data.accounts.find((a) => a.id === id);
    if (!account) return { ok: false, detail: `No Gmail account "${id}" on file.` };
    gmailAccounts.save({ ...data, defaultAccountId: id });
    return { ok: true, detail: `"${account.label}" is now the default send-from account.` };
  },
  gmailDisconnect: async (id) => {
    const { removed } = gmailAccounts.remove(id);
    if (!removed) return { ok: false, detail: `No Gmail account "${id}" on file.` };
    vault.remove(removed.vaultName);
    appendFileSync(`${stateDir}/gmail-receipts.jsonl`,
      JSON.stringify({ ts: Date.now(), kind: "gmail-account", action: "disconnect", account: removed.id, label: removed.label }) + "\n");
    return { ok: true, detail: `Disconnected "${removed.label}" — its credential is removed from the vault (receipted). Other accounts are untouched. Revoke on Google's permissions page too for a full cut.` };
  },
  gmailDisconnectAll: async () => {
    const data = gmailAccounts.load();
    const names = data.accounts.map((a) => a.label);
    for (const a of data.accounts) vault.remove(a.vaultName);
    const legacy = vault.remove(GMAIL_OAUTH_SECRET);
    gmailAccounts.save({ accounts: [] });
    appendFileSync(`${stateDir}/gmail-receipts.jsonl`,
      JSON.stringify({ ts: Date.now(), kind: "gmail-account", action: "disconnect-all", accounts: data.accounts.map((a) => a.id), legacy }) + "\n");
    return { ok: true, detail: names.length || legacy
      ? `Disconnected all Gmail accounts (${[...names, ...(legacy ? ["legacy gmail-oauth"] : [])].join(", ")}) — credentials removed from the vault, receipted.`
      : "No Gmail accounts were connected — nothing to disconnect." };
  },
  // v0.100.26 Microsoft connector. Client ID is not a secret
  // (state file); refresh token straight to the vault, never
  // echoed/logged/shown back. Receipts name actions only.
  microsoftStatus: () => ({
    configured: !!loadMicrosoftConfig(microsoftConfigPath).clientId
      || vault.has(MICROSOFT_OAUTH_SECRET),
    connected: vault.has(MICROSOFT_OAUTH_SECRET),
    account: microsoftAccountLabel(),
    redirectUri: MICROSOFT_REDIRECT_URI,
    scopeWords: [...MICROSOFT_SCOPE_WORDS],
    hardLines: [...MICROSOFT_HARD_LINES],
  }),
  microsoftSaveClientId: async (input) => {
    const bad = validateMicrosoftClientId(input.clientId);
    if (bad) return { ok: false, detail: bad };
    writeMicrosoftConfig(microsoftConfigPath, { clientId: input.clientId.trim() });
    appendFileSync(`${stateDir}/microsoft-receipts.jsonl`,
      JSON.stringify({ ts: Date.now(), kind: "microsoft", action: "client-id-saved" }) + "\n");
    return { ok: true, detail: "Microsoft client ID saved. Tap Connect and your browser pops open to Microsoft's account chooser — pick your Hotmail or work account, approve, done." };
  },
  microsoftOAuthStart: async () => {
    const clientId = loadMicrosoftConfig(microsoftConfigPath).clientId;
    if (!clientId) return { ok: false, detail: MICROSOFT_NOT_CONFIGURED };
    const flow = new MicrosoftOAuthFlow({
      clientId,
      onError: (detail) => {
        appendFileSync(`${stateDir}/microsoft-receipts.jsonl`,
          JSON.stringify({ ts: Date.now(), kind: "microsoft", action: "connect-browser-failed", detail }) + "\n");
      },
      onConnected: async ({ refreshToken, account }) => {
        vault.add(MICROSOFT_OAUTH_SECRET, JSON.stringify({
          client_id: clientId, refresh_token: refreshToken, account,
        }));
        appendFileSync(`${stateDir}/microsoft-receipts.jsonl`,
          JSON.stringify({ ts: Date.now(), kind: "microsoft", action: "connect-browser", account }) + "\n");
        const health = await microsoftCredentialHealth(vault);
        return health.healthy
          ? `Microsoft account ${account} connected and verified — Graph accepted the credential. It lives in the vault and is never shown back.`
          : `Microsoft account ${account} saved to the vault, but the test failed: ${health.detail} Tap Test connection.`;
      },
    });
    try {
      const authUrl = await flow.start();
      microsoftOAuthFlows.set(flow.id, flow);
      return { ok: true, detail: "Opening your browser to Microsoft's account chooser…", authUrl, flowId: flow.id };
    } catch (e) {
      return { ok: false, detail: e instanceof Error ? e.message : String(e) };
    }
  },
  microsoftOAuthStatus: (flowId) => {
    const flow = microsoftOAuthFlows.get(flowId);
    if (!flow) return { ok: false, detail: "That sign-in flow is gone (expired or already finished). Tap Connect to try again.", state: "error" };
    if (flow.state !== "pending") microsoftOAuthFlows.delete(flowId);
    return { ok: flow.state === "done", detail: flow.detail, state: flow.state, email: flow.account };
  },
  microsoftTest: async () => {
    const health = await microsoftCredentialHealth(vault);
    return { ok: health.healthy, detail: health.healthy
      ? `Connected — ${health.detail}`
      : `Microsoft test failed: ${health.detail}` };
  },
  microsoftDisconnect: async () => {
    const removed = vault.remove(MICROSOFT_OAUTH_SECRET);
    appendFileSync(`${stateDir}/microsoft-receipts.jsonl`,
      JSON.stringify({ ts: Date.now(), kind: "microsoft", action: "disconnect", removed }) + "\n");
    return { ok: true, detail: removed
      ? "Disconnected Microsoft — the credential is removed from the vault (receipted). The client ID stays saved so reconnecting is one tap. Revoke GUS in your Microsoft account permissions too for a full cut."
      : "No Microsoft account was connected — nothing to disconnect." };
  },
  utilitiesKeepAwake: async (action: string, minutes: number, jiggle: boolean) => {
    const r = await utilities.execute("operator-settings", "keep_awake", { action, minutes, jiggle }, "operator-settings");
    return { ok: r.ok, detail: r.summary };
  },
  utilitiesTypeText: async (text: string, source: string, credentialConfirmed: boolean) => {
    const r = await utilities.execute("operator-settings", "type_text",
      { text, source, credentialConfirmed }, "operator-settings");
    return { ok: r.ok, detail: r.summary };
  },
  trainingAdd: async (input) => training.add(input),
  trainingExport: async () => training.exportDataset(),
  trainingBuild: async (input) => training.build(input),
  setShieldPreset: async (preset) => {
    const defconMatch = /^defcon([1-5])$/.exec(preset);
    if (defconMatch) {
      const level = Number(defconMatch[1]) as DefconLevel;
      const cfg = writeDefcon(stateDir, { ...loadDefcon(stateDir), defcon_level: level }, "panel");
      const { governorMode } = applyShieldPreset(stateDir, defconPreset(level), "panel");
      return { ok: true, detail: `DEFCON ${level} set (Governor: ${governorMode}, accelerator ${cfg.accelerator_enabled && !cfg.kill_switch ? "on" : "off"}). Board toggle/directed endeavor = authorization at DEFCON 5; spend/delete/legal/secrets/client-confidential/bulk spam always stop.` };
    }
    if (preset !== "open" && preset !== "balanced" && preset !== "locked") {
      return { ok: false, detail: `Unknown preset "${preset}" — expected open, balanced, or locked. Nothing changed.` };
    }
    const { governorMode } = applyShieldPreset(stateDir, preset as ShieldPreset, "panel");
    const detail: Record<string, string> = {
      open: "Shield preset: OPEN — Governor permissive. GUS acts without click-approve fatigue; Shield still scans, caps and kill switch still bind, every action is receipted and every let-through is in the report.",
      balanced: "Shield preset: BALANCED — enforcing, with your learned always/never rules honored. Everything else asks once and can be learned.",
      locked: "Shield preset: LOCKED — enforcing, learned always-rules ignored. Every action asks. Receipts unchanged.",
    };
    return { ok: true, detail: `${detail[preset]} (Governor: ${governorMode}.)` };
  },
  learnApproval: async (actionClass, choice) => {
    if (choice !== "once" && choice !== "always" && choice !== "never") {
      return { ok: false, detail: `Unknown choice "${choice}" — expected once, always, or never. Nothing learned.` };
    }
    if (!actionClass) return { ok: false, detail: "No action class named. Nothing learned." };
    const r = learnApprovalChoice(stateDir, actionClass, choice, "panel");
    return { ok: true, detail: r.detail };
  },
  boardConnectGoogle: async (input) => {
    const r = await connectBoardWithGoogle(input.jwt, {
      stateDir, version: GUS_VERSION,
      vaultAdd: (name, value) => vault.add(name, value),
    });
    appendFileSync(`${stateDir}/crew-pair-receipts.jsonl`,
      JSON.stringify({ ts: Date.now(), kind: "board-connect", action: "google", ok: r.ok }) + "\n");
    return r;
  },
  keysHealth: () => ({ entries: keysHealth({
    stateDir, vaultHas: (name) => vault.has(name) }) }),
  // v0.100.48 AI evidence: approved list from the actual
  // configured brain + fixed tool set; Review now stamps
  // the date locally in the state dir and receipts it.
  aiEvidence: () => aiEvidence({
    stateDir,
    provider: loadProviderConfig(stateDir),
    tools: NATIVE_TOOLS.map((t) => t.tool),
  }),
  // v0.100.53 cloud relay: dedicated-Mac tasks from the phone
  // via the identity spine, no Tailscale. Executor rides the
  // ordinary chat pipeline; result = next outbound transcript
  // entry, or a plain parked note if approval is needed.
  cloudRelayStatus: () => relayStatus(relayDeps()),
  // v0.100.59 PC Shield modes: ⚠ indicator + daily reminder in
  // status; downgrade/kill one click; Admin ceremony is local
  // on the PC companion (hosts/pc-companion), never panel-raised.
  pcShieldStatus: () => pcShieldStatus(stateDir) as unknown as Record<string, unknown>,
  pcShieldDowngrade: () => {
    const r = setPcShieldMode(stateDir, "standard", { setBy: "panel" });
    return { ok: r.ok, detail: r.detail ?? "Downgraded to Standard; approval tiers revoked." };
  },
  pcShieldKill: (on: boolean) => {
    const r = pcKillSwitch(stateDir, on, "panel");
    return { ok: true, detail: r.indicator };
  },
  cloudRelayLinkStart: () => relayLinkStart(relayDeps()),
  cloudRelayLinkFinish: () => relayLinkFinish(relayDeps()),
  aiAccessReviewNow: () => {
    const lastAccessReview = stampAccessReview(stateDir);
    appendFileSync(`${stateDir}/ai-evidence-receipts.jsonl`,
      JSON.stringify({ ts: Date.now(), kind: "ai-evidence",
        action: "access-review", ok: true }) + "\n");
    return { ok: true, lastAccessReview,
      detail: `Access review recorded ${lastAccessReview.slice(0, 10)} on this Mac.` };
  },
  imessageTestSend: async (handle: string) => {
    const r = await imessage.execute("operator-test", "imessage_send", { handle, text: "Hi, this is GUS — Glenn's AI agent — sending a test message from his Mac. Most AI agents can't show you this receipt. GUS can." }, "operator-test-send");
    return { ok: r.ok, detail: r.summary };
  },
  setKilled: async (on) => {
    if (on) {
      const { settled } = host.killAll("panel");
      return { ok: true, detail: `Kill switch ON — GUS is stopped. ${settled} unsettled job(s) settled failed-loudly.` };
    }
    host.resumeAll("panel");
    return { ok: true, detail: "Kill switch OFF — GUS is live." };
  },
  vaultNames: () => vault.listNames(),
  storeSecret: (name, value) => {
    if (!/^[a-z0-9][a-z0-9_-]{0,63}$/.test(name)) {
      return { ok: false, detail: "Secret names are lowercase letters, digits, dashes and underscores (max 64 chars)." };
    }
    if (!value) return { ok: false, detail: "The value is empty — nothing was stored." };
    try {
      vault.add(name, value);
      return { ok: true, detail: `Stored "${name}" in the vault. The value is never shown again, anywhere.` };
    } catch (e) {
      return { ok: false, detail: `Could not store: ${e instanceof Error ? e.message : String(e)}` };
    }
  },
  onboarding: () => onboarding.view(),
  onboardingShield: (payload) => onboarding.shield(payload.onUnavailable),
  onboardingTelegram: async (payload) => onboarding.telegram(payload.token),
  onboardingProvider: async (payload) => onboarding.provider(payload),
  onboardingCaps: async (payload) => onboarding.caps(payload),
  onboardingFirstJob: async () => onboarding.firstJob(),
  skills: () => skillInstaller.listInstalled(),
  installSkill: async (payload) => skillInstaller.install(payload.path ?? ""),
  // v0.10 (Memory Slice A): the Memory card's backend — the context
  // pack's status (files, pending candidates, warnings; hashes and
  // sizes only) and a per-profile preview of the exact pack a job
  // would receive. v0.13.0 (Slice B) adds the write loop directly
  // below (memoryCandidates/promote/reject/remember/forget).
  memoryStatus: () => {
    const s = contextStore.status();
    return {
      enabled: s.enabled,
      files: s.files,
      pendingCandidates: s.pendingCandidates,
      quarantinedSections: s.quarantinedSections,
      warnings: s.warnings,
      lastEventTs: s.lastEventTs,
      config: {
        maxPackChars: s.config.maxPackChars,
        maxDigestChars: s.config.maxDigestChars,
      },
    };
  },
  memoryPreview: async (profile) => {
    const p: ContextProfile = (CONTEXT_PROFILES as readonly string[]).includes(profile)
      ? (profile as ContextProfile)
      : "operator-full";
    const r = await contextAssembler.preview(p);
    return {
      ok: r.ok,
      detail: r.detail,
      text: r.text,
      manifest: r.manifest
        ? {
            profile: r.manifest.profile,
            digest: r.manifest.digest,
            sections: r.manifest.sections,
            estTokens: r.manifest.estTokens,
            scanReceiptIds: r.manifest.scanReceiptIds,
            assembledAt: r.manifest.assembledAt,
          }
        : undefined,
    };
  },
  // v0.17.8 (Gmail cleanup chunk 4): the batch tap-through — the
  // morning report's batch + receipt line resolves to the batch's
  // full record, read from the cleanup manifest store and nothing
  // else. The panel route is GET-only; there is no write path
  // here, and the store read is the whole implementation.
  gmailCleanupBatch: (batchId) =>
    cleanupBatchRecord(new GmailCleanupManifestStore(`${stateDir}/gmail-cleanup`), batchId),
  // v0.51 (Front Door step 1): the gateway's operator surface —
  // status + recent receipts read from the same record family the
  // gateway writes (receipts.jsonl, kind "front-door"), and token
  // issuance through the door's own store. The raw token crosses
  // exactly one boundary: this return value, to the operator's
  // panel, once.
  frontDoor: () => {
    const st = frontDoor.status();
    const receipts: PanelFrontDoorData["receipts"] = [];
    try {
      const lines = readFileSync(`${stateDir}/receipts.jsonl`, "utf8").split("\n");
      for (const line of lines) {
        if (!line.trim()) continue;
        try {
          const e = JSON.parse(line) as {
            kind?: string;
            ts?: number;
            delegate?: string;
            upstream?: string;
            tool?: string;
            decision?: string;
            detail?: string;
            shieldReceiptIds?: string[];
            receipt?: { receiptId?: string };
          };
          if (e.kind === "front-door") {
            receipts.push({
              ts: e.ts ?? 0,
              delegate: e.delegate ?? "",
              upstream: e.upstream ?? "",
              tool: e.tool ?? "",
              decision: e.decision ?? "",
              detail: e.detail ?? "",
              receiptId: e.receipt?.receiptId ?? "",
              shieldReceiptIds: e.shieldReceiptIds ?? [],
            });
          }
        } catch {
          /* a torn line is skipped, never fatal to the page */
        }
      }
    } catch {
      /* no receipts file yet — the page says "no calls yet" */
    }
    // v0.55 (step 2): the resolved allowance per delegate — token
    // holders plus anyone with a profile on file — resolved
    // through the same store the gateway decides with, so the
    // page shows what will actually happen, not just what's filed.
    const profiles = frontDoor.allowances.allProfiles();
    const allowanceNames = new Set<string>([
      ...st.delegates.map((d) => d.name),
      ...Object.keys(profiles),
    ]);
    const allowances: PanelFrontDoorData["allowances"] = [...allowanceNames].map((name) => {
      const classes: Record<string, string> = {};
      for (const c of TOOL_CLASSES) {
        classes[c] = frontDoor.allowances.ruleFor(name, "", c).rule;
      }
      return { name, classes };
    });
    return {
      listening: frontDoorListenUrl,
      upstream: st.upstream,
      extraUpstreams: st.extraUpstreams,
      upstreams: st.upstreams,
      delegates: st.delegates,
      allowances,
      receipts: receipts.slice(-20).reverse(),
      snippet: claudeCodeConfigSnippet(frontDoorListenUrl ?? "http://127.0.0.1:8732/mcp"),
    };
  },
  frontDoorIssueToken: async (name) => {
    try {
      const { token } = frontDoor.tokens.issue(name);
      return {
        ok: true,
        detail: `Gateway token issued for "${name.trim()}". It is shown once — put it in the client's environment as GUS_FRONT_DOOR_TOKEN.`,
        token,
      };
    } catch (e) {
      return { ok: false, detail: e instanceof Error ? e.message : String(e) };
    }
  },
  // v0.55 (Front Door step 2): revocation + allowance saves. Both
  // land on the very next request/call — the stores re-read per
  // decision, no restart.
  frontDoorRevokeToken: async (name) => {
    const clean = name.trim();
    if (!clean) return { ok: false, detail: "Name the delegate whose token to revoke. Nothing changed." };
    return frontDoor.tokens.revoke(clean)
      ? { ok: true, detail: `Gateway token for "${clean}" revoked. That app is refused at the door from its next request on.` }
      : { ok: false, detail: `"${clean}" has no live gateway token to revoke. Nothing changed.` };
  },
  frontDoorSetAllowance: async (name, classes) => {
    const clean = name.trim();
    if (!clean) return { ok: false, detail: "Name the delegate whose allowance to save. Nothing changed." };
    const parsed: Partial<Record<string, AllowanceRule>> = {};
    for (const c of TOOL_CLASSES) {
      const v = classes[c];
      if (v === "allow" || v === "ask" || v === "never") parsed[c] = v;
      else if (v !== undefined) {
        return { ok: false, detail: `Unknown allowance rule "${String(v)}" for ${c} — expected allow, ask, or never. Nothing changed.` };
      }
    }
    try {
      // Merge over the existing profile: the panel edits class
      // rules; a hand-filed default or per-tool rule survives.
      const existing = frontDoor.allowances.profileFor(clean);
      frontDoor.allowances.setProfile(clean, {
        ...existing,
        classes: { ...(existing.classes ?? {}), ...parsed },
      });
      return {
        ok: true,
        detail:
          `Allowance saved for "${clean}". It decides that app's very next call. ` +
          `Reminder: deletes and sends can never be pre-approved — an "allow" there is refused at call time; "ask" parks them for your tap.`,
      };
    } catch (e) {
      return { ok: false, detail: e instanceof Error ? e.message : String(e) };
    }
  },
  // v0.13.0 (Memory Slice B): the Memory inbox + the panel twins
  // of /remember and /forget — the SAME MemoryWriteService the
  // channel commands use, so the semantics (screening, dated
  // [operator] bullets, count-confirmed forgetting) cannot drift
  // between surfaces.
  memoryCandidates: () => memoryWrite.listCandidates(),
  promoteCandidate: (id, text, targetFile) => {
    const r = memoryWrite.promote(id, { text, targetFile });
    return { ok: r.ok, detail: r.detail, identityCategory: r.identityCategory };
  },
  rejectCandidate: (id) => memoryWrite.reject(id),
  memoryRemember: (text, target) => {
    if (target !== "MEMORY.md" && target !== "OPERATOR.md") {
      return {
        ok: false,
        detail: `Unknown memory target "${target}" — the panel writes to MEMORY.md or OPERATOR.md (preferences). Nothing was remembered.`,
      };
    }
    return memoryWrite.remember(text, target);
  },
  memoryForget: (query, confirmCount) => {
    if (confirmCount === undefined) {
      const { matches } = memoryWrite.forgetSearch(query);
      return {
        ok: true,
        detail:
          matches.length === 0
            ? `Nothing in memory matches "${query}".`
            : `${matches.length} match(es) for "${query}" — confirm with the count to remove exactly these.`,
        matches,
      };
    }
    return memoryWrite.forgetApply(query, confirmCount);
  },
  // v0.12.0 (pivot Phase 1 / iPhone Step 1): devices +
  // entitlements. v0.13.0 (redo R1): the pairing-grant/exchange
  // methods are DELETED with the flow itself — devices are
  // credentials of the identity now (enrolled locally, never by
  // a remote grant), and the identity readout + its local
  // settings join the surface. Revocation is the registry's own
  // decision and lands on the very next request.
  devices: () => deviceRegistry.list(),
  revokeDevice: (id) => {
    const found = deviceRegistry.list().find((d) => d.id === id);
    if (!found) return { ok: false, detail: "No device with that id in the registry. Nothing was revoked." };
    if (found.revoked) return { ok: false, detail: `${found.name} is already revoked. Nothing changed.` };
    deviceRegistry.revoke(id);
    return {
      ok: true,
      detail: `Revoked — ${found.name}'s credential stops working immediately. The record stays in the registry.`,
    };
  },
  identity: () => {
    const rec = identityService.identity();
    return {
      id: rec.id,
      createdAt: rec.createdAt,
      displayName: rec.displayName,
      provider: rec.provider,
      providers: identityService.providers(),
    };
  },
  setIdentityPassword: (username, password) => identityService.setPassword(username, password),
  setIdentityProvider: (kind) => {
    const kinds = ["local", "local-password", "google", "apple", "sso"];
    if (!kinds.includes(kind)) {
      return { ok: false, detail: `Unknown identity provider "${kind}" — expected one of ${kinds.join(", ")}. Nothing changed.` };
    }
    return identityService.setActiveProvider(kind as "local" | "local-password" | "google" | "apple" | "sso");
  },
  // v0.14.5: the launch gate's surface — session status for
  // the app's gate derivation, sign-in through the active
  // provider, sign-out, and the first-run welcome marker.
  identitySession: () => {
    const s = identityService.sessionStatus();
    return {
      welcomedAt: s.welcomedAt,
      provider: s.provider,
      signedIn: s.session !== null,
      ...(s.session ? { session: s.session } : {}),
      launchGateEnabled: s.launchGateEnabled,
    };
  },
  identityLogin: (username, password) => identityService.signIn({ username, password }),
  identityLogout: () => identityService.signOut(),
  identityWelcome: () => {
    const rec = identityService.markWelcomed();
    return { ok: true, detail: "First-run welcome recorded — the login screen won't show at launch again.", welcomedAt: rec.welcomedAt };
  },
  identityLaunchGate: (enabled) => {
    identityService.setLaunchGateEnabled(enabled);
    return {
      ok: true,
      detail: enabled
        ? "Launch gate ON — the login screen applies at launch."
        : "Launch gate OFF — the app opens straight in (auto-login). Your password, if set, is unchanged and the gate can be turned back on anytime.",
    };
  },
  entitlements: () => {
    const c = resolveEntitlements(stateDir);
    return { edition: c.edition, features: c.features, expiresAt: c.expiresAt, keyId: c.keyId };
  },
  // v0.6: the Chat view — submission is the chat adapter emitting
  // the ordinary channel event; history is the adapter's durable
  // transcript plus this conversation's jobs from the same store
  // /api/jobs reads.
  submitChat: async (text, images, identity, personaContext) =>
    panelChat.submit(text, images, identity, personaContext),
  // v0.26.0: chat-history sync — the adapter's exchange,
  // verbatim. Ingested records are history only; the adapter
  // never emits them as channel events.
  chatSync: (req) => panelChat.syncExchange(req),
  // v0.91.4: a reaction from the Mac chat — a core-born
  // synced record in the same store, so it syncs to the
  // phone like any other history fact.
  chatReact: (targetId, reaction) => panelChat.reactToMessage(targetId, reaction),
  chatHistory: () => {
    const urls = shieldVerifyUrls();
    return {
      conversationId: PANEL_CHAT_CONVERSATION,
      messages: panelChat.history(),
      jobs: jobs
        .list(200)
        .filter((j) => j.conversationId === PANEL_CHAT_CONVERSATION)
        .reverse()
        .map((j) => toPanelJob(j, urls)),
    };
  },
  // v0.6: the Watch view — one on-demand observation of the Mac
  // bridge per ask, throttled to ~1 fps inside WatchFrameSource
  // (watch.ts). The frame is served by the panel and never
  // written to disk; the model never sees it.
  watchFrame: () => watchFrames.frame(),
  watchTimeline: () => readWatchTimeline(stateDir, 60),
  // v0.9: the voice channel — settings read/write on voice.json
  // (the call service re-reads per call, so a save is live on the
  // next call), and the push-to-talk exchange itself, delegated
  // whole to the call service over the voice adapter. The backend
  // adds no path: no transcript is minted here, no approval is
  // resolved here — those happen inside the ChannelHost, reached
  // through the adapter like every other channel's business.
  // v0.17.2: the settings read also carries the bundled
  // engine's last known status (the supervisor's cache — the
  // read stays sync; the cache is kept warm by the save and
  // call paths that drive the supervisor, and by the child
  // exit events that update it the moment they happen).
  voiceSettings: () => ({ ...loadVoiceConfig(stateDir), bundled: kokoroManager.statusSync() }),
  setVoiceSettings: async (s) => {
    writeVoiceConfig(
      stateDir,
      {
        enabled: s.enabled === true,
        // v0.9.6: a save that doesn't mention an engine keeps the
        // value on file, the bargeIn rule — the web panel doesn't
        // send engines, and its saves must not silently flip a
        // call back to built-in (or to an endpoint).
        sttEngine:
          s.sttEngine === "endpoint" || s.sttEngine === "local"
            ? s.sttEngine
            : loadVoiceConfig(stateDir).sttEngine,
        sttBaseUrl: s.sttBaseUrl,
        sttModel: s.sttModel,
        ttsEngine:
          s.ttsEngine === "endpoint" || s.ttsEngine === "local" || s.ttsEngine === "bundled"
            ? s.ttsEngine
            : loadVoiceConfig(stateDir).ttsEngine,
        ttsBaseUrl: s.ttsBaseUrl,
        ttsModel: s.ttsModel,
        ttsVoice: s.ttsVoice,
        // v0.15.6: the enginesChosen marker — a save whose body
        // actually carries engine values came from a surface
        // presenting the pickers (the Mac app always sends both),
        // so the stored engines become the operator's explicit
        // choice and a picked "local" sticks. A save without
        // engines (the web panel) preserves the marker on file,
        // the same preserve-on-omit rule as the engines
        // themselves.
        enginesChosen:
          s.sttEngine === "endpoint" ||
          s.sttEngine === "local" ||
          s.ttsEngine === "endpoint" ||
          s.ttsEngine === "local" ||
          s.ttsEngine === "bundled"
            ? true
            : loadVoiceConfig(stateDir).enginesChosen === true,
        // v0.9.1: a save that doesn't mention barge-in keeps the
        // value on file rather than resetting it to the default.
        bargeIn: typeof s.bargeIn === "boolean" ? s.bargeIn : loadVoiceConfig(stateDir).bargeIn,
        // v0.9.9: same preserve-on-omit rule for the Shield-scan
        // switch — a surface that doesn't send it must not
        // silently re-enable (or disable) the scan.
        shieldScan: typeof s.shieldScan === "boolean" ? s.shieldScan : loadVoiceConfig(stateDir).shieldScan,
        // v0.91.6: same preserve-on-omit rule for auto
        // hang-up — only the three literal choices are
        // accepted; anything else keeps the value on file.
        autoHangUp:
          s.autoHangUp === "off" || s.autoHangUp === "3min" || s.autoHangUp === "10min"
            ? s.autoHangUp
            : loadVoiceConfig(stateDir).autoHangUp,
      },
      "panel",
    );
    const saved = loadVoiceConfig(stateDir);
    const ears =
      saved.sttEngine === "local"
        ? "transcription: built into the app"
        : `transcription: ${saved.sttModel} at ${saved.sttBaseUrl}`;
    const mouth =
      saved.ttsEngine === "local"
        ? "speech: built into the app"
        : saved.ttsEngine === "bundled"
          ? `speech: built-in Kokoro (${saved.ttsVoice}) — bundled with GUS, runs on this Mac`
          : `speech: ${saved.ttsModel} (${saved.ttsVoice}) at ${saved.ttsBaseUrl}`;
    // v0.17.2: the bundled engine's lifecycle follows the
    // saved pick — selecting it starts the server (and the
    // first-enable model download) NOW, not at some later
    // call; selecting anything else stops the server, so a
    // switched-away engine never lingers. Fire-and-forget: the
    // save's answer must not wait on a 330 MB download; the
    // status rides the settings read.
    if (saved.ttsEngine === "bundled") {
      void kokoroManager.ensureRunning().catch(() => undefined);
    } else {
      kokoroManager.stop();
    }
    // v0.9.9: the scan sentence follows the switch — the save
    // confirmation must not claim a scan the operator just
    // turned off, and must say plainly what off means.
    // v0.9.10: the ON sentence names the fast scan — spoken
    // turns get the Shield's deterministic fast mode, not the
    // full semantic review typed messages get, and the note
    // must not imply otherwise.
    const scanNote = saved.shieldScan
      ? "Spoken transcripts get the fast Shield scan (deterministic patterns; the full semantic review still guards typed messages), capped and receipted like typed messages"
      : "Voice Shield scan is OFF: spoken turns become jobs WITHOUT the ingress scan (each skip is recorded in voice-turns.jsonl); caps, approvals, and receipts still apply";
    // v0.91.6: the auto hang-up sentence follows the pick —
    // the save confirmation states the ending rule the next
    // call will actually run under, Off included.
    const hangUpNote =
      saved.autoHangUp === "off"
        ? "Auto hang-up is OFF: a call stays open through silence with no session limit until you end it"
        : `Auto hang-up ends a call after ${saved.autoHangUp === "10min" ? "10" : "3"} minutes of silence (sixty-minute session limit)`;
    return {
      ok: true,
      detail: saved.enabled
        ? `Voice is ON — ${ears}; ${mouth}. Live on the next call. ${scanNote}. ${hangUpNote}; approvals by voice need an exact "confirm" or "yes, do it".`
        : "Voice is OFF — the call endpoint will refuse until you enable it here. Settings saved.",
    };
  },
  // v0.90.6: the phone bridge's settings (Settings -> Phone
  // line (Twilio)) — read phone.json with its live status, save
  // it through the phone package's defensive parse, then sync
  // the bridge server to match, so enabling the line in the
  // pane starts answering without a restart and disabling stops
  // it. The save's detail names anything the parse dropped (a
  // number that isn't E.164, a tunnel URL that isn't https) —
  // a silently dropped field would read as a broken bridge.
  phoneSettings: () => phoneSettingsRead(),
  setPhoneSettings: async (s) => {
    // v0.92.17: brain/priceSheet/brainTimeoutMs are phone.json
    // fields the pane does not edit yet — a pane save preserves
    // them instead of wiping the price sheet it cannot see.
    const existing = loadPhoneConfig(stateDir);
    writePhoneConfig(
      stateDir,
      {
        enabled: s.enabled === true,
        accountSid: s.accountSid,
        authTokenEnv: s.authTokenEnv,
        fromNumber: s.fromNumber,
        publicBaseUrl: s.publicBaseUrl,
        allowlist: s.allowlist,
        businessName: s.businessName,
        port: s.port,
        brain: s.brain === "script" || s.brain === "model" ? s.brain : existing.brain,
        priceSheet: Array.isArray(s.priceSheet) ? s.priceSheet : existing.priceSheet,
        brainTimeoutMs:
          typeof s.brainTimeoutMs === "number" ? s.brainTimeoutMs : existing.brainTimeoutMs,
      },
      "panel",
    );
    const saved = loadPhoneConfig(stateDir);
    await syncPhoneBridge();
    const dropped: string[] = [];
    if (s.fromNumber.trim() && !saved.fromNumber) {
      dropped.push(`the Twilio number "${s.fromNumber.trim()}" isn't a valid international number (it needs the country code, like +15551234567), so it was not saved`);
    }
    if (s.publicBaseUrl.trim() && !saved.publicBaseUrl) {
      dropped.push(`the tunnel URL "${s.publicBaseUrl.trim()}" isn't an https address, so it was not saved`);
    }
    const badCallers = s.allowlist.filter((n) => n.trim() && !normalizeNumber(n));
    if (badCallers.length > 0) {
      dropped.push(`these allowlist entries aren't valid international numbers and were not saved: ${badCallers.join(", ")}`);
    }
    const dropNote = dropped.length > 0 ? ` Heads up: ${dropped.join("; ")}.` : "";
    if (!saved.enabled) {
      return {
        ok: true,
        detail: `Phone line is OFF — the bridge is stopped and the number will not be answered. Settings saved.${dropNote}`,
      };
    }
    const problem = phoneConfigProblem(saved);
    if (problem) {
      return {
        ok: true,
        detail: `Phone line settings saved, but calls will be refused for now: ${problem}.${dropNote}`,
      };
    }
    if (phoneBridge?.port === undefined) {
      return {
        ok: true,
        detail: `Phone line settings saved and complete, but the bridge could not listen on 127.0.0.1:${saved.port} — something else may be using that port. Pick another port and save again.${dropNote}`,
      };
    }
    return {
      ok: true,
      detail: `Phone line is ON — listening on 127.0.0.1:${saved.port}, ready for allowlisted callers at ${saved.fromNumber}. In Twilio, point the number's voice webhook at ${saved.publicBaseUrl}/twilio/voice (POST).${dropNote}`,
    };
  },
  // v0.9.9: Test Connection — the detailed probe against the
  // values the Settings form is showing, unsaved. Nothing is
  // read from voice.json and nothing is written: the form's
  // URL + model in, the probe's full answer out, with the
  // one-sentence version composed here in plain language.
  // v0.90.9: local models on this Mac + Mac cluster. The probe
  // asks the real endpoint (Ollama /api/tags + /api/ps; the
  // OpenAI-compatible /v1/models for MLX/cluster/exo) and an
  // unreachable one answers "not running" in plain words — no
  // guessed model list. The pull starts an Ollama download on
  // the operator's own machine and tracks it here, so a later
  // probe can say it is still downloading; the download itself
  // is Ollama's, and a finished one simply appears in the next
  // probe's downloaded list. No key crosses either route:
  // local endpoints have none.
  localProbe: async (kindRaw, baseUrl) => {
    const kind: LocalEngineKind =
      kindRaw === "mlx" || kindRaw === "cluster" || kindRaw === "exo" ? kindRaw : "ollama";
    const preset = localEnginePreset(kind);
    const target = baseUrl.trim() || (kind === "cluster" ? "" : preset.defaultBaseUrl);
    const probe = await probeLocalEndpoint(kind, target);
    return {
      ok: probe.reachable,
      kind: probe.kind,
      baseUrl: probe.baseUrl,
      reachable: probe.reachable,
      models: probe.models,
      pulling: [...localPullsInFlight],
      detail: probe.detail,
    };
  },
  localPull: async (modelRaw) => {
    const model = modelRaw.trim();
    if (!model || /\s/.test(model)) {
      return { ok: false, detail: "Name the Ollama model to download first — nothing was downloaded." };
    }
    if (localPullsInFlight.has(model)) {
      return {
        ok: true,
        pulling: [...localPullsInFlight],
        detail: `"${model}" is already downloading into Ollama on this Mac. Check again in a bit — it appears under Downloaded when it lands.`,
      };
    }
    // Ollama must answer before a download is promised.
    const probe = await probeLocalEndpoint("ollama", localEnginePreset("ollama").defaultBaseUrl);
    if (!probe.reachable) {
      return { ok: false, detail: probe.detail };
    }
    if (probe.models.some((m) => m.name === model || m.name === `${model}:latest`)) {
      return { ok: true, pulling: [...localPullsInFlight], detail: `"${model}" is already downloaded in Ollama on this Mac.` };
    }
    localPullsInFlight.add(model);
    void (async () => {
      try {
        const res = await fetch("http://127.0.0.1:11434/api/pull", {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ name: model, stream: false }),
        });
        await res.text().catch(() => "");
      } catch {
        /* the next probe tells the truth: downloaded or not */
      } finally {
        localPullsInFlight.delete(model);
      }
    })();
    return {
      ok: true,
      pulling: [...localPullsInFlight],
      detail: `Downloading "${model}" into Ollama on this Mac — a few GB, once. Press Check again to see it land under Downloaded, then Use this brain and Save.`,
    };
  },
  voiceTestConnection: async (kind, baseUrl, model) => {
    const url = baseUrl.trim().replace(/\/+$/, "");
    if (!/^https?:\/\/\S+$/.test(url)) {
      return {
        ok: false,
        reachable: false,
        latencyMs: 0,
        models: [],
        modelPresent: null,
        detail: `That doesn't look like an endpoint URL — nothing was tested. Endpoints look like http://127.0.0.1:8000/v1.`,
      };
    }
    const probe = await probeEndpointDetailed(fetch, url, model.trim() || undefined, 5_000);
    const what = kind === "tts" ? "speech (TTS)" : "transcription (STT)";
    if (!probe.reachable) {
      return {
        ok: false,
        reachable: false,
        latencyMs: probe.latencyMs,
        models: [],
        modelPresent: null,
        detail: `Not reachable — the ${what} endpoint at ${url} didn't answer within 5 seconds. Check the service is running and the URL is right; nothing was saved or changed.`,
      };
    }
    if (probe.modelPresent === true) {
      return {
        ok: true,
        reachable: true,
        latencyMs: probe.latencyMs,
        models: probe.models,
        modelPresent: true,
        detail: `Reachable in ${probe.latencyMs} ms — and "${model.trim()}" is in its model list. This ${what} endpoint should work.`,
      };
    }
    if (probe.modelPresent === false) {
      const listed = probe.models.length > 0 ? probe.models.slice(0, 8).join(", ") : "(none)";
      return {
        ok: true,
        reachable: true,
        latencyMs: probe.latencyMs,
        models: probe.models,
        modelPresent: false,
        detail: `Reachable in ${probe.latencyMs} ms, but "${model.trim()}" is NOT in its model list — it offers: ${listed}. Fix the model name before you save.`,
      };
    }
    return {
      ok: true,
      reachable: true,
      latencyMs: probe.latencyMs,
      models: probe.models,
      modelPresent: null,
      detail: `Reachable in ${probe.latencyMs} ms. It answered, but not with a readable model list, so the model name couldn't be checked — the endpoint is up; the model is unverified.`,
    };
  },
  // v0.9.9: Test mic and speaker, endpoint half — synthesize
  // the test sentence with the form's current (unsaved) TTS
  // values and hand the audio back for playback. A failure is
  // the service's own error text, never a silent no-op.
  voiceTestSpeech: async (baseUrl, model, voice, text) => {
    const url = baseUrl.trim().replace(/\/+$/, "");
    if (!/^https?:\/\/\S+$/.test(url)) {
      return { ok: false, detail: "That doesn't look like an endpoint URL — nothing was synthesized." };
    }
    // v0.91.3: a caller-supplied line (the mid-call voice
    // switcher's "How's this one?") replaces the test
    // sentence — bounded hard, one short line only, so this
    // door can never become a general synthesize-anything
    // route. Empty after trimming: the test sentence, as
    // every pre-v0.91.3 caller expects.
    const line = (text ?? "").trim().slice(0, 120)
      || "This is the GUS speaker test. If you can hear me, your speech endpoint works.";
    try {
      const { audio, contentType } = await synthesize(
        fetch,
        { baseUrl: url, model: model.trim() || "kokoro", voice: voice.trim() || "af_heart" },
        line,
      );
      return {
        ok: true,
        detail: "Synthesized by the endpoint — playing it now.",
        audioBase64: Buffer.from(audio).toString("base64"),
        audioContentType: contentType,
      };
    } catch (e) {
      return {
        ok: false,
        detail: e instanceof SpeechServiceError ? e.message : `Speech synthesis failed: ${String(e)}`,
      };
    }
  },
  voiceCall: async (audio, contentType) => {
    const result = await voiceService.handleAudio(audio, contentType);
    return {
      ok: result.ok,
      kind: result.kind,
      detail: result.detail,
      transcript: result.transcript,
      replyText: result.replyText,
      audioBase64: result.audioBase64,
      audioContentType: result.audioContentType,
    };
  },
  // v0.9.1: the live call, delegated whole to the session
  // service. The state crosses field for field (the voice
  // package's state shape IS the panel contract, mapped here so
  // the packages stay decoupled); audio in/out and the
  // interrupt are the service's own results, passed through.
  voiceSessionStart: async (personaContext, incognito, dogCompanion) =>
    toPanelVoiceSession(
      await voiceSessions.start(personaContext, { incognito, dogCompanion }),
    ),
  voiceSessionContext: (sessionId, personaContext) =>
    voiceSessions.setPersonaContext(sessionId, personaContext),
  voiceSessionAudio: (sessionId, audio) => voiceSessions.pushAudio(sessionId, audio),
  voiceSessionTranscript: (sessionId, text, images) =>
    voiceSessions.submitTranscript(sessionId, text, images),
  voiceSessionWatch: (sessionId, on, cameras) =>
    voiceSessions.submitWatch(sessionId, on, cameras),
  voiceSessionWatchFrame: (sessionId, camera, image, hash, turnRefresh) =>
    voiceSessions.submitWatchFrame(sessionId, camera, image, hash, turnRefresh),
  voiceSessionScreenShare: (sessionId, on) =>
    voiceSessions.submitScreenShare(sessionId, on),
  voiceSessionState: (sessionId) => toPanelVoiceSession(voiceSessions.state(sessionId)),
  voiceSessionNextAudio: (sessionId, afterSeq) => voiceSessions.nextAudio(sessionId, afterSeq),
  voiceSessionInterrupt: (sessionId) => voiceSessions.interrupt(sessionId),
  voiceSessionEnd: (sessionId) => toPanelVoiceSession(voiceSessions.end(sessionId)),
};

// The operator token: a 0600 file in control-plane state, minted on
// first boot. The value is never printed — the operator opens the
// panel with the token file (or an SSH-tunneled ?t= link made from it).
const panelTokenPath = `${stateDir}/panel-token`;
let panelToken = "";
try {
  if (existsSync(panelTokenPath)) panelToken = readFileSync(panelTokenPath, "utf8").trim();
} catch { /* fall through to minting */ }
if (!panelToken) {
  panelToken = randomBytes(24).toString("hex");
  writeFileSync(panelTokenPath, panelToken + "\n", { mode: 0o600 });
}
const panelPort = Number(process.env.GUS_PANEL_PORT ?? "8731") || 8731;
const panel = new PanelServer(panelBackend, {
  token: panelToken,
  host: process.env.GUS_PANEL_HOST ?? "127.0.0.1",
  port: panelPort,
  // v0.12.0: paired-device credentials authenticate through the
  // registry (re-read per call — revocation is immediate). The
  // server confines them to the companion's surface.
  deviceAuth: (credential) => deviceRegistry.authenticate(credential) !== null,
  onError: (e) =>
    appendFileSync(
      `${stateDir}/runtime-log.jsonl`,
      JSON.stringify({ ts: Date.now(), level: "warn", text: `panel could not bind: ${e.message} (control plane continues without it)` }) + "\n",
    ),
});
await panel.start();
appendFileSync(
  `${stateDir}/runtime-log.jsonl`,
  JSON.stringify({
    ts: Date.now(),
    level: "info",
    text: `panel listening on ${process.env.GUS_PANEL_HOST ?? "127.0.0.1"}:${panel.port ?? panelPort} (operator token: ${panelTokenPath})`,
  }) + "\n",
);

// v0.51 (Front Door step 1): the gateway's MCP surface, beside the
// panel — loopback by default (GUS_FRONT_DOOR_HOST is the explicit
// wider choice, e.g. the operator's Tailscale address), its own
// port so the two surfaces never contend. Non-fatal on bind error,
// like the panel: the control plane continues without it and the
// log says so.
const frontDoorPort = Number(process.env.GUS_FRONT_DOOR_PORT ?? "8732") || 8732;
const frontDoorServer = new FrontDoorServer(frontDoor, {
  host: process.env.GUS_FRONT_DOOR_HOST ?? "127.0.0.1",
  port: frontDoorPort,
  onError: (e) =>
    appendFileSync(
      `${stateDir}/runtime-log.jsonl`,
      JSON.stringify({ ts: Date.now(), level: "warn", text: `front door could not bind: ${e.message} (control plane continues without it)` }) + "\n",
    ),
});
await frontDoorServer.start();
if (frontDoorServer.port !== undefined) {
  frontDoorListenUrl = frontDoorServer.url;
  appendFileSync(
    `${stateDir}/runtime-log.jsonl`,
    JSON.stringify({
      ts: Date.now(),
      level: "info",
      text: `front door listening on ${frontDoorServer.url} (delegate tokens: ${stateDir}/front-door-tokens.json)`,
    }) + "\n",
  );
}

// v0.90.0: the phone bridge — Twilio carries the call, GUS
// keeps its ears, voice, and brain (Media Streams, not
// ConversationRelay). Loopback only, like the panel and the
// Front Door; the operator's tunnel is the sole way in and it
// dials out from this machine. The bridge listens only when
// phone.json enables it, and even then every call must pass
// Twilio's signature check and the caller allowlist or it gets
// the polite refusal — unconfigured means refusing, never
// half-open. Caller words are Shield-scanned (fast mode, like
// voice) before the receptionist hears them and GUS's words
// before they are spoken; a caller is never the operator, so
// nothing here enters the channel pipeline — no commands, no
// approvals, no tools. The end-of-call receipt lands in the
// chat (the Dog Companion report's phone sibling) and verbatim
// in phone-calls.jsonl. Non-fatal on bind error, like the
// panel: the control plane continues without it.
// v0.90.6: boot rides the same sync the settings pane saves
// through — enabled in phone.json means listening now, and a
// later save can start or stop it without a restart.
await syncPhoneBridge();

await comm.start();
await host.start();
// Phase 5: the Job Runner boot sweep. Jobs a previous incarnation left
// queued/running have no driver in this one — settle them failed-loudly
// with receipts instead of leaving them hanging (spec §1.5: no silent
// failure). Update jobs are swept too UNLESS an update record is still
// in flight: promotion works by exiting this process, so a live record
// means bootReconcile (below) owns that job and settles it from the
// record — confirmed, rolled back, or aborted.
const updRec = updater.readRecord();
const updateInFlight =
  updRec !== null &&
  ["waiting-idle", "verifying", "staging", "canary", "promoting"].includes(updRec.status);
const swept = jobs.sweepOrphanedJobs({ includeUpdateJobs: !updateInFlight });
for (const rec of swept) {
  appendFileSync(
    `${stateDir}/runtime-log.jsonl`,
    JSON.stringify({
      ts: Date.now(),
      level: "warn",
      text: `boot sweep: job ${rec.id} (${rec.kind}) left unsettled by a previous incarnation — settled failed-loudly, receipt ${rec.receiptId}`,
    }) + "\n",
  );
  void host
    .notifyOperator(
      rec.conversationId,
      `⚠️ GUS restarted and a job didn't survive it: the ${rec.kind} job from ${new Date(rec.createdAt).toLocaleString()} was settled as FAILED with a receipt (id ${rec.receiptId ?? "—"}) rather than left hanging. Nothing from it ran after the restart.`,
    )
    .catch(() => {});
}
// Settle anything a previous incarnation left in flight — above all a
// promotion this process was booted to confirm (updater.ts).
void updater.bootReconcile(GUS_VERSION);
// Spec §5 kill-criteria instrumentation: the anonymous install
// heartbeat. OFF unless the operator opted in (GUS_HEARTBEAT=1 with a
// counter URL); the payload is { version, mode } and nothing else.
startHeartbeat();
// v0.100.17 dispatch polling (60s active, idle backoff) + iMessage
// blocker nudges (config-gated, rate-limited, receipted).
const relayDeps = (): RelayDeps => ({
  stateDir,
  vaultAdd: (name, value) => vault.add(name, value),
  vaultWith: (name, fn) => vault.withSecret(name, fn),
  execute: async (text) => {
    const before = panelChat.history(200).filter((e) => e.direction === "out").length;
    const submitted = panelChat.submit(text);
    if (!submitted.ok) return { ok: false, result: submitted.detail };
    const deadline = Date.now() + 5 * 60_000;
    while (Date.now() < deadline) {
      await new Promise((r) => setTimeout(r, 2000));
      const outs = panelChat.history(200).filter((e) => e.direction === "out");
      if (outs.length > before) return { ok: true, result: outs[outs.length - 1].text };
      const parked = jobs.list(20).find((j) => j.conversationId === PANEL_CHAT_CONVERSATION && j.state === "needs-approval");
      if (parked) return { ok: false, result: "Parked on your Mac: this needs your approval there (hard gate). Nothing ran past the gate." };
    }
    return { ok: false, result: "Still running on your Mac after 5 minutes — check GUS on the Mac for the result." };
  },
  log: (text) => appendFileSync(`${stateDir}/cloud-relay-receipts.jsonl`,
    JSON.stringify({ ts: Date.now(), kind: "cloud-relay", text }) + "\n"),
});
startCloudRelay(relayDeps());
startDispatchPoller({
  stateDir, client: boardClient, version: GUS_VERSION,
  executeTask: (prompt, conversationId) => host.runSystemJob(conversationId, prompt, "task"),
  sendIMessage: (handle, text) => imessage.execute("board-nudge", "imessage_send", { handle, text }),
  log: (text) => appendPollerLog(stateDir, text),
});
// Gmail cleanup chunk 3: the overnight scheduler. DEFAULT OFF —
// its config file ships absent (disabled) and every tick re-reads
// it, so `gmail-admin cleanup schedule enable` arms it without a
// restart. When armed, the nightly cycle rides the chunks 1–2
// engine (fresh dry run → archive from that run's own manifest)
// and the morning report goes out through the channel host's
// Telegram send path. The scheduler never throws and its timer
// never keeps this process alive.
startGmailCleanupScheduler({
  stateDir,
  vault,
  directory: gmailDirectory,
  shield: shieldGate,
  notify: (conversationId, text) => host.notifyOperator(conversationId, text),
  log: (text) =>
    appendFileSync(
      `${stateDir}/runtime-log.jsonl`,
      JSON.stringify({ ts: Date.now(), level: "info", text }) + "\n",
    ),
});
// GUS-lead / Nova-fallback design (2026-11-16) Phase 0: the local
// liveness beat — <state>/liveness.json rewritten every 15 minutes so
// Nova's watchdog can tell whether this GUS can take a job now. $0:
// control-plane instrumentation only, no model call, no cap spend.
startLivenessBeat(stateDir, {
  governorMode: () => loadGovernorMode(stateDir),
  budgetProfile: () => governor.budgetProfile(),
  daySpentUsd: () => governor.spendSummary().todayUsd,
  dayCapUsd: () => governor.effectiveConfig().maxUsdPerDay ?? null,
  jobs: () => jobs.list(1000),
});
appendFileSync(
  `${stateDir}/runtime-log.jsonl`,
  JSON.stringify({ ts: Date.now(), level: "info", text: `control plane up; channel=${adapter.name} transport=${channelKind} killed=${governor.isKilled()}` }) + "\n",
);
console.log(`gus control plane up (channel=${channelKind}, killed=${governor.isKilled()})`);

// v0.17.2: the bundled Kokoro server is this process's child —
// stop it on the way out. (Its own parent-death watchdog is the
// backstop for exits these handlers can't see.)
process.on("SIGTERM", () => {
  kokoroManager.stop();
  process.exit(0);
});
process.on("SIGINT", () => {
  kokoroManager.stop();
  process.exit(0);
});
