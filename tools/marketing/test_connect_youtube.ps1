# Runs connect_accounts.ps1 -YouTube with a made-up Google. The local answer page is the real one. Nothing goes to Google or GitHub.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'connect_accounts.ps1') -LoadOnly
$script:mode = 'good'; $script:last = 'yes'
function Read-Hidden([string]$ask) { if ($ask -eq 'Client ID') { 'CLIENTID' } else { 'CLIENTSECRET' } }
function Read-Host([string]$ask) { if ($ask -like '*one Short a day*') { $script:last } else { 'no' } }
function Set-Secret([string]$name, [string]$value) { $script:saved[$name] = $value }
function Set-Choice([string]$name, [string]$value) { $script:saved[$name] = $value }
function Start-Process([string]$url) {
  # the "browser": Google sends the person back to the address in the link
  $q = @{}; foreach ($p in ($url -split '\?', 2)[1] -split '&') { $k, $v = $p -split '=', 2; $q[$k] = [Uri]::UnescapeDataString($v) }
  if ($q.scope -ne 'https://www.googleapis.com/auth/youtube.upload' -or $q.code_challenge_method -ne 'S256') { throw 'wrong link' }
  $script:challenge = $q.code_challenge
  $answer = if ($script:mode -eq 'refused') { 'error=access_denied' } else { 'code=THE%2FCODE' }
  $script:web = @()
  if ($script:mode -eq 'stranger') { $script:web += (New-Object Net.WebClient).DownloadStringTaskAsync("$($q.redirect_uri)/?code=EVIL&state=wrong") }
  $script:web += (New-Object Net.WebClient).DownloadStringTaskAsync("$($q.redirect_uri)/?$answer&state=$($q.state)")
}
function Invoke-RestMethod($Method, $Uri, $Body) {
  if ($Uri -ne 'https://oauth2.googleapis.com/token' -or $Body.code -ne 'THE/CODE') { throw "wrong $($Body.code)" }
  $c = [Convert]::ToBase64String([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::ASCII.GetBytes($Body.code_verifier))).TrimEnd('=').Replace('+', '-').Replace('/', '_')
  if ($c -ne $script:challenge) { throw 'verifier' }
  if ($script:mode -eq 'badsecret') { throw 'CLIENTSECRET' }
  $r = @{ access_token = 'ACCESS'; refresh_token = $(if ($script:mode -eq 'nokey') { '' } else { 'REFRESHKEY' }) }
  if ($script:mode -eq 'week') { $r.refresh_token_expires_in = 604799 }
  return [pscustomobject]$r
}
function Test-Yt($mode, $last = 'yes') {
  $script:saved = @{}; $script:mode = $mode; $script:last = $last
  try { $script:out = (Connect-YouTubeAll 6>&1 | Out-String) } catch { $script:out = $_.Exception.Message }
  foreach ($s in 'CLIENTID', 'CLIENTSECRET', 'REFRESHKEY', 'ACCESS', 'THE/CODE') { if ($script:out -clike "*$s*") { throw "a secret was shown: $s" } }
}
function Confirm-That($ok, $what) { if (-not $ok) { throw "FAILED: $what ($($script:out))" }; Write-Host "ok: $what" }
Test-Yt 'good'
Confirm-That ($saved.Count -eq 6 -and $saved.YT_CLIENT_ID -eq 'CLIENTID' -and $saved.YT_CLIENT_SECRET -eq 'CLIENTSECRET' -and $saved.YT_REFRESH_TOKEN -eq 'REFRESHKEY' -and
  $saved.AUTO_POST_YOUTUBE -eq 'true' -and $saved.AUTO_POST_MADE_FOR_KIDS -eq 'no' -and $saved.AUTO_POST_AI_YOUTUBE -eq 'no' -and $out -match 'CONNECTED') 'YouTube: connected, answered, switched on'
Test-Yt 'good' 'no'; Confirm-That ($saved.AUTO_POST_YOUTUBE -eq 'false') 'connected, but not switched on'
Test-Yt 'week'; Confirm-That ($out -match 'this key ends on') 'a key of 7 days is said'
Test-Yt 'stranger'; Confirm-That ($saved.YT_REFRESH_TOKEN -eq 'REFRESHKEY') 'an answer from somebody else is ignored'
Test-Yt 'refused'; Confirm-That ($saved.Count -eq 0 -and $out -match 'did not allow') 'not allowed: nothing saved'
Test-Yt 'badsecret'; Confirm-That ($saved.Count -eq 0 -and $out -match 'refused the Client ID') 'a wrong secret: nothing saved, nothing shown'
Test-Yt 'nokey'; Confirm-That ($saved.Count -eq 0 -and $out -match 'no lasting key') 'no lasting key: nothing saved'
