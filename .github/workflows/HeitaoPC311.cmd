@echo off
setlocal
set "HEITAO_SELF=%~f0"
set "HEITAO_MODE=%~1"
if not defined HEITAO_MODE set "HEITAO_MODE=install"
powershell.exe -NoLogo -NoProfile -STA -Command "$s=[IO.File]::ReadAllText($env:HEITAO_SELF);$m='#'+'--HEITAO-PS--';$p=$s.IndexOf($m);if($p -lt 0){throw 'Missing payload'};& ([scriptblock]::Create($s.Substring($p+$m.Length))) $env:HEITAO_MODE"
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
  $old=@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object {$_.ProcessId -ne $PID -and $_.CommandLine -match 'HEITAO_SELF' -and $_.CommandLine -match 'HEITAO-PS' -and $_.SessionId -eq (Get-Process -Id $PID).SessionId})
  if($old.Count){
    if((Read-Host 'Old Heitao assistant found. Stop it and upgrade? [Y/N]') -notmatch '^[yY]$'){exit 0}
    foreach($p0 in $old){Stop-Process -Id $p0.ProcessId -ErrorAction Stop}
    Start-Sleep -Milliseconds 600
  }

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
  $lnk.TargetPath=$env:ComSpec; $lnk.Arguments='/c ""'+$installed+'" run"'; $lnk.WindowStyle=1; $lnk.Save()
  Write-Host 'Keep PC awake on AC power, turn off screen after 5 minutes? [Y/N]'
  if((Read-Host) -match '^[yY]$') { & powercfg.exe /change standby-timeout-ac 0; & powercfg.exe /change hibernate-timeout-ac 0; & powercfg.exe /change monitor-timeout-ac 5 }
}
$mutex=New-Object Threading.Mutex($false,'Local\HeitaoPC18761')
try{$acquired=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$acquired=$true}
if(-not $acquired){Write-Host 'Already running. Open the existing Heitao window, press P to pair.'; Read-Host 'Press Enter'; exit 0}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class HeitaoNative {
 [DllImport("user32.dll", SetLastError=true)] static extern IntPtr SendMessageTimeout(IntPtr h,uint m,UIntPtr w,IntPtr l,uint f,uint t,out UIntPtr r);
 [DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags);
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h,int cmd);
 [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h,uint m,UIntPtr w,IntPtr l);
 [DllImport("user32.dll")] static extern void mouse_event(uint flags,uint dx,uint dy,uint data,UIntPtr extra);
 [DllImport("user32.dll")] static extern void keybd_event(byte key,byte scan,uint flags,UIntPtr extra);
 [DllImport("user32.dll")] public static extern bool LockWorkStation();
 [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 public static int ForegroundPid(){uint pid;GetWindowThreadProcessId(GetForegroundWindow(),out pid);return (int)pid;}
 public static void Screen(bool on){if(on){mouse_event(1,1,0,0,UIntPtr.Zero);mouse_event(1,unchecked((uint)-1),0,0,UIntPtr.Zero);}else{if(!PostMessage(new IntPtr(0xffff),0x112,new UIntPtr(0xf170),new IntPtr(2))) throw new Exception("Monitor request failed");}}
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

Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Drawing
$names=@{
 douyin=@('Douyin',([string][char]0x6296+[char]0x97f3));
 doubao=@('Doubao',([string][char]0x8c46+[char]0x5305));
 music=@('cloudmusic','NetEase Cloud Music',(-join ([char[]]@(0x7f51,0x6613,0x4e91,0x97f3,0x4e50))))
}
$sites=@{douyin='https://www.douyin.com/';doubao='https://www.doubao.com/';music='https://music.163.com/'}
function NormalizeName([string]$n){return (($n.Trim().ToLowerInvariant()) -replace '[\s_-]','')}
function FindShortcut([string[]]$aliases){
 $wanted=@($aliases | ForEach-Object {NormalizeName $_})
 $dirs=@([Environment]::GetFolderPath('DesktopDirectory'),[Environment]::GetFolderPath('CommonDesktopDirectory'),[Environment]::GetFolderPath('Programs'),[Environment]::GetFolderPath('CommonPrograms'))
 $shell=New-Object -ComObject WScript.Shell
 foreach($dir in $dirs){
  if(!$dir -or !(Test-Path -LiteralPath $dir)){continue}
  $links=@(Get-ChildItem -LiteralPath $dir -Filter '*.lnk' -File -Recurse -ErrorAction SilentlyContinue | Where-Object {(NormalizeName $_.BaseName) -in $wanted})
  foreach($link in $links){
   $sc=$shell.CreateShortcut($link.FullName);$target=$sc.TargetPath
   if($target -and [IO.Path]::GetExtension($target) -ieq '.exe' -and (Test-Path -LiteralPath $target) -and [IO.Path]::GetFileNameWithoutExtension($target) -notin @('cmd','powershell','pwsh','wscript','cscript','mshta','rundll32','regsvr32','msiexec')){return $link.FullName}
  }
 }
 return $null
}
function FindAppWindow([string[]]$aliases){
 $wanted=@($aliases | ForEach-Object {NormalizeName $_})
 foreach($p in (Get-Process -ErrorAction SilentlyContinue | Where-Object {$_.MainWindowHandle -ne 0})){
  if((NormalizeName $p.ProcessName) -in $wanted -or (NormalizeName $p.MainWindowTitle) -in $wanted){return $p}
 }
 return $null
}
function FocusApp($p){
 [HeitaoNative]::ShowWindowAsync($p.MainWindowHandle,9)|Out-Null
 [HeitaoNative]::SetForegroundWindow($p.MainWindowHandle)|Out-Null
 Start-Sleep -Milliseconds 150
 return ([HeitaoNative]::ForegroundPid() -eq $p.Id)
}
function OpenKnownApp([string]$kind){
 $aliases=$names[$kind];$p=FindAppWindow $aliases
 if($p -and (FocusApp $p)){return 'Existing application focused'}
 $link=FindShortcut $aliases
 if($link){Start-Process -FilePath $link;return 'Installed application launch requested'}
 Start-Process $sites[$kind];return 'Website launch requested; no matching installed shortcut found'
}
function OpenNamedApp([string]$name){
 foreach($k in $names.Keys){if((NormalizeName $name) -in @($names[$k] | ForEach-Object {NormalizeName $_})){return (OpenKnownApp $k)}}
 $p=FindAppWindow @($name);if($p -and (FocusApp $p)){return 'Existing application focused'}
 $link=FindShortcut @($name);if($link){Start-Process -FilePath $link;return 'Installed application launch requested'}
 throw 'No exact matching desktop or Start menu shortcut; use its displayed name'
}
function FindNamedEdit($p,[string]$kind){
 $rootEl=[Windows.Automation.AutomationElement]::FromHandle($p.MainWindowHandle)
 $cond=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ControlTypeProperty,[Windows.Automation.ControlType]::Edit)
 $items=$rootEl.FindAll([Windows.Automation.TreeScope]::Descendants,$cond)
 $labels=if($kind -eq 'douyin'){ @('Search',(-join ([char[]]@(0x641c,0x7d22)))) }else{ @('Message','Ask anything','Type a message',(-join ([char[]]@(0x53d1,0x9001,0x6d88,0x606f))),(-join ([char[]]@(0x8f93,0x5165,0x95ee,0x9898)))) }
 $found=@(foreach($el in $items){if(!$el.Current.IsPassword -and $el.Current.IsEnabled -and !$el.Current.IsOffscreen -and $el.Current.Name -in $labels){$el}})
 if($found.Count -eq 1){return $found[0]}
 return $null
}
function AppQuery([string]$kind,[string]$value){
 $p=FindAppWindow $names[$kind]
 if(!$p){$link=FindShortcut $names[$kind];if($link){Start-Process -FilePath $link;for($i=0;$i -lt 10 -and !$p;$i++){Start-Sleep -Milliseconds 500;$p=FindAppWindow $names[$kind]}}}
 if($p -and (FocusApp $p)){
  $el=FindNamedEdit $p $kind
  if($el){
   $vp=$null
   if($el.TryGetCurrentPattern([Windows.Automation.ValuePattern]::Pattern,[ref]$vp) -and !$vp.Current.IsReadOnly){
    $el.SetFocus();$vp.SetValue($value)
    if($vp.Current.Value -eq $value -and [HeitaoNative]::ForegroundPid() -eq $p.Id){
     # Do not press Enter into an unverified control; require focus still be on this element.
     $focused=[Windows.Automation.AutomationElement]::FocusedElement
     if($el.Equals($focused)){[HeitaoNative]::Key(13);return 'Query entered in identified application field and Enter sent; results not verified'}
    }
    return 'Query entered; submission not verified'
   }
  }
 }
 if($kind -eq 'douyin'){Start-Process ('https://www.douyin.com/search/'+[Uri]::EscapeDataString($value));return 'Douyin web search requested; results not verified'}
 Start-Process $sites[$kind];return 'Doubao opened; no uniquely identified input field, question NOT submitted'
}
function AutoNote([string]$value){
 $folder=Join-Path $root 'Notes';New-Item -ItemType Directory -Force -Path $folder|Out-Null
 $file=Join-Path $folder (([DateTime]::Now.ToString('yyyyMMdd-HHmmss'))+'-'+(RandomHex 4)+'.txt')
 [IO.File]::WriteAllText($file,$value,[Text.UTF8Encoding]::new($true));Start-Process notepad.exe -ArgumentList ('"'+$file+'"');return 'Text saved to a new note and Notepad launch requested'
}
function SaveScreenshot {
 $folder=Join-Path $root 'Screenshots';New-Item -ItemType Directory -Force -Path $folder|Out-Null
 $bounds=[Windows.Forms.SystemInformation]::VirtualScreen
 $bmp=New-Object Drawing.Bitmap($bounds.Width,$bounds.Height);$g=[Drawing.Graphics]::FromImage($bmp)
 try{$g.CopyFromScreen($bounds.Location,[Drawing.Point]::Empty,$bounds.Size);$file=Join-Path $folder (([DateTime]::Now.ToString('yyyyMMdd-HHmmss'))+'-'+(RandomHex 4)+'.png');$bmp.Save($file,[Drawing.Imaging.ImageFormat]::Png)}finally{$g.Dispose();$bmp.Dispose()}
 return 'Screenshot saved locally under HeitaoPC/Screenshots; not sent or analyzed'
}

function ExecuteAction([string]$act){
 switch -CaseSensitive ($act){
 'status' {return 'online'}
 'screen_on' {[HeitaoNative]::Screen($true);return 'screen wake requested; does not unlock Windows'}
 'screen_off' {if([HeitaoNative]::SetThreadExecutionState([uint32]2147483649) -eq 0){throw 'Cannot keep system awake'};[HeitaoNative]::Screen($false);return 'monitor off requested; no sleep or lock command sent'}
 'lock' {if([HeitaoNative]::LockWorkStation()){return 'lock requested'};throw 'lock failed'}
 'volume_up' {[HeitaoNative]::Key(0xaf);return 'volume up requested'}
 'volume_down' {[HeitaoNative]::Key(0xae);return 'volume down requested'}
 'mute' {[HeitaoNative]::Key(0xad);return 'mute toggled'}
 'browser' {Start-Process 'https://www.bing.com/';return 'browser launch requested'}
 'douyin' {return (OpenKnownApp 'douyin')}
 'doubao' {return (OpenKnownApp 'doubao')}
 'music' {return (OpenKnownApp 'music')}
 'media_toggle' {[HeitaoNative]::Key(0xb3);return 'Media play/pause key sent'}
 'media_next' {[HeitaoNative]::Key(0xb0);return 'Media next key sent'}
 'media_previous' {[HeitaoNative]::Key(0xb1);return 'Media previous key sent'}
 'notepad' {Start-Process notepad.exe;return 'Notepad launch requested'}
 'downloads' {Start-Process explorer.exe -ArgumentList 'shell:Downloads';return 'Downloads folder launch requested'}
 'documents' {Start-Process explorer.exe -ArgumentList 'shell:Personal';return 'Documents folder launch requested'}
 'desktop' {Start-Process explorer.exe -ArgumentList 'shell:Desktop';return 'Desktop folder launch requested'}
 'screenshot' {return (SaveScreenshot)}
 'calculator' {Start-Process calc.exe;return 'Calculator launch requested'}
 'shutdown' {& shutdown.exe /s /t 0 2>$null | Out-Null; if($LASTEXITCODE -ne 0){throw 'shutdown failed'};return 'shutdown requested'}
 'restart' {& shutdown.exe /r /t 0 2>$null | Out-Null; if($LASTEXITCODE -ne 0){throw 'restart failed'};return 'restart requested'}
 default {throw 'unsupported action'}
 }
}
# shutdown /t >0 implies /f on Windows. Use a local timer instead, no force.
$pending=''; $due=[DateTime]::MaxValue
$typing=''; $typeExpiry=[DateTime]::MinValue; $typeDue=[DateTime]::MaxValue
function DecodeText([string]$hex){
 if($hex.Length -gt 1024 -or $hex.Length % 2 -ne 0 -or $hex -cnotmatch '^[0-9a-f]+$'){throw 'Invalid text encoding'}
 $bytes=New-Object byte[] ($hex.Length/2)
 for($i=0;$i -lt $bytes.Length;$i++){$bytes[$i]=[Convert]::ToByte($hex.Substring($i*2,2),16)}
 $value=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
 if($value -match '[\x00-\x1f\x7f-\x9f\u2028\u2029]'){throw 'Only ordinary single-line text allowed'}
 return $value
}
function PasteApproved([string]$value){
 $proc=Get-Process -Id ([HeitaoNative]::ForegroundPid()) -ErrorAction Stop
 if($proc.ProcessName -notin @('notepad','WINWORD','wps','msedge','chrome','firefox')){throw 'Paste canceled: foreground app is not an allowed editor/browser'}
 [Windows.Forms.Clipboard]::SetText($value)
 [Windows.Forms.SendKeys]::SendWait('^v')
 Write-Host 'Paste requested. Verify the text in the selected field.'
}
$l=New-Object Net.HttpListener; $l.Prefixes.Add('http://+:18761/heitao/'); $l.Start()
$task=$l.GetContextAsync()
Write-Host 'Heitao PC 3.11 running. P = pair; T = approve text; C = cancel; Q = stop.' -ForegroundColor Green
if($Mode -eq 'install' -or !$script:key){PairMode}
try {
 while($l.IsListening){
  if([Console]::KeyAvailable){$k=[Console]::ReadKey($true).Key; if($k -eq 'P'){PairMode};if($k -eq 'C'){$pending='';$typing='';$typeDue=[DateTime]::MaxValue;Write-Host 'Canceled.'};if($k -eq 'T' -and $typing -and [DateTime]::UtcNow -lt $typeExpiry){$typeDue=[DateTime]::UtcNow.AddSeconds(5);Write-Host 'Click the intended non-password text box within 5 seconds. No Enter will be sent.'};if($k -eq 'Q'){break}}
  if($typing -and [DateTime]::UtcNow -ge $typeExpiry){$typing='';$typeDue=[DateTime]::MaxValue}
  if($typing -and [DateTime]::UtcNow -ge $typeDue){$v=$typing;$typing='';$typeDue=[DateTime]::MaxValue;try{PasteApproved $v}catch{Write-Host $_}}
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
   if($act -cmatch '^(type|search|music_search|open_app|douyin_search|doubao_ask|note):([0-9a-f]+)$'){
    $kind=$Matches[1];$value=DecodeText $Matches[2]
    if($kind -eq 'open_app'){Reply $ctx 200 (OpenNamedApp $value);continue}
    if($kind -eq 'douyin_search'){Reply $ctx 200 (AppQuery 'douyin' $value);continue}
    if($kind -eq 'doubao_ask'){Reply $ctx 200 (AppQuery 'doubao' $value);continue}
    if($kind -eq 'note'){Reply $ctx 200 (AutoNote $value);continue}
    if($kind -eq 'type'){
     if($typing){Reply $ctx 409 'Another text request is pending; press C to cancel';continue}
     $typing=$value;$typeExpiry=$now.AddSeconds(60);$typeDue=[DateTime]::MaxValue
     Write-Host 'TEXT REQUEST (review, never use password or command fields):' -ForegroundColor Yellow
     Write-Host $value;Write-Host 'Press T to approve, then click intended text box within 5 seconds; C cancels. Clipboard will change.'
     Reply $ctx 200 'Text queued, NOT typed. User must press T on PC and select a non-password text box within 5 seconds.';continue
    }
    if($kind -eq 'music_search'){$value=$value+' music site:music.163.com'}
    Start-Process ('https://www.bing.com/search?q='+[Uri]::EscapeDataString($value));Reply $ctx 200 'Search page launch requested; playback and results not verified';continue
   }
   if($act -ceq 'shutdown' -or $act -ceq 'restart'){$pending=$act;$due=$now.AddSeconds(30);Write-Host "$act scheduled in 30 seconds. Press C to cancel (or send cancel).";Reply $ctx 200 "$act scheduled in 30 seconds; not yet completed";continue}
   if($act -ceq 'cancel'){$pending='';Reply $ctx 200 'pending shutdown/restart canceled';continue}
   Reply $ctx 200 (ExecuteAction $act)
  }catch{try{Reply $ctx 500 'action failed'}catch{};Write-Host $_}
 }
}finally{$l.Stop();$l.Close();[HeitaoNative]::SetThreadExecutionState([uint32]2147483648)|Out-Null;$mutex.ReleaseMutex();$mutex.Dispose()}
