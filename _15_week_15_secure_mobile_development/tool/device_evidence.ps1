# Bukti uji dinamis dari perangkat: isi secure storage, screenshot, logcat.
#
# Yang dibuktikan skrip ini (codelab Minggu 15 bagian "Demo: mengamati
# penyimpanan pada build debug"):
#
#   - `run-as` hanya bekerja pada build **debug** milik sendiri. Skrip ini
#     memasang build debug lebih dulu, lalu menginventaris isi direktori
#     `shared_prefs` milik aplikasi.
#   - Nilai yang disimpan lewat `flutter_secure_storage` tidak muncul sebagai
#     teks biasa: yang terlihat adalah ciphertext base64 hasil AES-GCM dengan
#     kunci yang dibungkus Android KeyStore.
#   - Log aplikasi pada kanal `campus_notify` tidak memuat token utuh, karena
#     `AppLog` menyaringnya.
#
# Etika: skrip ini menolak berjalan bila paket bukan milik aplikasi ini.
# Jangan mengarahkannya ke aplikasi orang lain.
#
# Pemakaian (dari root repository):
#   powershell -ExecutionPolicy Bypass -File _15_week_15_secure_mobile_development\tool\device_evidence.ps1 -Label "01-login"
#
# Tambahkan -SkipInstall bila build debug sudah terpasang dan hanya ingin
# mengambil bukti baru (mis. setelah login manual).

param(
    [string]$Label = '01-login',
    [string]$Package = 'com.example.u_06_week_6_authentication_security_fcm',
    [switch]$SkipInstall,
    [switch]$Logcat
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

# Pagar etika: paket harus milik project ini.
if ($Package -ne 'com.example.u_06_week_6_authentication_security_fcm') {
    Write-Host "DITOLAK: skrip ini hanya untuk paket aplikasi sendiri." -ForegroundColor Red
    exit 1
}

$devices = (& $adb devices) | Select-String 'device$'
if (-not $devices) {
    Write-Host 'GAGAL: tidak ada perangkat dengan status "device".' -ForegroundColor Red
    exit 1
}

$apkDebug = Join-Path $project 'build\app\outputs\flutter-apk\app-debug.apk'

if (-not $SkipInstall) {
    Write-Host '==> build apk debug' -ForegroundColor Cyan
    Push-Location $project
    try {
        cmd /c 'flutter build apk --debug > nul 2>&1'
        if ($LASTEXITCODE -ne 0) {
            Write-Host 'GAGAL: build debug gagal.' -ForegroundColor Red
            exit 1
        }
    }
    finally {
        Pop-Location
    }

    Write-Host '==> install -r (mempertahankan data bila signature sama)' -ForegroundColor Cyan
    & $adb install -r $apkDebug 2>&1 | Out-String | Write-Host
    & $adb shell am start -n "$Package/.MainActivity" 2>&1 | Out-Null
    Start-Sleep -Seconds 8
}

# --- 1. Inventaris shared_prefs lewat run-as -------------------------------
$prefsFile = Join-Path $evidenceDir 'shared-prefs.txt'

# Bukti harus bisa dibagikan. Token FCM dan kunci API yang tertangkap dari
# perangkat disamarkan SEBELUM ditulis ke berkas, karena berkas ini masuk
# repository. Panjang nilai asli tetap terlihat (lewat jumlah karakter yang
# disisakan) supaya pembaca tahu nilainya memang ada.
function Protect-Secret {
    param([string]$Text)
    $out = $Text
    # Token FCM utuh: "<instance-id>:APA91b<hash>"
    $out = [regex]::Replace($out, '[0-9A-Za-z_\-]{11}:APA91b[A-Za-z0-9_\-]{20,}', 'FCM-TOKEN-<disamarkan>')
    # Kunci Google mentah
    $out = [regex]::Replace($out, 'AIza[0-9A-Za-z_\-]{20,}', 'AIza-<disamarkan>')
    # Bearer token
    $out = [regex]::Replace($out, '(Bearer\s+)[A-Za-z0-9\-._~+/]{20,}', '$1<disamarkan>')
    return $out
}

$report = @()
$report += "# Bukti isi shared_prefs build debug"
$report += "# diambil : $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))"
$report += "# paket   : $Package"
$report += "# perintah: adb shell run-as $Package ..."
$report += "# catatan : token FCM dan kunci API disamarkan sebelum disimpan"
$report += ''

$listing = (& $adb shell run-as $Package ls -la shared_prefs 2>&1) | Out-String
$report += '## ls -la shared_prefs'
$report += $listing.Trim()
$report += ''

# Nama berkas dapat berbeda antarversi plugin, jadi isi direktori dibaca
# lebih dulu lalu setiap berkas XML ditampilkan. Isi mentah dikumpulkan dulu
# (untuk pemeriksaan kebocoran), baru kemudian disamarkan untuk laporan.
$xmlFiles = (& $adb shell run-as $Package ls shared_prefs 2>&1) |
    Where-Object { $_ -match '\.xml$' }

$rawJoined = $listing
foreach ($file in $xmlFiles) {
    $content = (& $adb shell run-as $Package cat "shared_prefs/$file" 2>&1) | Out-String
    $rawJoined += "`n$content"
    $report += "## cat shared_prefs/$file"
    $report += (Protect-Secret $content.Trim())
    $report += ''
}

# Penanda hasil: nilai yang tampak sebagai teks biasa (token/API key) adalah
# kebocoran; ciphertext base64 adalah hasil yang diharapkan. Pemeriksaan ini
# memakai teks SEBELUM disamarkan agar hasilnya jujur.
$plaintextMarkers = @('mock-access-for-', 'mock-refresh-for-', 'AIza')
$leaked = @($plaintextMarkers | Where-Object { $rawJoined.Contains($_) })
$report += '## kesimpulan otomatis'
if ($leaked.Count -eq 0) {
    $report += 'Tidak ditemukan token/API key dalam bentuk teks biasa pada shared_prefs.'
}
else {
    $report += "PERINGATAN: ditemukan penanda teks biasa -> $($leaked -join ', ')"
}
$report | Set-Content -Path $prefsFile -Encoding UTF8

# --- 2. Screenshot ---------------------------------------------------------
# `adb exec-out` di PowerShell 5.1 merusak byte PNG, jadi berkas diambil
# lewat /sdcard seperti pada skrip Minggu 14.
$remote = '/sdcard/week15-shot.png'
$shot = Join-Path $shotDir "$Label.png"
& $adb shell screencap -p $remote 2>&1 | Out-Null
& $adb pull $remote $shot 2>&1 | Out-Null
& $adb shell rm $remote 2>&1 | Out-Null

# --- 3. Logcat kanal aplikasi ---------------------------------------------
# `developer.log(..., name: 'campus_notify')` tetap dicetak dengan tag
# `flutter` di Android; nama kanal ada di dalam pesan. Jadi yang diambil
# adalah seluruh baris proses ini, lalu disaring pada nama kanal — bukan
# `-s campus_notify`, yang tidak akan menemukan apa pun.
if ($Logcat) {
    $logFile = Join-Path $evidenceDir "logcat-$Label.txt"
    $pidApp = (& $adb shell pidof $Package | Out-String).Trim()
    $raw = if ($pidApp) {
        & $adb logcat -d --pid=$pidApp 2>&1
    }
    else {
        & $adb logcat -d -t 4000 2>&1
    }
    # Disamarkan sebelum ditulis: logcat bisa memuat token dari library lain.
    ($raw | Out-String) | ForEach-Object { Protect-Secret $_ } |
        Out-File -FilePath $logFile -Encoding UTF8

    $appLines = @($raw | Select-String 'campus_notify')
    # Kebocoran = nilai utuh, bukan nilai yang sudah dipotong `maskSecret`.
    # Token FCM utuh berbentuk "<id>:APA91b..." dan kunci Google "AIza" + 35
    # karakter; keduanya tidak akan cocok dengan "f7ucvfOkReiJ...".
    $leakPattern = 'AIza[0-9A-Za-z_\-]{20,}|[0-9a-zA-Z_\-]{11}:APA91b[A-Za-z0-9_\-]{20,}|Bearer\s+[A-Za-z0-9\-._~+/]{20,}'
    $tokenLines = @($raw | Select-String $leakPattern)
    Write-Host "Logcat     : $logFile" -ForegroundColor Green
    Write-Host "  baris kanal campus_notify : $($appLines.Count)"
    Write-Host "  baris memuat nilai utuh   : $($tokenLines.Count)"
    if ($tokenLines.Count -gt 0) {
        Write-Host '  PERINGATAN: nilai sensitif utuh ditemukan di log.' -ForegroundColor Red
    }
}

$model = (& $adb shell getprop ro.product.model | Out-String).Trim()
$android = (& $adb shell getprop ro.build.version.release | Out-String).Trim()
$debuggable = (& $adb shell getprop ro.debuggable | Out-String).Trim()
$version = (& $adb shell dumpsys package $Package) |
    Select-String 'versionName|versionCode' |
    ForEach-Object { $_.Line.Trim() }

Write-Host ''
Write-Host "Screenshot : $shot" -ForegroundColor Green
Write-Host "Bukti prefs: $prefsFile" -ForegroundColor Green
Write-Host "Perangkat  : $model / Android $android (ro.debuggable=$debuggable)"
$version | ForEach-Object { Write-Host "Versi      : $_" }

if ($leaked.Count -gt 0) {
    Write-Host "PERINGATAN: penanda teks biasa ditemukan -> $($leaked -join ', ')" -ForegroundColor Red
    exit 1
}
