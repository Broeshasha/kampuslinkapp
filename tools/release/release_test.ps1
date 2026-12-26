# Quick tests of release.ps1 (no build, nothing changed):
#   powershell -ExecutionPolicy Bypass -File tools\release\release_test.ps1
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\release.ps1"
$script:bad = 0
function Assert-That([bool]$Ok, [string]$Name) {
  if ($Ok) { Write-Host "ok    $Name" } else { $script:bad++; Write-Host "WRONG $Name" -ForegroundColor Red }
}
function Get-Stop([scriptblock]$Do) { try { $null = & $Do; '' } catch { if ($_.Exception -is [ReleaseStop]) { $_.Exception.Message } else { "UNEXPECTED $($_.Exception.Message)" } } }

$tmp = Join-Path ([IO.Path]::GetTempPath()) "fhemt_release_test_$PID"
$null = New-Item -ItemType Directory $tmp
try {
  # version codes: always higher than everything known
  Assert-That ((Resolve-NextCode 22 22) -eq 23) 'after 22 comes 23'
  Assert-That ((Resolve-NextCode 22 25) -eq 26) 'Play is ahead of this PC'
  Assert-That ((Resolve-NextCode 24 22) -eq 25) 'this PC is ahead of Play'
  Assert-That ((Get-Stop { Resolve-NextCode 22 0 }) -like 'That is not*') 'zero is refused'
  Assert-That ((Get-Stop { Resolve-NextCode 22 142 }) -like '142 is much higher*') 'a strange number is refused'
  $OutDir = $tmp; $NumberFile = Join-Path $tmp 'last_version.txt'
  Assert-That ((Get-KnownHighest) -eq 22 -and (Get-NextName) -eq '1.4.3') 'empty folder: 22 and 1.4.3'
  $null = New-Item (Join-Path $tmp 'kampuslink-1.4.10+31.aab')
  Set-Content $NumberFile '30'
  Assert-That ((Get-KnownHighest) -eq 31 -and (Get-NextName) -eq '1.4.11') 'the finished files count too'

  # secrets
  $b64 = { param($t) [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($t)).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
  $jwt = { param($role) "$(& $b64 '{"alg":"HS256","typ":"JWT"}').$(& $b64 ('{"iss":"supabase","role":"' + $role + '"}')).sig" }
  Assert-That (-not (Test-SecretText (& $jwt 'anon'))) 'the public key is allowed'
  Assert-That (Test-SecretText (& $jwt 'service_role')) 'a server key is found'
  Assert-That (Test-SecretText ('x sb_' + 'secret_abc123 y')) 'a new server key is found'

  # reasons from the log
  foreach ($c in @(
      @('java.lang.OutOfMemoryError: Java heap space', '*not enough memory*'),
      @('java.io.IOException: Unable to establish loopback connection', '*360 Total Security*'),
      @('There is not enough space on the disk', '*disk C: is full*'),
      @('java.net.UnknownHostException: dl.google.com', '*internet*'),
      @('Failed to read key upload from store: keystore password was incorrect', '*signing key*'),
      @('something else', '*reason not known*'))) {
    $log = Join-Path $tmp 'x.log'; Set-Content $log $c[0]
    Assert-That ((Get-Stop { Stop-FromLog $log 1 'The build' }) -like $c[1]) "log: $($c[1])"
  }
  Assert-That ((Get-Stop { Stop-FromLog 'none' -99 'The build' }) -like '*too long*') 'log: too long'

  # running tools
  Assert-That ((Invoke-Tool "$env:ComSpec" @('/c', 'exit 7') $tmp (Join-Path $tmp 'a.log') 1 '') -eq 7) 'the exit code is kept'
  $null = New-Item -ItemType Directory (Join-Path $tmp 'a b')
  Set-Content (Join-Path $tmp 'a b\t.cmd') '@echo hello %~1'
  Assert-That ((Get-ToolText (Join-Path $tmp 'a b\t.cmd') @('big world') $tmp) -eq 'hello big world') 'spaces in paths'
  Assert-That ((Invoke-Tool "$env:SystemRoot\System32\ping.exe" @('-n', '30', '127.0.0.1') $tmp (Join-Path $tmp 'b.log') 0 '') -eq -99) 'a tool that hangs is stopped'

  # .properties
  Set-Content (Join-Path $tmp 'k') "storeFile=C\:\\keys\\x.jks`nkeyAlias = a"
  $k = Read-Pairs (Join-Path $tmp 'k')
  Assert-That (($k['storeFile'] -replace '\\(.)', '$1') -eq 'C:\keys\x.jks' -and $k['keyAlias'] -eq 'a') 'key.properties is read'
} finally { Remove-Item -LiteralPath $tmp -Recurse -Force }
if ($script:bad) { Write-Host "$($script:bad) WRONG" -ForegroundColor Red; exit 1 }
Write-Host 'all good' -ForegroundColor Green
