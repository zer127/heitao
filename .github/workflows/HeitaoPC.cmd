@echo off
setlocal
set "HEITAO_SELF=%~f0"
set "HEITAO_MODE=%~1"
if not defined HEITAO_MODE set "HEITAO_MODE=install"
powershell.exe -NoLogo -NoProfile -Command "$s=[IO.File]::ReadAllText($env:HEITAO_SELF);$m='#'+'--HEITAO-PS--';$p=$s.IndexOf($m);if($p -lt 0){throw 'Missing payload'};& ([scriptblock]::Create($s.Substring($p+$m.Length))) $env:HEITAO_MODE"
if errorlevel 1 pause
exit /b
#--HEITAO-PS--
param([string]$Mode='install')
$ErrorActionPreference='Stop'
$root=Join-Path $env:LOCALAPPDATA 'HeitaoPC'
$installed=Join-Path $root 'HeitaoPC.cmd'
$port=18761
function RandomHex([int]$n) { $b=New-Object byte[] $n; $r=[Security.Cryptography.RandomNumberGenerator]::Create(); try {$r.GetBytes($b)} finally {$r.Dispose()}; return ([BitConverter]::ToString($b)).Replace('-','').ToLowerInvariant() }
function ToHex([byte[]]$b) { return ([BitConverter]::ToString($b)).Replace('-','').ToLowerInvariant() }
function EqualFixed([string]$a,[string]$b) { if($a.Length -ne $b.Length){return $false}; $d=0; for($i=0;$i -lt $a.Length;$i++){$d=$d -bor ([int]$a[$i] -bxor [int]$b[$i])}; return ($d -eq 0) }
if($Mode -eq 'install') {
  New-Item -ItemType Directory -Force -Path $root | Out-Null
  if($env:HEITAO_SELF -ne $installed){Copy-Item -LiteralPath $env:HEITAO_SELF -Destination $installed -Force}
  $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
  $admin=@"
`$ErrorActionPreference='Stop'
& netsh.exe http add urlacl url=http://+:18761/heitao/ sddl=D:(A;;GX;;;$sid)
if (`$LASTEXITCODE -ne 0) { & netsh.exe http show urlacl url=http://+:18761/heitao/; if (`$LASTEXITCODE -ne 0) {exit 1} }
if(-not (Get-NetFirewallRule -Name HeitaoPC18761 -ErrorAction SilentlyContinue)){New-NetFirewallRule -Name HeitaoPC18761 -DisplayName 'Heitao PC local control' -Direction Inbound -Action Allow -Protocol TCP -LocalPort 18761 -RemoteAddress LocalSubnet -Profile Any | Out-Null}
"@
  # Quote the SDDL as a single native argument in PowerShell.
  $admin=$admin.Replace("sddl=D:(A;;GX;;;$sid)","'sddl=D:(A;;GX;;;$sid)'")
  $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($admin))
  $p=Start-Process powershell.exe -Verb RunAs -ArgumentList @('-NoProfile','-EncodedCommand',$encoded) -Wait -PassThru
  if($p.ExitCode -ne 0){throw 'Firewall or HTTP setup failed.'}
  $w=New-Object -ComObject WScript.Shell
  $lnk=$w.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Startup')) 'HeitaoPC.lnk'))
  $lnk.TargetPath=$env:ComSpec; $lnk.Arguments='/c ""'+$installed+'" run"'; $lnk.WindowStyle=7; $lnk.Save()
  Write-Host 'Keep PC awake on AC power, turn off screen after 5 minutes? [Y/N]'
  if((Read-Host) -match '^[yY]$') { & powercfg.exe /change standby-timeout-ac 0; & powercfg.exe /change hibernate-timeout-ac 0; & powercfg.exe /change monitor-timeout-ac 5 }
}
$mutex=New-Object Threading.Mutex($false,'Local\HeitaoPC18761')
if(-not $mutex.WaitOne(0)){Write-Host 'Already running. Open the existing Heitao window, press P to pair.'; Read-Host 'Press Enter'; exit 0}
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class HeitaoNative {
 [DllImport("user32.dll", SetLastError=true)] static extern IntPtr SendMessageTimeout(IntPtr h,uint m,UIntPtr w,IntPtr l,uint f,uint t,out UIntPtr r);
 [DllImport("user32.dll")] static extern void mouse_event(uint flags,uint dx,uint dy,uint data,UIntPtr extra);
 [DllImport("user32.dll")] static extern void keybd_event(byte key,byte scan,uint flags,UIntPtr extra);
 [DllImport("user32.dll")] public static extern bool LockWorkStation();
 public static void Screen(bool on){UIntPtr r; SendMessageTimeout(new IntPtr(0xffff),0x112,new UIntPtr(0xf170),new IntPtr(on?-1:2),2,1000,out r); if(on){mouse_event(1,1,0,0,UIntPtr.Zero);mouse_event(1,unchecked((uint)-1),0,0,UIntPtr.Zero);}}
 public static void Key(byte k){keybd_event(k,0,0,UIntPtr.Zero);keybd_event(k,0,2,UIntPtr.Zero);}
}
'@
$keyPath=Join-Path $root 'key.txt'
$script:key=''
if(Test-Path $keyPath){try{$secure=ConvertTo-SecureString ((Get-Content -LiteralPath $keyPath -Raw).Trim());$ptr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure);try{$script:key=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)}finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)}}catch{$script:key=''}}
if($script:key -notmatch '^[0-9a-f]{64}$'){$script:key=''}
$script:code=''; $script:until=[DateTime]::MinValue; $script:tries=0; $nonces=@{}
function PairMode { $script:code=([Convert]::ToUInt32((RandomHex 4),16)%90000000+10000000).ToString(); $script:until=[DateTime]::UtcNow.AddMinutes(5); $script:tries=0; Write-Host "PAIR CODE: $script:code (5 minutes)" -ForegroundColor Yellow; Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object {$_.IPAddress -like '192.168.*' -or $_.IPAddress -like '10.*'} | ForEach-Object {Write-Host ($_.InterfaceAlias+' : '+$_.IPAddress)} }
function Reply($ctx,[int]$status,[string]$body){$b=[Text.Encoding]::UTF8.GetBytes($body);$ctx.Response.StatusCode=$status;$ctx.Response.ContentType='text/plain; charset=utf-8';$ctx.Response.ContentLength64=$b.Length;try{$ctx.Response.OutputStream.Write($b,0,$b.Length)}finally{$ctx.Response.Close()}}
function ExecuteAction([string]$act){
 switch -CaseSensitive ($act){
 'status' {return 'online'}
 'screen_on' {[HeitaoNative]::Screen($true);return 'screen wake requested; does not unlock Windows'}
 'screen_off' {[HeitaoNative]::Screen($false);return 'screen off requested'}
 'lock' {if([HeitaoNative]::LockWorkStation()){return 'lock requested'};throw 'lock failed'}
 'volume_up' {[HeitaoNative]::Key(0xaf);return 'volume up requested'}
 'volume_down' {[HeitaoNative]::Key(0xae);return 'volume down requested'}
 'mute' {[HeitaoNative]::Key(0xad);return 'mute toggled'}
 'browser' {Start-Process 'https://www.bing.com/';return 'browser launch requested'}
 'notepad' {Start-Process notepad.exe;return 'Notepad launch requested'}
 'calculator' {Start-Process calc.exe;return 'Calculator launch requested'}
 'shutdown' {& shutdown.exe /s /t 0 2>$null | Out-Null; if($LASTEXITCODE -ne 0){throw 'shutdown failed'};return 'shutdown requested'}
 'restart' {& shutdown.exe /r /t 0 2>$null | Out-Null; if($LASTEXITCODE -ne 0){throw 'restart failed'};return 'restart requested'}
 default {throw 'unsupported action'}
 }
}
# shutdown /t >0 implies /f on Windows. Use a local timer instead, no force.
$pending=''; $due=[DateTime]::MaxValue
$l=New-Object Net.HttpListener; $l.Prefixes.Add('http://+:18761/heitao/'); $l.Start()
$task=$l.GetContextAsync()
Write-Host 'Heitao PC assistant running. P = new pairing code; Q = stop.' -ForegroundColor Green
if($Mode -eq 'install' -or !$script:key){PairMode}
try {
 while($l.IsListening){
  if([Console]::KeyAvailable){$k=[Console]::ReadKey($true).Key; if($k -eq 'P'){PairMode};if($k -eq 'C'){$pending='';Write-Host 'Canceled.'};if($k -eq 'Q'){break}}
  if($pending -and [DateTime]::UtcNow -ge $due){$a=$pending;$pending='';try{ExecuteAction $a | Out-Null}catch{Write-Host $_}}
  if(!$task.Wait(100)){continue}
  $ctx=$task.Result; $task=$l.GetContextAsync()
  try {
   $r=$ctx.Request; $path=$r.Url.AbsolutePath; $now=[DateTime]::UtcNow
   if($r.HttpMethod -ne 'POST' -or $r.ContentLength64 -gt 0){Reply $ctx 405 'POST without body required';continue}
   if($path -ceq '/heitao/pair'){
    if(!$script:code -or $now -gt $script:until -or $script:tries -ge 5){Reply $ctx 403 'pairing closed';continue}
    $script:tries++
    if(!(EqualFixed ([string]$r.Headers['X-Heitao-Code']) $script:code)){Reply $ctx 403 'wrong pairing code';continue}
    $new=RandomHex 32
    (ConvertTo-SecureString $new -AsPlainText -Force | ConvertFrom-SecureString) | Set-Content -LiteralPath $keyPath -Encoding ASCII
    $script:key=$new;$script:code='';$nonces.Clear();Reply $ctx 200 $new;Write-Host 'Paired successfully.';continue
   }
   if(!$script:key){Reply $ctx 403 'not paired';continue}
   if($path -ceq '/heitao/challenge'){
    foreach($n in @($nonces.Keys)){if($nonces[$n].expires -lt $now){$nonces.Remove($n)}}
    if($nonces.Count -ge 32){Reply $ctx 429 'try later';continue}
    $n=RandomHex 16;$nonces[$n]=@{expires=$now.AddSeconds(20);ip=$r.RemoteEndPoint.Address.ToString()};Reply $ctx 200 $n;continue
   }
   if($path -cne '/heitao/action'){Reply $ctx 404 'unknown path';continue}
   $nonce=[string]$r.Headers['X-Heitao-Nonce'];$act=[string]$r.Headers['X-Heitao-Action'];$sig=[string]$r.Headers['X-Heitao-Signature']
   if(!$nonces.ContainsKey($nonce)){Reply $ctx 403 'invalid challenge';continue}
   $entry=$nonces[$nonce];$nonces.Remove($nonce)
   if($entry.expires -lt $now -or $entry.ip -ne $r.RemoteEndPoint.Address.ToString()){Reply $ctx 403 'expired challenge';continue}
   $hm=[Security.Cryptography.HMACSHA256]::new([Text.Encoding]::ASCII.GetBytes($script:key));try{$expected=ToHex ($hm.ComputeHash([Text.Encoding]::ASCII.GetBytes($nonce+':'+$act)))}finally{$hm.Dispose()}
   if(!(EqualFixed $sig $expected)){Reply $ctx 403 'authentication failed';continue}
   if($act -ceq 'shutdown' -or $act -ceq 'restart'){$pending=$act;$due=$now.AddSeconds(30);Write-Host "$act scheduled in 30 seconds. Press C to cancel (or send cancel).";Reply $ctx 200 "$act scheduled in 30 seconds; not yet completed";continue}
   if($act -ceq 'cancel'){$pending='';Reply $ctx 200 'pending shutdown/restart canceled';continue}
   Reply $ctx 200 (ExecuteAction $act)
  }catch{try{Reply $ctx 500 'action failed'}catch{};Write-Host $_}
 }
}finally{$l.Stop();$l.Close();$mutex.ReleaseMutex();$mutex.Dispose()}
