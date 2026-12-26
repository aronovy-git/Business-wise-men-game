[CmdletBinding()]
param(
    [ValidateSet('default','opengl','angle','vulkan','d3d12','reset')]
    [string]$Mode = 'default',
    [string]$Exe = '',
    [switch]$NoPrompt
)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $Exe) {
    $candidate = Get-ChildItem -LiteralPath $scriptDir -Filter '*.exe' -File |
        Where-Object { $_.Name -notmatch 'console|launcher' } |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $candidate) { throw "Game .exe not found next to Start-Game.ps1. Use -Exe <path>." }
    $Exe = $candidate.FullName
}
$Exe = (Resolve-Path -LiteralPath $Exe).Path
$stateDir = Join-Path $env:APPDATA 'Godot\app_userdata\The Sage and the Businessman'
$marker = Join-Path $stateDir 'launcher_startup_in_progress.json'
$settings = Join-Path $stateDir 'launcher_renderer.txt'
$logDir = Join-Path $stateDir 'logs'
New-Item -ItemType Directory -Force -Path $stateDir, $logDir | Out-Null
$log = Join-Path $logDir 'windows_launcher.log'
function Write-LauncherLog([string]$Message) {
    $line = "[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-ddTHH:mm:ssK'), $Message
    Add-Content -LiteralPath $log -Value $line -Encoding UTF8
    Write-Host $line
}
function Get-NextMode([string]$Current) {
    switch ($Current) {
        'default' { 'angle' }
        'opengl' { 'angle' }
        'angle' { 'vulkan' }
        'vulkan' { 'd3d12' }
        default { '' }
    }
}
if ($Mode -eq 'reset') {
    Remove-Item -LiteralPath $marker, $settings -Force -ErrorAction SilentlyContinue
    Write-LauncherLog 'Renderer settings reset to default.'
    exit 0
}
if ($Mode -eq 'default' -and (Test-Path -LiteralPath $settings)) {
    $saved = (Get-Content -LiteralPath $settings -Raw).Trim()
    if ($saved -in @('opengl','angle','vulkan','d3d12')) { $Mode = $saved }
}
if (Test-Path -LiteralPath $marker) {
    try { $previous = Get-Content -LiteralPath $marker -Raw | ConvertFrom-Json } catch { $previous = $null }
    $failedMode = if ($previous -and $previous.mode) { [string]$previous.mode } else { $Mode }
    $next = Get-NextMode $failedMode
    Write-LauncherLog "Previous startup did not reach first frame (mode=$failedMode)."
    if ($next -and -not $NoPrompt) {
        $answer = Read-Host "Try fallback renderer '$next' now? [Y/n]"
        if ($answer -notmatch '^(n|no)$') { $Mode = $next }
    } elseif ($next) {
        Write-LauncherLog "NoPrompt: not auto-switching; rerun with -Mode $next if needed."
    }
    Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
}
$modeArgs = switch ($Mode) {
    'opengl' { @('--rendering-method','gl_compatibility','--rendering-driver','opengl3','--verbose') }
    'angle' { @('--rendering-method','gl_compatibility','--rendering-driver','opengl3_angle','--verbose') }
    'vulkan' { @('--rendering-method','mobile','--rendering-driver','vulkan','--verbose') }
    'd3d12' { @('--rendering-method','mobile','--rendering-driver','d3d12','--verbose') }
    default { @('--verbose') }
}
@{ mode=$Mode; exe=$Exe; started=(Get-Date -Format 'o'); args=$modeArgs } |
    ConvertTo-Json | Set-Content -LiteralPath $marker -Encoding UTF8
Set-Content -LiteralPath $settings -Value $Mode -Encoding ASCII
Write-LauncherLog "Starting mode=$Mode exe=$Exe args=$($modeArgs -join ' ')"
$process = Start-Process -FilePath $Exe -ArgumentList $modeArgs -WorkingDirectory $scriptDir -PassThru -Wait
$exitCode = $process.ExitCode
# Godot clears its own marker after first frame. The launcher marker is a
# pre-script guard: a clean process exit clears it; crash/hang-kill leaves the
# in-game marker/log for diagnosis, while nonzero exit keeps launcher marker.
if ($exitCode -eq 0) {
    Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
    Write-LauncherLog "Exited cleanly mode=$Mode exit=0. Diagnostics: $logDir"
} else {
    Write-LauncherLog "Exited nonzero mode=$Mode exit=$exitCode. Marker kept; next launch will offer fallback. Diagnostics: $logDir"
}
exit $exitCode
