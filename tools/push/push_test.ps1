# Sends a TEST push to every push tester (SQL 66, kl_push_testers = the founder) through the live kl-push Worker.
# Run in your own PowerShell window:
#   powershell -ExecutionPolicy Bypass -File C:\kampuslink\tools\push\push_test.ps1 -Url https://kl-push.<name>.workers.dev
# Asks for your ADMIN_TOKEN (typed, never shown). Prints only counts and short error codes, never a token.
param([Parameter(Mandatory = $true)][string]$Url)
$sec = Read-Host 'Your ADMIN_TOKEN' -AsSecureString
$t = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
try {
  $r = Invoke-RestMethod -Method Post -Uri ($Url.TrimEnd('/') + '/admin-test') -Headers @{ 'x-admin-token' = $t } -TimeoutSec 30
} catch {
  $resp = $_.Exception.Response
  if ($resp) {
    $reader = New-Object IO.StreamReader($resp.GetResponseStream())
    $r = $reader.ReadToEnd() | ConvertFrom-Json
  } else { $r = @{ ok = $false; error = $_.Exception.Message } }
}
$t = $null
$line = $r | ConvertTo-Json -Compress
Write-Host $line
Add-Content -Path (Join-Path $PSScriptRoot 'push_test.log') -Value ("{0} {1}" -f (Get-Date -Format s), $line)
if ($r.ok) { Write-Host 'Sent. Look at your phone (lock it or go to the home screen).' }
