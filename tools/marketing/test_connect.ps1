# Runs connect_accounts.ps1's Facebook + Instagram part with made-up answers. No network, no account, nothing goes to GitHub.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'connect_accounts.ps1') -LoadOnly
$script:saved = @{}; $script:typed = $null; $script:scopes = $null; $script:ig = $null
function Read-Hidden([string]$ask) { $script:typed.Dequeue() }
function Read-Host([string]$ask) { '2' }
function Set-Secret([string]$name, [string]$value) { $script:saved[$name] = $value }
function Invoke-RestMethod($Uri, $Body) {
  switch -Wildcard ($Uri) {
    '*/oauth/access_token' { if ($Body.fb_exchange_token -ne 'SHORT') { throw "secret $($Body.client_secret)" }; return [pscustomobject]@{ access_token = 'LONG' } }
    '*/me/accounts' { return [pscustomobject]@{ data = @([pscustomobject]@{ id = '1'; name = 'Other'; access_token = 'P1' }, [pscustomobject]@{ id = '100'; name = 'Fhemt'; access_token = 'P2' }) } }
    '*/debug_token' { if ($Body.access_token -ne '77|APPSECRET') { throw 'x' }; return [pscustomobject]@{ data = [pscustomobject]@{ scopes = $script:scopes; expires_at = 0; data_access_expires_at = 1806000000 } } }
    '*/100' { return [pscustomobject]@{ instagram_business_account = $(if ($script:ig) { [pscustomobject]@{ id = $script:ig } }) } }
    default { throw "unexpected $Uri" }
  }
}
function Test-Run($scopes, $ig, $token = 'SHORT') {
  $script:saved = @{}; $script:scopes = $scopes; $script:ig = $ig
  $script:typed = New-Object 'Collections.Generic.Queue[string]'
  '77', 'APPSECRET', $token | ForEach-Object { $script:typed.Enqueue($_) }
  try { $script:out = (Connect-Meta 6>&1 | Out-String) } catch { $script:out = $_.Exception.Message }
  foreach ($s in 'APPSECRET', 'SHORT', 'LONG', 'P2') { if ($script:out -clike "*$s*") { throw "a secret was shown: $s" } }
}
function Confirm-That($ok, $what) { if (-not $ok) { throw "FAILED: $what" }; Write-Host "ok: $what" }
$all = 'pages_show_list', 'pages_read_engagement', 'pages_manage_posts', 'instagram_basic', 'instagram_content_publish'
Test-Run $all '200'
Confirm-That ($saved.Count -eq 5 -and $saved.FB_PAGE_TOKEN -eq 'P2' -and $saved.FB_PAGE_ID -eq '100' -and $saved.IG_USER_ID -eq '200' -and $saved.FB_APP_ID -eq '77') 'both connected, the chosen Page'
Confirm-That ($out -match 'data ends on') 'the end date is shown'
Test-Run $all $null
Confirm-That ($saved.Count -eq 4 -and $out -match 'Facebook alone') 'no Instagram account: Facebook alone'
Test-Run @('pages_show_list') '200'
Confirm-That ($saved.Count -eq 0 -and $out -match 'pages_read_engagement') 'a missing permission saves nothing'
Test-Run $all '200' 'OLD'
Confirm-That ($saved.Count -eq 0 -and $out -match 'Nothing changed') 'a dead token saves nothing and shows no secret'
