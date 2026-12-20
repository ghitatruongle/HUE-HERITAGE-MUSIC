param(
  [string]$TargetDir = ""
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$AppDir = (Resolve-Path (Join-Path $ScriptDir "..")).Path
$CoreDir = Join-Path $AppDir "native\acestep_core"
$PatchDir = Join-Path $CoreDir "patches"

if ([string]::IsNullOrWhiteSpace($TargetDir)) {
  if (-not [string]::IsNullOrWhiteSpace($env:ACESTEP_SRC)) {
    $TargetDir = $env:ACESTEP_SRC
  } else {
    $TargetDir = Join-Path $CoreDir "acestep_src"
  }
}

$UpstreamUrl = if (-not [string]::IsNullOrWhiteSpace($env:ACESTEP_UPSTREAM_REPO)) {
  $env:ACESTEP_UPSTREAM_REPO
} else {
  "https://github.com/ServeurpersoCom/acestep.cpp.git"
}
$UpstreamSha = "973517be024ff8b6bbd50e0adc9e308ab2ed71b3"
$GgmlSha = "ef4555b7aede4467a5de803b103615e0a5f30dd8"

if (-not (Test-Path (Join-Path $TargetDir ".git"))) {
  if (Test-Path $TargetDir) {
    Remove-Item -Recurse -Force $TargetDir
  }
  $ParentDir = Split-Path -Parent $TargetDir
  if (-not (Test-Path $ParentDir)) {
    New-Item -ItemType Directory -Path $ParentDir | Out-Null
  }
  & git -c core.autocrlf=false -c core.eol=lf clone --recursive $UpstreamUrl $TargetDir
  if ($LASTEXITCODE -ne 0) { throw "git clone failed" }
}

& git -C $TargetDir config core.autocrlf false
& git -C $TargetDir config core.eol lf
& git -C $TargetDir cat-file -e "$UpstreamSha`^{commit}" 2>$null
if ($LASTEXITCODE -ne 0) {
  & git -C $TargetDir fetch --all --tags
  if ($LASTEXITCODE -ne 0) { throw "git fetch failed" }
}
& git -C $TargetDir checkout -f $UpstreamSha
if ($LASTEXITCODE -ne 0) { throw "git checkout failed" }
& git -C $TargetDir reset --hard $UpstreamSha
if ($LASTEXITCODE -ne 0) { throw "git reset failed" }
& git -C $TargetDir checkout-index -a -f
if ($LASTEXITCODE -ne 0) { throw "git checkout-index failed" }
& git -C $TargetDir clean -fdx
if ($LASTEXITCODE -ne 0) { throw "git clean failed" }
& git -C $TargetDir submodule sync --recursive
if ($LASTEXITCODE -ne 0) { throw "git submodule sync failed" }
& git -C $TargetDir -c core.autocrlf=false -c core.eol=lf submodule update --init --recursive --force
if ($LASTEXITCODE -ne 0) { throw "git submodule update failed" }

$GgmlDir = Join-Path $TargetDir "ggml"
if (Test-Path (Join-Path $GgmlDir ".git")) {
  & git -C $GgmlDir config core.autocrlf false
  & git -C $GgmlDir config core.eol lf
  & git -C $GgmlDir checkout -f $GgmlSha
  if ($LASTEXITCODE -ne 0) { throw "ggml checkout failed" }
  & git -C $GgmlDir reset --hard $GgmlSha
  if ($LASTEXITCODE -ne 0) { throw "ggml reset failed" }
  & git -C $GgmlDir checkout-index -a -f
  if ($LASTEXITCODE -ne 0) { throw "ggml checkout-index failed" }
  & git -C $GgmlDir clean -fdx
  if ($LASTEXITCODE -ne 0) { throw "ggml clean failed" }
}

function Apply-LfPatch([string]$RepoDir, [string]$PatchPath, [string]$Label) {
  $tmpPatch = Join-Path ([System.IO.Path]::GetTempPath()) ("ghm_" + [System.Guid]::NewGuid().ToString("N") + ".patch")
  try {
    $raw = [System.IO.File]::ReadAllText($PatchPath, [System.Text.Encoding]::UTF8)
    $lf = $raw.Replace("`r`n", "`n").Replace("`r", "`n")
    [System.IO.File]::WriteAllText($tmpPatch, $lf, (New-Object System.Text.UTF8Encoding($false)))
    & git -C $RepoDir apply --whitespace=nowarn $tmpPatch
    if ($LASTEXITCODE -ne 0) { throw "$Label apply failed" }
  } finally {
    if (Test-Path $tmpPatch) { Remove-Item -Force $tmpPatch }
  }
}

$MainPatch = Join-Path $PatchDir "acestep_ghm.patch"
$GgmlPatch = Join-Path $PatchDir "ggml_ghm.patch"
Apply-LfPatch -RepoDir $TargetDir -PatchPath $MainPatch -Label "acestep_ghm.patch"
Apply-LfPatch -RepoDir $GgmlDir -PatchPath $GgmlPatch -Label "ggml_ghm.patch"

Write-Output $TargetDir
