# GUS PC companion — Shield modes, real terminal, screen control

Browser alone can't control a PC. Web GUS prompts install of this
companion; it polls the cloud queue outbound (no inbound ports),
executes through the PC Shield gate, and posts results back.
Windows + Mac. No spend, no installer signing yet (alpha: run from
the repo; signed installer is a later gate).

## Shield modes (owner-chosen, dial down any time)

- **Locked** — no terminal/click/type; screenshot asks.
- **Standard** — read-only allowlist auto; everything else asks.
- **Permissive** — user-scope terminal + screenshot/click/type.
- **Admin** — almost domain-administrator: terminal + administrative
  tasks, elevation **15m / 60m / 8h / 24h / 7d / persistent** until
  revoked. Persistent needs the stronger local typed ceremony,
  shows a ⚠ indicator everywhere, reminds daily, and downgrades in
  one click (which also revokes approval tiers).

Approval tiers: ask each time · approve-always per action type ·
global approve-all (one local ceremony, persistent, audited
receipts, one-click revoke). Shield blocks malicious patterns at
every mode/tier. Destructive actions still ask unless approve-all
explicitly included them **and** the request is second-confirmed.
Kill switch stops everything instantly. Every decision/execution
lands in `~/.gus/pc/pc-shield-receipts.jsonl` (hash-chained).

## Install + test on OMEN (Windows, via the Muse app there)

```powershell
git clone https://github.com/startekenterprises-ai/gus.git
cd gus
npm install
npm run build
node hosts/pc-companion/gus-pc.mjs status
node hosts/pc-companion/gus-pc.mjs run "whoami; hostname"          # Standard allowlist
node hosts/pc-companion/gus-pc.mjs run "Get-ChildItem C:\Users"    # asks -> parked
node hosts/pc-companion/gus-pc.mjs set-mode permissive
node hosts/pc-companion/gus-pc.mjs run "Get-ChildItem C:\Users"    # really runs
node hosts/pc-companion/gus-pc.mjs screenshot
node hosts/pc-companion/gus-pc.mjs set-mode admin persistent       # typed ceremony on the PC
node hosts/pc-companion/gus-pc.mjs run "whoami /groups" --admin    # UAC elevation prompt
node hosts/pc-companion/gus-pc.mjs approve-all on                  # typed ceremony
node hosts/pc-companion/gus-pc.mjs kill on                         # everything stops
node hosts/pc-companion/gus-pc.mjs kill off
node hosts/pc-companion/gus-pc.mjs set-mode standard               # one-click downgrade
```

Mac: same commands (`node hosts/pc-companion/gus-pc.mjs …`);
screenshot uses `screencapture`, click/type need Accessibility
permission for the terminal app, admin uses the macOS
administrator-privileges prompt.

## Cloud queue

Link once with the Google device-code flow, then:

```powershell
$env:GUS_PC_DEVICE_ID = "<device id>"
$env:GUS_PC_DEVICE_CREDENTIAL = "<device credential>"   # never commit/print
node hosts/pc-companion/gus-pc.mjs serve
```

Cloud tasks carry a directive: `pc:shell <cmd>`, `pc:shell-admin
<cmd>`, `pc:screenshot`, `pc:click x y`, `pc:type <text>`. "Ask"
verdicts park with the exact command for owner approval — nothing
fakes success. Security can be dialed down/up per mode at any time;
the receipts prove what ran, under which mode, approved how.

## Download/install prompt (web GUS, v0.100.60)
`web-download-prompt.html` embeds in gus.startekenterprises.com when
no companion is linked: OS-detects Windows/Mac/Linux, honest
unsigned-alpha words. Panel: `GET /api/pc-companion/download-info`.
Windows installable: `hosts/windows-app/` (unsigned alpha, SmartScreen
warns; signing later gate). Linux: `hosts/linux-app/` (systemd user
service, pkexec admin, scrot/gnome-screenshot/grim, xdotool/ydotool).
