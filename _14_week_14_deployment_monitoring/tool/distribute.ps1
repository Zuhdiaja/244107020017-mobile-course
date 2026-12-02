# Mendistribusikan APK kandidat beta ke tester lewat Firebase App Distribution.
#
# Kenapa App Distribution, bukan Play Console Internal testing:
# applicationId project ini masih `com.example.*`, dan Play Console menolak
# prefix itu. App Distribution menerima package apa pun dan tidak menuntut
# akun Play Console. Keterbatasan: tester harus menerima undangan, dan
# aplikasi tidak bisa "update" lewat Play Store.
#
# Pemakaian (dari root repository):
#   powershell -ExecutionPolicy Bypass -File _14_week_14_deployment_monitoring\tool\distribute.ps1 `
#       -Testers "email1@gmail.com,email2@gmail.com"
#
# Prasyarat (sekali saja):
#   npm install -g firebase-tools
#   firebase login
#
# Tanpa argumen -Testers, skrip berhenti: mengirim build ke orang yang tidak
# diminta adalah kesalahan, bukan default yang aman.

param(
    [Parameter(Mandatory = $true)]
    [string]$Testers,

    [string]$ReleaseNotes = 'Beta 1.0.0+3 - Crashlytics + Analytics, belum ada perubahan perilaku.',
    [string]$AppId = '1:205882060870:android:dd61b395a60ec2f6445a47',
    [string]$Project = 'campus-notify-zuhdi',
    [string]$ApkPath = ''
)

$ErrorActionPreference = 'Continue'

$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$projectDir = Join-Path $repoRoot '_12_week_12_testing_quality_assurance'
if ([string]::IsNullOrWhiteSpace($ApkPath)) {
    $ApkPath = Join-Path $projectDir 'build\app\outputs\flutter-apk\app-release.apk'
}
$evidenceDir = Join-Path $PSScriptRoot '..\docs\evidence'

if (-not (Test-Path $ApkPath)) {
    Write-Host "GAGAL: APK tidak ditemukan - $ApkPath" -ForegroundColor Red
    Write-Host 'Jalankan dulu: tool\release_build.ps1' -ForegroundColor Yellow
    exit 1
}

# Firebase CLI adalah paket npm: di PowerShell 5.1, shim `firebase.ps1` bisa
# diblokir ExecutionPolicy. Panggil `firebase.cmd` lewat cmd agar konsisten
# dengan cara skrip Minggu 13 memanggil `flutter.bat`.
$probe = cmd /c "firebase.cmd --version 2>&1"
if ($LASTEXITCODE -ne 0) {
    Write-Host 'GAGAL: Firebase CLI tidak tersedia.' -ForegroundColor Red
    Write-Host 'Pasang dulu: npm install -g firebase-tools lalu firebase login' -ForegroundColor Yellow
    exit 1
}
Write-Host "Firebase CLI: $($probe | Select-Object -First 1)" -ForegroundColor DarkGray

$hash = (Get-FileHash $ApkPath -Algorithm SHA256).Hash.ToLower()
$sizeMB = [math]::Round((Get-Item $ApkPath).Length / 1MB, 2)
$commit = (cmd /c 'git rev-parse HEAD' | Out-String).Trim()

Write-Host ''
Write-Host "APK    : $ApkPath" -ForegroundColor Cyan
Write-Host "Ukuran : $sizeMB MB"
Write-Host "SHA-256: $hash"
Write-Host "Commit : $commit"
Write-Host "Tester : $Testers"
Write-Host ''

$cmd = 'firebase.cmd appdistribution:distribute "' + $ApkPath + '"' +
    ' --app "' + $AppId + '"' +
    ' --project "' + $Project + '"' +
    ' --testers "' + $Testers + '"' +
    ' --release-notes "' + $ReleaseNotes + '"'

$log = Join-Path ([System.IO.Path]::GetTempPath()) 'appdistribution.log'
cmd /c "$cmd > `"$log`" 2>&1" | Out-Null
$code = $LASTEXITCODE
$output = (Get-Content $log -Raw -ErrorAction SilentlyContinue | Out-String).Trim()
Remove-Item $log -Force -ErrorAction SilentlyContinue

Write-Host $output
Write-Host ''

if ($code -ne 0) {
    Write-Host "GAGAL: distribusi (exit $code)" -ForegroundColor Red
    Write-Host 'Penyebab umum: belum `firebase login`, App ID salah, atau tester bukan email Google.' -ForegroundColor Yellow
    exit 1
}

if (-not (Test-Path $evidenceDir)) {
    New-Item -ItemType Directory -Path $evidenceDir -Force | Out-Null
}
$record = [pscustomobject]@{
    distributedAt = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
    commit        = $commit
    apkSha256     = $hash
    apkSizeMB     = $sizeMB
    testers       = $Testers
    appId         = $AppId
    project       = $Project
    releaseNotes  = $ReleaseNotes
    consoleOutput = $output
}
$record | ConvertTo-Json -Depth 4 |
    Set-Content -Path (Join-Path $evidenceDir 'app-distribution.json') -Encoding UTF8

Write-Host 'Distribusi selesai. Salin release ID/tautan dari keluaran di atas.' -ForegroundColor Green
