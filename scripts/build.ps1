param(
    [string]$Version = "",
    [string]$ZigExe = ""
)

$ErrorActionPreference = "Stop"

$RootDir = Split-Path -Parent $PSScriptRoot
$ModDir  = Join-Path $RootDir "module"
$SrcDir  = Join-Path $RootDir "src"
$DistDir = Join-Path $RootDir "dist"

if (-not $Version) {
    $propLine = Get-Content (Join-Path $ModDir "module.prop") | Where-Object { $_ -match '^version=' } | Select-Object -First 1
    if ($propLine) {
        $Version = ($propLine -replace '^version=', '').Trim()
    }
}
if (-not $Version) {
    throw "Failed to read version from module.prop"
}

if (-not $ZigExe -and $env:ZIG_EXE) {
    $ZigExe = $env:ZIG_EXE
}
if (-not $ZigExe) {
    $zigCmd = Get-Command zig -ErrorAction SilentlyContinue
    if ($zigCmd) {
        $ZigExe = $zigCmd.Source
    }
}
if (-not $ZigExe -or -not (Test-Path $ZigExe)) {
    throw "zig.exe not found. Add zig to PATH, set ZIG_EXE, or pass -ZigExe <path>."
}

$PythonExe = (Get-Command python -ErrorAction SilentlyContinue | Select-Object -First 1).Source
if (-not $PythonExe) {
    $PythonExe = (Get-Command python3 -ErrorAction SilentlyContinue | Select-Object -First 1).Source
}
if (-not $PythonExe) {
    throw "python/python3 not found in PATH"
}

$StageDir = Join-Path ([System.IO.Path]::GetTempPath()) ("oneplus-usb10g-stage-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $StageDir | Out-Null

try {
    Copy-Item -Path "$ModDir\*" -Destination $StageDir -Recurse -Force
    $StageBin = Join-Path $StageDir "bin"
    if (Test-Path $StageBin) { Remove-Item -Recurse -Force $StageBin }
    New-Item -ItemType Directory -Force -Path $StageBin | Out-Null

    $OutBin = Join-Path $StageBin "usb_10g_ko_synth"
    $SrcC   = Join-Path $SrcDir "usb_10g_ko_synth.c"

    if (-not $env:ZIG_GLOBAL_CACHE_DIR) {
        $env:ZIG_GLOBAL_CACHE_DIR = Join-Path ([System.IO.Path]::GetTempPath()) "zig-global-cache"
    }
    if (-not $env:ZIG_LOCAL_CACHE_DIR) {
        $env:ZIG_LOCAL_CACHE_DIR = Join-Path ([System.IO.Path]::GetTempPath()) "zig-local-cache"
    }

    Write-Host "Compiling usb_10g_ko_synth with $ZigExe (aarch64-linux-musl)..."
    & $ZigExe cc -target aarch64-linux-musl -O2 -Wall -Wextra -Werror -static -s $SrcC -o $OutBin
    if ($LASTEXITCODE -ne 0) {
        throw "zig cc failed with exit code $LASTEXITCODE"
    }

    New-Item -ItemType Directory -Force -Path $DistDir | Out-Null
    $ZipName = "oneplus-usb-10gbps-$Version.zip"
    $OutZip  = Join-Path $DistDir $ZipName

    @'
import os, sys, zipfile

src_dir, out_zip = sys.argv[1], sys.argv[2]
exec_files = {
    "action.sh",
    "common.sh",
    "customize.sh",
    "post-fs-data.sh",
    "service.sh",
    "uninstall.sh",
    "bin/usb_10g_ko_synth",
    "META-INF/com/google/android/update-binary",
}
lf_text_files = {
    "action.sh",
    "common.sh",
    "customize.sh",
    "post-fs-data.sh",
    "service.sh",
    "uninstall.sh",
    "module.prop",
    "META-INF/com/google/android/update-binary",
    "META-INF/com/google/android/updater-script",
}

with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
    for root, dirs, files in os.walk(src_dir):
        dirs.sort()
        files.sort()
        for fn in files:
            if fn == ".DS_Store":
                continue
            full = os.path.join(root, fn)
            rel = os.path.relpath(full, src_dir).replace(os.sep, "/")
            with open(full, "rb") as f:
                data = f.read()
            if rel in lf_text_files:
                data = data.replace(b"\r\n", b"\n")
            zi = zipfile.ZipInfo(rel, date_time=(2026, 1, 1, 0, 0, 0))
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.create_system = 3
            zi.external_attr = (0o100755 if rel in exec_files else 0o100644) << 16
            zf.writestr(zi, data)
'@ | & $PythonExe - $StageDir $OutZip
    if ($LASTEXITCODE -ne 0) {
        throw "Python zip packager failed with exit code $LASTEXITCODE"
    }

    $hash = (Get-FileHash -Path $OutZip -Algorithm SHA256).Hash.ToLower()
    $ShaLine = "$hash  $ZipName"
    Set-Content -Path "$OutZip.sha256" -Value $ShaLine -Encoding ASCII
    Write-Host "Built: $OutZip"
    Write-Host "SHA256: $ShaLine"
} finally {
    if (Test-Path $StageDir) {
        Remove-Item -Recurse -Force $StageDir -ErrorAction SilentlyContinue
    }
}
