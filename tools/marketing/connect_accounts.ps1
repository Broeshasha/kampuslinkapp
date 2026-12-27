# Connects YOUR accounts for the automatic posting, and sets your choices. Guide: docs/claude/AUTO_POST_RUNBOOK.md
# Run it in your own PowerShell window:
#   powershell -ExecutionPolicy Bypass -File C:\kampuslink-social-video\tools\marketing\connect_accounts.ps1
# What you type is hidden, never shown, never saved in a file. It goes straight to GitHub's secret store (gh secret set).
#   ... connect_accounts.ps1 -SystemUser      one step: Facebook + Instagram with the lasting token of the Meta system user
#   ... connect_accounts.ps1 -YouTube         one step: YouTube, your answers, and the switch
param([switch]$LoadOnly, [switch]$SystemUser, [switch]$YouTube)
$ErrorActionPreference = 'Stop'
$repo = 'Broeshasha/kampuslinkapp'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Read-Hidden([string]$ask) {
  $s = Read-Host $ask -AsSecureString
  $p = (New-Object Net.NetworkCredential('', $s)).Password.Trim()
  if (-not $p) { throw 'Nothing was typed. Nothing changed.' }
  return $p
}

function Send-Gh([string]$arguments, [string]$text) {
  # the value goes through the program's input, never on the command line (other programs can read command lines)
  [Console]::InputEncoding = New-Object Text.UTF8Encoding $false
  $i = New-Object Diagnostics.ProcessStartInfo 'gh', $arguments
  $i.UseShellExecute = $false; $i.RedirectStandardInput = $true; $i.RedirectStandardOutput = $true; $i.RedirectStandardError = $true
  $p = [Diagnostics.Process]::Start($i)
  $b = [Text.Encoding]::UTF8.GetBytes($text)
  $p.StandardInput.BaseStream.Write($b, 0, $b.Length); $p.StandardInput.BaseStream.Close()
  $null = $p.StandardOutput.ReadToEnd(); $null = $p.StandardError.ReadToEnd(); $p.WaitForExit()
  return $p.ExitCode -eq 0
}

function Set-Secret([string]$name, [string]$value) {
  for ($n = 1; $n -le 4; $n++) {
    if (Send-Gh "secret set $name --repo $repo" $value) { Write-Host "  saved: $name"; return }
    Start-Sleep -Seconds 4
  }
  throw "GitHub did not take $name. Check the internet and 'gh auth status', then start again."
}

function Set-Choice([string]$name, [string]$value) {
  for ($n = 1; $n -le 4; $n++) {
    if (Send-Gh "variable set $name --repo $repo" $value) { Write-Host "  $name = $value"; return }
    Start-Sleep -Seconds 4
  }
  throw "GitHub did not take $name."
}

function ConvertTo-UrlText([byte[]]$b) { [Convert]::ToBase64String($b).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
function New-Random { $b = New-Object byte[] 48; ([Security.Cryptography.RandomNumberGenerator]::Create()).GetBytes($b); ConvertTo-UrlText $b }

function Connect-YouTube {
  Write-Host "`nYouTube. You need the Client ID and the Client secret from Google Cloud (guide, part 2)."
  $id = Read-Hidden 'Client ID'
  $secret = Read-Hidden 'Client secret'
  $verifier = New-Random; $state = New-Random
  $challenge = ConvertTo-UrlText ([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::ASCII.GetBytes($verifier)))
  $listen = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), 0
  $listen.Start()
  try {
    $back = 'http://127.0.0.1:' + $listen.LocalEndpoint.Port
    $e = { param($x) [Uri]::EscapeDataString($x) }
    $url = 'https://accounts.google.com/o/oauth2/v2/auth?response_type=code&client_id=' + (& $e $id) + '&redirect_uri=' + (& $e $back) +
      '&scope=' + (& $e 'https://www.googleapis.com/auth/youtube.upload') + "&code_challenge=$challenge&code_challenge_method=S256&state=$state"
    Write-Host 'Your browser opens. Choose the Google account and the CHANNEL of Fhemt, then allow. I wait up to 5 minutes.'
    Start-Process $url
    $code = $null; $end = (Get-Date).AddMinutes(5)
    while (-not $code -and (Get-Date) -lt $end) {
      if (-not $listen.Pending()) { Start-Sleep -Milliseconds 200; continue }
      $c = $listen.AcceptTcpClient(); $c.ReceiveTimeout = 5000; $s = $c.GetStream(); $line = ''
      try { $line = (New-Object IO.StreamReader $s).ReadLine() } catch { }
      $good = $line -match '[?&]state=([^& ]+)' -and $Matches[1] -eq $state
      if ($good -and $line -match '[?&]code=([^& ]+)') { $code = [Uri]::UnescapeDataString($Matches[1]) }
      $t = if ($code) { 'Done. Go back to the PowerShell window.' } else { 'Not connected. Go back to the PowerShell window.' }
      $o = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: text/plain`r`nContent-Length: $($t.Length)`r`nConnection: close`r`n`r`n$t")
      try { $s.Write($o, 0, $o.Length) } catch { }
      $c.Close()
      if ($good -and -not $code) { throw 'Google says you did not allow it. Nothing changed.' }
    }
    if (-not $code) { throw 'No answer from Google in 5 minutes. Nothing changed.' }
  } finally { $listen.Stop() }
  try {
    $r = Invoke-RestMethod -Method Post -Uri 'https://oauth2.googleapis.com/token' -Body @{ client_id = $id; client_secret = $secret; code = $code
      code_verifier = $verifier; grant_type = 'authorization_code'; redirect_uri = $back }
  } catch { throw 'Google refused the Client ID or the secret. Check them and start again. Nothing changed.' }
  if (-not $r.refresh_token) { throw 'Google gave no lasting key. Start again. Nothing changed.' }
  Set-Secret 'YT_CLIENT_ID' $id; Set-Secret 'YT_CLIENT_SECRET' $secret; Set-Secret 'YT_REFRESH_TOKEN' $r.refresh_token
  if ($r.refresh_token_expires_in) {
    Write-Host ("  WARNING: this key ends on {0:d MMMM yyyy}. See the guide, part 2, `"7 days`"." -f (Get-Date).AddSeconds($r.refresh_token_expires_in))
  }
  Write-Host 'YouTube is connected. Nothing is posted until you switch it on.'
}

function Connect-YouTubeAll {
  Connect-YouTube
  Write-Host "`nTwo questions. My advice: no, no (Enter = leave the answer you gave before)"
  Set-YesNo 'AUTO_POST_MADE_FOR_KIDS' 'Are the videos made for kids (aimed at children)?'
  Set-YesNo 'AUTO_POST_AI_YOUTUBE' 'Do they show REALISTIC altered or AI content (cartoons do not count)?'
  Write-Host 'CONNECTED.' -ForegroundColor Green
  do { $a = (Read-Host "`nPost one Short a day by itself from now on? (yes / no)").Trim().ToLower() } until ($a -in 'yes', 'no')
  Set-Choice 'AUTO_POST_YOUTUBE' $(if ($a -eq 'yes') { 'true' } else { 'false' })
  if ($a -eq 'yes') { Write-Host 'ON. The next video goes out between 16:00 and 22:30. The first day, look that it is public and has sound.' -ForegroundColor Green }
}

function Get-Meta([string]$path, [hashtable]$q, [string]$what) {
  # the error text of Windows can hold the address with the key: never show it
  try { return Invoke-RestMethod -Uri "https://graph.facebook.com/v27.0/$path" -Body $q } catch { throw "$what Nothing changed." }
}

function Connect-Meta {
  Write-Host "`nFacebook + Instagram. You need the App ID, the App secret and a token from the Graph API Explorer (guide, part 2b)."
  $id = Read-Hidden 'App ID'
  $secret = Read-Hidden 'App secret'
  $short = Read-Hidden 'Token from the Graph API Explorer'
  $long = (Get-Meta 'oauth/access_token' @{ grant_type = 'fb_exchange_token'; client_id = $id; client_secret = $secret; fb_exchange_token = $short } `
      'Meta refused the App ID, the App secret or the token. The token lives only about an hour: make a new one.').access_token
  $pages = @((Get-Meta 'me/accounts' @{ access_token = $long; fields = 'id,name,access_token' } 'Meta did not give the list of your Pages.').data)
  if ($pages.Count -eq 0) { throw 'Meta shows no Page. In the Explorer, make the token again and tick your Fhemt Page. Nothing changed.' }
  for ($i = 0; $i -lt $pages.Count; $i++) { Write-Host "  $($i + 1) = $($pages[$i].name)" }
  $n = 0
  if (-not [int]::TryParse((Read-Host 'Number of the Fhemt Page'), [ref]$n) -or $n -lt 1 -or $n -gt $pages.Count) { throw 'No such number. Nothing changed.' }
  $page = $pages[$n - 1]
  $info = (Get-Meta 'debug_token' @{ input_token = $page.access_token; access_token = "$id|$secret" } 'Meta did not check the key.').data
  foreach ($p in 'pages_read_engagement', 'pages_manage_posts') {
    if ($info.scopes -notcontains $p) { throw "The token has no '$p'. Make it again with every permission of the guide. Nothing changed." }
  }
  $ig = (Get-Meta $page.id @{ fields = 'instagram_business_account'; access_token = $page.access_token } 'Meta did not answer about Instagram.').instagram_business_account.id
  Set-Secret 'FB_APP_ID' $id; Set-Secret 'FB_APP_SECRET' $secret; Set-Secret 'FB_PAGE_ID' $page.id; Set-Secret 'FB_PAGE_TOKEN' $page.access_token
  if ($ig -and $info.scopes -contains 'instagram_content_publish') { Set-Secret 'IG_USER_ID' $ig; Write-Host '  Instagram: found.' }
  elseif ($ig) { Write-Host "  Instagram: found, but the token has no 'instagram_content_publish'. Make the token again to connect it." -ForegroundColor Yellow }
  else { Write-Host '  Instagram: no professional account is linked to this Page. Facebook alone is connected.' -ForegroundColor Yellow }
  foreach ($d in @(@('expires_at', 'The key ends'), @('data_access_expires_at', 'The access to your data ends'))) {
    $t = $info.($d[0])
    if ($t) { Write-Host ("  {0} on {1:d MMMM yyyy}. Telegram warns you 7 days before." -f $d[1], [DateTimeOffset]::FromUnixTimeSeconds($t).LocalDateTime) }
  }
  Write-Host 'Connected. Nothing is posted until you switch it on.'
}

function Connect-SystemUser {
  Write-Host "`nFacebook + Instagram, with the token of the system user."
  $token = Read-Hidden 'Paste the token (nothing is shown), then Enter'
  $info = $null
  try { $info = (Invoke-RestMethod -Uri 'https://graph.facebook.com/v27.0/debug_token' -Body @{ input_token = $token; access_token = $token }).data } catch { }
  $facebook = $false  # without pages_manage_posts: Instagram alone
  if ($info -and $info.scopes) {
    foreach ($p in 'pages_show_list', 'pages_read_engagement', 'instagram_basic', 'instagram_content_publish') {
      if ($info.scopes -notcontains $p) { throw "The token has no '$p'. Make it again with that right. Nothing changed." }
    }
    $facebook = $info.scopes -contains 'pages_manage_posts'
  }
  $pages = @((Get-Meta 'me/accounts' @{ access_token = $token; fields = 'id,name,tasks,access_token,instagram_business_account{id,username}' } `
      'Meta refused the token. Copy it again, complete, with no space.').data)
  $page = $null
  if ($pages.Count -eq 1) { $page = $pages[0] }
  else { $f = @($pages | Where-Object { $_.name -match 'fhemt' }); if ($f.Count -eq 1) { $page = $f[0] } }
  if (-not $page) { throw "Meta shows $($pages.Count) Pages for this token and I cannot tell which one is Fhemt. Give the system user only the Fhemt Page. Nothing changed." }
  if (-not $page.access_token -or ($facebook -and $page.tasks -and $page.tasks -notcontains 'CREATE_CONTENT')) { throw "The system user may not post on the Page '$($page.name)'. Give it full control. Nothing changed." }
  $ig = $page.instagram_business_account
  if (-not $ig.id) { throw "The Page '$($page.name)' has no Instagram account linked to it. Link it (Page > Settings > Linked accounts), then start again. Nothing changed." }
  Write-Host "  Page: $($page.name)    Instagram: @$($ig.username)"
  # the Page's own key is enough for Instagram; if Meta does not agree, the token itself
  $key = $null
  foreach ($k in $page.access_token, $token) {
    try { $null = Invoke-RestMethod -Uri "https://graph.facebook.com/v27.0/$($ig.id)/content_publishing_limit" -Body @{ fields = 'quota_usage'; access_token = $k }; $key = $k; break } catch { }
  }
  if (-not $key) { throw 'Meta does not let this token post on Instagram. Give the system user full control of the Instagram account and make the token again. Nothing changed.' }
  Set-Secret 'IG_USER_ID' "$($ig.id)"
  if ($facebook) {
    Set-Secret 'FB_PAGE_ID' "$($page.id)"
    Write-Host "`nThree short questions. Without them nothing is posted. My advice: yes, yes, fr"
    Set-YesNo 'AUTO_POST_AI_FACEBOOK' 'Facebook: were the videos created with AI?'
  } else {
    Write-Host '  Instagram only: this token has no right to post on the Facebook Page.'
    Set-Choice 'AUTO_POST_FACEBOOK' 'false'
    Write-Host "`nTwo short questions. Without them nothing is posted. My advice: yes, fr"
  }
  Set-YesNo 'AUTO_POST_AI_INSTAGRAM' 'Instagram: was AI used to make the videos?'
  Set-Captions
  Set-Secret 'FB_PAGE_TOKEN' $key  # last: when it is there, everything is there
  if ($info -and $info.expires_at) { Write-Host ('  This token ends on {0:d MMMM yyyy}.' -f [DateTimeOffset]::FromUnixTimeSeconds($info.expires_at).LocalDateTime) -ForegroundColor Yellow }
  Write-Host 'CONNECTED. The daily posting stays off until you switch it on.' -ForegroundColor Green
}

function Set-Captions {
  do { $a = (Read-Host 'Captions: fr, or fr+ar (Enter = leave it)').Trim().ToLower() } until ($a -in 'fr', 'fr+ar', '')
  if ($a) { Set-Choice 'AUTO_POST_CAPTIONS' $a }
}

function Set-YesNo([string]$name, [string]$question) {
  do { $a = (Read-Host "$question (yes / no / Enter = leave it)").Trim().ToLower() } until ($a -in 'yes', 'no', '')
  if ($a) { Set-Choice $name $a }
}

function Set-Choices {
  Write-Host "`nYour choices (guide, part 1). A platform with a missing choice does not post."
  Set-YesNo 'AUTO_POST_MADE_FOR_KIDS' 'YouTube: are the videos made for kids (aimed at children)?'
  Set-YesNo 'AUTO_POST_AI_YOUTUBE' 'YouTube: do they show REALISTIC altered or AI content?'
  Set-YesNo 'AUTO_POST_AI_FACEBOOK' 'Facebook: were the videos created with AI?'
  Set-YesNo 'AUTO_POST_AI_INSTAGRAM' 'Instagram: was AI used to make the videos?'
  Set-Captions
}

function Set-Switches {
  Write-Host "`nSwitches. The main one stops or starts everything."
  foreach ($n in 'AUTO_POST_LIVE', 'AUTO_POST_YOUTUBE', 'AUTO_POST_FACEBOOK', 'AUTO_POST_INSTAGRAM') {
    do { $a = (Read-Host "$n (on / off / Enter = leave it)").Trim().ToLower() } until ($a -in 'on', 'off', '')
    if ($a) { Set-Choice $n $(if ($a -eq 'on') { 'true' } else { 'false' }) }
  }
}

if ($LoadOnly) { return }
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { throw 'The GitHub program (gh) is not on this PC.' }
if ($YouTube) { try { Connect-YouTubeAll } catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }; return }
if ($SystemUser) { try { Connect-SystemUser } catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }; return }
while ($true) {
  Write-Host "`n1 = connect YouTube   2 = connect Facebook + Instagram   3 = my choices   4 = switches on / off   0 = finish"
  try {
    switch ((Read-Host 'Number').Trim()) {
      '1' { Connect-YouTube }
      '2' { Connect-Meta }
      '3' { Set-Choices }
      '4' { Set-Switches }
      '0' { return }
    }
  } catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }
}
