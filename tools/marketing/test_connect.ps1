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

# the one step with the token of the system user
$script:answers = @{}; $script:order = @(); $script:me = $null; $script:debug = $true
function Read-Host([string]$ask) { if ($ask -like 'Captions*') { 'fr' } else { 'yes' } }
function Set-Secret([string]$name, [string]$value) { $script:saved[$name] = $value; $script:order += $name }
function Set-Choice([string]$name, [string]$value) { $script:saved[$name] = $value; $script:order += $name }
function Invoke-RestMethod($Uri, $Body) {
  if ($Uri -like '*/200/content_publishing_limit') { if ($script:igkeys -contains $Body.access_token) { return [pscustomobject]@{ data = @() } }; throw "no $($Body.access_token)" }
  if ($Body.access_token -ne 'SYSTOKEN') { throw "token $($Body.access_token)" }
  switch -Wildcard ($Uri) {
    '*/debug_token' { if (-not $script:debug) { throw 'x SYSTOKEN' }; return [pscustomobject]@{ data = [pscustomobject]@{ scopes = $script:scopes; expires_at = 0 } } }
    '*/me/accounts' { return [pscustomobject]@{ data = $script:me } }
    default { throw "unexpected $Uri" }
  }
}
$script:igkeys = 'PAGEKEY100', 'SYSTOKEN'
function New-Page($id, $name, $ig, $tasks = @('CREATE_CONTENT', 'MANAGE')) {
  [pscustomobject]@{ id = $id; name = $name; tasks = $tasks; access_token = "PAGEKEY$id"; instagram_business_account = $(if ($ig) { [pscustomobject]@{ id = $ig; username = 'test.account' } }) }
}
function Test-Sys($me, $scopes = $all, $debug = $true, $token = 'SYSTOKEN') {
  $script:saved = @{}; $script:order = @(); $script:me = $me; $script:scopes = $scopes; $script:debug = $debug
  $script:typed = New-Object 'Collections.Generic.Queue[string]'; $script:typed.Enqueue($token)
  try { $script:out = (Connect-SystemUser 6>&1 | Out-String) } catch { $script:out = $_.Exception.Message }
  foreach ($s in 'SYSTOKEN', 'PAGEKEY', 'BADONE') { if ($script:out -clike "*$s*") { throw "a secret was shown: $s" } }
}
foreach ($d in @($true)) {
  Test-Sys @(New-Page '100' 'Fhemt' '200') $all $d
  Confirm-That ($saved.Count -eq 6 -and $saved.FB_PAGE_ID -eq '100' -and $saved.IG_USER_ID -eq '200' -and $saved.FB_PAGE_TOKEN -eq 'PAGEKEY100' -and $order[-1] -eq 'FB_PAGE_TOKEN' -and
    $saved.AUTO_POST_CAPTIONS -eq 'fr' -and $out -match 'CONNECTED' -and $out -match '@test.account') "system user: Page and Instagram found, the key last (Meta checks the token: $d)"
}
Test-Sys @((New-Page '1' 'Other' '9'), (New-Page '100' 'Fhemt' '200')); Confirm-That ($saved.FB_PAGE_ID -eq '100') 'two Pages: Fhemt is taken'
Test-Sys @((New-Page '1' 'A' '9'), (New-Page '2' 'B' '8')); Confirm-That ($saved.Count -eq 0) 'two unknown Pages: nothing saved'
Test-Sys @(); Confirm-That ($saved.Count -eq 0 -and $out -match 'shows 0 Pages') 'no Page: nothing saved'
Test-Sys @(New-Page '100' 'Fhemt' $null); Confirm-That ($saved.Count -eq 0 -and $out -match 'no Instagram account linked') 'no Instagram: nothing saved'
Test-Sys @(New-Page '100' 'Fhemt' '200' @('ANALYZE')); Confirm-That ($saved.Count -eq 0 -and $out -match 'may not post') 'no right on the Page: nothing saved'
Test-Sys @(New-Page '100' 'Fhemt' '200') @('pages_show_list'); Confirm-That ($saved.Count -eq 0 -and $out -match 'pages_read_engagement') 'a missing right: nothing saved'
Test-Sys @(New-Page '100' 'Fhemt' '200') $all $true 'BADONE'; Confirm-That ($saved.Count -eq 0 -and $out -match 'refused the token') 'a wrong token: nothing saved, nothing shown'
$igOnly = @($all | Where-Object { $_ -ne 'pages_manage_posts' })
foreach ($c in @(@($igOnly, $true), @($all, $false))) {
  Test-Sys @(New-Page '100' 'Fhemt' '200' @('ANALYZE')) $c[0] $c[1]
  Confirm-That ($saved.Count -eq 5 -and $saved.IG_USER_ID -eq '200' -and $saved.FB_PAGE_TOKEN -eq 'PAGEKEY100' -and $saved.AUTO_POST_FACEBOOK -eq 'false' -and -not $saved.FB_PAGE_ID -and
    -not $saved.AUTO_POST_AI_FACEBOOK -and $order[-1] -eq 'FB_PAGE_TOKEN' -and $out -match 'Instagram only') "Instagram alone, Facebook off (Meta checks the token: $($c[1]))"
}
$script:igkeys = @('SYSTOKEN'); Test-Sys @(New-Page '100' 'Fhemt' '200') $igOnly; Confirm-That ($saved.FB_PAGE_TOKEN -eq 'SYSTOKEN') 'the key of the Page is not enough: the token itself is stored'
$script:igkeys = @(); Test-Sys @(New-Page '100' 'Fhemt' '200') $igOnly; Confirm-That ($saved.Count -eq 0 -and $out -match 'does not let this token post') 'no right on Instagram: nothing saved'
