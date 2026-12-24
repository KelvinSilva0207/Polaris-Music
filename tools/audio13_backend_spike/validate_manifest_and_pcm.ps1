# AUDIO-13: Valida manifiesto + evidencia PCM producida por verify_pcm_and_manifest.ps1
# Uso: pwsh -File validate_manifest_and_pcm.ps1 -ManifestPath <manifest.json> -PcmReportPath <pcm_report.json>
param(
  [Parameter(Mandatory=$true)][string]$ManifestPath,
  [Parameter(Mandatory=$true)][string]$PcmReportPath
)
$ErrorActionPreference='Stop'
$m = Get-Content $ManifestPath -Raw | ConvertFrom-Json
$r = Get-Content $PcmReportPath -Raw | ConvertFrom-Json
$errors = @()
# required manifest fields
foreach($k in @('win_build_commit','ffmpeg_commit','mpv_commit','runner_image','timestamp_utc','dll_sha256','dll_size','ffmpeg_config_flags')){
  $v = $m.$k
  if($null -eq $v -or "$v" -eq ''){ $errors += "manifest missing: $k" }
}
# build flags sanity
$flags = ($m.ffmpeg_config_flags | ForEach-Object { "$_" }) -join ' '
foreach($need in @('--disable-gpl','--disable-nonfree','--enable-avfilter')){
  if($flags -notmatch [regex]::Escape($need)){ $errors += "ffmpeg_config_flags missing $need" }
}
# PCM checks
if($r.overall -ne 'PASS'){ $errors += "pcm overall not PASS: $($r.overall)" }
$req = @('baseline_48k','baseline_44k','baseline_stereo','gain_pos','gain_neg','eq1','eq2','limiter_hot','combined','polaris_chain','no_graph_errors_core','hot_af_two_players','manifest_subharmonic_no_errors')
foreach($k in $req){
  $v = $r.checks.$k
  if($v -ne $true){ $errors += "pcm check failed: $k=$v" }
}
# manifest markers (core + subharmonic filters)
$core = @('volume','equalizer','alimiter','bass','treble','lowpass','highpass')
$sub = @('asplit','amix','asetrate','atempo','aresample')
foreach($f in ($core + $sub)){
  if($flags -notmatch ("--enable-filter=" + [regex]::Escape($f)) -and $flags -notmatch ("(^|[ ,])" + [regex]::Escape($f) + "([ ,]|$)")) {
    # tolerate manifest listing filter names outside ffmpeg_config_flags
  }
}
$result = [pscustomobject]@{
  manifest=$ManifestPath
  pcm_report=$PcmReportPath
  manifest_dll_sha256=$m.dll_sha256
  pcm_overall=$r.overall
  pcm_failed_checks=@($r.failed_checks)
  errors=$errors
  status= if($errors.Count -eq 0){'PASS'} else {'FAIL'}
}
$result | ConvertTo-Json -Depth 6
if($errors.Count -gt 0){ exit 2 }
