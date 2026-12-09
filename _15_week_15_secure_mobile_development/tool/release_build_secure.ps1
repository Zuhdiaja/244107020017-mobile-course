# Build rilis ter-obfuscate + pemeriksaan manifest pada APK hasil build.
#
# Dua hal dibuktikan di sini (codelab Minggu 15, M7 dan M8):
#
#   1. Obfuscation dipakai. `--obfuscate` menyamarkan nama kelas/fungsi Dart,
#      dan `--split-debug-info` memisahkan peta simbol agar stack trace
#      produksi masih bisa dibaca. Tanpa pemisahan itu, satu-satunya salinan
#      simbol ikut terbuang saat folder build dibersihkan.
#   2. Manifest hasil kompilasi benar-benar membawa atribut hardening.
#      Memeriksa AndroidManifest.xml di repo tidak cukup: manifest akhir
#      adalah gabungan manifest aplikasi + manifest library (Firebase dkk.),
#      jadi bisa berbeda dari yang kita tulis. Yang diperiksa di sini adalah
#      manifest di dalam APK.
#
# Pemakaian (dari root repository):
#   powershell -ExecutionPolicy Bypass -File _15_week_15_secure_mobile_development\tool\release_build_secure.ps1
#
# Tambahkan -SkipChecks untuk melewati format/analyze/test bila sudah
# dijalankan pada commit yang sama (security_scan.ps1).
#
# Peringatan yang diwarisi dari Minggu 13/14: build ini masih ditandatangani
# debug keystore. Layak untuk uji internal, BUKAN untuk Play Store.

param(
    [switch]$SkipChecks
)

$ErrorActionPreference = 'Continue'

$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$project = Join-Path $repoRoot '_12_week_12_testing_quality_assurance'
$evidenceDir = Join-Path $PSScriptRoot '..\docs\evidence'
New-Item -ItemType Directory -Path $evidenceDir -Force | Out-Null

$apkPath = Join-Path $project 'build\app\outputs\flutter-apk\app-release.apk'
$aabPath = Join-Path $project 'build\app\outputs\bundle\release\app-release.aab'
$symbolsDir = Join-Path $project 'build\symbols'

# Path relatif dipakai di dalam perintah flutter; dijalankan dari $project.
$defineArgs = '--dart-define=API_BASE_URL=https://example-campus-api.test'

function Invoke-Step {
    param([string]$Label, [string]$Command)

    Write-Host "==> $Label" -ForegroundColor Cyan
    $tmp = [System.IO.Path]::GetTempFileName()
    $start = Get-Date
    try {
        cmd /c "$Command > `"$tmp`" 2>&1" | Out-Null
        $code = $LASTEXITCODE
        $output = (Get-Content -Path $tmp -Raw -ErrorAction SilentlyContinue) | Out-String
        $seconds = [int]((Get-Date) - $start).TotalSeconds
        return [pscustomobject]@{
            label   = $Label
            exit    = $code
            seconds = $seconds
            output  = $output.Trim()
        }
    }
    finally {
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    }
}

Push-Location $project
try {
    $steps = @()

    if (-not $SkipChecks) {
        $steps += Invoke-Step 'dart format' 'dart format --output=none --set-exit-if-changed lib test integration_test test_driver'
        $steps += Invoke-Step 'flutter analyze --fatal-infos' 'flutter analyze --fatal-infos'
        $steps += Invoke-Step 'flutter test' 'flutter test'
    }

    $steps += Invoke-Step 'build appbundle (obfuscate)' "flutter build appbundle --release --obfuscate --split-debug-info=build/symbols $defineArgs"
    $steps += Invoke-Step 'build apk (obfuscate)' "flutter build apk --release --obfuscate --split-debug-info=build/symbols $defineArgs"
}
finally {
    Pop-Location
}

$failed = @($steps | Where-Object { $_.exit -ne 0 })
if ($failed.Count -gt 0) {
    foreach ($step in $failed) {
        Write-Host "GAGAL: $($step.label) (exit $($step.exit))" -ForegroundColor Red
        Write-Host $step.output -ForegroundColor DarkGray
    }
    exit 1
}

foreach ($p in @($apkPath, $aabPath)) {
    if (-not (Test-Path $p)) {
        Write-Host "GAGAL: artefak tidak ditemukan - $p" -ForegroundColor Red
        exit 1
    }
}

# --- Versi + manifest dari dalam APK ---------------------------------------
$aapt2 = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Android\Sdk\build-tools') -Directory |
    Sort-Object Name -Descending | Select-Object -First 1 |
    ForEach-Object { Join-Path $_.FullName 'aapt2.exe' }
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

$manifestDump = (& $aapt2 dump xmltree --file AndroidManifest.xml $apkPath 2>$null) | Out-String
$manifestDumpFile = Join-Path $evidenceDir 'manifest-release.xmltree.txt'
$manifestDump | Set-Content -Path $manifestDumpFile -Encoding UTF8

# Atribut yang harus ada, dan yang harus tidak ada, pada manifest APK.
$expectPresent = [ordered]@{
    'allowBackup'           = 'false'
    'usesCleartextTraffic'  = 'false'
    'networkSecurityConfig' = 'resource'
    'label'                 = 'Campus Notify'
}
$manifestChecks = @()
foreach ($attr in $expectPresent.Keys) {
    $expected = $expectPresent[$attr]
    # Bentuk keluaran aapt2: "A: android:allowBackup(0x01010280)=(type 0x12)0x0"
    # atau untuk string: "A: android:label(0x01010001)="Campus Notify""
    $line = ($manifestDump -split "`n") | Where-Object { $_ -match "android:$attr\(" } | Select-Object -First 1
    $present = $false
    if ($line) {
        if ($attr -eq 'label') { $present = $line.Contains('Campus Notify') }
        elseif ($attr -eq 'networkSecurityConfig') { $present = $line -match '=\@|resource|0x7f' }
        elseif ($expected -eq 'false') { $present = $line -match '0x0|false' }
        else { $present = $line -match $expected }
    }
    $manifestChecks += [pscustomobject]@{
        attribute = $attr
        expected  = $expected
        found     = $present
        line      = ($line | Out-String).Trim()
    }
    $color = if ($present) { 'Green' } else { 'Red' }
    Write-Host ("  {0} android:{1} = {2}" -f $(if ($present) { 'OK  ' } else { 'GAGAL' }), $attr, $expected) $color
}

# `debuggable` harus TIDAK ada: Flutter menandai build debug lewat manifest,
# dan keberadaannya pada build rilis berarti artefak ini bukan build rilis.
$debuggableLine = ($manifestDump -split "`n") | Where-Object { $_ -match 'android:debuggable\(' } | Select-Object -First 1
$debuggableAbsent = -not $debuggableLine
Write-Host ("  {0} android:debuggable tidak ada" -f $(if ($debuggableAbsent) { 'OK  ' } else { 'GAGAL' })) $(if ($debuggableAbsent) { 'Green' } else { 'Red' })

# --- Simbol obfuscation ----------------------------------------------------
$symbolFiles = @()
if (Test-Path $symbolsDir) {
    $symbolFiles = Get-ChildItem -Path $symbolsDir -Recurse -File
}
$symbolBytes = ($symbolFiles | Measure-Object -Property Length -Sum).Sum

$apk = Get-Item $apkPath
$aab = Get-Item $aabPath

$evidence = [pscustomobject]@{
    generatedAt       = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
    commit            = (cmd /c 'git rev-parse HEAD' | Out-String).Trim()
    branch            = (cmd /c 'git rev-parse --abbrev-ref HEAD' | Out-String).Trim()
    versionName       = $versionName
    versionCode       = $versionCode
    applicationId     = $appId
    buildArgs         = '--release --obfuscate --split-debug-info=build/symbols'
    artifacts         = @(
        [pscustomobject]@{
            file   = $apk.Name
            bytes  = $apk.Length
            sizeMB = [math]::Round($apk.Length / 1MB, 2)
            sha256 = (Get-FileHash $apkPath -Algorithm SHA256).Hash.ToLower()
        },
        [pscustomobject]@{
            file   = $aab.Name
            bytes  = $aab.Length
            sizeMB = [math]::Round($aab.Length / 1MB, 2)
            sha256 = (Get-FileHash $aabPath -Algorithm SHA256).Hash.ToLower()
        }
    )
    symbols           = [pscustomobject]@{
        directory = 'build/symbols'
        files     = $symbolFiles.Count
        bytes     = $symbolBytes
        note      = 'Wajib diarsipkan: tanpa folder ini stack trace rilis tidak terbaca.'
    }
    manifestChecks    = $manifestChecks
    debuggableAbsent  = $debuggableAbsent
    manifestDumpFile  = 'docs/evidence/manifest-release.xmltree.txt'
    steps             = $steps | ForEach-Object {
        [pscustomobject]@{ label = $_.label; exit = $_.exit; seconds = $_.seconds }
    }
}

$evidenceFile = Join-Path $evidenceDir 'build-secure-evidence.json'
$evidence | ConvertTo-Json -Depth 6 | Set-Content -Path $evidenceFile -Encoding UTF8

Write-Host ''
Write-Host 'Artefak rilis ter-obfuscate:' -ForegroundColor Green
$evidence.artifacts | Format-Table file, sizeMB, sha256 -AutoSize
Write-Host "Versi        : $versionName+$versionCode"
Write-Host "Simbol       : $($symbolFiles.Count) berkas ($([math]::Round($symbolBytes/1MB,2)) MB) di build/symbols"
Write-Host "Bukti JSON   : $evidenceFile"
Write-Host "Manifest dump: $manifestDumpFile"

$allOk = ($manifestChecks | Where-Object { -not $_.found }).Count -eq 0 -and $debuggableAbsent
if (-not $allOk) {
    Write-Host ''
    Write-Host 'GAGAL: manifest build rilis tidak sesuai harapan.' -ForegroundColor Red
    exit 1
}
