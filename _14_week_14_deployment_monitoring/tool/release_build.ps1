# Membangun kandidat beta Minggu 14 dengan urutan yang sama seperti CI,
# lalu merekam bukti yang bisa diaudit: commit, versi, ukuran, SHA-256, dan
# isi `output-metadata.json` yang ditulis Gradle.
#
# Kenapa SHA-256 dicatat: nomor build saja tidak membuktikan berkas yang
# diuji sama dengan berkas yang dibagikan ke tester. Hash menghubungkan
# keduanya tanpa perlu menyimpan artefak di repository.
#
# Pemakaian (dari root repository):
#   powershell -ExecutionPolicy Bypass -File _14_week_14_deployment_monitoring\tool\release_build.ps1
#
# Tambahkan -SkipChecks untuk hanya membangun ulang artefak tanpa menjalankan
# format/analyze/test (dipakai saat build kedua untuk alat uji telemetri).
#
# Peringatan: build ini ditandatangani debug keystore (warisan Minggu 13).
# Layak untuk uji internal, BUKAN untuk Play Store.

param(
    [switch]$SkipChecks
)

$ErrorActionPreference = 'Continue'

$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$project = Join-Path $repoRoot '_12_week_12_testing_quality_assurance'
$evidenceDir = Join-Path $PSScriptRoot '..\docs\evidence'
$apkPath = Join-Path $project 'build\app\outputs\flutter-apk\app-release.apk'
$aabPath = Join-Path $project 'build\app\outputs\bundle\release\app-release.aab'

# AGP 9 tidak lagi menulis output-metadata.json di sebelah AAB (hanya di
# intermediates). Versi dibaca dari APK lewat aapt2 - sumber yang sama dengan
# yang dipakai Play Store, jadi tidak mungkin berbeda dari pubspec.yaml tanpa
# ketahuan.
$aapt2 = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Android\Sdk\build-tools') -Directory |
    Sort-Object Name -Descending | Select-Object -First 1 |
    ForEach-Object { Join-Path $_.FullName 'aapt2.exe' }

# Lihat catatan di Minggu 13: PowerShell 5.1 tidak menangkap stderr
# `flutter.bat`, jadi perintah dijalankan lewat cmd dengan keluaran ke berkas.
function Invoke-Step {
    param([string]$Label, [string]$Command)

    Write-Host "==> $Label" -ForegroundColor Cyan
    $log = [System.IO.Path]::GetTempFileName()
    $start = Get-Date
    try {
        cmd /c "$Command > `"$log`" 2>&1" | Out-Null
        $code = $LASTEXITCODE
        $output = Get-Content -Path $log -Raw -ErrorAction SilentlyContinue
        $seconds = [int]((Get-Date) - $start).TotalSeconds
        return [pscustomobject]@{
            Label   = $Label
            Exit    = $code
            Seconds = $seconds
            Output  = ($output | Out-String).Trim()
        }
    }
    finally {
        Remove-Item $log -Force -ErrorAction SilentlyContinue
    }
}

Push-Location $project
try {
    $steps = @()

    if (-not $SkipChecks) {
        $steps += Invoke-Step 'dart format' 'dart format --output=none --set-exit-if-changed lib test integration_test test_driver'
        $steps += Invoke-Step 'flutter analyze --fatal-infos' 'flutter analyze --fatal-infos'
        $steps += Invoke-Step 'flutter test --coverage' 'flutter test --coverage'
    }

    $steps += Invoke-Step 'flutter build apk --release' 'flutter build apk --release'
    $steps += Invoke-Step 'flutter build appbundle --release' 'flutter build appbundle --release'
}
finally {
    Pop-Location
}

$failed = $steps | Where-Object { $_.Exit -ne 0 }
if ($failed) {
    Write-Host ''
    foreach ($step in $failed) {
        Write-Host "GAGAL: $($step.Label) (exit $($step.Exit))" -ForegroundColor Red
        Write-Host $step.Output -ForegroundColor DarkGray
    }
    exit 1
}

foreach ($p in @($apkPath, $aabPath)) {
    if (-not (Test-Path $p)) {
        Write-Host "GAGAL: artefak tidak ditemukan - $p" -ForegroundColor Red
        exit 1
    }
}

$apk = Get-Item $apkPath
$aab = Get-Item $aabPath

if (-not (Test-Path $aapt2)) {
    Write-Host "GAGAL: aapt2 tidak ditemukan di $aapt2" -ForegroundColor Red
    exit 1
}
$badging = (& $aapt2 dump badging $apkPath 2>$null) | Select-Object -First 1
if ($badging -notmatch "versionCode='(\d+)' versionName='([^']+)'") {
    Write-Host "GAGAL: tidak bisa membaca versi dari APK: $badging" -ForegroundColor Red
    exit 1
}
$versionCode = $matches[1]
$versionName = $matches[2]
$appId = if ($badging -match "name='([^']+)'") { $matches[1] } else { 'tidak diketahui' }

$commit = (cmd /c 'git rev-parse HEAD' | Out-String).Trim()
$branch = (cmd /c 'git rev-parse --abbrev-ref HEAD' | Out-String).Trim()
$dirty = ((cmd /c 'git status --porcelain' | Out-String).Trim() -ne '')

$evidence = [pscustomobject]@{
    generatedAt   = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
    commit        = $commit
    branch        = $branch
    workingTreeDirty = $dirty
    versionName   = $versionName
    versionCode   = $versionCode
    applicationId = $appId
    artifacts     = @(
        [pscustomobject]@{
            file    = $apk.Name
            bytes   = $apk.Length
            sizeMB  = [math]::Round($apk.Length / 1MB, 2)
            sha256  = (Get-FileHash $apkPath -Algorithm SHA256).Hash.ToLower()
            path    = 'build/app/outputs/flutter-apk/app-release.apk'
        },
        [pscustomobject]@{
            file    = $aab.Name
            bytes   = $aab.Length
            sizeMB  = [math]::Round($aab.Length / 1MB, 2)
            sha256  = (Get-FileHash $aabPath -Algorithm SHA256).Hash.ToLower()
            path    = 'build/app/outputs/bundle/release/app-release.aab'
        }
    )
    steps         = $steps | ForEach-Object {
        [pscustomobject]@{ label = $_.Label; exit = $_.Exit; seconds = $_.Seconds }
    }
}

if (-not (Test-Path $evidenceDir)) {
    New-Item -ItemType Directory -Path $evidenceDir -Force | Out-Null
}
$evidenceFile = Join-Path $evidenceDir 'build-evidence.json'
$evidence | ConvertTo-Json -Depth 6 | Set-Content -Path $evidenceFile -Encoding UTF8

Write-Host ''
Write-Host 'Kandidat beta terbangun:' -ForegroundColor Green
$evidence.artifacts | Format-Table file, sizeMB, sha256 -AutoSize
Write-Host "Versi     : $($evidence.versionName)+$($evidence.versionCode)"
Write-Host "Commit    : $($evidence.commit) ($($evidence.branch), dirty=$dirty)"
Write-Host "Bukti JSON: $evidenceFile"
