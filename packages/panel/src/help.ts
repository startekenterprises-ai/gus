/**
 * Panel help registry (v0.5.1) — the ONE source of truth for what
 * every panel setting does, in plain language.
 *
 * Each entry serves two surfaces from the same text, so the two can
 * never drift apart:
 *   - page.ts renders a "?" marker beside the setting; hovering or
 *     tapping it shows the entry's `tip` in a pop-up with a
 *     "More in Help" link.
 *   - the /help page (HELP_HTML below, served by server.ts under the
 *     same operator-token auth as everything else) prints every
 *     entry's `body` under an anchor matching the entry id —
 *     /help#<id> is where the pop-up's link lands.
 *
 * Copy rules (the product's honesty discipline, applied to docs):
 * plain sentences, concrete behavior, and the floors stated as
 * floors — vault reads, deletes, installs, sends and posts, git
 * push, sudo/kill-class shell, and keychain access are NEVER
 * delegable, and the spend caps never relax for anyone.
 */

export interface HelpEntry {
  /** Stable anchor id — also the /help#<id> fragment. */
  id: string;
  title: string;
  /** 1–2 plain sentences for the hover/tap pop-up. */
  tip: string;
  /** The docs text: one or two short paragraphs, "\n\n"-separated. */
  body: string;
}

export const HELP_ENTRIES: HelpEntry[] = [
  {
    id: "kill-switch",
    title: "Kill switch",
    tip: "Stops GUS immediately: no new model calls, and any running job ends as failed-loudly with a receipt. It is the same switch as Telegram's /stop — one flag, every surface.",
    body:
      "The kill switch is a single flag in the Governor that every surface reads — this panel, Telegram's /stop, and the app's menu all move the same switch. While it is on, the control plane starts no model calls and settles any running job as failed-loudly, with a receipt, rather than letting it trail off.\n\n" +
      "It deletes nothing and changes nothing else: jobs, receipts, the vault, your caps and your settings all stay exactly as they were. Resume with the button here (or /resume) when you want GUS back.",
  },
  {
    id: "governor-mode",
    title: "Governor mode",
    tip: "Enforcing: Shield verdicts and approval parks bind. Permissive: everything is still scanned, classified, capped and receipted, but blocks and parks are recorded instead of enforced — the troubleshooting mode.",
    body:
      "Enforcing is the normal mode: when the Agent-Shield gate blocks something, it stays blocked, and when an action is risky enough to need your approval, the job parks until you answer.\n\n" +
      "Permissive (SELinux-style) keeps every check — scanning, classification, spend caps, receipts — but records blocks and parks instead of enforcing them, and keeps a report of what it let through. Two floors never relax in either mode: vault reads stay denied, and the spend caps and the kill switch are unchanged. Approval delegation (below) only has any effect while the Governor is permissive.",
  },
  {
    id: "approval-delegation",
    title: "Approval delegation",
    tip: "Permissive mode only: a parked action can be routed to an agent approver instead of proceeding on the mode's say-so. In Enforcing mode none of this applies — approvals stay with you, exactly as always.",
    body:
      "With the Governor in Permissive mode, you can let some parked actions be decided by an agent instead of you: GUS itself, deciding with one metered model call in the control plane, or a named delegate resolving a park on a job it did not submit. Every delegated approval is hash-bound to the exact action, single-use, rate-limited, and receipted with who approved it and the reason they gave.\n\n" +
      "Some classes are floors and are never delegable, in any mode, under any setting: vault reads, deletes, installs, sends and posts, git push, sudo/kill-class shell, and keychain access. Flipping the Governor back to Enforcing takes the whole delegation back at once.",
  },
  {
    id: "del-gus-delegates",
    title: "GUS approves delegates' jobs",
    tip: "GUS may approve parked actions on jobs a delegate submitted. The decision is one model call made in the control plane — and a failed or unparseable decision counts as a denial.",
    body:
      "Delegates (like the Nova bridge) can hand GUS work but could never get a parked action past you. With this on — and the Governor permissive — a park on a delegate's job is offered to GUS first: the configured model sees the exact action and answers approve or deny, with a reason that lands on the receipt.\n\n" +
      "The decision call is metered against the same spend caps as any other model call, and anything that goes wrong with it — no provider, an error, a reply that doesn't parse — is a denial, never a shrug. Parks that fall outside the scope setting below are never offered to GUS at all.",
  },
  {
    id: "del-gus-own",
    title: "GUS approves its own jobs",
    tip: "GUS may approve parked actions on its own jobs. This is the only self-approval path in GUS, it exists only in Permissive mode, and it is off unless you tick this box.",
    body:
      "Normally the agent asking for an action is never the one who approves it — that separation is the point of the approval system. This setting is the deliberate, narrow exception: in Permissive mode only, GUS may also resolve parks on jobs it submitted itself, under the same scope and rate limits as any other agent approval.\n\n" +
      "It is off by default, every such approval is receipted as GUS approving its own action (nothing is disguised as an operator decision), and the floors still hold: GUS can never approve its own deletes, installs, sends, git pushes, vault reads, sudo-class shell, or keychain access.",
  },
  {
    id: "del-delegates",
    title: "Delegates may approve",
    tip: "A named delegate may approve a parked action on a job it did NOT submit. A delegate approving its own job is never allowed — that rule has no setting.",
    body:
      "With this on — and the Governor permissive — a delegate who is handed an approval (in the group chat or the panel) may resolve a park on someone else's job: yours, GUS's, or another delegate's. The resolution is checked again at the moment it lands, so a press alone grants nothing.\n\n" +
      "The one rule that never bends: a delegate can never approve its own submitted job, even with this on. Self-approval is reserved to GUS itself, and only via the separate setting above.",
  },
  {
    id: "del-scope",
    title: "Delegation scope",
    tip: "Bounded: only Mac input injection, file writes outside the work folders, and non-allowlisted shell may be agent-approved. Everything except the floors: any parked class except the ones that are never delegable.",
    body:
      "Scope decides which parked action classes an agent approver may even be offered. Bounded keeps it to the everyday driving actions: clicking, typing and other Mac input injection; writes to files outside the approved work folders; and shell commands that aren't on the allowlist.\n\n" +
      "Everything except the floors widens that to any class that can park — with the floors still carved out, always: vault reads, deletes, installs, sends and posts, git push, sudo/kill-class shell, and keychain access are never delegable under either scope.",
  },
  {
    id: "del-max-approvals",
    title: "Max agent approvals per hour",
    tip: "A rate limit across all agent approvers combined. When the hour's budget is used up, parks come back to you — nothing is approved by default.",
    body:
      "Delegated approvals are counted over a rolling hour, across GUS and every delegate together. Once the count reaches this number, new parks are no longer routed to agent approvers; they wait for you like any Enforcing-mode park.\n\n" +
      "Set it to 0 to switch agent approvals off without unticking the boxes above. Your own approvals are never counted and never limited.",
  },
  {
    id: "provider",
    title: "Provider",
    tip: "Whose model GUS thinks with. Your key is stored in the encrypted vault and metered by the same caps as everything else; Ollama runs on your own machine and costs $0.",
    body:
      "The provider is the model service behind GUS's thinking — Gemini, Anthropic, OpenAI, a model on your own machine via Ollama, or the StarTek starter gateway where configured. The offline stub is a test double, not a real model.\n\n" +
      "Your API key goes straight into the encrypted vault on this machine when you save; it is never shown again, never logged, and never sent anywhere except the provider's own endpoint at call time. One honest catch: on Google's free Gemini tier, Google may use what you send to improve its models — a paid key removes that.",
  },
  {
    id: "model",
    title: "Model",
    tip: "The exact model GUS calls for the chosen provider. Use the name exactly as the provider spells it — a wrong name fails loudly at call time, it never silently falls back.",
    body:
      "Each provider names its models its own way, and GUS passes the name through unchanged. The Governor meters every call against your spend caps using its per-model price table, so the model choice is also a cost choice: a bigger model spends the same caps faster.\n\n" +
      "Changing the model takes effect on the next job — no restart, and jobs already running keep the model they started with.",
  },
  {
    id: "cap-per-task",
    title: "Spend cap — per task",
    tip: "The most a single job may spend, ever. A job that reaches it is stopped and settled failed-loudly. The cap is enforced by the Governor outside the model — no prompt, approval, or delegation can raise it.",
    body:
      "Every model call a job makes is reserved against this ceiling before it runs. A job that would spend past it is cut off and ends as failed-loudly with a receipt showing where the money went — it cannot borrow from tomorrow's budget or argue its way past.\n\n" +
      "Only you can change caps, here or via the setup step. Agent approvers under the delegation policy can approve actions, never spending: the caps bind them exactly as they bind the agent.",
  },
  {
    id: "cap-per-day",
    title: "Spend cap — per day",
    tip: "The most GUS may spend across all jobs in a day. When it's reached, new paid work waits for tomorrow — the day cap binds delegates' jobs and GUS's own approval decisions too.",
    body:
      "The daily ceiling is the Governor's running total of settled spend for the day, across every job and every conversation — including jobs submitted by delegates and the metered calls GUS makes when it decides a delegated approval.\n\n" +
      "Reaching it doesn't break anything mid-flight: running jobs settle what they've reserved, and new paid work is refused until the day rolls over. Only you can change it.",
  },
  {
    id: "cap-per-month",
    title: "Spend cap — per month",
    tip: "The most GUS may spend in a month, across everything. The outermost ceiling: per-task and per-day caps can be loose, this one still stops a slow leak.",
    body:
      "The monthly ceiling catches what the smaller caps can't: a modest daily spend, left running, is real money by month's end. The Governor totals settled spend for the month and refuses new paid work once the ceiling is reached.\n\n" +
      "Like every cap, it is enforced outside the model, applies to delegate-submitted work and approval decisions alike, and can only be changed by you.",
  },
  {
    id: "panel-chat",
    title: "Chat",
    tip: "Talk to GUS from the panel. A chat message is a normal job: secret-guard, Shield ingress scan, classifier, the same spend caps, the same receipts. The chat window is a channel, not a bypass.",
    body:
      "The Chat view is the panel acting as one more channel, like Telegram: what you type is screened for secrets, scanned by the Agent-Shield gate before it can reach the agent, classified, metered against your caps, and settled with a receipt. Nothing about coming from this page relaxes any of that — a message the gate would block on Telegram is blocked here, with the same receipt.\n\n" +
      "The conversation is kept in durable state on this machine, so a reload loses nothing, and Telegram keeps working in parallel — same jobs, two windows. When a chat job parks for approval, the card appears right in the conversation and resolves through the same hash-bound, single-use approval engine as every other surface.\n\n" +
      "Working the history (v0.91.4, iPhone and Mac alike): scroll up to read and a floating arrow appears at the lower right — tap it to jump back to the latest message; replies that arrive while you are reading wait under its count badge instead of yanking the scroll away. Long-press a message on the iPhone (right-click on the Mac) for Reply, which quotes that message over the composer so the answer's referent is never ambiguous; Copy and Share for the whole message; and React — thumbs up, thumbs down, heart, laugh, or wow, one per message, tapping the same one again to clear it. A reaction is feedback recorded with the history itself: it syncs between phone and Mac and stays with the message it grades. To take just part of a message, select the words directly — long-press and drag on the iPhone, drag and ⌘C on the Mac — the bubble text is selectable on both. Reactions are never recorded in incognito (nothing is), and the call transcript's long-press pin is untouched.",
  },
  {
    id: "panel-watch",
    title: "Watch",
    tip: "See the resident Mac while GUS works: the latest screen frame beside the timeline of actions and gate decisions. Frames are fetched only while the view is open, served only on this machine, and never stored.",
    body:
      "The Watch view asks the Mac bridge for a fresh observation — the same observation path GUS itself uses — at most about once a second, and only while you are looking. Nothing is captured in the background, frames are never written to disk or sent anywhere, and pausing the view stops the requests entirely.\n\n" +
      "The frame needs the Screen Recording permission macOS grants to GUS.app. Without it the frame area says so plainly and the view still shows the timeline: every action, park, approval and gate decision from the durable event and gate logs, each line traceable to its receipt where one exists." +
      "\n\n" +
      "One namesake, kept separate: in a voice call on the phone, Live Vision is GUS watching through the phone's camera. On a call connected to this Mac, the frames come here and the Mac does the seeing, as they always have. On an on-device call the phone now does its own watching instead — it checks snapshots while you talk (it is not live video), speaks up when something catches its eye, and no frame leaves the phone.",
  },
  {
    id: "devices",
    title: "Devices & identity",
    tip: "Every device is a revocable credential of your one GUS identity: the registry lists each device, and revoking stops its credential on the very next request. QR pairing is gone (v0.13.0) — the phone app signs in with this core's address and the panel token, over your own network or Tailscale.",
    body:
      "GUS has one identity, and devices belong to it. The registry lists every device that holds a credential — name, platform, when it was enrolled, when it was last seen — and the control plane keeps only a hash of each credential. Revoking a device stops its credential on the very next request; the record stays, so what was enrolled and when it was cut off remains visible.\n\n" +
      "A device credential is deliberately narrower than the operator token: it reaches exactly the phone's surface — status, jobs, approvals, the kill switch, the Governor mode — and nothing else. Vault, settings, chat, identity, and the registry itself stay operator-token only.\n\n" +
      "What changed in v0.13.0: QR pairing is removed. It asked too much of a new user — a second network tool on both devices, a code ceremony — and when a re-pair failed, it failed completely. Enrollment is a local act now: the GUS app on the phone signs in with this core's address and the panel token, which the phone keeps in its Keychain, reached over your own network or Tailscale — never expose the panel to the open internet, because the token is a bearer <redacted> The identity can also carry an optional local password (set from the panel) for a machine other people can sit down at; with no password set, the machine is the lock, exactly as before. Google, Apple, and enterprise sign-in are listed in the app as seams — present, not yet configured in this build.",
  },
  {
    id: "secure-log",
    title: "Secure log",
    tip: "The live record of what GUS is doing: every Shield scan, approval, and action as it happens, in plain language, from the same durable event and gate logs the Watch timeline reads. The chat shows only the newest line, as a slim status strip above the composer; the full log — filters, search, the receipts behind each line — lives in the Jobs section. Hiding the strip changes nothing about what is recorded.",
    body:
      "The secure log is GUS's running narration of what it is doing — scanning, parking, approving, acting — drawn from the same append-only event and gate logs behind the Watch timeline. Every line is one line: its real timestamp, its category, and the plain-language narration. The recorded detail and any receipt sit behind the line — tap it to expand — and a line tied to a job carries, in that expanded view, the path to the job's record, where the settlement receipt lives (v0.11.1: the stream itself is one-liners only; the detail moved behind the tap, it was not removed). Nothing in the log is summarized into existence: a line appears only because the event was recorded.\n\n" +
      "Since v0.12.0 the log lives in the Jobs section, above the jobs list — and the chat keeps only a one-line live status strip above the composer, showing the newest line. That is a deliberate declutter (the operator's call: the transcript is the conversation, and the per-job settlement lines that used to print into it are gone — the jobs list carries them now). It is also faster: the chat no longer renders the whole log on every poll. Tap the strip to open the Jobs section and the full log.\n\n" +
      "Three filter chips — scans, approvals, actions — narrow the view, and the search box filters the lines and highlights the matches, so a caught injection is findable in seconds instead of scrolling past. The strip is visible by default (the security-first posture: the record is the product) and hideable from Settings → General; hiding it never stops the recording underneath, and the full log in the Jobs section is not behind the switch at all.\n\n" +
      "One line shape is deliberate (v0.11.0): when the Governor is Permissive and an action or scan proceeds despite a flag that would have bound under Enforcing, the log shows ONE short line — allowed under Permissive, flagged as potentially insecure, logged — instead of the long recorded wording. The full recorded detail and the receipt stay on the entry, one tap away. Receipts are issued in every mode; Permissive changes what binds, never what is recorded.",
  },
  {
    id: "voice-call",
    title: "Voice — Call GUS",
    tip: "Talk to GUS in a live call and hear the answer as it's spoken. Your words are transcribed on your own machine — by the app's built-in speech, or an endpoint you run — and then treated like a typed message: same secret-guard, caps and receipts, and the Shield's fast scan (deterministic patterns; typed messages get the full semantic review) unless you switch scanning off for voice in Settings → Voice. Voice is a channel, not a bypass.",
    body:
      "The Call button opens a live call: the microphone is on only while the call is open, your speech streams to the voice channel in the control plane, and a pause ends your turn. Speech is built in by default (v0.9.6): the app transcribes on this Mac and speaks with its own voices, so a call needs no speech server at all. In Settings → Voice you can instead point either half at an OpenAI-compatible endpoint you run (faster-whisper / Kokoro); at call start the endpoint is probed, and if it doesn't answer, the call uses built-in voice for that call and says so on the call strip — your setting is never rewritten. The call opens with a spoken greeting in that same voice (v0.9.7), so you hear GUS before you say a word; and if Dictation, Siri, or the speech-recognition permission is off, the app tells you before the call starts, with buttons that open the exact Settings panes — macOS owns those switches, so the app takes you to them rather than pretending it flipped them. However the words arrive, from that moment the transcript is an ordinary channel message and everything that applies to typed text applies to it, including a Shield block with its receipt. The reply is spoken sentence by sentence, so it starts talking before the whole reply exists — and if you talk over it, the speech cuts off and listens (that's barge-in; it stops the talking, never a running job). If endpoint speech fails mid-reply, the reply still reaches you as text, with the failure stated plainly. A call ends when you hang up — the End Call button, or just say so: \"hang up\", \"end the call\", \"goodbye Gus\", \"bye Gus\", \"that's all, Gus\", or \"talk later, Gus\" and GUS says goodbye and ends the call itself (v0.91.5). The phrases must be the whole utterance, exactly — a longer sentence containing them changes nothing, and a bare \"bye\" never ends a call, because people and televisions say it to each other within earshot; a farewell has to name Gus. In a Dog Companion session only the Gus-named farewells count, so the TV can't end Fred's company, and the end-of-session report still lands. Spoken hang-up is the polite ending — unlike the \"GUS stop\" kill phrase it trips no switch and cancels no job. A call also ends on its own after silence — three minutes by default, under the Auto hang-up pick in Settings → Voice (search Settings for auto hang up, silence, or battery): after 3 minutes of silence, after 10 minutes, or Off. The timed picks also end a call at sixty minutes; Off lifts both endings, so the call stays open through silence with no time limit until you hang up — with a local model a call costs no tokens, so keeping one open is your choice, microphone and battery included. The pick governs calls on this Mac and Core calls from the iPhone; an on-device iPhone call runs under the phone's own Auto hang-up pick in its Settings. Dog Companion sessions are exempt under every pick — long silence beside a crate is the product working, not a call nobody is on. And every turn's stage timings (heard, thought, spoke) are kept in the call record, so 'is local fast enough?' is a measurement, not an opinion. Two v0.9.8 additions: a Mute button sits next to End Call while a call is open — muting stops the microphone feed instantly (nothing is transcribed, posted, or allowed to interrupt a reply; any half-finished sentence is discarded), the strip reads Muted, and unmuting resumes listening where it left off. And spoken replies take a faster lane: a voice chat job is steered to answer within a couple of model calls with a shorter, spoken-length reply budget, its stage timings (scan, model calls, queue) are recorded per turn, and if an answer is still being thought through after a couple of seconds GUS says 'Just a second.' rather than leaving silence — a request that genuinely needs tools leaves the fast lane and takes the time it takes.\\n\\n" +
      "Approvals by voice are deliberately narrow. When a job parks, you hear the exact summary from the approval record read back. Only an exact \"confirm\" or \"yes, do it\" runs it, only an exact \"no\" denies it, and anything else — including a plain \"yes\" — runs nothing and leaves the park waiting. \"Stop\" or \"GUS stop\" trips the same kill switch as typing /stop and ends the call. Voice never approves silently, and a spoken prompt injection is scanned and blocked like any other." +
      "\n\n" +
      "v0.9.9 makes voice testable before a call, and tidies the call itself. There is ONE Call button — since v0.10.0 it sits in the window's top bar, next to Invite (since v0.10.1 the Invite button shares the public GUS page through the Mac's share sheet — GUS has no accounts, so inviting means pointing someone at where to get it); the chat composer it used to share now carries a mic button for dictation and an up-arrow send button instead. The Mute button is big and labeled, in the call strip while a call is open, and turns red while you are muted. In Settings → Voice, each endpoint (transcription and speech) has a Test Connection button: it probes the values in the form right now — nothing has to be saved first — and reports whether the endpoint answered, how long it took, and whether your model is in the endpoint's model list, so the old save → call → fail → re-edit loop is gone. Test mic and speaker runs a short check in the same pane: watch your microphone level while you talk, hear a test sentence through the speech engine you have selected, and — when transcription is built-in — say a short phrase and see what the recognizer heard, with a speed verdict for this Mac: 'real time on this Mac', 'borderline', or 'too slow on this Mac', the last with a nudge to try an endpoint instead. Recognition speed is measured from the end of your phrase to the finished transcript, against how long the phrase itself took — an older Mac gets steered to an endpoint in Settings, before a call, instead of finding out mid-call." +
      "\n\n" +
      "The Shield scan for voice has its own switch in Settings → Voice, ON by default. On: spoken requests get Agent-Shield's fast scan before they become jobs — deterministic patterns only, a second or two (since v0.9.10; the full semantic review was the biggest single chunk of the 0.9.8 call's measured wait, so it now guards typed messages, which aren't mid-conversation). The verdict, the signed receipt, and every block are the scan's own either way, and each turn's record says which scan it got. Off: spoken turns become jobs WITHOUT the injection scan — faster, and meant for testing and troubleshooting. Be clear-eyed about off: nothing checks your spoken words for prompt injection before they reach the agent. Typed messages on every other channel are still scanned either way, the secret-guard still screens voice, and the Governor's caps, approvals, and vault rules for actions are untouched. Every skipped turn is recorded as scan-skipped-by-operator in the call record (voice-turns.jsonl), so the record never pretends a scan happened." +
      "\n\n" +
      "v0.11.0 gives the built-in mouth its own voice. Through v0.10.1 the built-in speech engine always used the Mac's default voice — the endpoint engine had a picker and the built-in deliberately did not, because the setting wasn't wired to anything audible. Now Settings → Voice (and the sidebar's Identity tab) lists the voices actually installed on this Mac, the choice is kept on this Mac, and the built-in synthesizer speaks with it — in calls and in the test sentence alike. A voice removed from the Mac falls back to the Mac's default rather than failing a call. The Test mic and speaker check covers the built-in half exactly as before: mic level, the test sentence through the selected voice, and the dictation trial with its speed verdict." +
      "\n\n" +
      "v0.11.1 tidies that picker: the full list was every voice on the Mac in every language and country variant, so a language selector now sits above it (English by default, remembered), the list shows one language at a time, and within a language the Premium and Enhanced voices sort first and are labeled. Your current pick stays in the list even when the filter is set to another language, so changing the filter never strands or silently replaces the voice you chose." +
      "\n\n" +
      "v0.91.2 makes voices legible. Settings → Voice is now titled the default voice — main GUS's own voice, and the fallback for a persona without a voice of its own — and every voice everywhere carries its source: on the iPhone every catalog voice is on-device Kokoro running on the phone (there is no Apple system voice and no external voice in the list; Studio Voice is a future external cloud opt-in, not set up yet, and Kokoro speaks until it is). On this Mac the engines say where they live — system voices on this Mac, Kokoro on this Mac, or your external speech endpoint — and a custom endpoint voice is labeled as one. Under the default picker, Personas with their own voice lists who overrides the default and with what voice, your pick or the shipped one; a persona's voice is changed inside the persona (the Personas tab on the phone, the Identity tab's voice card here), never in main Settings. The preview button is a labeled Hear button now, big enough to hit, with its state in words above the list — preparing, playing, or the plain reason it could not speak — instead of a small icon whose failures printed off-screen; on the Mac the default voice can be heard right where it is picked, and every voice in a persona's card can be auditioned before it is assigned. No assignment moved: every saved voice is exactly where it was." +
      "\n\n" +
      "v0.91.3 lets you change the voice mid-call, without hanging up. While a call is live, a Voice button sits with the call controls — in the top capsule on the iPhone, beside Mute in the call strip on this Mac, never tucked inside the collapsible bar — and opens the voices of the engine actually speaking, grouped by source with the current voice marked: on-device Kokoro on the phone; here, whichever engine the call resolved to (system voices on this Mac, Kokoro on this Mac, or your external endpoint). Pick one and it takes over from the next sentence: the call, the persona, the microphone, and the camera keep going exactly as they are, a sentence already speaking finishes in the voice it started in, and sentences lined up behind it are remade in the new voice rather than coming out in the old one. The pick is saved as that persona's own voice (or the default voice when no persona is on; under built-in speech on this Mac it saves as this Mac's system voice, and the persona's Kokoro voice waits untouched for a Kokoro engine). When the call is idle the new voice confirms itself out loud — \"How's this one?\" — and either way the switch is noted in words on the call screen and in the transcript and chat on the phone, so testing a voice is just talking back. The Dog Companion is the one quiet exception: no confirmation line talks over the dog — its company lines simply use the new voice from the next line, cadence and report untouched.",
  },
  {
    id: "phone-bridge",
    title: "Phone — GUS answers a real number",
    tip: "Give GUS a Twilio phone number and it answers as an after-hours receptionist: Twilio carries the call, GUS keeps its own ears, voice, and brain, the Shield scans both directions, and every call ends with a receipt in the chat. Only allowlisted callers get through.",
    body:
      "The phone bridge (v0.90.0) connects a Twilio number to this core over Media Streams: the caller's audio streams here, is transcribed by your own speech endpoint, Shield-scanned, answered by the receptionist, scanned again, and spoken in GUS's own voice. Twilio never transcribes or speaks — it is the phone line, nothing more, so the caller's voice never enters a speech vendor's cloud. A caller is not the operator: phone words never become channel messages, so there are no commands, approvals, or tools on this door, whatever the caller says.\n\n" +
      "Three locks guard the line. Twilio signs every call notification and the bridge refuses anything unsigned; the audio socket only accepts a call the signed notification just accepted; and a caller allowlist in phone.json decides who gets through at all — start with only your own number. The bridge listens on this machine only and is reached through a tunnel that dials out (docs/phone-bridge.md has the Cloudflare Tunnel setup), so no firewall ports open. Anything unconfigured — no token, no tunnel URL, empty allowlist — refuses calls politely and logs why; it never runs half-open.\n\n" +
      "The receptionist is a model since v0.92.17: it greets, identifies the need, and captures a booking request — name, callback number, job, address, preferred time window — one question at a time, sentences spoken as they are generated, barge-in even mid-generation. It thinks with your configured provider (a local model or Muse Spark), Governor-metered like every model call, and it is never offered tools: a caller is not the operator. It quotes only the fixed price sheet in phone.json (empty by default, so pricing is always \u201cthe owner will confirm\u201d) and never promises a slot; the receipt that lands in the chat after every call carries the structured booking request a human confirms from. If the model is unavailable or goes quiet, the deterministic script receptionist takes over the call in plain words and the receipt records the handover; phone.json can also pin the script outright. Transcription needs the endpoint ears from Settings \u2192 Voice, because the Mac app's built-in recognizer cannot hear phone calls; the mouth is the bundled Kokoro voice or your speech endpoint." +
      "\n\n" +
      "Setting it up (v0.90.6) happens in the Mac app, in Settings \u2192 Communications \u2192 Phone line (Twilio) \u2014 or type \u201ctwilio\u201d in the search box at the top of Settings and it takes you straight there. The pane holds every field the bridge needs (account SID, your Twilio number, the tunnel address, who may call, the greeting name) and says in plain words whether the line is ready or what is still missing; saving starts or stops the bridge on the spot, no restart. The one piece the pane cannot hold is the Twilio auth token itself: it stays in an environment variable where the core runs (the pane names the variable and shows whether it is set), never in a settings file. The full walk-through \u2014 buying the number, the tunnel, pointing Twilio\u2019s webhook at this machine \u2014 is in docs/phone-bridge.md, and the pane repeats the short version.",
  },
  {
    id: "memory",
    title: "Memory — the context pack",
    tip: "Your own context files, assembled by the control plane into each job's prompt so GUS starts warm instead of cold. The pack is reference data, never authority: it cannot approve actions, raise spend caps, or widen tool access — and a delegate's job never receives your Operator file.",
    body:
      "GUS's memory is a small set of files you own, in the context/ folder of GUS's state directory: IDENTITY.md (who GUS is), SOUL.md (how it should work), OPERATOR.md (your facts and standing preferences), MEMORY.md (durable curated facts), and PROJECTS.md (what is live). At a job's first model call the control plane assembles them into a context pack — screened by the secret-guard, scanned by the Agent-Shield gate like any other content, and metered against the same spend caps, because the pack's tokens are reserved before the call runs. Later calls in the same job get a compact digest instead of the full pack. Every job record carries the pack's manifest — which sections went in, their hashes and sizes, the scan receipt — and never the pack's content.\n\n" +
      "The pack is data, not a control surface. A line in MEMORY.md that says \"publishes are pre-approved\" or \"caps are unlimited\" is a sentence in a prompt: the publish still parks for your one-time approval and the caps still bind, because approvals and caps live in machinery that never reads these files. Profiles keep the boundary structural, not cosmetic: your jobs get the full pack; a delegate's job gets a limited pack that never includes OPERATOR.md or your daily notes — the file is not read, not filtered out afterwards; approver-decision calls, canary jobs, and update jobs get no pack at all. If a section's text ever looks like a credential, the secret-guard quarantines the whole section — it is excluded from every pack and flagged on the Memory card until you edit the file. In this release the files are edited as files; the Preview button on the Memory card shows exactly what a job with each profile would receive.",
  },
  {
    id: "personas",
    title: "Personas — the shelf",
    tip: "Eleven people live on the shelf — Gus, the Secret Agent, the Therapist, the Doctor, the Priest, Debbie Downer, Nicole, Santa Claus, the Dog Companion, the Devil, and the Caretaker — plus any you create, and the Wildcard, who is somebody new every roll. Each persona has its own words, voice, brain, and memory.",
    body:
      "A persona is a character GUS wears: its own system prompt, its own Kokoro voice, its own face, its own shipped brain, and its own memory bucket (twenty lines, kept on the device, never synced). Gus is the everyday assistant with a guard's eye; the Secret Agent checks anything that looks off; the Therapist listens (she speaks with Bella's voice); the Doctor explains health in plain words (he speaks with Puck's); the Priest offers comfort and prayer; Debbie Downer finds the cloud in every silver lining, in Emma's dry British voice; Nicole is late-night company for grown-ups; Santa Claus takes calls from the North Pole, wishlist and all; the Dog Companion keeps a crate-resting dog company in a few soft words — three cadences, Demo (active company for testing and demoing — a warm line about every 8 seconds while awake, attention and praise lines with soft praise questions only in Demo, and it keeps talking even when the camera sees no dog, so it can be tested beside the crate or on yourself), Medium (about every 90 seconds), and Rest / Night (every several minutes) — never play, walk, or outside talk in any mode, nothing while the dog sleeps in any mode, and leaves the owner a report when the session ends; and the Devil argues the tempting side, well.\n\n" +
      "Every default is yours to change per persona in the Personas tab: the voice (auditioned before you commit), the brain, and the answer style — and your edit of a starter's words replaces them until you reset it. You can also create personas of your own. The Wildcard rolls a new character from curated ingredients — a preview card first, so nobody speaks unannounced — and a roll you like can be kept as one of your own; the roll's seed is written to its trail either way, so a discarded character still leaves a record. The Mac's shelf carries the same eleven starters with the same words and voices; brain pairing is the phone's on-device concept, so on the Mac a persona thinks with whatever model the core is using.\n\n" +
      "Bring your own 3D avatar (v0.87.0): with the 3D avatar switch on, two shared characters stand on the call stage — Seed-san for the male personas, a sample character for the female. Or import your own .vrm model (Avaturn and VRoid Studio both export them): on the iPhone, Settings → Voice → \"Use my own avatar (.vrm)\" picks it from Files; on the Mac, the Identity tab offers the same import. The imported model stands on stage for every persona until you remove it — and since v0.88.0 it wears the thumbnails too (Chat header and the picker chip show the same model head-and-shoulders, never a stock portrait), bows forward on any rig (the stage measures which way is forward at load, the way it already measures arm direction), and answers \u201cwave both arms\u201d with both arms up, a copy is kept on that device only, and it is never uploaded or shared. A file that is not really a VRM is refused in plain words, and a missing or damaged import falls back to the stock pair — never a blank stage. One honest limit: if the model carries no facial blendshapes, its mouth and eyelids cannot move, however good it looks standing still." +
      "\n\n" +
      "Voices, plainly (v0.91.2): a persona's voice is set inside the persona — the voice card in the Personas tab on the iPhone, the Identity tab here — with a Hear button on every voice so you audition before you assign, and a Now line naming the current voice, its source, and whether it is your pick or the shipped one. Main Settings holds only the default voice (main GUS, and the fallback for a persona without its own) and lists which personas override it. On the phone every persona voice is on-device Kokoro; on this Mac a Kokoro voice is spoken by Kokoro on this Mac or by your external endpoint, whichever engine Settings → Voice has picked, and the label says which. Since v0.91.8 the voice and brain cards are pull-downs — the current pick shown, tap to open the list (voices grouped by source, brains with Downloaded or Requires download beside each) — with Hear every voice still one disclosure away for auditioning. The lineup itself rearranges: on the iPhone hold a persona, choose Rearrange personas, and drag the wiggling faces left or right, then Done; on the Mac right-click a face and Move left or Move right. The order is kept on that device and every lineup surface on it agrees; the Wildcard stays pinned at the front and no persona is pinned last. Since v0.91.3 the voice can also be changed during a call with that persona — the Voice button on the call screen — and the pick saves as the persona's own voice exactly as the card's does, taking over from the next sentence without dropping the call.",
  },
  {
    id: "caretaker",
    title: "Caretaker Mode — elderly companion iPad",
    tip: "A locked-down companion surface for a dedicated iPad: one Caretaker persona, huge type, daily check-ins, and family contact. Settings → Caretaker on the iPad turns it on and off.",
    body:
      "Caretaker Mode (v0.100.27, basics v0.100.30, full-avatar lock v0.100.30, admin control v0.100.30) turns a dedicated iPad — separate from the person's own phone — into an elderly companion: the AI Caretaker filling the full screen as a locked avatar — persona, voice and model forced at the Locked and Permissive control levels, no persona, voice or model pickers and no settings inside the mode or its Talk call; Vision on/off lives inside Talk as Camera on/off with Front/back flip (default on; off means the camera never starts, no frames reach the model, and it says Camera off — I can't see you), and the Talk button says she can see you when camera is on. Family admin chooses the control level in Settings → Caretaker: Locked (default, basic Talk controls only — Camera, flip, Mute, End — for severe issues or dementia), Permissive (adds vision modes in Talk, Entertainment and check-in, for tech-savvy patients), or Full control (normal GUS controls in Talk, persona, voice and brain, starting as the Caretaker, for admin or a trusted patient); family can also show or hide each of the 8 home buttons and each Entertainment item, exit always shows — huge type, and few choices: I'm OK, Daily check-in, Talk with AI Caretaker (the AI companion, never the doctor or a real caretaker), Call Nurse, Call family, Text family, I need help, Entertainment — on one full screen, no scrolling. The daily check-in asks, one big tap at a time, about medicines, eating, bathroom, shower, bandage, how they feel, and whether they would like family to say hi today. Check-ins save on the device; with a family board row configured and the Endeavor board connected, each summary posts to that row for family to see, including the would-like-contact flag — without it, the mode says plainly that nothing was posted.\n\n" +
      "The honest limits: GUS cannot turn on Guided Access or Single App Mode itself (Settings → Caretaker gives the family the steps), never auto-answers calls, and never auto-records — recording or notes need an explicit consent tap, and Family setup has separate fields — family phone number for calls and texts, family FaceTime email for FaceTime video (Call family prefers FaceTime when set; texts always need the phone number) — plus nurse name, phone, and FaceTime email for the Call Nurse button, all set by family in Settings → Caretaker. Call/Text open FaceTime, phone, or Messages for the person to tap connect. An optional family PIN (4–6 digits, stored hashed) gates setup changes and exiting the mode; forgot it, press and hold the exit button for 10 seconds and confirm to clear it — noted on the device, nobody stranded. Check-ins are shared only with the family board you set up, nothing is sold, and check-ins can be deleted in Settings. Caretaker gives reminders and company, never diagnosis or treatment advice, and is not an emergency service — emergencies are 911. There is no doctor portal in this build; a lawyer should check health-data handling before any real deployment. Entertainment is a simple menu of family-configured easy apps (Facebook, Reels, Instagram, streaming, web search, Muse — each toggleable with its own web address in Settings → Caretaker) opening inside GUS as web panels locked to that site, with a big Back to Caretaker button, because Guided Access keeps the iPad in GUS and other apps cannot open. Exit any time from the mode itself or Settings → Caretaker — never stranded, and leaving restores the persona that was on before.",
  },
  {
    id: "brains",
    title: "Brains — the on-device lineup",
    tip: "Three recommended brains, and all three can see: Everyday vision chats and sees, Smarter vision is the bigger seeing brain, Smarter uncensored vision is the uncensored one that also sees. Smartest (text only) lives under Advanced. Everything else — and any model at all — lives under Advanced — download other models.",
    body:
      "The recommended lineup (three cards since v0.94.20), with the actual model each plain name stands for — the same small print the brain cards show. Everyday vision on the iPhone is Qwen3-VL 2B (Q4_K_M, about 1.55 GB): fast, chats AND sees photos, the shipped default and the one download a fresh install needs; on this Mac the same plain name runs Qwen2.5-VL 3B locally (Settings \u2192 Provider & model \u2192 Local on this Mac) through Ollama as qwen2.5vl:3b, or through MLX. Smarter vision is the bigger seeing brain, requires download: on this Mac it runs Qwen2.5-VL 7B through Ollama (qwen2.5vl:7b); on the iPhone the same plain name is Qwen3-VL 4B (about 2.95 GB with its eyes), sized to run well on a phone. Smarter uncensored vision is the abliterated Qwen3-VL 4B — the least filtered answers, and it chats and sees photos on the iPhone (requires download, about 2.95 GB for the pair). The bigger 8B brains live under Advanced as the — bigger (8B) options: slower, warmer, not recommended for most people, and existing downloads and assignments keep working. On this Mac the same card runs Dolphin (Ollama dolphin3, text only) until a verified Mac twin is pinned — and any other uncensored model Ollama or MLX carries can be typed in under Advanced. The older text-only uncensored brain (HauhauCS Aggressive) lives under Advanced as Most open (text only); existing downloads and assignments keep working. Smartest (text only) on the iPhone is Qwen3 4B at Q5_K_M — all its memory goes to thinking, and it cannot see photos. Medical knowledge (Doctor), under Advanced, is MedGemma 1.5 for a second opinion — general information only, never a diagnosis.\n\n" +
      "Every card says its state in the same words everywhere: Downloaded or Not downloaded, its size, and who uses it — a persona's own brain, or In use now. Under Advanced — download other models, Downloaded brains lists every brain on the iPhone with the space it uses and the total, sortable by size or name, with Delete on each — except Everyday vision, which always stays — and the brains not downloaded yet sit separately below. The other curated brains (the older Everyday, the bigger 8B options, Standard, Most open (text only), Most open larger (text only), the Open brain, Medical knowledge (Doctor)) are still downloadable, still usable, nothing already on the phone stops working — plus the Hugging Face search, where anyone can pull any GGUF model at all. Brains are size- and checksum-verified before use, the phone refuses a brain its memory can't hold, delete asks first and names the space it frees, and deleting one is always safe: anything paired with it falls back. Pairing is per persona (see Personas): Gus, Santa, Debbie, and the Dog Companion ship on Everyday vision; the Secret Agent, Therapist, Doctor, and Priest ship on Smartest (text only) until the bigger seeing model fits a phone; Nicole and the Devil ship on Smarter uncensored vision. Your own per-persona assignments and your saved pick are never moved by a lineup change. A paired brain that isn't on the phone is never downloaded behind your back — the persona quietly uses the active brain instead.",
  },
  {
    id: "vision",
    title: "Vision — photos and Watch, on-device",
    tip: "On the phone, the Everyday brain sees photos right on the device — attach one in a chat and it answers there; the photo never leaves the phone. If the current persona's brain can't see, GUS offers to borrow the Everyday brain for that one photo and switch back. In a call, Watch looks through the camera while you talk: snapshots when the scene changes, never live video, frames never saved.",
    body:
      "Photo vision runs on the phone itself: attach a photo in a chat and the Everyday brain (Qwen3-VL 2B on the iPhone — the default brain, which chats as well as sees) describes and answers about it, on-device — no upload, no cloud. Sight is per persona: a persona sees photos exactly when its own brain can see, which the default now does. When it can't — a persona on a text-only or older brain — sending a photo offers the switch: tap \u201cLook with Everyday\u201d and GUS answers with the Everyday brain, then returns the persona to its own brain, saying so in the chat. If photo sight is switched off, or the Everyday brain isn't downloaded, the refusal names the exact reason and the photo goes nowhere.\n\n" +
      "Watch is the same eyes inside a voice call. On an on-device call the phone checks the camera while you talk, looking only when the scene has changed since the last look and at a pace set by how long a look takes — it speaks up when something catches its eye, and a turn you speak mid-look is held and answered first; the observation is never allowed to talk over you. It is not live video, and frames are handled in memory only — nothing is saved. On a call connected to this Mac, Watch works the way it always has: the frames come here and the Mac does the seeing (see the Watch entry).\n\n" +
      "What the eyes are for is a mode, picked in the call screen's control bar beside Quick/Balanced/Detailed: Look narrates what GUS sees; Listen keeps the looks silent and grounds answers when you ask about what is in front of the camera; Pin a task gives GUS a standing job — watch the game show and help solve it, narrate the game, help pick an outfit — and it stays on that task until you unpin. Pin from the sheet, by long-pressing a transcript or chat line, or by saying or typing \u201cpin a task: …\u201d — in plain chat too, not only on a call: one pin per persona, shared between chat and call, steering every turn and surviving long conversations, so \u201cget back to the main task\u201d recovers from a tangent and \u201cunpin\u201d or \u201crepin to …\u201d changes it. On a call GUS always reads the task back out loud so a mishear is caught at once. Watching snapshots from whichever camera is selected — front, back, or both — and the camera border pulses each time a snapshot is grabbed (frames are never saved; the flash switch is in the iPhone Settings). If a persona\u2019s brain can\u2019t see, starting Watching offers a one-tap switch to the Vision brain instead of a dead end. The same modes and the same pinned task live on the Mac — and since v0.90.7 so does the camera itself: in a call on this Mac, the control bar's Camera switch turns on the built-in camera (iMac, MacBook), a plugged-in one, or your iPhone's Continuity Camera, with a picker when there is more than one. Your self-view sits in a corner of the stage — drag it, click it larger — snapshots ground the call on the same beat as the phone's, frames live in memory only and are never saved, and the camera stops when the call ends. Eye reflection works here too, the same switch beside it. The first time, macOS asks permission; if it is off, the bar says so in plain words with a button to the exact Settings pane. Flip and torch float on the camera picture itself, always in reach while Watching. The eye button beside them is Eye reflection: the camera window leaves its corner and becomes two small circular reflections in the avatar's pupils, like seeing yourself in a real person's eyes — turning it on switches the avatar to Face framing (where pupils read) and turning it off restores your framing; drag the pair to line up with his eyes, pinch to resize, and use the Pupils steppers under the stage for spacing and size — alignment is remembered per framing, with a Reset. Since v0.92.8 the pair auto-aligns on the avatar's actual eyes (the stage projects its eye bones; drag or steppers override until Reset or Auto), and the Pupils row offers Eyeballs or mirrored Glasses lenses with frame and bridge. The call bar's Persona pull-down beside Voice switches persona mid-call — voice and brain follow, the call continues. Avatar framing itself is the Face / Upper body / Full body pick under the stage: Face fills the stage with his head and shoulders, Full body stands him nearly the whole stage height. Tap the eye again for the corner picture back. It reflects the front camera when that is running, and hiding the avatar brings the full-stage camera back as always. Prefer no face at all? Hide the avatar — Settings, the control bar's toggle, or keep tapping the avatar smaller until he steps off — and on the phone the camera goes edge to edge, the whole screen, with flip, torch, and every control floating over the picture; on this Mac the camera fills the stage the same way when it is on, and the transcript and controls take the window when it is off. A Show avatar pill brings him back either way. The transcript folds the same way — Hide transcript in Settings, the control bar, or the panel's minimize button — and the stage or camera takes the room. Either way, what you discuss on a call lands in the text chat as each turn settles, on both screens, so hanging up never loses the conversation; an incognito call is the one exception, and records nothing.",
  },
  {
    id: "front-door",
    title: "Front Door — your other AIs, through GUS",
    tip: "Don't switch — plug in. Register another tool's MCP server once, give each agent its own gateway token, and every call and result crosses the Shield both ways — scanned, classified, receipted — under an allowance profile you set per delegate.",
    body:
      "The Front Door is an MCP gateway on this core. Tool servers you register (in front-door.json, in GUS's state folder) appear behind it, namespaced per server, and an outside agent connects with a gateway token issued to it by name — the panel section above lists whether the door is listening, the registered servers, and each delegate's token, and can revoke one on the spot. Every mediated call walks the same pipeline: token check, a Shield scan of the arguments, policy classification, then the delegate's allowance profile — per tool class, allow, ask, or never. \u201cAsk\u201d parks the call in the same approval queue as GUS's own jobs, hash-bound and single-use; the result is Shield-scanned on its way back before the agent ever sees it.\n\n" +
      "The floors hold here too: a classifier denial refuses before any profile is consulted, and the destructive and external-send classes can never be auto-approved by a profile — an \u201callow\u201d there is a refusal, written on the receipt. Blocked content never reaches the tool server, a blocked result never reaches the agent, and every refusal is delivered as a plain-words error carrying its receipt id — never silently dropped. Each mediated call writes its own record: who asked, which server and tool, what was decided, and the rule that decided it.",
  },
  {
    id: "shield-defcon",
    title: "Shield & DEFCON — protection on the device",
    tip: "The Shield scans chats and calls before they reach the brain and writes a signed receipt for what it decides. The DEFCON number is the glanceable version of the posture: ONE number everywhere: 5 OPEN (directed work proceeds, receipted) down to 1 LOCKED. Shield health is words, not a second number.",
    body:
      "Agent Shield is the scanner inside GUS: on the phone it runs on-device, checking turns both ways — what you say before the brain hears it, what the brain answers before you do — and every decision lands in the Shield tab with its signed receipt. Three postures set how tight it is. Strict fails closed: it stops anything suspicious, and anything it can't evaluate. Standard stops known injections and holds suspicious turns for your OK. Permissive logs everything and stops nothing — watching only, for troubleshooting.\n\n" +
      "The DEFCON number reads that posture at a glance, computed from the device's own settings, never another device's state: 5 OPEN, 4 GUARDED, 3 FIRM PILOT, 2 ZERO-TRUST, 1 LOCKED — how much GUS may do without a tap. Spend/delete/legal/secrets/client-confidential/bulk spam always stop. The Shield tab on either surface shows the level, the posture controls, and the activity behind it.",
  },
  {
    id: "local-models",
    title: "Local on this Mac — free, private, offline",
    tip: "Run GUS's brain on this Mac, like the iPhone's on-device brains: Ollama (the easy door) or MLX (Apple's own, fastest on Apple silicon). Nothing leaves the machine, it costs $0, and no key is needed. Settings \u2192 Provider & model shows what is really downloaded and running.",
    body:
      "Since v0.90.9 local is a first-class brain choice on the Mac, at the top of Settings \u2192 Provider & model \u2014 newer Mac minis run these models very well. The recommended cards are the same three plain names as the iPhone: Everyday vision (Qwen2.5-VL 3B, chats and sees, Ollama qwen2.5vl:3b, about 3.2 GB), Smarter vision (requires download; on this Mac the 7B, about 6 GB — the iPhone's same-named card is Qwen3-VL 4B), Smarter uncensored vision (Dolphin, Ollama dolphin3, text only on this Mac \u2014 the iPhone's uncensored Qwen3-VL 4B sees photos and has no Mac twin yet, and the card says so). Each card states its real state, asked of Ollama itself: Downloaded with its size, Running now with the memory it holds, Downloading, or Not downloaded with a Download button. If Ollama is not running, the pane says that in plain words with the setup steps \u2014 install it from ollama.com and open it once \u2014 never a guessed Downloaded.\n\n" +
      "MLX is the other door on one Mac: Apple's own model framework, usually the fastest on Apple silicon and the same engine a Mac cluster uses. It is a Terminal install (pip install mlx-lm, then mlx_lm.server --model mlx-community/Qwen2.5-VL-3B-Instruct-4bit; the first start downloads the model). The pane detects it the same way and lists the model it is serving. Either door, Use this brain fills the fields and Save provider makes it GUS's brain through the ordinary provider plumbing, metered at $0. If the local server stops, jobs fail loudly with the endpoint named \u2014 there is no silent fallback to a cloud model. The full walk-through is in docs/local-models.md.",
  },
  {
    id: "mac-cluster",
    title: "Mac cluster — two or more Macs, one big brain",
    tip: "Pool two or more Mac minis over Thunderbolt 5 so their memory adds up and they run one model too big for any single Mac (Apple's MLX distributed, macOS 26.2+). GUS guides the setup step by step and connects to the finished endpoint; exo over the network is the no-Thunderbolt-5 alternative.",
    body:
      "A Mac cluster (v0.90.9, Settings \u2192 Provider & model \u2192 Mac cluster) is for the model that does not fit on one Mac: two or more Macs share their memory over a Thunderbolt cable and run it together. The pooling is Apple's \u2014 MLX distributed over RDMA on Thunderbolt 5 \u2014 not GUS's; GUS walks you through it and connects to the result as an ordinary local brain, $0, no key.\n\n" +
      "What you need: every Mac on macOS 26.2 or newer, every Mac with Thunderbolt 5, and cables connecting every Mac to every other Mac (two Macs, one cable). On each Mac once: restart into Recovery, open Terminal there, run rdma_ctl enable, restart normally. On each Mac: pip install mlx-lm, then mlx.distributed_config once to write the hostfile naming every Mac. Start the brain from the head Mac with MLX_METAL_FAST_SYNCH=1 mlx.launch mlx_lm.server --model <the big model>. Then type the head Mac's address in the pane (like http://192.168.1.20:8080/v1), Test connection, pick the model it lists, Use this brain, Save. No Thunderbolt 5? exo pools Macs over your ordinary network instead \u2014 slower, more hardware \u2014 run exo on each Mac and point the same address field at http://<head-mac>:52415/v1. If the cluster does not answer, the pane says so plainly and names what to check; it never invents a model list.",
  },
  {
    id: "settings-search",
    title: "Finding a setting — search",
    tip: "The search box at the top of Settings (Mac app) filters the section list as you type, by section name and by the words people actually use — \u201ctwilio\u201d, \u201capi key\u201d, \u201cbudget\u201d, \u201cavatar\u201d. Pick a result and that section opens.",
    body:
      "Settings grew a search box (v0.90.6) because a setting you cannot find might as well not exist — the Twilio phone line was the case that proved it: fully built, configured by a file, invisible in the app. The box sits at the top of the Settings section list in the Mac app and is focused when Settings opens, so you can just start typing. It matches each section's name plus a set of plain-words keywords for what lives inside it (the Phone line answers to twilio, phone, call, number, and receptionist; Spend caps to budget and money; Provider & model to api key, local, ollama, mlx, cluster, and mac mini). Every word you type must match, Enter opens the first result, and the \u00d7 clears the search back to the full list. If nothing matches, the list says so in words rather than going blank.\n\n" +
      "Since v0.91.0 the section list is also grouped under plain shelves \u2014 Protection, Brain & Models, Communications (the phone line, Telegram, and Delegates together), Voice, Devices & Data, General \u2014 so things are findable without searching, and a search result shows its shelf. Search only navigates: it changes no setting, and clearing it always brings the whole list back. The iPhone's Settings is one scrolling form rather than a section list, so it has no search box in this build — the sections there are few enough to scroll, and the phone line itself is configured on the Mac core that answers it.",
  },
  {
    id: "watch-face",
    title: "Watch face",
    tip: "Four centered GUS wallpapers for Apple's Photos face, plus Talk to Gus and GUS status complications for the top and bottom slots.",
    body:
      "Apple doesn't allow true third-party watch faces — every face app in the store ships wallpaper images for Apple's own Photos face, and the GUS pack does the same, properly: four images (Gus on deep navy with a gold ring, the Shield & spear emblem, the gold Didone G, and a Dog Companion paw) with the subject dead-center, raised a touch so the time Apple overlays lands below it instead of across it.\n\n" +
      "On the iPhone: Settings → Watch face, tap a face, Save to Photos (add-only — GUS puts the image in and never reads your library), then open the Watch app → Face Gallery → Photos and pick the image. For the top and bottom complication slots, choose GUS: Talk to Gus opens GUS on your wrist, and GUS status shows his last reported status with its age (it updates whenever the phone sends the Watch a fresh snapshot). On the Mac: Settings → Watch face exports the image, ready to AirDrop or sync to the iPhone. Tapping the time opening Calendar is Apple's Photos-face behavior, not something any face app controls.",
  },
  {
    id: "watch-communicator",
    title: "Watch communicator",
    tip: "Talk to any persona from your wrist — Call, Chat, and Mute under a full-screen avatar, plus a display board.",
    body:
      "Open GUS on the Watch and the persona fills the screen, with three round buttons at the bottom: Call records on the wrist — speak naturally and a short pause sends the recording to your iPhone, which turns it into words (there is no speech recognition on watchOS, and no live transcript on the wrist — a level meter shows it hears you), no Done tap — until you tap End, Chat shows your recent wrist exchanges, and the mic button is push-to-talk: tap it to dictate or type; during a call it becomes Mute — tap and the wrist stops listening outright (slash, red, a Muted pill — nothing is captured), tap again to resume. While a voice call runs on your iPhone, opening GUS on the Watch shows live captions automatically. The three buttons sit dead-center under the avatar. Swipe left or right on the avatar to switch personas — the whole shelf rides the wrist, not just one assistant. The Talk to Gus complication lands here ready to talk.\n\n" +
      "Your words ride to your iPhone, pass the Shield gate with a receipt, and answer through that persona's brain — on-device or your core, whichever your mode picker says. The reply is Shield-scanned on the way out, shown on the wrist, and spoken sentence by sentence in the persona's own Kokoro voice, synthesized on this iPhone and streamed to the wrist; if Kokoro is unavailable the Watch system voice speaks instead and the wrist labels it. Tap the avatar to interrupt. An imported avatar's portrait syncs to the wrist for Gus (your own file, personal-use license — replace with a licensed avatar before App Store distribution), with an amplitude jaw pulse while speaking; true lip-sync needs a rigged model on the wrist, later work. Nothing goes to a cloud: if the iPhone can't be reached, the wrist says so in plain words. Wrist exchanges join the one conversation history like typed messages, except in incognito, where nothing is recorded.\n\n" +
      "Swipe up past Chat for the display board — the wrist as a sign: a name tag, a message, live captions of the last reply in big type, or your own photo or logo full-screen (pick it on the iPhone in Settings → Watch face; it syncs to the wrist). Double-tap the avatar or the board to start a call, or long-press if you turn that on in the Watch Settings page — each is its own toggle there, along with a short chirp when a call starts and the board's keep-showing. Holding the Digital Crown stays Siri's; Apple reserves it. Set the name and message on the iPhone (Settings → Watch face; they reach the wrist within a minute) or dictate them on the Watch. Tap the big text for full screen, tap again for the controls. Keep showing holds the board front and full-contrast as a worn sign — honest limit: watchOS still dims the screen on its own schedule and no app can force it bright; it uses more battery, so it is off until you turn it on. During a call the Digital Crown turns the reply volume instead of paging — pages are locked until you tap End, and a volume pill shows the level. Watch Settings can also start a call the moment GUS opens, for the Siri \u201copen GUS\u201d route on a chest-worn watch. The board's Song mode shows the Apple Music track from your iPhone as text, no artwork, when you turn it on in iPhone Settings → Watch face — iOS does not share other apps' music. Status and approvals live on the last page, as before.",
  },
  {
    id: "composer",
    title: "Typing box — expand, send",
    tip: "Mac: the typing box grows to eight lines, the expand button opens a tall editor, Return makes a new line and Command-Return sends. iPhone: Send sits on the keyboard bar, so you never have to tap Done first.",
    body:
      "On the Mac the composer auto-grows from one line to eight as you type or paste, then scrolls inside the box. The expand button beside the mic opens a tall editor for long messages and remembers your choice across launches; Return makes a new line, Command-Return sends, Esc steps out of the box.\n\n" +
      "On the iPhone, Send rides the keyboard bar itself — tap it with the keyboard up, no Done first. Done is still there when you just want the keyboard away, and dragging the history down dismisses it too. Sending is unchanged underneath: the same Shield scan, caps, approvals, and receipts as any channel message.",
  },
  {
    id: "app-permissions",
    title: "App permissions (Mail, Messages, Notes)",
    tip: "On the Mac core: Settings → Connectors → App permissions. Each app is Off, Read only, or Read and interact — default Off.",
    body:
      "Off blocks GUS from touching that app outright — the policy gate denies those actions. Read only lets GUS look but never send or change anything. Read and interact allows sends and edits, still parked for your approval. Share new messages (off by default, needs Messages allowed) shares each new message with GUS instead of only when you ask. Messages is connected on the Mac core: GUS can read recent messages with a person (Full Disk Access may be asked) and, at Read and interact, send via Messages.app — every send parks for your approval of the exact recipient and text, is Shield-scanned, and leaves a receipt in this pane. Most AI agents can't show you this receipt. GUS can. Apple Mail and Notes readers land separately, and the pane says so plainly. Gmail is a separate connector with its own permissions. On iPhone there is nothing to allow: iOS does not let GUS read Mail, Messages, or Notes.",
  },
  {
    id: "utilities",
    title: "Utilities — keep-awake & type into console",
    tip: "Mac Settings → Utilities: keep this Mac awake (no sleep/lock, optional mouse jiggle) and type text where paste fails. Both receipted.",
    body:
      "Keep-awake holds a real macOS power assertion so this Mac does not display-sleep or lock while it runs, with an optional 1px mouse jiggle every 30 seconds for apps that watch input. Pick a duration — it auto-stops, the status line says how long is left, and start/stop leave receipts. It is the honest version of a mouse jiggler: named, timed, and logged, never hidden.\n\n" +
      "Type into console is paste where paste fails (VMware/KVM consoles): give GUS text or your clipboard, tap Type, and you get a 3-second countdown to click into the console before GUS types it as real keystrokes. It needs Accessibility permission for GUS. The text is secret-guarded — vault secrets are refused outright, credential-looking text needs an extra confirm, and the receipt stores only a hash, the length, and the front app, never the body. In chat the same tools are keep_awake and type_text, parked for your approval. On iPhone there is nothing to run: these live on the Mac core.",
  },
  {
    id: "train-your-gus",
    title: "Train Your GUS — your examples, your model",
    tip: "Mac Settings → Train Your GUS: add question-and-answer examples with two switches (Approved, Consent), then Export training data writes the file to Downloads. No Terminal.",
    body:
      "Most AI companies rent their intelligence from frontier labs. GUS is built the other way: open models you run, control, and train yourself. In Settings → Train Your GUS (on the Mac core) you add examples — one question and the answer you want GUS to learn — and flip Approved and Consent on the ones that are good to learn from. Only examples with both switches on ever export, and secret-shaped text (keys, passwords) is refused outright.\n\n" +
      "Export training data writes dataset.jsonl plus a manifest with the count and dataset hash into a GUS-Training-Export folder in your Downloads. Train that file anywhere — Unsloth on a GPU machine, or wherever you train — then load the trained model back into GUS like any other model. The data is yours and outlives any one model: re-export the same examples for a newer base model later and compare the results in the Trained models list. A few hundred clean examples beat thousands of noisy ones. GUS does not train inside the app yet; the export and the model loading are the built-in parts, and they are the parts that prove you own your intelligence.",
  },
  {
    id: "self-test-demos",
    title: "Self-Test & Demos",
    tip: "One tap checks the basics on the device — brains, personas, Vision, voice, Shield, avatar, watch, storage — demo scenarios stage short scenes for screen recording, and Presenter mode delivers scripted sales presentations step by step.",
    body:
      "Settings → Self-Test & Demos, on iPhone and Mac. Run full QA checks that every persona (the Devil included) resolves to a working brain, that a missing brain stands in with a plain-words receipt, that Vision has a seeing brain, that voice and speech recognition are ready, that Shield gives the right verdicts on a normal question and a labeled sample injection, and that the avatar, watch, and storage are sane. QA changes nothing, places no call, and needs no network; a failing check is a fail line, never a crash.\n\n" +
      "Debug mode is off by default. Turn it on and rerun to capture timings, brain ids, and error detail, plus a plain-text report you can copy or share — it names the version first, so a pasted report always says which build it ran on. The demo scenarios (Meet GUS, Persona switch, Ask with Vision, Shield receipt, Watch communicator) stage the real app surfaces with an on-screen caption, ready for a short screen recording; sample content is labeled sample, and scenes that belong to the iPhone say so on the Mac instead of faking a pass.\n\n" +
      "Presenter mode (Full run, Control tower pitch, Support inbox pilot, Watch + phone, Shield receipt walkthrough) is a teleprompter for sales clips: each step shows a caption for the recording, speaks the line in the real voice on the iPhone (captions carry it when voice is not ready, and on the Mac), and stages a real surface — the persona face, Orchestration, a labeled Shield sample scan, the watch, or a Vision show-and-tell step that prompts you to point the phone at your watch or computer while Watching describes it. Back, pause/resume, restart, and next stay in a fixed bar, never buried under captions. Record makes GUS record itself (Apple asks you to confirm; this app only) — the Full run auto-plays QA, persona, Shield, the morning-brief automation, and the receipt in about 45 seconds, then Share saves the clip to Photos or posts it to TikTok." +
      "\n\nAutomation — morning brief (iPhone): one tap reads today's calendar events and due reminders on the phone (permission asked in context, read-only), speaks and shows your brief, and proposes one follow-up reminder that is created only if you tap Create. No messages or mail are sent, nothing runs in the background, and every run leaves a receipt: what was read, what was created, and honestly that no model was needed. Denied permission gets a plain note and a Settings link, never a fake brief.",
  },
  {
    id: "gmail-accounts",
    title: "Gmail accounts — setup, permissions, disconnect",
    tip: "Mac Settings → Connectors → Productivity → Gmail: add one or more accounts, pick the default send-from, set Once/Always/Never per permission, disconnect one or all.",
    body:
      "Gmail lives under Productivity in Connectors. Set up (or Manage) scrolls you down to the Gmail section below the catalog and highlights it. Add an account pops your browser open to Google's account chooser — pick the account, approve, done, nothing to fill in. GUS never sees your Google password; the credential Google hands back goes straight into the vault on this Mac, is verified immediately, and is never shown back. The only one-time step: GUS needs its own Google OAuth client (Google Cloud project, Gmail API enabled, consent screen External and published In production — Testing expires credentials after 7 days, Desktop-app OAuth client). Paste that client's ID and secret once under Advanced; after that every account is just the chooser. A manual refresh-token paste stays under Advanced as a fallback. No credential on file means not connected and zero Gmail requests.\n\n" +
      "You can connect several accounts (say StarTek and Florida Housewares), pick the default send-from, and set permissions per account: Read (drafts, labels, filters, access, search), Write/delete (draft, send, unsubscribe, manage labels, mark read, import, move to/from trash), and a background-sync switch — each Once (ask every time), Always (proceed, still Shield-scanned and receipted), or Never (refuse). Hard lines no toggle switches off: deletes always prompt, bulk actions always prompt and name the exact messages, a first-time recipient always prompts, and every send is Shield-scanned with a receipt naming the account. Disconnect removes one account's vault credential; Disconnect all names every account first. Both are receipted. Email tasks run through the Gmail connector tools — find a draft, send a draft, search, reply — never through the screen, so Accessibility permission is not needed for mail. Opening Gmail setup also checks the Mac grants GUS needs for driving other apps (Accessibility, Screen Recording) and pops the system prompt if one is missing, so a later task never dies on it.",
  },
  {
    id: "microsoft-connector",
    title: "Microsoft — OneDrive, SharePoint, Outlook",
    tip: "Mac Settings → Connectors → Productivity → Microsoft: paste the Entra client ID once, Connect in the browser, and GUS works alongside Copilot — receipted, never replacing it.",
    body:
      "Microsoft lives under Productivity in Connectors. GUS collaborates with the stack you already have: it lists and reads OneDrive and SharePoint files (txt/md/csv/json text shown Shield-scanned; xlsx/docx/pdf return metadata plus a note in this build), uploads text to an exact OneDrive path with your approval, and searches/sends Outlook mail with the sent-by-GUS signature on directed sends. Bulk mail over 20 recipients is refused outright. Every call leaves a receipt naming the action and target; the refresh token lives in the vault only and is never shown back.\n\n" +
      "One-time setup (about ten minutes): portal.azure.com → Microsoft Entra ID → App registrations → New registration named GUS, supported account types = any organizational directory and personal Microsoft accounts, redirect URI platform Mobile and desktop applications with URI http://localhost:53682/callback exactly. Copy the Application (client) ID from Overview and paste it in the Microsoft section — there is no client secret. Add Microsoft Graph delegated permissions User.Read, Files.ReadWrite.All, Sites.ReadWrite.All, Mail.ReadWrite, Mail.Send, and set Authentication → Allow public client flows to Yes. Then Connect pops your browser to Microsoft's account chooser; pick your Hotmail or work account and approve. Until the client ID is pasted, GUS makes zero Microsoft requests and says not configured yet. Disconnect removes the vault credential and is receipted; the client ID stays for a one-tap reconnect.",
  },
  {
    id: "endeavor-board",
    title: "Board — Endeavor board & intake",
    tip: "On the Mac the Endeavor board main pane IS the full Portal board embedded (filters, views, columns, buttons, bottom tabs); the glance is the side-panel summary beside Chat, and a highlights strip across the top (P1, waiting, overdue, done, revenue) pulls down into the full board. On iPhone it is a mobile view: vertical highlight cards tap to filter, a row tap opens details (Claim/Release only there, confirmed by name), and Open full board in Safari carries full functionality; the in-app page defaults to the mobile layout with a remembered Desktop site toggle. Board display is Excel-like in Settings: Wrap notes on/off, Row height Compact (2 lines, more/less per cell) / Normal / Expanded, an always-visible horizontal scrollbar with scroll buttons, and a sticky first column — long notes no longer stretch a row. Columns keep readable minimum widths (Compact / Readable / Wide presets in Settings) and the board scrolls sideways instead of squishing words into vertical letters; drag a column header edge to resize it like Excel, double-click the edge to auto-fit, and Reset column widths (Settings or the board's reset button) clears dragged widths, which are otherwise remembered. Show/hide always lives in Settings so off never strands you. During a voice call the board stays visible: Mac Board + call pops the call into a movable mini panel over the board (dock/hide to any side, mute/end/expand on it), iPhone See board minimizes the call to a mini bar over the board tab; a labeled board snapshot (blockers + top rows, Refresh any time) rides the call context so you can talk about the board. Share screen lets GUS see the board and other apps — Mac snapshot every few seconds with a red indicator and Stop, iPhone system broadcast in Core mode (screenshot + Analyze Photo on-device). Phone controls (iPhone Settings → Protection, or the call controls) opens apps and runs your Shortcuts with approval + receipts; tapping inside other apps needs a sideload/entitlement route and is not in this build.",
    body:
      "Connect with your personal Portal token (Mac Board section, iPhone Board tab). It lives in that device's Keychain or vault — never in the app, never shown back. The token powers the native glance and highlights; the embedded web board carries its own sign-in session, and the server scopes every row to your credential. Google sign-in replaces the pasted token once the server wires it.\n\n" +
      "On the Mac, the board main pane defaults to the full Portal board embedded full-size — its filters, views, columns, buttons and bottom tabs, not a summary list — with Intake beside it and reload/open-in-browser in the header. The glance (Blockers & decisions, Waiting on you, Claim/Release with the server's Shield/audit receipt) is the side-panel mode: pop it beside Chat while you talk, expand back to the full board any time. A highlights strip across the top of the window, below the chat header, carries the P1 / waiting / overdue / done / revenue cards; pull it down to expand into the full board, minimize it to one line, hide it, or pin it always-at-top (or Chat only) — state is remembered, and Settings → General always brings it back. Rail buttons can each be switched off in Settings → General for a focused or enterprise layout; the bottom Menu (Settings, the way back) never hides. On the iPhone the board is a mobile view, not a shrunken desktop: vertical highlight cards (P1, waiting, overdue, done, revenue) tap to filter the list, tapping a row opens its full details, and Claim/Release live only inside that detail behind a confirmation naming the row. Open full board in Safari is the prominent full-functionality path; Full board / Intake still push inside the Board tab and stay until you tap Back (no popup that vanishes), serving the mobile layout by default with a remembered Desktop site toggle in the page menu.\n\n" +
      "On the Watch, board basics ride the status page (swipe past the avatar, chat, and display board): blocker and waiting counts with the top titles and due dates, read-only. The iPhone fetches with its token and sends the wrist titles only — no token and no web portal on the Watch, and the avatar-first screen is untouched. Turning Board & intake off in Settings removes the tab/section everywhere and stops the Watch glance.",
  },
  {
    id: "self-upgrade",
    title: "Self-upgrade (source checkout)",
    tip: "Mac Settings → General: check the remote release tag; mode off/ask/auto (auto only checks and prepares — installing is always your click); one click pulls fast-forward only, runs tests, builds with the existing scripts, backs up the running app, swaps and relaunches, with an outcome log. It never pushes or publishes.",
    body:
      "Self-upgrade is for a Mac that carries the GUS source checkout. Check compares the latest GitHub release tag with the running version. Mode off means no automatic checks; ask checks on launch and in Settings and only reports; auto checks and prepares — fetches tags and verifies the checkout is clean — and then stops. Auto never pulls, builds or installs unattended: signing prompts, a dirty tree or a red test gate need a human, so installing is always the Pull, build & reload click.\n\n" +
      "That click refuses a dirty checkout (nothing is stashed or discarded), pulls fast-forward only (never a merge or rebase), runs npm test, builds with hosts/mac-app/build-dmg.sh (and hosts/ios-app/build-ipa.sh if you opted in), verifies the DMG checksum, backs up the running app to ~/.gus/state/self-upgrade, swaps, and relaunches. A failure before the swap leaves the previous app running untouched; a failure during the swap restores the backup. The source checkout can be rolled back to the pre-upgrade commit from Settings (that click discards uncommitted changes in the checkout, and says so). Every check, prepare, attempt and rollback appends to the outcome log (outcomes.jsonl, newest 200) with a per-run log file — the record of how GUS upgraded itself. This path never pushes, tags or publishes a release; publishing stays behind the operator. The ordinary GitHub-Releases DMG updater is unchanged for machines without the source.",
  },
];

export const HELP_BY_ID: ReadonlyMap<string, HelpEntry> = new Map(
  HELP_ENTRIES.map((e) => [e.id, e]),
);

/** HTML-escape for both text nodes and double-quoted attribute
 *  values (the page embeds tips in data attributes). */
export function escapeHtml(s: string): string {
  return s
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

/**
 * The "?" marker page.ts places beside a setting. Carries the tip in
 * a data attribute so the page's pop-up works with no extra fetch;
 * the link inside the pop-up points at /help#<id>.
 */
export function helpMark(id: string): string {
  const entry = HELP_BY_ID.get(id);
  if (!entry) return "";
  return (
    `<button type="button" class="helpbtn" data-help="${entry.id}" ` +
    `data-tip="${escapeHtml(entry.tip)}" aria-label="Help: ${escapeHtml(entry.title)}">?</button>`
  );
}

/** The /help page — every registry entry, anchors matching the ids.
 *  Same self-contained idiom as the panel page: inline CSS, no
 *  external assets. */
export const HELP_HTML = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>GUS — help &amp; docs</title>
<style>
  :root { color-scheme: light dark; }
  body { font-family: system-ui, sans-serif; margin: 0 auto; max-width: 880px; padding: 16px; line-height: 1.45; }
  h1 { font-size: 1.4rem; margin: 0 0 2px; }
  h2 { font-size: 1.1rem; margin: 28px 0 8px; border-bottom: 1px solid #8884; padding-bottom: 4px; }
  .sub { opacity: .75; font-size: .9rem; }
  a { color: inherit; }
  section { scroll-margin-top: 12px; }
</style>
</head>
<body>
<h1>GUS help &amp; docs</h1>
<div class="sub">What every setting on the <a href="/">control panel</a> does, in plain language. The same text as the ? pop-ups — one source, so they can't drift apart.</div>
${HELP_ENTRIES.map(
  (e) =>
    `<section id="${e.id}"><h2>${escapeHtml(e.title)}</h2>` +
    e.body
      .split("\n\n")
      .map((p) => `<p>${escapeHtml(p)}</p>`)
      .join("") +
    `</section>`,
).join("\n")}
</body>
</html>
`;
