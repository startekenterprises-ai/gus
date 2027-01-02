# Build Windows alpha package: zip always; Inno Setup .exe if ISCC present.
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$zip = Join-Path $here "GUS-Windows-alpha-unsigned.zip"
Compress-Archive -Force -Path (Join-Path $here "install-gus-pc.ps1"),(Join-Path $here "README.md"),(Join-Path $here "gus-pc.iss") -DestinationPath $zip
Write-Host "Wrote $zip (unsigned alpha)"
$iscc = Get-Command ISCC.exe -ErrorAction SilentlyContinue
if ($iscc) { & $iscc.Source (Join-Path $here "gus-pc.iss") } else { Write-Host "Inno Setup not found - zip only. Install Inno Setup to build the .exe." }
