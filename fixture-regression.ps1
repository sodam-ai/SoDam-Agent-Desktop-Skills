# fixture-regression.ps1 -- regression check for the sodam-desktop skill (fixture window only).
# Usage (Windows PowerShell 5.1), only while NOBODY IS TYPING on this PC (about 1 minute):
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\fixture-regression.ps1 -ConfirmNoTyping
# Why: the new fixture window may take keyboard focus, so keys typed at that moment can land in it.
#
# What it does (nothing else):
#   1. Refuses to start without -ConfirmNoTyping, if virtual memory use >= 90%, or if a fixture window is already open.
#   2. Launches ONLY the skill's own assets\fixture-window.ps1 (title: so-dam test window), polls up to 30 times.
#      It works only on a window with that title AND the process id it launched itself.
#   3. Quiet-mode operations on that window only: set-value (English, then Korean), check, set-value combo,
#      password field (fake value), click OK, read the result line, compare with the file.
#   4. Closes ONLY the process it launched (through its own process handle). It deletes its temp FILES (never folders)
#      only when the lifecycle log proves that this process created them; otherwise it keeps and reports them.
# It never uses --headed, press, --force, --cdp, and never touches any other app or window.
# It never prints what a field or the result contains: only match true/false, field names that differ, and lengths.
# A failed or odd query is never a PASS. Each action is tried once (a click is never retried).
# Exit code: 0 = all PASS, 1 = some FAIL, 2 = not started.
#
# This file must stay ASCII-only (Windows PowerShell 5.1 reads BOM-less UTF-8 as CP949). Korean text is built from code points.
param([switch]$ConfirmNoTyping)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
$OutputEncoding = New-Object System.Text.UTF8Encoding($false)

function K([int[]]$codes) { return (-join ($codes | ForEach-Object { [char]$_ })) }

$titleText  = K 0xC18C,0xB2F4,0x20,0xC2DC,0xD5D8,0xCC3D   # fixture window title
$nameLabel  = K 0xC774,0xB984
$agreeLabel = K 0xB3D9,0xC758
$fruitLabel = K 0xACFC,0xC77C
$okLabel    = K 0xD655,0xC778
$apple      = K 0xC0AC,0xACFC
$grape      = K 0xD3EC,0xB3C4
$resultWord = K 0xACB0,0xACFC
$koreanName = K 0xD14C,0xC2A4,0xD2B8

$script:pass = 0
$script:fail = 0
function Report([string]$id, [bool]$ok, [string]$detail) {
    if ($ok) { $script:pass++; $tag = 'PASS' } else { $script:fail++; $tag = 'FAIL' }
    Write-Output ($tag + ' ' + $id + ' : ' + $detail)
}

# ok must be the boolean true (the string "false" would count as true in a plain test).
function Test-Ok($r) { return [bool](($null -ne $r) -and ($r.ok -is [bool]) -and $r.ok) }

# Only a short upper-case error code is ever printed.
function Get-Code($r) {
    if (Test-Ok $r) { return 'ok' }
    $code = ''
    try { $code = [string]$r.error.code } catch { }
    if ($code -cmatch '^[A-Z0-9_]{1,40}$') { return $code }
    return 'error_without_code'
}

function New-Failure([string]$code) { return [pscustomobject]@{ ok = $false; data = $null; error = [pscustomobject]@{ code = $code } } }

function Invoke-Ad([string[]]$AdArgs) {
    $global:LASTEXITCODE = 0
    $raw = & agent-desktop @AdArgs
    $exitCode = $global:LASTEXITCODE
    try { $parsed = (($raw -join "`n") | ConvertFrom-Json) } catch { return (New-Failure 'UNPARSABLE_OUTPUT') }
    if ($null -eq $parsed) { return (New-Failure 'EMPTY_OUTPUT') }
    if (($exitCode -ne 0) -and (Test-Ok $parsed)) { return (New-Failure ('EXIT_' + $exitCode)) }
    return $parsed
}

function Get-Windows {
    # A failed query must never look like "0 windows". It throws, and each caller decides: not started, keep polling, or FAIL.
    $r = Invoke-Ad @('list-windows', '--app', 'powershell.exe')
    if (-not (Test-Ok $r)) { throw ('list-windows query failed: ' + (Get-Code $r)) }
    if (-not ($r.data -is [array])) { throw 'list-windows query failed: DATA_NOT_A_LIST' }   # null or {} is not "0 windows"
    foreach ($entry in @($r.data)) {   # an entry without title and pid is not a window list: never count it as "0 windows"
        $names = @()
        if ($null -ne $entry) { $names = @($entry.PSObject.Properties.Name) }
        if (-not (($names -contains 'title') -and ($names -contains 'pid'))) { throw 'list-windows query failed: ODD_ENTRY' }
        # An empty title is normal (hidden windows), but a missing value is not.
        if (($null -eq $entry.title) -or ($null -eq $entry.pid)) { throw 'list-windows query failed: ODD_ENTRY' }
    }
    return @(@($r.data) | Where-Object { $_.title -ceq $titleText })
}

function Get-Ref([string]$winId, [string]$role, [string]$name) {
    $r = Invoke-Ad @('find', '--window-id', $winId, '--role', $role, '--name', $name, '--exact', '--first')
    if ((Test-Ok $r) -and $r.data -and $r.data.match -and $r.data.match.ref_id) { return [string]$r.data.match.ref_id }
    return $null
}

# Returns the result line only when the query worked and there is exactly one result line.
function Get-ResultLine([string]$winId) {
    $r = Invoke-Ad @('find', '--window-id', $winId, '--text', $resultWord)
    if (-not (Test-Ok $r)) { return $null }
    $hit = @(@($r.data.matches) | Where-Object { $_ -and $_.role -eq 'statictext' -and $_.name -clike ($resultWord + '*') })
    if ($hit.Count -eq 1) { return [string]$hit[0].name }
    return $null
}

# Describes a comparison WITHOUT showing the actual text (it may contain keys somebody typed).
function Compare-Safe($actual, [string]$expected) {
    if ($null -eq $actual) { return 'match=False actual=not_readable' }
    if ([string]$actual -ceq $expected) { return ('match=True length=' + $expected.Length) }
    $differs = @()
    foreach ($key in @('name', 'agree', 'combo', 'pw_len')) {
        $pattern = '(^|;|: )' + $key + '=([^;]*)'
        $e = [regex]::Match($expected, $pattern)
        $a = [regex]::Match([string]$actual, $pattern)
        if ($e.Success -and ((-not $a.Success) -or ($a.Groups[2].Value -cne $e.Groups[2].Value))) {
            $differs += ($key + '(len ' + $a.Groups[2].Value.Length + ', expected ' + $e.Groups[2].Value.Length + ')')
        }
    }
    if ($differs.Count -eq 0) { $differs = @('format') }
    return ('match=False actual_len=' + ([string]$actual).Length + ' expected_len=' + $expected.Length + ' differs=' + ($differs -join ','))
}

function Get-Disp($r) {
    $parts = @()
    foreach ($key in @('delivery', 'retry')) {
        $v = ''
        try { $v = [string]$r.data.disposition.$key } catch { }
        if ($v -cmatch '^[a-z_]{1,30}$') { $parts += ($key + '=' + $v) }
    }
    if ($parts.Count -eq 0) { return ('code=' + (Get-Code $r)) }
    return ($parts -join ' ')
}

# The fixture window keeps its two files open while it runs, so they must be read with write sharing allowed
# ([IO.File]::ReadAllText would fail). Returns $null when the file is missing or cannot be read.
function Read-SharedText([string]$path) {
    try {
        $stream = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)
            return $reader.ReadToEnd()
        } finally { $stream.Dispose() }
    } catch { return $null }
}

# Proof that the two files belong to the window we launched: its own start line is in the lifecycle log.
function Test-OwnLog([string]$logPath, [int]$ownProcessId) {
    if ($ownProcessId -le 0) { return $false }
    $text = Read-SharedText $logPath
    if ($null -eq $text) { return $false }
    return [bool]($text -cmatch ('(?m)^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} start pid=' + $ownProcessId + ' ppid=\d+ '))
}

# ---- 0. gate: typing, memory load and leftovers ------------------------------------------------------
if (-not $ConfirmNoTyping) { Write-Output 'NOT STARTED: add -ConfirmNoTyping only while nobody is typing on this PC (the new window may take keyboard focus).'; exit 2 }

$os = Get-CimInstance Win32_OperatingSystem
$memPct = [math]::Round(100 * (($os.TotalVirtualMemorySize - $os.FreeVirtualMemory) / $os.TotalVirtualMemorySize), 1)
Write-Output ('virtual memory use: ' + $memPct + '%')
if ($memPct -ge 90) { Write-Output 'NOT STARTED: virtual memory use is 90% or more (the fixture window can vanish or lag under load).'; exit 2 }

if ([string]::IsNullOrEmpty($env:AGENT_DESKTOP_HOME)) { Write-Output 'NOT STARTED: AGENT_DESKTOP_HOME is not set in this process (PERM_DENIED risk). Open a new terminal.'; exit 2 }

$st = Invoke-Ad @('status')
Report 'S1 status' (Test-Ok $st) (Get-Code $st)
if (-not (Test-Ok $st)) { exit 2 }

$existing = -1
try { $existing = @(Get-Windows).Count } catch { Write-Output ('NOT STARTED: cannot check for an existing fixture window (' + $_.Exception.Message + ').'); exit 2 }
if ($existing -ne 0) { Write-Output 'NOT STARTED: a fixture window is already open (would double up). Close it first.'; exit 2 }

# ---- 1. launch the fixture (our own file, our own temp files) -----------------------------------------
$fixture = Join-Path $PSScriptRoot 'sodam-desktop\assets\fixture-window.ps1'
if (-not (Test-Path -LiteralPath $fixture)) { Write-Output ('NOT STARTED: fixture script not found: ' + $fixture); exit 2 }
$tag = [guid]::NewGuid().ToString('N')   # full 32 characters: the file name must not collide by accident
$outFile = Join-Path $env:TEMP ('sodam-regress-' + $tag + '.txt')
$lifeFile = $outFile + '.life.txt'
$proc = $null

# Focus measurement (information only, never PASS/FAIL): does the foreground window belong to the process we launched?
# Only a process id is read; no window title or text.
$focusApi = $null
try {
    $focusApi = Add-Type -PassThru -Namespace SodamRegress -Name ('Fg' + $tag) -MemberDefinition '[DllImport("user32.dll")] public static extern System.IntPtr GetForegroundWindow(); [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(System.IntPtr hWnd, out uint processId);'
} catch { $focusApi = $null }
function Get-ForegroundPid {   # 0 = could not be read
    if ($null -eq $focusApi) { return 0 }
    try {
        $owner = [uint32]0
        [void]$focusApi::GetWindowThreadProcessId($focusApi::GetForegroundWindow(), [ref]$owner)
        return [int]$owner
    } catch { return 0 }
}
$script:focusSamples = 0
$script:focusTaken = $false
function Add-FocusSample([int]$ownPid) {
    $front = Get-ForegroundPid
    if ($front -gt 0) { $script:focusSamples++ }
    if (($front -gt 0) -and ($front -eq $ownPid)) { $script:focusTaken = $true }
}

try {
    # Paths are quoted: Start-Process joins the argument list with spaces.
    $proc = Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', ('"' + $fixture + '"'), '-OutFile', ('"' + $outFile + '"'), '-AutoCloseMinutes', '5' -PassThru
    Write-Output ('launched fixture process ' + $proc.Id + ' (auto-close 5 min)')

    $win = $null
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $queryErrors = 0
    $lastQueryError = ''
    $otherSameTitle = 0
    for ($i = 1; $i -le 30; $i++) {
        Start-Sleep -Seconds 1
        Add-FocusSample $proc.Id
        try { $w = @(Get-Windows) }   # @() is required: in Windows PowerShell 5.1 a single object has no .Count
        catch { $queryErrors++; $lastQueryError = $_.Exception.Message; continue }
        $mine = @($w | Where-Object { ([string]$_.pid -eq [string]$proc.Id) -and ([string]$_.id) })   # same title is not enough; an id is required
        $otherSameTitle = $w.Count - $mine.Count
        if ($mine.Count -eq 1) { $win = $mine[0]; break }
    }
    $s2 = 'seconds=' + [math]::Round($sw.Elapsed.TotalSeconds, 1) + ' query_errors=' + $queryErrors + ' same_title_other_process=' + $otherSameTitle
    if ($queryErrors -gt 0) { $s2 = $s2 + ' last_error=' + $lastQueryError }
    Report 'S2 our own fixture window appears within 30 polls' ($null -ne $win) $s2
    if ($null -ne $win) { for ($i = 1; $i -le 5; $i++) { Start-Sleep -Milliseconds 200; Add-FocusSample $proc.Id } }
    $focusState = 'unknown'
    if ($script:focusSamples -gt 0) { $focusState = 'not_seen' }
    if ($script:focusTaken) { $focusState = 'TAKEN' }
    # not_seen does not prove it is safe: it depends on how and when the script was started.
    Write-Output ('INFO focus: fixture_window_in_foreground=' + $focusState + ' samples=' + $script:focusSamples)
    if ($null -eq $win) { throw 'fixture: our window did not appear; no input was sent' }
    $winId = [string]$win.id

    $refName = Get-Ref $winId 'textfield' $nameLabel
    $refAgree = Get-Ref $winId 'checkbox' $agreeLabel
    $refFruit = Get-Ref $winId 'combobox' $fruitLabel
    $refOk = Get-Ref $winId 'button' $okLabel
    $found = @(@($refName, $refAgree, $refFruit, $refOk) | Where-Object { $_ }).Count
    Report 'S3 four controls found (name, agree, fruit, OK)' ($found -eq 4) ('found=' + $found + '/4')
    $tf = Invoke-Ad @('find', '--window-id', $winId, '--role', 'textfield')
    $pwHits = @()
    if (Test-Ok $tf) { $pwHits = @($tf.data.matches | Where-Object { $_ }) }
    # The password field is the textfield WITHOUT a name. Do not compare ref ids: each find returns a new snapshot id.
    $unnamed = @($pwHits | Where-Object { -not $_.name })
    $refPw = $null
    if ($unnamed.Count -eq 1) { $refPw = [string]$unnamed[0].ref_id }
    Report 'S3b password field found (exactly one unnamed textfield)' ([bool]$refPw) ('textfields=' + $pwHits.Count + ' unnamed=' + $unnamed.Count + ' query=' + (Get-Code $tf))
    if (($found -ne 4) -or (-not $refPw)) { throw 'fixture: a required control is missing; no input was sent' }

    $initial = $resultWord + ': -'
    $before = Get-ResultLine $winId
    Report 'R0 result line before any click is the initial value' ($before -ceq $initial) (Compare-Safe $before $initial)
    if ($before -cne $initial) { throw 'fixture: unexpected initial state; no input was sent' }

    # ---- 2. round 1: English name, fruit 1 ---------------------------------------------------------
    $a = Invoke-Ad @('set-value', $refName, 'test')
    $b = Invoke-Ad @('check', $refAgree)
    $c = Invoke-Ad @('set-value', $refFruit, $apple)
    $d = Invoke-Ad @('set-value', $refPw, 'abc')
    Report 'R1a input actions accepted' ((Test-Ok $a) -and (Test-Ok $b) -and (Test-Ok $c) -and (Test-Ok $d)) ('name:' + (Get-Code $a) + ' agree:' + (Get-Code $b) + ' fruit:' + (Get-Code $c) + ' pw:' + (Get-Code $d))
    Write-Output ('     pw set-value disposition: ' + (Get-Disp $d))
    # Stop at the first sign of trouble: text nobody sent may be in a field, so no further input is sent.
    if (-not ((Test-Ok $a) -and (Test-Ok $b) -and (Test-Ok $c) -and (Test-Ok $d))) { throw 'fixture: an input action failed; stopping before the click' }
    $k1 = Invoke-Ad @('click', $refOk)
    Report 'R1b click accepted (not retried)' (Test-Ok $k1) (Get-Disp $k1)
    Start-Sleep -Milliseconds 700
    $line1 = Get-ResultLine $winId
    $want1 = $resultWord + ': name=test;agree=True;combo=' + $apple + ';pw_len=3'
    Report 'R1c result line equals expected (English)' ($line1 -ceq $want1) (Compare-Safe $line1 $want1)
    $file1 = $null
    if (Test-Path -LiteralPath $outFile) { $file1 = Read-SharedText $outFile }
    $wantFile1 = $want1.Substring($resultWord.Length + 2)
    Report 'R1d result file equals the line' (($file1 -ceq $wantFile1) -and ($line1 -ceq ($resultWord + ': ' + $file1))) (Compare-Safe $file1 $wantFile1)
    if (-not ((Test-Ok $k1) -and ($line1 -ceq $want1) -and ($file1 -ceq $wantFile1) -and ($line1 -ceq ($resultWord + ': ' + $file1)))) { throw 'fixture: round 1 did not match; no further input is sent' }

    # ---- 3. round 2: Korean name, fruit 3 ----------------------------------------------------------
    $e = Invoke-Ad @('set-value', $refName, $koreanName)
    $f = Invoke-Ad @('set-value', $refFruit, $grape)
    Report 'R2a input actions accepted' ((Test-Ok $e) -and (Test-Ok $f)) ('name:' + (Get-Code $e) + ' fruit:' + (Get-Code $f))
    if (-not ((Test-Ok $e) -and (Test-Ok $f))) { throw 'fixture: an input action failed; stopping before the click' }
    $k2 = Invoke-Ad @('click', $refOk)
    Report 'R2b click accepted (not retried)' (Test-Ok $k2) (Get-Disp $k2)
    Start-Sleep -Milliseconds 700
    $line2 = Get-ResultLine $winId
    $want2 = $resultWord + ': name=' + $koreanName + ';agree=True;combo=' + $grape + ';pw_len=3'
    Report 'R2c result line equals expected (Korean)' ($line2 -ceq $want2) (Compare-Safe $line2 $want2)
    $file2 = $null
    if (Test-Path -LiteralPath $outFile) { $file2 = Read-SharedText $outFile }
    $wantFile2 = $want2.Substring($resultWord.Length + 2)
    Report 'R2d result file equals the line' (($file2 -ceq $wantFile2) -and ($line2 -ceq ($resultWord + ': ' + $file2))) (Compare-Safe $file2 $wantFile2)

    # ---- 4. lifecycle log: our process started the window and it has not closed by itself ----------
    $life = ''
    if (Test-Path -LiteralPath $lifeFile) { $life = [string](Read-SharedText $lifeFile) }
    $hasStart = $life -cmatch ('start pid=' + $proc.Id + ' ')
    $closed = $life -cmatch 'exit normally|closing reason='
    $running = -not $proc.HasExited   # a crash leaves no "closing" line, so ask the process itself
    Report 'L1 our process still runs; log has its start line and no close line' ($running -and $hasStart -and (-not $closed)) ('running=' + $running + ' start_of_our_pid=' + $hasStart + ' closed=' + $closed)
}
catch {
    $message = [string]$_.Exception.Message
    # Only our own fixed messages are shown; anything else could carry window or field text.
    if (-not ($message -cmatch '^(fixture:|list-windows query failed:)')) { $message = 'unexpected ' + $_.Exception.GetType().Name + ' at line ' + $_.InvocationInfo.ScriptLineNumber }
    Report 'ABORT' $false $message
}
finally {
    # ---- 5. cleanup: only the process we launched, only our own temp files ------------------------
    $procAlive = $false
    if ($null -ne $proc) {
        # The process object holds a handle, so this can only ever end the process we started.
        try { if (-not $proc.HasExited) { $proc.Kill(); [void]$proc.WaitForExit(5000) } } catch { }
        try { $procAlive = -not $proc.HasExited } catch { $procAlive = $true }
    }
    try {   # reading the log must never stop the cleanup below (and its error text must not be shown)
        if (Test-Path -LiteralPath $lifeFile) {
            $lastLife = [string](@(Get-Content -LiteralPath $lifeFile) | Select-Object -Last 1)
            $lifeShape = '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} (start pid=\d+ ppid=\d+|alive|auto-close-timer|closing reason=\w+|exit normally) parent_alive=(True|False|unknown)$'
            if (-not ($lastLife -cmatch $lifeShape)) { $lastLife = '(unrecognized line, hidden)' }
            Write-Output ('life log last line: ' + $lastLife)
        }
    } catch { Write-Output 'life log last line: (not readable)' }
    # Delete only with proof of ownership AND after our process is gone. The exit code is not used for this decision.
    $ownProof = ($null -ne $proc) -and (Test-OwnLog $lifeFile $proc.Id)
    if ($ownProof -and (-not $procAlive)) {
        foreach ($path in @($outFile, $lifeFile)) { if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue } }
        foreach ($path in @($outFile, $lifeFile)) { if (Test-Path -LiteralPath $path) { Write-Output ('NOT DELETED (delete failed; the result file may hold typed text): ' + $path) } }
    } else {
        foreach ($path in @($outFile, $lifeFile)) { if (Test-Path -LiteralPath $path) { Write-Output ('KEPT (not deleted, ownership or process end not proven): ' + $path) } }
    }
    $left = -1   # -1 = not verified. It must stay a FAIL.
    $leftWhy = ''
    for ($i = 1; $i -le 3; $i++) {   # the closed window can stay listed for a moment
        try { $left = @(Get-Windows).Count; $leftWhy = '' } catch { $left = -1; $leftWhy = ' (' + $_.Exception.Message + ')' }
        if ($left -eq 0) { break }
        Start-Sleep -Seconds 1
    }
    $leftText = [string]$left
    if ($left -lt 0) { $leftText = 'unknown' + $leftWhy }
    $leftFiles = @(@($outFile, $lifeFile) | Where-Object { Test-Path -LiteralPath $_ }).Count
    Report 'C1 cleanup verified: windows 0, launched process gone, temp files 0' (($left -eq 0) -and (-not $procAlive) -and ($leftFiles -eq 0)) ('windows=' + $leftText + ' process_alive=' + $procAlive + ' files=' + $leftFiles)
}

$total = $script:pass + $script:fail
if ($script:fail -eq 0) { Write-Output ('RESULT: PASS (' + $script:pass + '/' + $total + ')'); exit 0 }
Write-Output ('RESULT: FAIL (' + $script:pass + ' pass, ' + $script:fail + ' fail)'); exit 1
