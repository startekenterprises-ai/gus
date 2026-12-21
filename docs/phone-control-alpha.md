# Phone control alpha — design (v0.98.0, not built)

Glenn's direction 2026-12-21: agents should be able to *do*
things on the phone, better than Skydive-style clones, and more
secure because Agent-Shield can lock down everything the agent
can do. Think the best way first; do not build touch injection
until the route is chosen. This doc is that thinking, recorded.

## The mechanism the clones use

Skydive-for-iOS / mobile-dive / Poki (Dec 2026, Apache/MIT/AGPL
respectively — patterns only, no AGPL code): Developer Mode
pairing in Settings → Privacy & Security, screen capture
(ScreenCaptureKit / broadcast), and a temporary local VPN or
loopback tunnel so the app can reach the phone's own paired
developer services (the Xcode/UI-automation channel) and inject
taps, swipes, typing, and Home presses system-wide. A vision
model reads screenshots and picks the next action.

Honest limits: alpha/sideload territory. Developer Mode pairing,
iOS 27, experimental entitlements (Network Extensions), and App
Review will not pass system-wide touch injection. Apple can
close the channel in any release. The clones also ship screen
frames to a cloud model and (mobile-dive, explicitly) do not
filter actions.

## Routes

### A. Mac-hosted control (recommended first spike)
GUS on the Mac/appliance drives the iPhone over developer
services: screenshot → local/your-keys vision brain → tap/swipe/
type → read back, receipt per action. No Network Extension, no
loopback VPN, no sideload flavor; fits the Mac-brain/appliance
architecture already shipping. Cost: phone and Mac must be
reachable (same network / paired), and there's a double route
(talk to phone → Mac brain → back to phone) with real latency.
Good for demos and appliance customers; not the walk-around
experience.

### B. Standalone on-phone alpha (opt-in, separate)
The clone pattern, GUS-shaped: a separately downloaded,
off-by-default alpha component (like open models — users opt in
and install it themselves), Developer Mode pairing, on-device
or your-keys brain so frames stay in the building. The App
Store core is unchanged and never links the injection code.
Gated on: Network Extensions on the Apple team, Xcode 27
availability on the build Mac, and accepting alpha fragility.

### C. App Store-safe skills (ship regardless)
App Intents / Shortcuts actions, per-app permissions
(Mail/Messages/Notes already shipped), Morning brief-style
automations. Can't tap anywhere, but passes review and covers
the jobs customers actually ask for. This is the sellable layer;
A/B are the wow layer.

## Safety design (the differentiator, all routes)

- Brain local or customer's keys — screen frames never go to a
  vendor the customer didn't choose.
- Shield scans screen text (on-screen prompt injection is the
  attack: a web page telling the agent to tap "send") and every
  proposed action, both directions.
- Approval policy (v0.98.0): Open preset = act without fatigue,
  everything receipted; Balanced = learned always/never per
  action class; Locked = ask everything. Confirm-before
  send/pay/delete/password in Balanced/Locked; floors
  (vault reads, deletes, sends) never learn "always".
- Receipt per tap: screenshot hash, action, verdict, model,
  cost. Kill switch halts mid-task. Pairing file is a credential.
- First field test stays benign: type a line in Notes, Home,
  read a Settings value back. No unattended runs.

## Decision needed from Glenn

Route A spike after the next field test, Route B straight to
standalone alpha, or park behind pilot revenue. Nothing here is
built in v0.98.0 beyond the approval-policy layer all routes
share.
