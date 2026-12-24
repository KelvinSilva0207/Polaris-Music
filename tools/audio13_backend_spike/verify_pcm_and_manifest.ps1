param(
  [Parameter(Mandatory=$true)][string]$DllPath,
  [string]$WorkDir = (Join-Path $env:TEMP 'audio12_verify'),
  [string]$JsonOut = ''
)
$ErrorActionPreference = 'Stop'
if (!(Test-Path $DllPath)) { throw "DLL no encontrada: $DllPath" }
New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
if ($JsonOut -eq '') { $JsonOut = Join-Path $WorkDir 'pcm_report.json' }
$dll = [IO.Path]::GetFullPath($DllPath).Replace('\','/')

Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices; using System.Text;
public static class A12Mpv {
  [DllImport("$dll", CallingConvention=CallingConvention.Cdecl)] public static extern IntPtr mpv_create();
  [DllImport("$dll", CallingConvention=CallingConvention.Cdecl)] public static extern int mpv_initialize(IntPtr ctx);
  [DllImport("$dll", CallingConvention=CallingConvention.Cdecl)] public static extern int mpv_set_option_string(IntPtr ctx, [MarshalAs(UnmanagedType.LPUTF8Str)] string name, [MarshalAs(UnmanagedType.LPUTF8Str)] string data);
  [DllImport("$dll", CallingConvention=CallingConvention.Cdecl)] public static extern int mpv_command(IntPtr ctx, IntPtr[] args);
  [DllImport("$dll", CallingConvention=CallingConvention.Cdecl)] public static extern int mpv_set_property_string(IntPtr ctx, [MarshalAs(UnmanagedType.LPUTF8Str)] string name, [MarshalAs(UnmanagedType.LPUTF8Str)] string data);
  [DllImport("$dll", CallingConvention=CallingConvention.Cdecl)] public static extern IntPtr mpv_get_property_string(IntPtr ctx, [MarshalAs(UnmanagedType.LPUTF8Str)] string name);
  [DllImport("$dll", CallingConvention=CallingConvention.Cdecl)] public static extern ulong mpv_client_api_version();
  [DllImport("$dll", CallingConvention=CallingConvention.Cdecl)] public static extern void mpv_terminate_destroy(IntPtr ctx);
  public static string S(IntPtr p){ if(p==IntPtr.Zero) return ""; int len=0; while(Marshal.ReadByte(p,len)!=0) len++; byte[] b=new byte[len]; Marshal.Copy(p,b,0,len); return Encoding.UTF8.GetString(b); }
  public static IntPtr U8(string s){ var b=Encoding.UTF8.GetBytes(s+"\0"); IntPtr p=Marshal.AllocHGlobal(b.Length); Marshal.Copy(b,0,p,b.Length); return p; }
}
"@

function Cmd($ctx,[string[]]$cmd){ $ptrs=@(); foreach($c in $cmd){ $ptrs += [A12Mpv]::U8($c) }; $arr=New-Object IntPtr[] $ptrs.Count; for($i=0;$i -lt $ptrs.Count;$i++){ $arr[$i]=$ptrs[$i] }; [A12Mpv]::mpv_command($ctx,$arr)|Out-Null; foreach($p in $ptrs){ [Runtime.InteropServices.Marshal]::FreeHGlobal($p) } }
function Prop($ctx,[string]$name){ return [A12Mpv]::S([A12Mpv]::mpv_get_property_string($ctx,$name)) }
function MakeWav([string]$path,[double]$amp,[int]$sr=48000,[int]$ch=1){
  $n=$sr; $bw=New-Object System.IO.BinaryWriter([System.IO.File]::Open($path,[System.IO.FileMode]::Create))
  $dataLen=$n*$ch*2
  $bw.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $bw.Write([int](36+$dataLen))
  $bw.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt ')); $bw.Write([int]16)
  $bw.Write([Int16]1); $bw.Write([Int16]$ch); $bw.Write([int]$sr); $bw.Write([int]($sr*$ch*2))
  $bw.Write([Int16]($ch*2)); $bw.Write([Int16]16)
  $bw.Write([Text.Encoding]::ASCII.GetBytes('data')); $bw.Write([int]$dataLen)
  for($i=0;$i -lt $n;$i++){ $s=[Math]::Sin(2*[Math]::PI*440*$i/$sr)*$amp; if($s -gt 1){$s=1}; if($s -lt -1){$s=-1}; $v=[int16]([Math]::Round($s*32767)); for($c=0;$c -lt $ch;$c++){ $bw.Write($v) } }
  $bw.Close()
}
function Stats([string]$path){
  if(!(Test-Path $path)){ return [pscustomobject]@{ok=$false;format='missing';peak=0;rms=0;peak_dbfs=-999;rms_dbfs=-999;n=0} }
  $b=[IO.File]::ReadAllBytes($path); $fmt=[BitConverter]::ToInt16($b,20); $ch=[BitConverter]::ToInt16($b,22); $bits=[BitConverter]::ToInt16($b,34)
  $dataOff=44; for($i=12;$i -lt [Math]::Min($b.Length-8,400);$i++){ if($b[$i]-eq 100 -and $b[$i+1]-eq 97 -and $b[$i+2]-eq 116 -and $b[$i+3]-eq 97){ $dataOff=$i+8; break } }
  $max=0.0;$sum=0.0;$count=0
  if($bits -eq 16){ for($i=$dataOff;$i+1 -lt $b.Length;$i+=2){ $v=[double][BitConverter]::ToInt16($b,$i)/32767.0; $a=[Math]::Abs($v); if($a -gt $max){$max=$a}; $sum+=$v*$v; $count++ } }
  elseif($bits -eq 32 -and ($fmt -eq 3 -or $fmt -eq -2)){ for($i=$dataOff;$i+3 -lt $b.Length;$i+=4){ $v=[double][BitConverter]::ToSingle($b,$i); $a=[Math]::Abs($v); if($a -gt $max){$max=$a}; $sum+=$v*$v; $count++ } }
  else { return [pscustomobject]@{ok=$false;format="unsupported bits=$bits fmt=$fmt";peak=0;rms=0;peak_dbfs=-999;rms_dbfs=-999;n=0} }
  $rms=if($count -le 0){0}else{[Math]::Sqrt($sum/$count)}
  $pdb=if($max -le 0){-999}else{20*[Math]::Log10($max)}
  $rdb=if($rms -le 0){-999}else{20*[Math]::Log10($rms)}
  return [pscustomobject]@{ok=$true;format="bits=$bits fmt=$fmt ch=$ch";peak=[Math]::Round($max,5);rms=[Math]::Round($rms,5);peak_dbfs=[Math]::Round($pdb,3);rms_dbfs=[Math]::Round($rdb,3);n=$count}
}
function RunCase([string]$name,[string]$af,[string]$wav){
  $out=Join-Path $WorkDir ("case_$name.wav"); $log=Join-Path $WorkDir ("case_$name.log")
  foreach($f in @($out,$log)){ if(Test-Path $f){ Remove-Item $f -Force } }
  $ctx=[A12Mpv]::mpv_create()
  [A12Mpv]::mpv_set_option_string($ctx,'log-file',$log)|Out-Null
  [A12Mpv]::mpv_set_option_string($ctx,'msg-level','all=v')|Out-Null
  [A12Mpv]::mpv_set_option_string($ctx,'vo','null')|Out-Null
  [A12Mpv]::mpv_set_option_string($ctx,'ao','pcm')|Out-Null
  [A12Mpv]::mpv_set_option_string($ctx,'ao-pcm-file',$out)|Out-Null
  [A12Mpv]::mpv_set_option_string($ctx,'keep-open','no')|Out-Null
  [A12Mpv]::mpv_set_option_string($ctx,'video','no')|Out-Null
  [A12Mpv]::mpv_initialize($ctx)|Out-Null
  $rc=[A12Mpv]::mpv_set_property_string($ctx,'af',$af)
  $read=Prop $ctx 'af'
  Cmd $ctx @('loadfile',$wav,'replace')
  Start-Sleep -Milliseconds 2200
  [A12Mpv]::mpv_terminate_destroy($ctx)
  $st=Stats $out
  $logText=if(Test-Path $log){ Get-Content $log -Raw } else { '' }
  $errors=@(Get-Content $log | Select-String -Pattern "No such filter|Error parsing|Audio filter initialized failed|failed to configure filter graph" | ForEach-Object { $_.Line.Trim() })
  $parsed=@()
  foreach($m in [regex]::Matches($logText,'Parsed_([a-z0-9_]+)_\d+')){ $n=$m.Groups[1].Value -replace '^auto_',''; if($parsed -notcontains $n){ $parsed += $n } }
  return [pscustomobject]@{name=$name;af=$af;set_rc=$rc;af_read=$read;graph_errors=$errors;parsed=$parsed;stats=$st;log=$log}
}

$m48=Join-Path $WorkDir 'in_mono48.wav'; $m44=Join-Path $WorkDir 'in_mono44.wav'; $s48=Join-Path $WorkDir 'in_stereo48.wav'
MakeWav $m48 0.999 48000 1; MakeWav $m44 0.999 44100 1; MakeWav $s48 0.999 48000 2
$results=@()
$results += RunCase 'base_mono48' '' $m48
$results += RunCase 'base_mono44' '' $m44
$results += RunCase 'base_stereo48' '' $s48
$results += RunCase 'gain_pos_mono44' 'lavfi=[volume=12.00dB]' $m44
$results += RunCase 'gain_neg_stereo48' 'lavfi=[volume=-6.00dB]' $s48
$results += RunCase 'eq1_stereo48' 'lavfi=[equalizer=f=100:t=q:w=1:g=4.00]' $s48
$results += RunCase 'eq2_mono44' 'lavfi=[equalizer=f=100:t=q:w=1:g=4.00,equalizer=f=1000:t=q:w=1:g=-3.00]' $m44
$results += RunCase 'limiter_hot_stereo48' 'lavfi=[volume=12.00dB,alimiter=limit=0.89:level=0]' $s48
$results += RunCase 'combined_stereo48' 'lavfi=[volume=-2.00dB,equalizer=f=100:t=q:w=1:g=4.00,alimiter=limit=0.89:level=0]' $s48
$results += RunCase 'polaris_chain_mono48' 'lavfi=[volume=3.00dB,equalizer=f=60:t=q:w=1.0:g=2.0,equalizer=f=1000:t=q:w=1.0:g=-1.5,alimiter=limit=0.891251:level=disabled]' $m48
$results += RunCase 'manifest_all_filters' 'lavfi=[volume=-1.00dB,equalizer=f=100:t=q:w=1:g=1.00,bass=f=100:g=1.00:t=q:w=0.7,treble=f=4000:g=1.00:t=q:w=0.7,lowpass=f=12000,highpass=f=20,alimiter=limit=0.89:level=0]' $s48
$results += RunCase 'manifest_subharmonic' 'lavfi=[asplit=2[pm][sb];[sb]lowpass=f=120,volume=0.3,aresample=48000,asetrate=24000,atempo=2,aresample=48000[so];[pm][so]amix=inputs=2:duration=first:normalize=0,alimiter=limit=0.89:level=0]' $s48

# Hot af change + 2 independent contexts (crossfade-like)
$hotLog=Join-Path $WorkDir 'hot_and_two_players.log'; if(Test-Path $hotLog){ Remove-Item $hotLog -Force }
$c1=[A12Mpv]::mpv_create(); $c2=[A12Mpv]::mpv_create()
foreach($c in @($c1,$c2)){
  [A12Mpv]::mpv_set_option_string($c,'log-file',$hotLog)|Out-Null
  [A12Mpv]::mpv_set_option_string($c,'msg-level','all=v')|Out-Null
  [A12Mpv]::mpv_set_option_string($c,'vo','null')|Out-Null
  [A12Mpv]::mpv_set_option_string($c,'ao','null')|Out-Null
  [A12Mpv]::mpv_initialize($c)|Out-Null
}
$chain='lavfi=[volume=-2.00dB,equalizer=f=100:t=q:w=1:g=4.00,alimiter=limit=0.89:level=0]'
[A12Mpv]::mpv_set_property_string($c1,'af',$chain)|Out-Null
[A12Mpv]::mpv_set_property_string($c2,'af',$chain)|Out-Null
Cmd $c1 @('loadfile',$m48,'replace'); Cmd $c2 @('loadfile',$m48,'replace')
Start-Sleep -Milliseconds 400
$initialC1=Prop $c1 'af'; $initialC2=Prop $c2 'af'
$hotChain='lavfi=[volume=-6.00dB,alimiter=limit=0.89:level=0]'
[A12Mpv]::mpv_set_property_string($c1,'af',$hotChain)|Out-Null
[A12Mpv]::mpv_set_property_string($c2,'af',$hotChain)|Out-Null
[A12Mpv]::mpv_set_property_string($c1,'volume','30')|Out-Null
[A12Mpv]::mpv_set_property_string($c2,'volume','70')|Out-Null
Start-Sleep -Milliseconds 400
$hotC1=Prop $c1 'af'; $hotC2=Prop $c2 'af'
$hot=[pscustomobject]@{
  initial_c1_af=$initialC1; initial_c2_af=$initialC2
  c1_af=$hotC1; c2_af=$hotC2
  c1_volume=Prop $c1 'volume'; c2_volume=Prop $c2 'volume'
  graph_changes=@(Select-String -Path $hotLog -Pattern "Setting option 'graph'" | Select-Object -First 8 | ForEach-Object { $_.Line.Trim() }).Count
}
[A12Mpv]::mpv_terminate_destroy($c1); [A12Mpv]::mpv_terminate_destroy($c2)

# Evaluacion
function GetR($n){ ($results | Where-Object { $_.name -eq $n }) }
$base=GetR 'base_mono48'
$checks=[ordered]@{}
$checks.baseline_48k=[bool]($base.stats.ok -and [Math]::Abs($base.stats.peak - 0.99899) -lt 0.01)
$checks.baseline_44k=[bool]((GetR 'base_mono44').stats.ok)
$checks.baseline_stereo=[bool]((GetR 'base_stereo48').stats.ok)
$checks.gain_pos=[bool]((GetR 'gain_pos_mono44').stats.peak_dbfs -gt 8)
$checks.gain_neg=[bool]([Math]::Abs((GetR 'gain_neg_stereo48').stats.peak_dbfs + 6) -lt 1)
$checks.eq1=[bool]([Math]::Abs((GetR 'eq1_stereo48').stats.rms - (GetR 'base_stereo48').stats.rms) -gt 0.005)
$checks.eq2=[bool]([Math]::Abs((GetR 'eq2_mono44').stats.rms - (GetR 'base_mono44').stats.rms) -gt 0.005)
$checks.limiter_hot=[bool]((GetR 'limiter_hot_stereo48').stats.peak -le 0.90 -and (GetR 'limiter_hot_stereo48').stats.peak -gt 0.70)
$checks.combined=[bool]((GetR 'combined_stereo48').stats.peak -le 0.90 -and [Math]::Abs((GetR 'combined_stereo48').stats.rms - (GetR 'base_stereo48').stats.rms) -gt 0.005)
$checks.polaris_chain=[bool]((GetR 'polaris_chain_mono48').stats.peak -le 0.90)
$checks.no_graph_errors_core=[bool](@($results | Where-Object { $_.name -notin @('manifest_all_filters','manifest_subharmonic') -and $_.graph_errors.Count -gt 0 }).Count -eq 0)
$checks.hot_af_two_players=[bool]($hot.initial_c1_af -eq $hot.initial_c2_af -and $hot.c1_af -eq $hot.c2_af -and $hot.c1_af -ne $hot.initial_c1_af -and $hot.c1_af -match 'volume=-6\.00dB' -and $hot.c1_af -match 'alimiter' -and $hot.c1_volume -eq '30.000000' -and $hot.c2_volume -eq '70.000000' -and $hot.graph_changes -ge 1)
$checks.manifest_core=@((GetR 'manifest_all_filters').parsed)
$checks.manifest_subharmonic=@((GetR 'manifest_subharmonic').parsed)
$checks.manifest_subharmonic_no_errors=[bool]((GetR 'manifest_subharmonic').graph_errors.Count -eq 0)

$tmpCtx=[A12Mpv]::mpv_create()
$mpvVer=Prop $tmpCtx 'mpv-version'
$ffVer=Prop $tmpCtx 'ffmpeg-version'
[A12Mpv]::mpv_terminate_destroy($tmpCtx)
$failed=@($checks.Keys | Where-Object { $_ -notmatch '^manifest_' -and -not $checks[$_] })
$overall=if($failed.Count -eq 0){'PASS'}else{'FAIL'}
$report=[pscustomobject]@{
  tool='AUDIO-12 verify_pcm_and_manifest.ps1'
  dll=$dll
  dll_size=(Get-Item $DllPath).Length
  mpv_version=$mpvVer
  ffmpeg_version=$ffVer
  client_api_version=[A12Mpv]::mpv_client_api_version()
  cases=($results | ForEach-Object { [pscustomobject]@{ name=$_.name; set_rc=$_.set_rc; af_read=$_.af_read; graph_errors=$_.graph_errors; parsed=$_.parsed; stats=$_.stats } })
  hot_and_two_players=$hot
  checks=$checks
  failed_checks=$failed
  overall=$overall
}
$report | ConvertTo-Json -Depth 8 | Set-Content -Path $JsonOut -Encoding UTF8
$report.checks | ConvertTo-Json -Depth 4
"OVERALL=$($report.overall) REPORT=$JsonOut"
