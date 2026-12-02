# Mengambil bukti uji dari perangkat Android yang tersambung: screenshot,
# versi aplikasi terpasang, dan potongan logcat yang relevan.
#
# Kenapa skrip, bukan ingatan: laporan beta harus bisa diaudit. Screenshot
# tanpa keterangan versi tidak membuktikan build mana yang diuji, dan logcat
# yang diambil "kira-kira" tidak bisa dicocokkan dengan urutan langkah.
#
# Pemakaian (dari root repository):
#   powershell -ExecutionPolicy Bypass -File _14_week_14_deployment_monitoring\tool\device_check.ps1 `
#       -Label "01-login" -Package com.example.u_06_week_6_authentication_security_fcm
#
# Menambah -Logcat mengambil log aplikasi sejak 2 menit terakhir ke berkas.

param(
    [Parameter(Mandatory = $true)]
    [string]$Label,

    [string]$Package = 'com.example.u_06_week_6_authentication_security_fcm',
    [switch]$Logcat
)

$ErrorActionPreference = 'Stop'

$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
if (-not (Test-Path $adb)) {
    Write-Host "GAGAL: adb tidak ditemukan di $adb" -ForegroundColor Red
    exit 1
}

$evidenceDir = Join-Path $PSScriptRoot '..\docs\evidence'
$shotDir = Join-Path $evidenceDir 'screenshots'
$logDir = Join-Path $evidenceDir 'logcat'
New-Item -ItemType Directory -Path $shotDir -Force | Out-Null
New-Item -ItemType Directory -Path $logDir -Force | Out-Null

$devices = (& $adb devices) | Select-String 'device$'
if (-not $devices) {
    Write-Host 'GAGAL: tidak ada perangkat dengan status "device".' -ForegroundColor Red
    Write-Host 'Cek kabel, lalu terima dialog "Izinkan USB debugging" di HP.' -ForegroundColor Yellow
    exit 1
}

# Screenshot: diambil ke /sdcard lalu ditarik, karena `adb exec-out` di
# PowerShell 5.1 merusak byte biner (CRLF) dan menghasilkan PNG rusak.
$remote = '/sdcard/week14-shot.png'
$local = Join-Path $shotDir "$Label.png"
& $adb shell screencap -p $remote | Out-Null
& $adb pull $remote $local | Out-Null
& $adb shell rm $remote | Out-Null

$version = (& $adb shell dumpsys package $Package) |
    Select-String 'versionName|versionCode' |
    ForEach-Object { $_.Line.Trim() }

$model = (& $adb shell getprop ro.product.model | Out-String).Trim()
$android = (& $adb shell getprop ro.build.version.release | Out-String).Trim()

Write-Host "Screenshot : $local" -ForegroundColor Green
Write-Host "Perangkat  : $model / Android $android"
$version | ForEach-Object { Write-Host "Versi      : $_" }

if ($Logcat) {
    $logFile = Join-Path $logDir "$Label.txt"
    & $adb logcat -d -t 2000 --pid=$((& $adb shell pidof $Package | Out-String).Trim()) 2>$null |
        Out-File -FilePath $logFile -Encoding UTF8
    Write-Host "Logcat     : $logFile" -ForegroundColor Green
}
