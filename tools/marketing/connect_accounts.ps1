# Connects YOUR accounts for the automatic posting, and sets your choices. Guide: docs/claude/AUTO_POST_RUNBOOK.md
# Run it in your own PowerShell window:
#   powershell -ExecutionPolicy Bypass -File C:\kampuslink-social-video\tools\marketing\connect_accounts.ps1
# What you type is hidden, never shown, never saved in a file. It goes straight to GitHub's secret store (gh secret set).
param([switch]$LoadOnly)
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

function Set-YesNo([string]$name, [string]$question) {
  do { $a = (Read-Host "$question (yes / no / Enter = leave it)").Trim().ToLower() } until ($a -in 'yes', 'no', '')
  if ($a) { Set-Choice $name $a }
}

function Set-Choices {
  Write-Host "`nYour choices (guide, part 1). A platform with a missing choice does not post."
  Set-YesNo 'AUTO_POST_MADE_FOR_KIDS' 'YouTube: are the videos made for kids (aimed at children)?'
  Set-YesNo 'AUTO_POST_AI_YOUTUBE' 'YouTube: do they show REALISTIC altered or AI content?'
  do { $a = (Read-Host 'Captions: fr, or fr+ar (Enter = leave it)').Trim().ToLower() } until ($a -in 'fr', 'fr+ar', '')
  if ($a) { Set-Choice 'AUTO_POST_CAPTIONS' $a }
}

function Set-Switches {
  Write-Host "`nSwitches. The main one stops or starts everything."
  foreach ($n in 'AUTO_POST_LIVE', 'AUTO_POST_YOUTUBE') {
    do { $a = (Read-Host "$n (on / off / Enter = leave it)").Trim().ToLower() } until ($a -in 'on', 'off', '')
    if ($a) { Set-Choice $n $(if ($a -eq 'on') { 'true' } else { 'false' }) }
  }
}

if ($LoadOnly) { return }
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { throw 'The GitHub program (gh) is not on this PC.' }
while ($true) {
  Write-Host "`n1 = connect YouTube   3 = my choices   4 = switches on / off   0 = finish"
  try {
    switch ((Read-Host 'Number').Trim()) {
      '1' { Connect-YouTube }
      '3' { Set-Choices }
      '4' { Set-Switches }
      '0' { return }
    }
  } catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }
}
