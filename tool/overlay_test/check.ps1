#requires -Version 7.0
# Use a disposable Android 11 emulator with "Don't keep activities" enabled
# and overlay permission granted. From the project root:
# flutter run -d emulator-XXXX -t tool/overlay_test/fixture.dart [--dart-define=EMULATED_CAMERA=true]
# ./tool/overlay_test/check.ps1 -Device emulator-XXXX
param(
    [Parameter(Mandatory)][ValidatePattern('^emulator-\d+$')][string]$Device,
    [string]$Adb = 'adb'
)
$ErrorActionPreference = 'Stop'
function Invoke-TestShell([string]$Command) {
    $lines = & $Adb -s $Device shell $Command
    if ($LASTEXITCODE) { throw "Failed to run $Command" }
    return ($lines -join "`n").Trim()
}
function Get-CallFrame {
    $windows = Invoke-TestShell 'dumpsys window windows'
    $targets = @($windows -split 'Window #\d+ Window\{' | Where-Object {
        $_ -match 'package=chat\.linyu\.mobile ' -and $_ -match 'ty=APPLICATION_OVERLAY'
    })
    if ($targets.Count -gt 1) { throw 'Duplicate floating windows' }
    if ($targets.Count -eq 1 -and $targets[0] -match 'mHasSurface=true isReadyForDisplay\(\)=true' -and
        $targets[0] -match 'mFrame=\[(\d+),(\d+)\]\[(\d+),(\d+)\]') {
        return "$([int](([int]$Matches[1] + [int]$Matches[3]) / 2)) $([int](([int]$Matches[2] + [int]$Matches[4]) / 2))"
    }
}
function Test-CallRestored {
    $top = Invoke-TestShell 'dumpsys activity activities | grep mResumedActivity || true'
    $call = Invoke-TestShell "logcat -d --pid=$appPid -s flutter:I | grep OverlayQA | tail -1"
    return $top.Contains('chat.linyu.mobile/.MainActivity') -and
        $call.Contains('active=true small=false native=false') -and !(Get-CallFrame)
}
function Get-DestroyEvent {
    Invoke-TestShell "logcat -b events -d --pid=$appPid -s wm_on_destroy_called:I | grep chat.linyu.mobile.MainActivity | tail -1"
}
$appPid = Invoke-TestShell 'pidof chat.linyu.mobile'
if ($appPid -notmatch '^\d+$' -or !(Test-CallRestored)) { throw 'Start the full-screen debug fixture first.' }
foreach ($route in 'Home','BackHome','BackBack','Clock','Settings') {
    $before = Get-DestroyEvent
    if ($route.StartsWith('Back')) {
        Invoke-TestShell 'input keyevent BACK; sleep 0.5'
        if (!(Get-CallFrame)) { throw 'Back did not create a native window' }
    }
    switch ($route) {
        'BackBack' { Invoke-TestShell 'input keyevent BACK' }
        'Clock' { Invoke-TestShell 'am start -a android.intent.action.SHOW_ALARMS' }
        'Settings' { Invoke-TestShell 'am start -a android.settings.SETTINGS' }
        default { Invoke-TestShell 'input keyevent HOME' }
    }
    $deadline = [DateTime]::UtcNow.AddSeconds(9)
    do {
        Start-Sleep -Milliseconds 400
        $after = Get-DestroyEvent
    } until (($after -and $after -ne $before) -or [DateTime]::UtcNow -ge $deadline)
    if (!$after -or $before -eq $after) { throw "$route did not destroy the Activity. Check developer options." }
    Start-Sleep -Milliseconds 600
    if ($route -eq 'Settings') {
        # System Settings can suppress overlays. Check they reappear on Home.
        Invoke-TestShell 'input keyevent HOME; sleep 1'
    }
    $center = Get-CallFrame
    if (!$center) { throw "Window disappeared on $route" }
    Invoke-TestShell "input tap $center"
    $deadline = [DateTime]::UtcNow.AddSeconds(9)
    do {
        Start-Sleep -Milliseconds 400
        $restored = Test-CallRestored
    } until ($restored -or [DateTime]::UtcNow -ge $deadline)
    if (!$restored) { throw "Could not restore the same call on $route" }
    Write-Output "$route passed"
}
