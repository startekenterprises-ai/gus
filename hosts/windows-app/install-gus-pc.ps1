# GUS for Windows (alpha, UNSIGNED) — installs the PC companion so
# web GUS (gus.startekenterprises.com) can control this PC through
# PC Shield (Locked/Standard/Permissive/Admin, kill switch, receipts).
# Unsigned alpha: Windows SmartScreen will warn "unknown publisher".
# Only run this if you got it from GUS/StarTek and you choose to.
# Signing is a later gate; nothing here pretends otherwise.
$ErrorActionPreference = "Stop"
$dest = Join-Path $env:LOCALAPPDATA "GUS"
New-Item -ItemType Directory -Force $dest | Out-Null
$src = Split-Path -Parent $MyInvocation.MyCommand.Path
# Expect a gus repo checkout next to / above this script, or set GUS_REPO.
$repo = if ($env:GUS_REPO) { $env:GUS_REPO } else { (Resolve-Path (Join-Path $src "..\..")).Path }
if (-not (Test-Path (Join-Path $repo "hosts\pc-companion\gus-pc.mjs"))) {
  throw "GUS repo not found at $repo - clone https://github.com/startekenterprises-ai/gus.git and set GUS_REPO."
}
if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
  throw "Node.js 22+ required: install from https://nodejs.org then re-run."
}
Push-Location $repo; npm install; npm run build; Pop-Location
@"
@echo off
node "$repo\hosts\pc-companion\gus-pc.mjs" %*
"@ | Set-Content (Join-Path $dest "GUS.cmd")
$shell = New-Object -ComObject WScript.Shell
$lnk = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath("Programs")) "GUS.lnk"))
$lnk.TargetPath = Join-Path $dest "GUS.cmd"; $lnk.Arguments = "status"; $lnk.Save()
Write-Host "GUS installed (unsigned alpha). Try: $dest\GUS.cmd status"
Write-Host "Shield starts Standard. Raise Admin only on this PC: GUS.cmd set-mode admin persistent"
