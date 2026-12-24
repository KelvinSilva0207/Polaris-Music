param(
  [Parameter(Mandatory=$true)][string]$CMakePath,
  [Parameter(Mandatory=$true)][string]$MpvCommit
)
$ErrorActionPreference = 'Stop'
$p = Resolve-Path $CMakePath
$t = Get-Content $p -Raw
if ($t -match 'GIT_TAG\s+') { throw "mpv.cmake ya contiene GIT_TAG; revise manualmente: $p" }
$t2 = $t -replace "`r`n","`n"
$old2 = "GIT_REPOSITORY https://github.com/mpv-player/mpv.git`n    SOURCE_DIR `${SOURCE_LOCATION}`n    GIT_CLONE_FLAGS `"--filter=tree:0`""
if ($t2.Contains($old2)) {
  $t2 = $t2.Replace($old2, $old2 + "`n    GIT_TAG $MpvCommit")
} else {
  $t2 = $t2 -replace "(GIT_REPOSITORY https://github.com/mpv-player/mpv\.git\s*\n)", "`$1    GIT_TAG $MpvCommit`n"
}
if ($t2 -notmatch [regex]::Escape("GIT_TAG $MpvCommit")) { throw "No se pudo inyectar GIT_TAG" }
Set-Content -Path $p -Value $t2 -Encoding UTF8 -NoNewline
Write-Host "Pinned mpv commit $MpvCommit in $p"
