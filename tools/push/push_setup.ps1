# Deploys the kl-push Worker from the repo and sets its ADMIN_TOKEN secret (for the PC test push).
# Run in YOUR OWN PowerShell window (wrangler works there):
#   powershell -ExecutionPolicy Bypass -File C:\kampuslink\tools\push\push_setup.ps1
# The ADMIN_TOKEN is a long password YOU choose (24+ characters, write it in your password manager).
# It is typed here, never shown, never saved in a file. Existing secrets (SB_SECRET, FCM_SA) are not touched.
$ErrorActionPreference = 'Continue'
$dir = Join-Path $PSScriptRoot '..\..\backend\workers\kl-push'
$log = Join-Path $PSScriptRoot 'push_setup.log'
Push-Location $dir
function Invoke-Retry([string]$what, [scriptblock]$block) {
  for ($i = 1; $i -le 4; $i++) {
    $out = & $block | ForEach-Object { "$_" }
    $out | Tee-Object -FilePath $log -Append | Out-Host
    if ($LASTEXITCODE -eq 0) { return $true }
    Write-Host "$what failed (try $i of 4, the network on this PC is flaky). Trying again in 5 s..."
    Start-Sleep -Seconds 5
  }
  return $false
}
try {
  Remove-Item $log -ErrorAction SilentlyContinue
  $set = Read-Host 'Set the ADMIN_TOKEN now? (y = first time / n = keep the one already set)'
  if ($set -eq 'y') {
    $a = Read-Host 'Type your ADMIN_TOKEN (24+ characters)' -AsSecureString
    $b = Read-Host 'Type it again' -AsSecureString
    $pa = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($a))
    $pb = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($b))
    if ($pa -ne $pb) { throw 'The two did not match. Nothing changed.' }
    if ($pa.Length -lt 24) { throw 'Too short (needs 24+ characters). Nothing changed.' }
    "===== deploy" | Tee-Object -FilePath $log -Append
    if (-not (Invoke-Retry 'deploy' { cmd /c 'wrangler deploy 2>&1' })) { throw 'deploy failed 4 times' }
    "===== secret ADMIN_TOKEN" | Tee-Object -FilePath $log -Append
    if (-not (Invoke-Retry 'secret' { $pa | cmd /c 'wrangler secret put ADMIN_TOKEN 2>&1' })) { throw 'secret failed 4 times' }
    $pa = $null; $pb = $null
  } else {
    "===== deploy" | Tee-Object -FilePath $log -Append
    if (-not (Invoke-Retry 'deploy' { cmd /c 'wrangler deploy 2>&1' })) { throw 'deploy failed 4 times' }
  }
  Write-Host ''
  Write-Host 'Done. Tell Claude: setup done.'
} finally {
  Pop-Location
}
