# Pemeriksaan keamanan statis yang dapat diulang — Minggu 15.
#
# Menjalankan lima pemeriksaan berurutan dan menyimpan keluarannya sebagai
# bukti:
#   1. dart format     -> kode yang diuji memang kode yang diformat
#   2. flutter analyze -> tidak ada peringatan (termasuk info)
#   3. flutter test    -> seluruh test lulus (termasuk 24 test keamanan)
#   4. pemindaian teks -> tidak ada kunci API, private key, atau print()
#   5. pemeriksaan manifest -> atribut hardening benar-benar terpasang
#
# Kenapa skrip, bukan langkah manual: hasil review keamanan hanya berguna bila
# bisa diulang orang lain pada commit yang sama. Skrip ini menulis ringkasan
# JSON + log mentah ke docs/evidence/ sehingga pembaca laporan tidak perlu
# memercayai ingatan penulisnya.
#
# Pemakaian (dari root repository):
#   powershell -ExecutionPolicy Bypass -File _15_week_15_secure_mobile_development\tool\security_scan.ps1

param(
    [switch]$SkipTests
)

$ErrorActionPreference = 'Continue'

$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$project = Join-Path $repoRoot '_12_week_12_testing_quality_assurance'
$evidenceDir = Join-Path $PSScriptRoot '..\docs\evidence'
New-Item -ItemType Directory -Path $evidenceDir -Force | Out-Null

$logFile = Join-Path $evidenceDir 'security-scan.log'
if (Test-Path $logFile) { Remove-Item $logFile -Force }

function Write-Log {
    param([string]$Text, [string]$Color = 'Gray')
    Write-Host $Text -ForegroundColor $Color
    Add-Content -Path $logFile -Value $Text -Encoding UTF8
}

# PowerShell 5.1 tidak menangkap stderr `flutter.bat` dengan benar, jadi
# perintah dijalankan lewat cmd dan keluarannya dibaca dari berkas.
function Invoke-Step {
    param([string]$Label, [string]$Command)

    Write-Log "==> $Label" 'Cyan'
    $tmp = [System.IO.Path]::GetTempFileName()
    $start = Get-Date
    try {
        cmd /c "$Command > `"$tmp`" 2>&1" | Out-Null
        $code = $LASTEXITCODE
        $output = (Get-Content -Path $tmp -Raw -ErrorAction SilentlyContinue) | Out-String
        $output = $output.Trim()
        $seconds = [int]((Get-Date) - $start).TotalSeconds
        Write-Log $output
        return [pscustomobject]@{
            label   = $Label
            exit    = $code
            seconds = $seconds
        }
    }
    finally {
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    }
}

$steps = @()

Push-Location $project
try {
    $steps += Invoke-Step 'dart format' 'dart format --output=none --set-exit-if-changed lib test integration_test test_driver'
    $steps += Invoke-Step 'flutter analyze --fatal-infos' 'flutter analyze --fatal-infos'
    if (-not $SkipTests) {
        $steps += Invoke-Step 'flutter test' 'flutter test'
    }
}
finally {
    Pop-Location
}

# ---------------------------------------------------------------------------
# 4. Pemindaian teks: nilai yang tidak boleh ada di kode sumber.
# ---------------------------------------------------------------------------
Write-Log '==> pindai nilai sensitif di lib/ dan android/' 'Cyan'
$patterns = [ordered]@{
    'Google API key (AIza...)'   = 'AIza[0-9A-Za-z\-_]{20,}'
    'Private key block'          = 'BEGIN (RSA |EC |)PRIVATE KEY'
    'Password literal'           = '(?i)password\s*[:=]\s*["''][^"'']{3,}["'']'
    'print()/debugPrint()'       = '^\s*(print|debugPrint)\s*\('
    'Secret literal'             = '(?i)(api[_-]?key|secret)\s*[:=]\s*["''][A-Za-z0-9_\-]{12,}["'']'
}

$scanRoots = @(
    (Join-Path $project 'lib'),
    (Join-Path $project 'android\app\src\main')
)

$hits = @()
# Satu pengecualian yang disengaja: `app_log.dart` memakai `debugPrint`
# sebagai penerima log bawaan, dan seluruh pemanggilannya bergerbang
# `kDebugMode`. Berkas itu tetap dipindai untuk pola rahasia, hanya pola
# print/debugPrint yang dilewati.
$printExempt = @('app_log.dart')

foreach ($patternName in $patterns.Keys) {
    $regex = $patterns[$patternName]
    foreach ($root in $scanRoots) {
        $matches = Get-ChildItem -Path $root -Recurse -File -Include *.dart, *.kt, *.java, *.xml, *.gradle, *.kts, *.properties |
            Select-String -Pattern $regex -CaseSensitive:$false
        foreach ($m in $matches) {
            # File hasil generate tidak ditulis manusia; lewati.
            if ($m.Path -match 'GeneratedPluginRegistrant') { continue }
            if ($patternName -eq 'print()/debugPrint()' -and
                ($printExempt | Where-Object { $m.Path.EndsWith($_) })) { continue }
            $hits += [pscustomobject]@{
                pattern = $patternName
                file    = (Resolve-Path -Relative $m.Path)
                line    = $m.LineNumber
                text    = $m.Line.Trim()
            }
        }
    }
}

if ($hits.Count -eq 0) {
    Write-Log 'Tidak ada temuan.' 'Green'
}
else {
    Write-Log "Ditemukan $($hits.Count) baris yang perlu ditinjau manual:" 'Yellow'
    foreach ($hit in $hits) {
        Write-Log ("  [{0}] {1}:{2} -> {3}" -f $hit.pattern, $hit.file, $hit.line, $hit.text)
    }
}

# ---------------------------------------------------------------------------
# 5. Pemeriksaan manifest: atribut hardening wajib ada.
# ---------------------------------------------------------------------------
Write-Log '==> periksa atribut hardening di AndroidManifest.xml' 'Cyan'
$manifestPath = Join-Path $project 'android\app\src\main\AndroidManifest.xml'
$manifest = Get-Content $manifestPath -Raw

$requiredAttributes = [ordered]@{
    'android:allowBackup="false"'                    = 'backup dimatikan'
    'android:usesCleartextTraffic="false"'           = 'cleartext ditolak'
    'android:networkSecurityConfig='                 = 'network security config dipasang'
    'android:label="Campus Notify"'                  = 'label produk'
}

$manifestChecks = @()
foreach ($attr in $requiredAttributes.Keys) {
    $present = $manifest.Contains($attr)
    $manifestChecks += [pscustomobject]@{
        attribute = $attr
        purpose   = $requiredAttributes[$attr]
        present   = $present
    }
    $color = if ($present) { 'Green' } else { 'Red' }
    Write-Log ("  {0} {1}" -f $(if ($present) { 'OK  ' } else { 'GAGAL' }), $attr) $color
}

$networkConfig = Join-Path $project 'android\app\src\main\res\xml\network_security_config.xml'
$networkOk = (Test-Path $networkConfig) -and
    ((Get-Content $networkConfig -Raw).Contains('cleartextTrafficPermitted="false"'))

# ---------------------------------------------------------------------------
# Ringkasan
# ---------------------------------------------------------------------------
$failedSteps = @($steps | Where-Object { $_.exit -ne 0 })
$manifestFailed = @($manifestChecks | Where-Object { -not $_.present })
# Hit pada print()/debugPrint() dan nilai sensitif adalah kegagalan; hit pada
# pola lain (mis. kata "password" di komentar) hanya perlu ditinjau manual.
$hardHits = @($hits | Where-Object { $_.pattern -in @('Google API key (AIza...)', 'Private key block', 'print()/debugPrint()') })

$summary = [pscustomobject]@{
    generatedAt      = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
    commit           = (cmd /c 'git rev-parse HEAD' | Out-String).Trim()
    branch           = (cmd /c 'git rev-parse --abbrev-ref HEAD' | Out-String).Trim()
    steps            = $steps
    secretHits       = $hits
    hardHits         = $hardHits.Count
    manifestChecks   = $manifestChecks
    networkConfigOk  = $networkOk
    result           = if ($failedSteps.Count -eq 0 -and $manifestFailed.Count -eq 0 -and $hardHits.Count -eq 0 -and $networkOk) { 'PASS' } else { 'FAIL' }
}

$summaryFile = Join-Path $evidenceDir 'security-scan.json'
$summary | ConvertTo-Json -Depth 6 | Set-Content -Path $summaryFile -Encoding UTF8

Write-Log ''
Write-Log "HASIL: $($summary.result)" $(if ($summary.result -eq 'PASS') { 'Green' } else { 'Red' })
Write-Log "Ringkasan: $summaryFile"
Write-Log "Log      : $logFile"

if ($summary.result -ne 'PASS') { exit 1 }
