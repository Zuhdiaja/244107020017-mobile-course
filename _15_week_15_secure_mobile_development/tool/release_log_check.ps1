# Membuktikan bahwa build rilis tidak menulis log diagnostik.
#
# Ini bukti negatif yang penting (codelab Minggu 15, M6/M9): `print` dan
# `debugPrint` **tetap mencetak pada build release**, sehingga satu baris log
# yang lupa digerbang sudah cukup membocorkan payload notifikasi atau token ke
# `adb logcat`. Setelah hardening, `AppLog.enabled` bernilai `kDebugMode`
# sehingga tidak ada satu baris pun yang ditulis.
#
# Skrip ini memasang APK **release** hasil `release_build_secure.ps1`,
# menjalankannya, lalu memeriksa logcat proses itu: kanal `campus_notify`
# harus kosong. Untuk perbandingan, jalankan `device_evidence.ps1` lebih dulu
# pada build debug — di sana kanal yang sama berisi baris log.
#
# Pemakaian (dari root repository):
#   powershell -ExecutionPolicy Bypass -File _15_week_15_secure_mobile_development\tool\release_log_check.ps1

param(
    [string]$Package = 'com.example.u_06_week_6_authentication_security_fcm',
    [int]$WaitSeconds = 12
)

$ErrorActionPreference = 'Continue'

$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$project = Join-Path $repoRoot '_12_week_12_testing_quality_assurance'
$evidenceDir = Join-Path $PSScriptRoot '..\docs\evidence\device'
$shotDir = Join-Path $PSScriptRoot '..\screenshots'
New-Item -ItemType Directory -Path $evidenceDir -Force | Out-Null
New-Item -ItemType Directory -Path $shotDir -Force | Out-Null

$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
if (-not (Test-Path $adb)) {
    Write-Host "GAGAL: adb tidak ditemukan di $adb" -ForegroundColor Red
    exit 1
}

if ($Package -ne 'com.example.u_06_week_6_authentication_security_fcm') {
    Write-Host 'DITOLAK: skrip ini hanya untuk paket aplikasi sendiri.' -ForegroundColor Red
    exit 1
}

$apkRelease = Join-Path $project 'build\app\outputs\flutter-apk\app-release.apk'
if (-not (Test-Path $apkRelease)) {
    Write-Host "GAGAL: APK rilis belum ada. Jalankan release_build_secure.ps1 lebih dulu." -ForegroundColor Red
    exit 1
}

Write-Host '==> install -r app-release.apk' -ForegroundColor Cyan
& $adb install -r $apkRelease 2>&1 | Out-String | Write-Host

Write-Host '==> jalankan aplikasi dan tangkap logcat' -ForegroundColor Cyan
& $adb shell am force-stop $Package 2>&1 | Out-Null
& $adb logcat -c 2>&1 | Out-Null
& $adb shell am start -n "$Package/.MainActivity" 2>&1 | Out-Null
Start-Sleep -Seconds $WaitSeconds

$pidApp = (& $adb shell pidof $Package | Out-String).Trim()
$raw = if ($pidApp) {
    & $adb logcat -d --pid=$pidApp 2>&1
}
else {
    & $adb logcat -d -t 4000 2>&1
}

$logFile = Join-Path $evidenceDir 'logcat-02-beranda-release.txt'
# Token yang tertangkap library Firebase disamarkan sebelum masuk repository.
$masked = ($raw | Out-String)
$masked = [regex]::Replace($masked, '[0-9A-Za-z_\-]{11}:APA91b[A-Za-z0-9_\-]{20,}', 'FCM-TOKEN-<disamarkan>')
$masked = [regex]::Replace($masked, 'AIza[0-9A-Za-z_\-]{20,}', 'AIza-<disamarkan>')
$masked = [regex]::Replace($masked, '(Bearer\s+)[A-Za-z0-9\-._~+/]{20,}', '$1<disamarkan>')
$masked | Out-File -FilePath $logFile -Encoding UTF8

# Screenshot sebagai bukti build yang berjalan memang versi rilis.
$remote = '/sdcard/week15-release.png'
$shot = Join-Path $shotDir '02-beranda-release.png'
& $adb shell screencap -p $remote 2>&1 | Out-Null
& $adb pull $remote $shot 2>&1 | Out-Null
& $adb shell rm $remote 2>&1 | Out-Null

$appLines = @($raw | Select-String 'campus_notify')
$flutterLines = @($raw | Select-String ' I flutter')
$leakPattern = 'AIza[0-9A-Za-z_\-]{20,}|[0-9a-zA-Z_\-]{11}:APA91b[A-Za-z0-9_\-]{20,}|Bearer\s+[A-Za-z0-9\-._~+/]{20,}'
$leakLines = @($raw | Select-String $leakPattern)

$version = (& $adb shell dumpsys package $Package) |
    Select-String 'versionName|versionCode' |
    ForEach-Object { $_.Line.Trim() }
$debuggable = (& $adb shell run-as $Package ls 2>&1) -match 'not debuggable'

$summary = [pscustomobject]@{
    generatedAt          = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
    package              = $Package
    apkSha256            = (Get-FileHash $apkRelease -Algorithm SHA256).Hash.ToLower()
    appLinesCampusNotify = $appLines.Count
    leakLines            = $leakLines.Count
    flutterLogLines      = $flutterLines.Count
    runAsRejected        = [bool]$debuggable
    result               = if ($appLines.Count -eq 0 -and $leakLines.Count -eq 0) { 'PASS' } else { 'FAIL' }
}

$summaryFile = Join-Path $evidenceDir 'release-log-check.json'
$summary | ConvertTo-Json -Depth 4 | Set-Content -Path $summaryFile -Encoding UTF8

Write-Host ''
Write-Host "Logcat              : $logFile" -ForegroundColor Green
Write-Host "Screenshot          : $shot" -ForegroundColor Green
Write-Host "Ringkasan           : $summaryFile" -ForegroundColor Green
$version | ForEach-Object { Write-Host "Versi               : $_" }
Write-Host "Baris campus_notify : $($appLines.Count) (harus 0)"
Write-Host "Baris nilai utuh    : $($leakLines.Count) (harus 0)"
Write-Host "run-as ditolak      : $debuggable (build rilis tidak debuggable)"
Write-Host ''
Write-Host "HASIL: $($summary.result)" $(if ($summary.result -eq 'PASS') { 'Green' } else { 'Red' })

if ($summary.result -ne 'PASS') { exit 1 }
