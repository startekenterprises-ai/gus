# GUS for Windows (alpha, unsigned)

Windows counterpart of the Mac app, growing from the PC companion:
web GUS prompts download/install of this so GUS can fully control
the PC — through PC Shield (Locked / Standard / Permissive / Admin,
approval tiers, kill switch, hash-chained receipts). Dial down any time.

**Unsigned alpha, honestly:** no code-signing certificate yet, so
SmartScreen warns "unknown publisher". Signing is a later gate
(cert = spend, needs approval). Do not claim signed.

## Install
1. Install Node.js 22+ (nodejs.org) and Git.
2. Clone the gus repo, then run:
   `powershell -ExecutionPolicy Bypass -File hosts\windows-app\install-gus-pc.ps1`
3. `%LOCALAPPDATA%\GUS\GUS.cmd status` — Shield starts **Standard**.
4. Link cloud (Google device-code) and `GUS.cmd serve` so web GUS
   tasks (`pc:shell`, `pc:screenshot`, `pc:click`, `pc:type`) run here.

Build the package: `hosts\windows-app\build-installer.ps1`
(zip always; Inno Setup `.exe` if ISCC is installed).
