<#
  Fhemt: builds the signed app file (.aab) for Google Play. Windows PowerShell 5.1.
  For the founder: double-click release.cmd in this folder and read docs/claude/RELEASE_FOR_FOUNDER.md.

    release.cmd                       the real build (about 1 hour)
    release.cmd -CheckOnly            looks at everything, builds and changes nothing (1 minute)
    release.cmd -VerifyFile x.aab     checks a finished file again

  It builds the code of the folder this script is in (its last commit), inside its own folder C:\kampuslink-release.
  It never prints a key or a password. Keep this file plain ASCII (PowerShell 5.1 reads it in the Windows code page).
#>
[CmdletBinding()]
param(
  [switch]$CheckOnly,
  [string]$VerifyFile,
  # the highest version code shown in Play Console (asked on screen when missing)
  [int]$PlayHighest = 0,
  # e.g. 1.4.3 (empty = the last one + 1)
  [string]$VersionName,
  # start with less free memory (slower, can fail; nothing breaks): e.g. 1.5
  [ValidateRange(1.0, 8.0)][double]$MinFreeGb = 2.5
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

# ---------------------------------------------------------------- settings
$BuildDir     = 'C:\kampuslink-release'            # only this script uses it
$OutDir       = 'C:\kampuslink\build\releases'
$NumberFile   = Join-Path $OutDir 'last_version.txt'
$LogDir       = Join-Path $OutDir 'logs'
$SecretHomes  = 'C:\kampuslink-build22', 'C:\kampuslink'
$Package      = 'com.kampuslink.kampuslink'
$LastCode     = 22                                 # 1.4.2+22, 26 Dec 2026
$LastName     = '1.4.2'
$FlutterWant  = '3.47.0'
$NdkWant      = '28.2.13676358'
$PlatformWant = 'android-37*'
$CertStart    = 'AF:0A:47:'                        # upload key, SHA1 (RELEASE_1.4.2_22.md)
$CertEnd      = ':59:86'
$BrainUrl     = 'https://brain.kampus-link.com'
$Defines      = '--dart-define=FHEMT_CONTENT_V2_RELEASE=true', "--dart-define=KL_BRAIN_URL=$BrainUrl"
$QuickTest    = 'test/core/server_switches_test.dart'
$MinRamGb = $MinFreeGb; $GoodRamGb = 3.5; $MinDiskGb = 15; $MaxBuildMinutes = 180
$Permissions = @(
  'android.permission.ACCESS_ADSERVICES_AD_ID', 'android.permission.ACCESS_ADSERVICES_ATTRIBUTION',
  'android.permission.ACCESS_NETWORK_STATE', 'android.permission.CAMERA', 'android.permission.FOREGROUND_SERVICE',
  'android.permission.FOREGROUND_SERVICE_SHORT_SERVICE', 'android.permission.INTERNET',
  'android.permission.POST_NOTIFICATIONS', 'android.permission.RECEIVE_BOOT_COMPLETED',
  'android.permission.USE_BIOMETRIC', 'android.permission.USE_FINGERPRINT', 'android.permission.VIBRATE',
  'android.permission.WAKE_LOCK', 'com.google.android.c2dm.permission.RECEIVE',
  'com.google.android.finsky.permission.BIND_GET_INSTALL_REFERRER_SERVICE',
  "$Package.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"
)

# ---------------------------------------------------------------- talking
function Write-Step([string]$t) { Write-Host ''; Write-Host "== $t" -ForegroundColor Cyan }
function Write-Good([string]$t) { Write-Host "   OK    $t" -ForegroundColor Green }
function Write-Note([string]$t) { Write-Host "   NOTE  $t" -ForegroundColor Yellow }

class ReleaseStop : System.Exception {
  [string]$Todo
  ReleaseStop([string]$what, [string]$todo) : base($what) { $this.Todo = $todo }
}
# One sentence: what happened. One sentence: what to do.
function Stop-Release([string]$What, [string]$Todo) { throw [ReleaseStop]::new($What, $Todo) }

$script:Problems = 0
# In -CheckOnly every problem is listed; in a real run the first one stops.
function Add-Problem([string]$What, [string]$Todo) {
  if (-not $CheckOnly) { Stop-Release $What $Todo }
  $script:Problems++
  Write-Host "   STOP  $What" -ForegroundColor Red
  Write-Host "         What to do: $Todo" -ForegroundColor Red
}

# ---------------------------------------------------------------- running tools
function ConvertTo-Arg([string]$a) { if ($a -match '[\s&()]') { '"' + $a + '"' } else { $a } }

# Runs a program, all its words go to $Log. Returns the exit code (-99 = took too long, it was stopped).
function Invoke-Tool([string]$Exe, [string[]]$Arguments, [string]$Dir, [string]$Log, [int]$Minutes, [string]$Busy) {
  $line = (@(ConvertTo-Arg $Exe) + @($Arguments | ForEach-Object { ConvertTo-Arg $_ })) -join ' '
  $start = Get-Date
  $p = Start-Process -FilePath $env:ComSpec -ArgumentList "/d /s /c `"$line > `"$Log`" 2>&1 < nul`"" -WorkingDirectory $Dir -PassThru -WindowStyle Hidden
  $null = $p.Handle   # without this PowerShell 5.1 forgets the exit code
  $said = 0
  while (-not $p.WaitForExit(2000)) {
    $min = [int][math]::Floor(((Get-Date) - $start).TotalMinutes)
    if ($min -ge $Minutes) {
      & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $p.Id | Out-Null   # only what this script started
      return -99
    }
    if ($Busy -and $min -ge $said + 2) { $said = $min; Write-Host "   $Busy ... $min minutes" }
  }
  return $p.ExitCode
}

# Short command, its text back. $null = it failed.
function Get-ToolText([string]$Exe, [string[]]$Arguments, [string]$Dir = $PSScriptRoot, [int]$Minutes = 3) {
  $tmp = [IO.Path]::GetTempFileName()
  try {
    if ((Invoke-Tool $Exe $Arguments $Dir $tmp $Minutes '') -ne 0) { return $null }
    return ([IO.File]::ReadAllText($tmp)).Trim()
  } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

function Get-FreeGb {
  [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB, 1)
}

function Get-BigPrograms {
  $rows = Get-Process | Group-Object ProcessName | ForEach-Object {
    [pscustomobject]@{ Name = $_.Name; Mb = [int](($_.Group | Measure-Object WorkingSet64 -Sum).Sum / 1MB) }
  } | Sort-Object Mb -Descending | Select-Object -First 5
  ($rows | ForEach-Object { "$($_.Name) $($_.Mb) MB" }) -join ', '
}

function Find-Java {
  $homes = @("$env:ProgramFiles\Android\Android Studio\jbr", $env:JAVA_HOME)
  $homes += @(Get-ChildItem "$env:ProgramFiles\Eclipse Adoptium", "$env:ProgramFiles\Java" -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
  foreach ($h in $homes) {
    if ($h -and (Test-Path "$h\bin\java.exe") -and (Test-Path "$h\bin\keytool.exe") -and (Test-Path "$h\bin\jarsigner.exe")) { return $h }
  }
  return $null
}

# ---------------------------------------------------------------- the .aab: reading its manifest and its content
Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public static class FhemtAwake {
  [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint f);
  public static void On()  { SetThreadExecutionState(0x80000001); }
  public static void Off() { SetThreadExecutionState(0x80000000); }
}
// The manifest inside an .aab is a protobuf (aapt.pb.XmlNode). Output: "element|attribute|value" lines.
public static class FhemtManifest {
  static ulong V(byte[] b, ref int i) { ulong r = 0; int s = 0; while (true) { byte x = b[i++]; r |= (ulong)(x & 127) << s; if (x < 128) return r; s += 7; } }
  static List<KeyValuePair<int, byte[]>> F(byte[] b) {
    var o = new List<KeyValuePair<int, byte[]>>(); int i = 0;
    while (i < b.Length) {
      ulong t = V(b, ref i); int w = (int)(t & 7), n = (int)(t >> 3);
      if (w == 0) V(b, ref i); else if (w == 1) i += 8; else if (w == 5) i += 4;
      else if (w == 2) { int l = (int)V(b, ref i); var x = new byte[l]; Array.Copy(b, i, x, 0, l); i += l; o.Add(new KeyValuePair<int, byte[]>(n, x)); }
      else throw new Exception("manifest format");
    }
    return o;
  }
  static void Node(byte[] b, List<string> o) {
    foreach (var f in F(b)) if (f.Key == 1) {
      string name = ""; var e = F(f.Value);
      foreach (var x in e) if (x.Key == 3) name = Encoding.UTF8.GetString(x.Value);
      o.Add(name + "||");
      foreach (var x in e) if (x.Key == 4) {
        string an = "", av = "";
        foreach (var a in F(x.Value)) { if (a.Key == 2) an = Encoding.UTF8.GetString(a.Value); if (a.Key == 3) av = Encoding.UTF8.GetString(a.Value); }
        o.Add(name + "|" + an + "|" + av);
      }
      foreach (var x in e) if (x.Key == 5) Node(x.Value, o);
    }
  }
  public static string[] Read(byte[] b) { var o = new List<string>(); Node(b, o); return o.ToArray(); }
}
'@
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem, System.Security

function Read-Entry($Entry) {
  $ms = New-Object IO.MemoryStream
  $s = $Entry.Open()
  try { $s.CopyTo($ms) } finally { $s.Dispose() }
  return , $ms.ToArray()
}

# A Supabase key that may never be inside the app.
function Test-SecretText([string]$Text) {
  if ($Text -match 'sb_secret_[A-Za-z0-9]|-----BEGIN [A-Z ]*PRIVATE KEY-----|github_pat_[A-Za-z0-9]{10}|ghp_[A-Za-z0-9]{30}') { return $true }
  foreach ($m in [regex]::Matches($Text, 'eyJ[A-Za-z0-9_-]{10,}\.(eyJ[A-Za-z0-9_-]{10,})\.')) {
    $p = $m.Groups[1].Value.Replace('-', '+').Replace('_', '/')
    $p += '=' * ((4 - $p.Length % 4) % 4)
    try { if ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($p)) -match 'service_role') { return $true } } catch { }
  }
  return $false
}

# Checks a finished file. Stops at the first thing that is not right.
function Test-Bundle([string]$File, [int]$Code, [string]$Name, [string]$EnvFile, [string]$JavaHome) {
  $bad = 'Do NOT upload this file. Send this window (a photo is fine) to whoever helps you.'
  $mb = [math]::Round((Get-Item -LiteralPath $File).Length / 1MB, 1)
  if ($mb -lt 60 -or $mb -gt 190) { Stop-Release "The file has a strange size ($mb MB, normal is 90 to 110)." $bad }
  Write-Good "size $mb MB"

  $latin = [Text.Encoding]::GetEncoding(28591)
  $zip = [IO.Compression.ZipFile]::OpenRead($File)
  try {
    $man = $zip.GetEntry('base/manifest/AndroidManifest.xml')
    if (-not $man) { Stop-Release 'The file has no Android manifest.' $bad }
    $x = [FhemtManifest]::Read((Read-Entry $man))
    $get = { param($k) $hit = @($x | Where-Object { $_.StartsWith("$k|") }); if ($hit.Count) { $hit[0].Substring($k.Length + 1) } else { '' } }
    $pkg = & $get 'manifest|package'
    $gotCode = & $get 'manifest|versionCode'
    $gotName = & $get 'manifest|versionName'
    if ($pkg -ne $Package) { Stop-Release "The file is another app ($pkg)." $bad }
    if ($Code -and $gotCode -ne "$Code") { Stop-Release "The file has version code $gotCode, expected $Code." $bad }
    if ($Name -and $gotName -ne $Name) { Stop-Release "The file has version $gotName, expected $Name." $bad }
    Write-Good "app $pkg, version $gotName, code $gotCode"
    if (@($x | Where-Object { $_ -match '^application\|(debuggable|testOnly)\|(true|1|-1)$' }).Count) { Stop-Release 'The file is a test (debug) version.' $bad }
    if ($zip.GetEntry('base/assets/flutter_assets/kernel_blob.bin') -or -not $zip.GetEntry('base/lib/arm64-v8a/libapp.so')) {
      Stop-Release 'The file is not a normal release build.' $bad
    }
    Write-Good 'a real release build, not a test version'

    $perm = @($x | Where-Object { $_ -match '^uses-permission(-sdk-\d+)?\|name\|' } | ForEach-Object { $_.Split('|')[2] } | Sort-Object -Unique)
    $new = @($perm | Where-Object { $Permissions -notcontains $_ })
    $gone = @($Permissions | Where-Object { $perm -notcontains $_ })
    if ($new.Count) { Stop-Release "The app asks for a permission it did not have before: $($new -join ', ')." $bad }
    if ($gone.Count) { Stop-Release "A permission is missing: $($gone -join ', ')." $bad }
    Write-Good "the same $($perm.Count) permissions as version 22"

    $ways = @($zip.Entries | Where-Object { $_.FullName -match '(?i)(key\.properties|\.jks|\.keystore|\.p12|\.pem|google-services\.json|service[-_]?account.*\.json)$' })
    if ($ways.Count) { Stop-Release "A private file is inside the app: $($ways[0].FullName)." $bad }
    $vid = @($zip.Entries | Where-Object { $_.FullName -match '(?i)\.(mp4|webm|mov|mkv)$' })
    if ($vid.Count) { Stop-Release "A video is inside the app: $($vid[0].FullName)." $bad }
    foreach ($e in $zip.Entries) {
      $isCode = $e.FullName -eq 'base/lib/arm64-v8a/libapp.so'
      $isText = $e.FullName -like 'base/assets/flutter_assets/*' -and $e.Length -lt 3MB -and $e.FullName -match '(?i)(\.env|\.json|\.txt|\.md|\.ya?ml|\.properties)$'
      if (-not ($isCode -or $isText)) { continue }
      $t = $latin.GetString((Read-Entry $e))
      if (Test-SecretText $t) { Stop-Release "A secret key is inside the app ($($e.FullName))." $bad }
      if ($isCode -and -not $t.Contains($BrainUrl)) { Stop-Release 'The Brain address is missing in the app (build settings were not used).' $bad }
    }
    $inside = $zip.GetEntry('base/assets/flutter_assets/.env')
    if (-not $inside) { Stop-Release 'The server address is missing in the app.' $bad }
    if ($EnvFile) {
      if ([Convert]::ToBase64String((Read-Entry $inside)) -ne [Convert]::ToBase64String([IO.File]::ReadAllBytes($EnvFile))) {
        Stop-Release 'The app was built with another server address.' $bad
      }
    }
    Write-Good 'no secret, no video inside; the right server address'

    # who signed it: the certificate inside META-INF (keytool needs minutes for the same answer)
    $sha = ''
    $block = @($zip.Entries | Where-Object { $_.FullName -match '^META-INF/[^/]+\.(RSA|EC|DSA)$' })
    if ($block.Count -eq 1) {
      $cms = New-Object Security.Cryptography.Pkcs.SignedCms
      $cms.Decode((Read-Entry $block[0]))
      $sha = $cms.SignerInfos[0].Certificate.Thumbprint -replace '(..)(?!$)', '$1:'
    }
  } finally { $zip.Dispose() }

  if (-not ($sha.StartsWith($CertStart) -and $sha.EndsWith($CertEnd))) { Stop-Release 'The file is not signed with the Fhemt upload key.' $bad }
  Write-Host '   checking the signature of every part (1 to 10 minutes) ...'
  $sigLog = [IO.Path]::GetTempFileName()
  try {
    $rc = Invoke-Tool "$JavaHome\bin\jarsigner.exe" @('-J-Duser.language=en', '-J-Xmx512m', '-verify', $File) $PSScriptRoot $sigLog 40 'checking'
    $sig = [IO.File]::ReadAllText($sigLog)
  } finally { Remove-Item -LiteralPath $sigLog -Force -ErrorAction SilentlyContinue }
  if ($rc -eq -99) { Stop-Release 'Checking the signature took too long.' "Close other programs, then type: release.cmd -VerifyFile `"$File`"" }
  if ($rc -ne 0 -or $sig -notmatch 'jar verified') { Stop-Release 'The signature of the file is broken.' $bad }
  Write-Good "signed with the Fhemt key (AF:0A:47 ... 59:86)"
}

# What went wrong, from the log of the build.
function Stop-FromLog([string]$Log, [int]$Exit, [string]$What) {
  $t = if (Test-Path $Log) { [IO.File]::ReadAllText($Log) } else { '' }
  $again = 'then double-click release.cmd again'
  if ($Exit -eq -99) { Stop-Release "$What took too long and was stopped." "Restart the PC, open nothing else, pause 360 Total Security, $again." }
  if ($t -match '(?i)OutOfMemory|insufficient memory|could not reserve enough|paging file is too small|daemon disappeared|GC overhead') {
    Stop-Release "$What failed: not enough memory." "Restart the PC, open nothing else (no Chrome), $again."
  }
  if ($t -match '(?i)no space left|not enough space on the disk') { Stop-Release "$What failed: the disk C: is full." "Delete big files you do not need, empty the recycle bin, $again." }
  if ($t -match '(?i)keystore was tampered|password was incorrect|failed to read key|keystore file .* not found|storeFile') {
    Stop-Release "$What failed: the signing key could not be opened." 'Nobody can fix this without your saved copy of the key file and key.properties: put both back in their place, then run again.'
  }
  if ($t -match '(?i)loopback connection|access is denied|accessdenied|being used by another process|unable to delete|contains a virus|operation not permitted') {
    Stop-Release "$What failed: Windows or 360 Total Security blocked a file." "Turn 360 Total Security protection off completely, restart the PC, $again."
  }
  if ($t -match '(?i)unknownhost|connection timed out|connection reset|handshake|could not (get|head|resolve)|failed host lookup|socketexception') {
    Stop-Release "$What failed: the internet connection stopped." "Check the internet (open a web page), $again."
  }
  Stop-Release "$What failed (reason not known)." "Restart the PC, $again. If it fails twice, send the file $Log to whoever helps you."
}

# ---------------------------------------------------------------- steps
function Test-Computer {
  Write-Step '1. This computer'
  $free = Get-FreeGb
  while ($free -lt $MinRamGb -and -not $CheckOnly) {
    Write-Note "Only $free GB of memory is free; $MinRamGb GB is needed. Biggest programs: $(Get-BigPrograms)."
    if ((Read-Host '   Close Chrome and the other programs, then press Enter (or type q to stop)') -match '^\s*q') {
      Stop-Release 'Stopped: not enough free memory.' 'Restart the PC, open nothing else, then double-click release.cmd again.'
    }
    $free = Get-FreeGb
  }
  if ($free -lt $MinRamGb) {
    Add-Problem "Only $free GB of memory is free; $MinRamGb GB is needed (biggest: $(Get-BigPrograms))." 'Close Chrome and the other programs before the real build.'
  } elseif ($free -lt $GoodRamGb) { Write-Note "$free GB of memory is free: enough, but slow. Better: close Chrome and everything else." }
  else { Write-Good "memory: $free GB free" }

  $disk = [math]::Round((Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'").FreeSpace / 1GB, 0)
  if ($disk -lt $MinDiskGb) { Add-Problem "Only $disk GB is free on C:; $MinDiskGb GB is needed." 'Delete big files you do not need and empty the recycle bin.' }
  else { Write-Good "disk C: $disk GB free" }

  $av = @(Get-Process | Where-Object { $_.ProcessName -match '^(360|QHSafe|QHActive|QHWatch|ZhuDongFangYu)' } | ForEach-Object { $_.ProcessName } | Sort-Object -Unique)
  if ($av.Count) {
    Write-Note '360 Total Security is running. It can block the build.'
    Write-Host '         Right-click its icon near the clock and turn the protection off (turn it on again after the build).'
    if (-not $CheckOnly) { $null = Read-Host '   Press Enter when the protection is off' }
  } else { Write-Good '360 Total Security is not running' }
  if (Get-Process rsEngineSvc -ErrorAction SilentlyContinue) { Write-Note 'RAV Endpoint Protection is running. It makes the build slower; pause it too if you can.' }

  $bat = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
  if ($bat.Count -and $bat[0].BatteryStatus -eq 1) { Write-Note 'The PC runs on battery: plug in the charger, the build takes about 1 hour.' }
}

function Test-Tools {
  Write-Step '2. Programs'
  $t = @{ Git = $null; Flutter = $null; Java = $null }
  $git = Get-Command git.exe -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($git) { $t.Git = $git.Source; Write-Good 'Git' } else { Add-Problem 'Git is not installed.' 'Install it from https://git-scm.com, then run again.' }

  $fl = Get-Command flutter.bat -ErrorAction SilentlyContinue | Select-Object -First 1
  $fl = if ($fl) { $fl.Source } elseif (Test-Path 'C:\src\flutter\bin\flutter.bat') { 'C:\src\flutter\bin\flutter.bat' } else { $null }
  if (-not $fl) { Add-Problem 'Flutter is not found.' 'It belongs in C:\src\flutter. Put that folder back, then run again.' }
  else {
    $t.Flutter = $fl
    $vf = Join-Path (Split-Path $fl) 'cache\flutter.version.json'
    $v = if (Test-Path $vf) { (Get-Content $vf -Raw | ConvertFrom-Json).frameworkVersion } else { 'unknown' }
    if ($v -ne $FlutterWant) { Add-Problem "Flutter is version $v, but the app was tested with $FlutterWant." "Open PowerShell and type: cd C:\src\flutter; git checkout $FlutterWant; flutter --version   then run again." }
    else { Write-Good "Flutter $v" }
  }

  $t.Java = Find-Java
  if ($t.Java) { Write-Good 'Java' } else { Add-Problem 'Java is not found.' 'Install Android Studio from https://developer.android.com/studio, then run again.' }

  $sdk = @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT, 'C:\Android\Sdk', "$env:LOCALAPPDATA\Android\Sdk") | Where-Object { $_ -and (Test-Path "$_\platform-tools") } | Select-Object -First 1
  if (-not $sdk) { Add-Problem 'The Android SDK is not found.' 'It belongs in C:\Android\Sdk. Open Android Studio > SDK Manager and install it there.' }
  elseif (-not (Test-Path "$sdk\platforms\$PlatformWant")) { Add-Problem 'Android platform 37 is missing.' 'Android Studio > SDK Manager > SDK Platforms: tick Android 37, press Apply.' }
  elseif (-not (Test-Path "$sdk\ndk\$NdkWant")) { Add-Problem "The NDK $NdkWant is missing." "Android Studio > SDK Manager > SDK Tools > Show package details > NDK: tick $NdkWant, press Apply." }
  else { $env:ANDROID_HOME = $sdk; $env:ANDROID_SDK_ROOT = $sdk; Write-Good 'Android SDK' }
  return $t
}

# "name=value" files: name -> value, kept in memory only. Never print a value.
function Read-Pairs([string]$File) {
  $h = @{}
  foreach ($l in [IO.File]::ReadAllLines($File)) { if ($l -match '^\s*([A-Za-z_][A-Za-z0-9_.]*)\s*[=:]\s*(.*?)\s*$') { $h[$Matches[1]] = $Matches[2] } }
  return $h
}

function Test-Secrets {
  Write-Step '3. Private files (never shown)'
  $todo = 'Put the file back from your safe copy, then run again. Never send it to anybody.'
  $dir = $SecretHomes | Where-Object { (Test-Path "$_\.env") -and (Test-Path "$_\android\key.properties") -and (Test-Path "$_\android\app\google-services.json") } | Select-Object -First 1
  if (-not $dir) {
    Add-Problem "The private files (.env, android\key.properties, android\app\google-services.json) are not in $($SecretHomes -join ' or ')." $todo
    return $null
  }
  $e = Read-Pairs "$dir\.env"
  foreach ($k in 'SUPABASE_URL', 'SUPABASE_ANON_KEY') { if (-not $e[$k]) { Add-Problem "$k is missing in $dir\.env." $todo } }
  if ($e['SUPABASE_URL'] -and $e['SUPABASE_URL'].Trim('"', "'") -notmatch '^https://[a-z0-9]{20}\.supabase\.co/?$') { Add-Problem "$dir\.env is a test copy: the app could not reach the server." $todo }
  if (Test-SecretText ([IO.File]::ReadAllText("$dir\.env") + '.')) { Add-Problem "$dir\.env holds a SERVER key. It must never go into the app." $todo }

  $k = Read-Pairs "$dir\android\key.properties"
  $miss = @('storePassword', 'keyPassword', 'keyAlias', 'storeFile' | Where-Object { -not $k[$_] })
  if ($miss.Count) { Add-Problem "key.properties has no $($miss -join ', ')." $todo; return $null }
  # a .properties file writes \\ for \ and \: for :
  $store = $k['storeFile'] -replace '\\(.)', '$1'
  if (-not [IO.Path]::IsPathRooted($store)) { $store = Join-Path "$dir\android\app" $store }
  if (-not (Test-Path -LiteralPath $store)) { Add-Problem 'The signing key file named in key.properties is not there.' $todo; return $null }
  if ((Get-Content "$dir\android\app\google-services.json" -Raw) -notmatch [regex]::Escape($Package)) { Add-Problem 'google-services.json belongs to another app.' $todo }
  Write-Good "server address, signing key and Google file are there (from $dir)"
  return @{ Dir = $dir; Store = $store }
}

function Get-Code([string]$Git) {
  Write-Step '4. The code'
  if (-not $Git) { return $null }
  $repo = Get-ToolText $Git @('-C', $PSScriptRoot, 'rev-parse', '--show-toplevel')
  if (-not $repo) { Add-Problem 'This folder is not the Fhemt code (Git does not know it).' 'Run release.cmd from C:\kampuslink-social\tools\release.'; return $null }
  $sha = Get-ToolText $Git @('-C', $repo, 'rev-parse', 'HEAD')
  $what = Get-ToolText $Git @('-C', $repo, 'log', '-1', '--format=%h_%cd', '--date=short')
  Write-Good "code of $repo, last change $($what -replace '_', ' of ')"
  $dirty = Get-ToolText $Git @('-C', $repo, 'status', '--porcelain', '--untracked-files=no', '--', 'lib', 'android', 'assets', 'pubspec.yaml')
  if ($dirty) { Write-Note 'Some files here were changed but not saved in Git. They will NOT be in the app.' }

  $gh = Get-Command gh.exe -ErrorAction SilentlyContinue | Select-Object -First 1
  $runs = $null
  if ($gh) { $runs = Get-ToolText $gh.Source @('run', 'list', '--commit', $sha, '--json', 'conclusion') $repo 1 }
  if ($runs -match '"failure"') { Add-Problem 'The automatic tests on GitHub FAILED for this code.' 'Do not release it. Go back to the last good code, or ask somebody to fix it.' }
  elseif ($runs -match '"success"') { Write-Good 'the automatic tests on GitHub passed' }
  else { Write-Note 'The result of the tests on GitHub could not be read. Not a problem if this code was already tested.' }
  return @{ Repo = $repo; Sha = $sha }
}

function Get-KnownHighest {
  $max = $LastCode
  if (Test-Path $NumberFile) { if ((Get-Content $NumberFile -Raw) -match '^\s*(\d+)') { $max = [math]::Max($max, [int]$Matches[1]) } }
  foreach ($f in @(Get-ChildItem $OutDir -Filter '*.aab' -ErrorAction SilentlyContinue)) { if ($f.Name -match '\+(\d+)\.aab$') { $max = [math]::Max($max, [int]$Matches[1]) } }
  return $max
}

function Get-NextName {
  $best = [version]$LastName
  foreach ($f in @(Get-ChildItem $OutDir -Filter '*.aab' -ErrorAction SilentlyContinue)) {
    if ($f.Name -match '-(\d+\.\d+\.\d+)\+\d+\.aab$' -and [version]$Matches[1] -gt $best) { $best = [version]$Matches[1] }
  }
  return "$($best.Major).$($best.Minor).$($best.Build + 1)"
}

# Play refuses a number that was used once. $Seen = the highest one in Play Console.
function Resolve-NextCode([int]$Known, [int]$Seen) {
  if ($Seen -lt 1) { Stop-Release 'That is not a version code.' 'Play Console > Fhemt > Test and release > App bundle explorer: the biggest number in the list.' }
  if ($Seen -gt $Known + 50) { Stop-Release "$Seen is much higher than the last build ($Known)." 'Look again: the version code is the small number, e.g. 22, not the version 1.4.2.' }
  return [math]::Max($Known, $Seen) + 1
}

function Get-Version {
  Write-Step '5. The version number'
  $known = Get-KnownHighest
  $name = if ($VersionName) { $VersionName } else { Get-NextName }
  if ($name -notmatch '^\d+\.\d+\.\d+$') { Stop-Release "'$name' is not a version." 'Write it like 1.4.3.' }
  Write-Host "   The last number built on this PC is $known."
  $seen = $PlayHighest
  if ($CheckOnly) { if (-not $seen) { $seen = $known } }
  while (-not $seen) {
    Write-Host '   Open Play Console > Fhemt > Test and release > App bundle explorer.'
    $a = Read-Host '   Type the HIGHEST version code you see there (a small number, e.g. 22)'
    if ($a -match '^\s*(\d{1,6})\s*$') { $seen = [int]$Matches[1] } else { Write-Note 'Please type only the number.' }
  }
  $code = Resolve-NextCode $known $seen
  Write-Good "the new version is $name, version code $code"
  return @{ Code = $code; Name = $name }
}

function Update-BuildFolder($Tools, $Code, $Secret) {
  Write-Step "6. Preparing the folder $BuildDir"
  $git = $Tools.Git
  if (Test-Path "$BuildDir\.git") {
    # its own folder: only this script writes in it
    $common = Get-ToolText $git @('-C', $BuildDir, 'rev-parse', '--path-format=absolute', '--git-common-dir')
    $mine = Get-ToolText $git @('-C', $Code.Repo, 'rev-parse', '--path-format=absolute', '--git-common-dir')
    if (-not $common -or $common -ne $mine) { Stop-Release "$BuildDir belongs to something else." "Rename the folder $BuildDir, then run again." }
    $ok = Get-ToolText $git @('-C', $BuildDir, 'checkout', '--detach', '--force', $Code.Sha) $BuildDir 10
  } else {
    if ((Test-Path $BuildDir) -and @(Get-ChildItem $BuildDir -Force).Count) { Stop-Release "$BuildDir exists but is not a build folder." "Rename the folder $BuildDir, then run again." }
    $null = Get-ToolText $git @('-C', $Code.Repo, 'worktree', 'prune')
    $ok = Get-ToolText $git @('-C', $Code.Repo, 'worktree', 'add', '--detach', $BuildDir, $Code.Sha) $PSScriptRoot 10
  }
  $now = Get-ToolText $git @('-C', $BuildDir, 'rev-parse', 'HEAD')
  if ($null -eq $ok -or $now -ne $Code.Sha) { Stop-Release 'The code could not be copied to the build folder.' "Restart the PC, rename the folder $BuildDir if it exists, then run again." }
  # Git must ignore the 3 private files there, or they are not copied
  foreach ($f in '.env', 'android/key.properties', 'android/app/google-services.json') {
    if ($null -eq (Get-ToolText $git @('-C', $BuildDir, 'check-ignore', $f))) { Stop-Release "Git does not ignore $f." 'Do not go on: the file could become public. Ask somebody to repair .gitignore.' }
    Copy-Item -LiteralPath (Join-Path $Secret.Dir $f) -Destination (Join-Path $BuildDir $f) -Force
  }
  $env:KS_FILE = $Secret.Store   # android/app/build.gradle.kts reads it first
  Write-Good 'ready'
}

function Invoke-Build($Tools, $Ver, $Secret) {
  $stamp = Get-Date -Format 'yyyyMMdd_HHmm'
  Write-Step '7. Quick test (about 5 to 10 minutes)'
  $log = Join-Path $LogDir "pubget_$stamp.log"
  $rc = Invoke-Tool $Tools.Flutter @('pub', 'get', '--enforce-lockfile') $BuildDir $log 15 'getting the parts'
  if ($rc -ne 0) { $rc = Invoke-Tool $Tools.Flutter @('pub', 'get', '--enforce-lockfile', '--offline') $BuildDir "$log.offline.log" 15 'getting the parts (offline)' }
  if ($rc -ne 0) { Stop-FromLog $log $rc 'Getting the parts of the app' }
  $log = Join-Path $LogDir "test_$stamp.log"
  $rc = Invoke-Tool $Tools.Flutter @('test', $QuickTest) $BuildDir $log 25 'testing'
  if ($rc -ne 0) { Stop-FromLog $log $rc 'The quick test' }
  Write-Good 'the switches work'

  Write-Step '8. Building (about 1 hour; you can leave the PC, do not close this window)'
  $aab = Join-Path $BuildDir 'build\app\outputs\bundle\release\app-release.aab'
  if (Test-Path $aab) { Remove-Item -LiteralPath $aab -Force }
  $log = Join-Path $LogDir "build_$stamp.log"
  $rc = Invoke-Tool $Tools.Flutter (@('build', 'appbundle', '--release', '--build-name', $Ver.Name, '--build-number', "$($Ver.Code)") + $Defines) $BuildDir $log $MaxBuildMinutes 'building'
  if ($rc -ne 0 -or -not (Test-Path $aab)) { Stop-FromLog $log $rc 'The build' }
  Write-Good 'built'

  Write-Step '9. Checking the file'
  Test-Bundle $aab $Ver.Code $Ver.Name (Join-Path $Secret.Dir '.env') $Tools.Java
  $out = Join-Path $OutDir "kampuslink-$($Ver.Name)+$($Ver.Code).aab"
  if (Test-Path $out) { Stop-Release "$out already exists." 'Run again: the next number is taken.' }
  Copy-Item -LiteralPath $aab -Destination $out
  if ((Get-FileHash -LiteralPath $aab).Hash -ne (Get-FileHash -LiteralPath $out).Hash) {
    Remove-Item -LiteralPath $out -Force
    Stop-Release 'The copy of the file is damaged.' 'Check the free space on C:, then run again.'
  }
  Set-Content -LiteralPath $NumberFile -Value "$($Ver.Code)" -Encoding ASCII
  return $out
}

# ---------------------------------------------------------------- start
if ($MyInvocation.InvocationName -eq '.') { return }   # loaded by release_test.ps1
$lock = New-Object Threading.Mutex($false, 'Global\FhemtRelease')
$owned = $false
$exit = 1
try {
  try { $owned = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
  if (-not $owned) { Stop-Release 'A release is already running in another window.' 'Wait for it, or close that window first.' }
  Write-Host 'Fhemt release' -ForegroundColor White
  if ($VerifyFile) {
    if (-not (Test-Path -LiteralPath $VerifyFile)) { Stop-Release "The file $VerifyFile is not there." 'Check the name.' }
    $j = Find-Java
    if (-not $j) { Stop-Release 'Java is not found.' 'Install Android Studio, then run again.' }
    Write-Step 'Checking the file'
    Test-Bundle (Resolve-Path -LiteralPath $VerifyFile).ProviderPath 0 '' '' $j
    Write-Host ''; Write-Host 'The file is good.' -ForegroundColor Green
    $exit = 0
  } else {
    if (-not $CheckOnly) { [FhemtAwake]::On(); $null = New-Item -ItemType Directory -Force -Path $LogDir }
    Test-Computer
    $tools = Test-Tools
    $secret = Test-Secrets
    $code = Get-Code $tools.Git
    $ver = Get-Version
    if ($CheckOnly) {
      Write-Host ''
      if ($script:Problems) { Write-Host "$($script:Problems) thing(s) to repair before the real build (see STOP above). Nothing was changed." -ForegroundColor Red }
      else { Write-Host 'Everything is ready for the real build. Nothing was changed.' -ForegroundColor Green; $exit = 0 }
    } else {
      Update-BuildFolder $tools $code $secret
      $out = Invoke-Build $tools $ver $secret
      Write-Host ''
      Write-Host 'DONE. Upload this file to Play Console:' -ForegroundColor Green
      Write-Host "   $out" -ForegroundColor White
      Write-Host ''
      Write-Host 'Next step: Play Console > Fhemt > Internal testing > Create new release > Upload.'
      Write-Host 'Then follow docs\claude\RELEASE_FOR_FOUNDER.md, part 2.'
      Write-Host 'Only when it is on Production at 100 %, this SQL line shows the "new version" card:'
      Write-Host "   insert into public.app_config (key, value) values ('latest_build', '$($ver.Code)'::jsonb) on conflict (key) do update set value = excluded.value, updated_at = now();"
      Write-Host 'Turn 360 Total Security on again.'
      Start-Process explorer.exe "/select,`"$out`""
      $exit = 0
    }
  }
} catch {
  $x = $_.Exception
  Write-Host ''
  if ($x -is [ReleaseStop]) {
    Write-Host "STOPPED: $($x.Message)" -ForegroundColor Red
    Write-Host "What to do: $($x.Todo)" -ForegroundColor Yellow
  } else {
    Write-Host "STOPPED: something unexpected happened (line $($_.InvocationInfo.ScriptLineNumber): $($x.Message))" -ForegroundColor Red
    Write-Host 'What to do: restart the PC and double-click release.cmd again. If it happens twice, send a photo of this window to whoever helps you.' -ForegroundColor Yellow
  }
} finally {
  [FhemtAwake]::Off()
  Remove-Item Env:\KS_FILE -ErrorAction SilentlyContinue
  if ($owned) { $lock.ReleaseMutex() }
  $lock.Dispose()
}
exit $exit
