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

# Instagram with its own login: made-up answers, the clipboard is not touched
$good = 'https://localhost/?code=AQB%2Dcode&state=STATE1#_'
Confirm-That ((Find-IgCode $good 'STATE1') -ceq 'AQB-code') 'the code is read, without the #_ of Instagram'
Confirm-That (-not (Find-IgCode $good 'STATE2') -and -not (Find-IgCode $good 'state1') -and -not (Find-IgCode 'https://evil.example/?code=x&state=STATE1' 'STATE1') -and -not (Find-IgCode 'my text' 'STATE1')) 'any other text or address is left alone'
$no = ''; try { $null = Find-IgCode 'https://localhost/?error=access_denied&state=STATE1' 'STATE1' } catch { $no = $_.Exception.Message }
Confirm-That ($no -match 'did not allow') 'a refusal is said'
$script:order = @(); $script:answer = 'yes'; $script:perm = 'instagram_business_basic,instagram_business_content_publish'; $script:flat = $false; $script:opened = ''
function Read-Host([string]$ask) { $script:asked = $ask; $script:answer }
function Set-Secret([string]$name, [string]$value) { $script:saved[$name] = $value; $script:order += $name }
function Set-Choice([string]$name, [string]$value) { $script:saved[$name] = $value; $script:order += $name }
function New-Random { 'STATE1' }
function Start-Process([string]$u) { $script:opened = $u }
function Wait-IgCode([string]$state) { Find-IgCode $good $state }
function Invoke-RestMethod($Method, $Uri, $Body) {
  switch ($Uri) {
    'https://api.instagram.com/oauth/access_token' {
      if ($Method -ne 'Post' -or $Body.code -ne 'AQB-code' -or $Body.redirect_uri -ne 'https://localhost/' -or $Body.client_secret -ne 'APPSECRET') { throw "secret $($Body.client_secret)" }
      $x = [pscustomobject]@{ access_token = 'SHORT'; user_id = '1'; permissions = $script:perm }
      if ($script:flat) { return $x } else { return [pscustomobject]@{ data = @($x) } } }
    'https://graph.instagram.com/access_token' { if ($Body.access_token -ne 'SHORT') { throw 'x' }; return [pscustomobject]@{ access_token = 'LONG'; token_type = 'bearer'; expires_in = 5183944 } }
    'https://graph.instagram.com/v27.0/me' { if ($Body.access_token -ne 'LONG') { throw 'x' }; return [pscustomobject]@{ user_id = '17841400000000001'; username = 'test.account' } }
    default { throw "unexpected $Uri" }
  }
}
function Test-Ig($secret = 'APPSECRET') {
  $script:saved = @{}; $script:order = @(); $script:typed = New-Object 'Collections.Generic.Queue[string]'
  '123456789', $secret | ForEach-Object { $script:typed.Enqueue($_) }
  try { $script:out = (Connect-Instagram 6>&1 | Out-String) } catch { $script:out = $_.Exception.Message }
  foreach ($s in 'APPSECRET', 'WRONGONE', 'SHORT', 'LONG', 'AQB') { if ($script:out -clike "*$s*") { throw "a secret was shown: $s" } }
}
foreach ($f in $false, $true) {
  $script:flat = $f; Test-Ig
  Confirm-That ($saved.Count -eq 3 -and $saved.IG_LOGIN_TOKEN -eq 'LONG' -and $saved.IG_LOGIN_USER_ID -eq '17841400000000001' -and $order[-1] -eq 'IG_LOGIN_TOKEN' -and
    [math]::Abs(([datetime]$saved.IG_LOGIN_ENDS - (Get-Date)).TotalDays - 60) -lt 2) "Instagram connected, the key last, its end day saved (answer shape $f)"
}
Confirm-That ($opened -match 'redirect_uri=https%3A%2F%2Flocalhost%2F&' -and $opened -match 'client_id=123456789&' -and $opened -notmatch 'APPSECRET') 'the address of the login is right and has no secret'
Confirm-That ($asked -match '@test.account') 'he sees which account it is'
Test-Ig 'WRONGONE'; Confirm-That ($saved.Count -eq 0 -and $out -match 'Nothing changed') 'a wrong app secret saves nothing and shows nothing'
$script:perm = 'instagram_business_basic'; Test-Ig; Confirm-That ($saved.Count -eq 0 -and $out -match 'right to post') 'no right to post: nothing saved'
$script:perm = 'instagram_business_content_publish'; $script:answer = 'no'; Test-Ig; Confirm-That ($saved.Count -eq 0) 'the wrong account: nothing saved'
