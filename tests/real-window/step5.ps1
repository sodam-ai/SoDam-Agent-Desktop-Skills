# step5.ps1 -- real fixture-window checks for sodam-desktop. Run ONLY while nobody is typing on this PC.
#   powershell -NoProfile -ExecutionPolicy Bypass -File step5.ps1 -ConfirmNoTyping
# Order: (1) refusal  (2) fixture-regression.ps1  (3) normal auto-close. A stage runs only if the one before passed.
# Output rule: no line produced by another program is printed. Lines are rebuilt here from fixed words, allowed values,
# numbers, exit codes and our own temp file paths. Command output is kept in memory only. Every call has a time limit.
# A failed query is never "zero windows". Only a process started here is ever ended.
# The two project scripts stay locked (others may read, not write, delete or rename) from before the hash check
# until this process ends. Nobody must type until the last line: in the worst case a run can take about 15 minutes.
# Not covered: this tool file itself, the agent-desktop program, and programs started by a process that was ended.
# ASCII only (Windows PowerShell 5.1). Korean text is built from code points.
param([switch]$ConfirmNoTyping)

$ErrorActionPreference = 'Stop'
$project = 'D:\AI_Dev_Work\2026y\26y_11m_21d_SoDam-Agent-Desktop-Skills'
$fixture = Join-Path $project 'sodam-desktop\assets\fixture-window.ps1'
$regress = Join-Path $project 'fixture-regression.ps1'
$expectedFixtureSha = 'D7FF2A5EAB36'
$expectedRegressSha = '7CBE6302C42D'
$stateHome = 'C:\Users\PC\AppData\Local\agent-desktop-state'
$installed = @(
    'C:\Users\PC\AppData\Roaming\claude-code\skills\sodam-desktop\assets\fixture-window.ps1',
    'C:\Users\PC\.codex_runtime\skills\sodam-desktop\assets\fixture-window.ps1',
    'C:\Users\PC\.codex\skills\sodam-desktop\assets\fixture-window.ps1')
$checkIds = @('S1', 'S2', 'S3', 'S3b', 'R0', 'R1a', 'R1b', 'R1c', 'R1d', 'R2a', 'R2b', 'R2c', 'R2d', 'L1', 'C1')

# ---- pure judging functions (tested without any window) -------------------------------------------
function Format-SafeDetail([string]$detail) {
    # Keep a key=value (or key:value) token only if the value is of the kind that key can have. Anything else is hidden:
    # a typed word or number must never pass just because it looks like a code or a count.
    $codes = 'ok|TIMEOUT|STALE_REF|AMBIGUOUS_TARGET|ELEMENT_NOT_FOUND|WINDOW_NOT_FOUND|APP_NOT_FOUND|ACTION_FAILED|ACTION_NOT_SUPPORTED|POLICY_DENIED|PERM_DENIED|INVALID_ARGS|INTERNAL|CALL_TIMEOUT|UNPARSABLE_OUTPUT|EMPTY_OUTPUT|UNSAFE_ARGUMENT|error_without_code'
    $rules = @(
        '^(match|running|start_of_our_pid|closed|process_alive)=(True|False)$',
        '^(length|actual_len|expected_len|textfields|unnamed|query_errors|same_title_other_process|windows|files)=\d{1,4}$',
        '^found=\d/4$',
        '^seconds=\d{1,3}(\.\d)?$',
        '^match=False$',
        ('^(name|agree|fruit|pw):(' + $codes + ')$'),
        ('^(query|code)=(' + $codes + ')$'),
        '^delivery=(delivered_verified|delivered_unverified|not_delivered)$',
        '^retry=(safe|unsafe)$')
    $kept = @(); $dropped = 0
    foreach ($token in @($detail -split ' ' | Where-Object { $_.Length -gt 0 })) {
        $allowed = $false
        foreach ($rule in $rules) { if ($token -cmatch $rule) { $allowed = $true; break } }
        if ($allowed) { $kept += $token } else { $dropped++ }
    }
    $text = $kept -join ' '
    if ($dropped -gt 0) { $text = ($text + ' (+' + $dropped + ' hidden)').Trim() }
    return $text
}

function Select-SafeLines($lines) {
    $shown = @(); $passed = @(); $failed = @(); $hidden = 0; $flags = @(); $results = @()
    foreach ($line in @($lines)) {
        if (($null -eq $line) -or ($line.Trim().Length -eq 0)) { continue }
        if ($line -cmatch '^(PASS|FAIL) (S1|S2|S3b|S3|R0|R1a|R1b|R1c|R1d|R2a|R2b|R2c|R2d|L1|C1|ABORT) ') {
            $tag = $Matches[1]; $id = $Matches[2]
            $parts = $line -split ' : ', 2
            $detail = ''
            if ($parts.Count -eq 2) { $detail = Format-SafeDetail $parts[1] }
            $shown += ($tag + ' ' + $id + ' ' + $detail).Trim()
            if ($tag -ceq 'PASS') { $passed += $id } else { $failed += $id }
        } elseif ($line -cmatch '^RESULT: PASS \((\d{1,3})/(\d{1,3})\)$') { $shown += $line; $results += $line }
        elseif ($line -cmatch '^RESULT: FAIL \(\d{1,3} pass, \d{1,3} fail\)$') { $shown += $line; $results += $line }
        elseif ($line -cmatch '^virtual memory use: \d{1,3}(\.\d)?%$') { $shown += $line }
        elseif ($line -cmatch '^INFO focus: fixture_window_in_foreground=(TAKEN|not_seen|unknown) samples=\d{1,3}$') { $shown += $line }
        elseif ($line -cmatch '^(KEPT|NOT DELETED|NOT STARTED)') { $flags += $Matches[1]; $shown += ($Matches[1] + ' (reason hidden)') }
        else { $hidden++ }
    }
    return [pscustomobject]@{ shown = $shown; passed = $passed; failed = $failed; results = $results; flags = $flags; hidden = $hidden }
}

function Test-RegressionOutcome([bool]$timedOut, [int]$exitCode, $safe, [int]$leftFiles, [int]$windowsAfter) {
    $why = @()
    if ($timedOut) { $why += 'timed out' }
    if ($exitCode -ne 0) { $why += ('exit=' + $exitCode) }
    foreach ($id in $checkIds) { if (@($safe.passed | Where-Object { $_ -ceq $id }).Count -ne 1) { $why += ('check ' + $id + ' not passed exactly once') } }
    if (@($safe.passed).Count -ne $checkIds.Count) { $why += ('passed lines=' + @($safe.passed).Count) }
    if (@($safe.failed).Count -ne 0) { $why += 'a FAIL line' }
    if ((@($safe.results).Count -ne 1) -or (@($safe.results)[0] -cne 'RESULT: PASS (15/15)')) { $why += 'no single RESULT: PASS (15/15)' }
    if (@($safe.flags).Count -ne 0) { $why += 'a KEPT, NOT DELETED or NOT STARTED line' }
    if ($leftFiles -ne 0) { $why += ('temp files left=' + $leftFiles) }
    if ($windowsAfter -ne 0) { $why += ('fixture windows after=' + $windowsAfter) }
    return @($why)
}

# Start-to-exit time of an ended process, measured by Windows. -1 = unknown or still running.
function Get-LifeSeconds($process) {
    try {
        if (-not $process.HasExited) { return -1 }
        $started = $process.StartTime
        $ended = $process.ExitTime
        if (($null -eq $started) -or ($null -eq $ended)) { return -1 }
        return ($ended - $started).TotalSeconds
    } catch { return -1 }
}

function Test-RefusalOutcome($o) {
    $why = @()
    if (-not $o.exited) { $why += 'process did not exit in time' }
    if (($o.lifeSeconds -lt 0) -or ($o.lifeSeconds -gt 30)) { $why += ('process lifetime unknown or over 30 s, seconds=' + [math]::Round($o.lifeSeconds, 1)) }
    if ($o.windowSeen) { $why += 'a fixture window was seen' }
    if (($o.queryFailures -ne 0) -or ($o.queries -lt 1)) { $why += ('window queries ok=' + $o.queries + ' failed=' + $o.queryFailures) }
    if ($o.exitCode -ne 3) { $why += ('exit=' + $o.exitCode) }
    if (-not $o.dummyUnchanged) { $why += 'existing file changed or missing' }
    if (-not $o.partnerAbsent) { $why += 'partner file was created' }
    if ($o.windowsAfter -ne 0) { $why += ('fixture windows after=' + $o.windowsAfter) }
    return @($why)
}

function Get-LifeFacts($text) {
    $facts = [pscustomobject]@{ lines = 0; badLines = 0; auto = $false; closing = $false; normal = $false }
    if ($null -eq $text) { return $facts }
    $shape = '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} (start pid=\d+ ppid=\d+|alive|auto-close-timer|closing reason=\w+|exit normally) parent_alive=(True|False|unknown)$'
    $all = @($text -split "`r?`n" | Where-Object { $_.Length -gt 0 })
    $facts.lines = $all.Count
    $facts.badLines = @($all | Where-Object { $_ -cnotmatch $shape }).Count
    $facts.auto = [bool](@($all | Where-Object { $_ -cmatch ' auto-close-timer ' }).Count)
    $facts.closing = [bool](@($all | Where-Object { $_ -cmatch ' closing reason=\w+ ' }).Count)
    $facts.normal = [bool](@($all | Where-Object { $_ -cmatch ' exit normally ' }).Count)
    return $facts
}

function Test-NormalCloseOutcome($o) {
    $why = @()
    if (-not $o.appeared) { $why += 'own window did not appear' }
    if (-not $o.proofWhileOpen) { $why += 'own start line not found while open' }
    if (-not $o.exitedByItself) { $why += 'did not exit by itself' }
    if ($o.seconds -lt 45) { $why += ('ended too early, seconds=' + $o.seconds) }
    if ($o.exitCode -ne 0) { $why += ('exit=' + $o.exitCode) }
    if (($o.facts.badLines -ne 0) -or (-not $o.facts.auto) -or (-not $o.facts.closing) -or (-not $o.facts.normal)) { $why += ('life log: bad=' + $o.facts.badLines + ' auto=' + $o.facts.auto + ' closing=' + $o.facts.closing + ' normal=' + $o.facts.normal) }
    if ($o.resultLength -ne 0) { $why += ('result file is not empty although nothing was clicked, length=' + $o.resultLength) }
    if (-not $o.released) { $why += 'files still locked after exit' }
    if (-not $o.deleted) { $why += 'own files not deleted' }
    if ($o.windowsAfter -ne 0) { $why += ('fixture windows after=' + $o.windowsAfter) }
    return @($why)
}

# ---- process helpers --------------------------------------------------------------------------------
function Invoke-Bounded([string]$file, [string]$arguments, [int]$timeoutMs, $extraEnvironment, [int]$graceMs = 0) {
    # Runs a program with a time limit; its output stays in memory. Being later than timeoutMs is always reported
    # (timedOut). With graceMs the program then gets that long to finish and clean up by itself. If it is still running
    # afterwards it is ended (endedByTool), so it cannot open a window or send input after this tool has finished.
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $file
    $info.Arguments = $arguments
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $info.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    if ($null -ne $extraEnvironment) { foreach ($key in $extraEnvironment.Keys) { $info.EnvironmentVariables[$key] = $extraEnvironment[$key] } }
    $process = [System.Diagnostics.Process]::Start($info)
    try {
        $outTask = $process.StandardOutput.ReadToEndAsync()
        $errTask = $process.StandardError.ReadToEndAsync()
        $late = -not $process.WaitForExit($timeoutMs)
        if ($late -and (($graceMs -le 0) -or (-not $process.WaitForExit($graceMs)))) { return [pscustomobject]@{ timedOut = $true; endedByTool = $true; code = -999; out = ''; errorChars = -1; id = $process.Id } }
        if (-not ($outTask.Wait(5000) -and $errTask.Wait(5000))) { return [pscustomobject]@{ timedOut = $true; endedByTool = (-not $process.HasExited); code = -999; out = ''; errorChars = -1; id = $process.Id } }
        return [pscustomobject]@{ timedOut = $late; endedByTool = $false; code = $process.ExitCode; out = $outTask.Result; errorChars = $errTask.Result.Length; id = $process.Id }
    } finally {
        try { if (-not $process.HasExited) { $process.Kill(); [void]$process.WaitForExit(5000) } } catch { }
    }
}

# FileShare.Read: while this stream is open others can read the file but cannot write, delete or rename it.
# Opening fails if another program has the file open for writing right now.
function Open-ReadLock([string]$path) { return (New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)) }
function Get-StreamSha12($stream) {
    $stream.Position = 0
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { $bytes = $sha.ComputeHash([System.IO.Stream]$stream) } finally { $sha.Dispose() }
    return ([System.BitConverter]::ToString($bytes) -replace '-', '').Substring(0, 12)
}
function Read-StreamText($stream) {
    $stream.Position = 0
    $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8, $true, 4096, $true)   # leaves the stream open
    try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}
function Get-Sha12([string]$path) { return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.Substring(0, 12) }
function Get-MemoryPercent { $os = Get-CimInstance Win32_OperatingSystem; return [math]::Round(100 * (($os.TotalVirtualMemorySize - $os.FreeVirtualMemory) / $os.TotalVirtualMemorySize), 1) }
function Stop-Run([string]$message) { Write-Output ('NOT STARTED: ' + $message); exit 2 }

# ---- gate: nothing is loaded from the project and nothing is launched unless proven ------------------
if (-not $ConfirmNoTyping) { Stop-Run 'add -ConfirmNoTyping only while nobody is typing on this PC.' }

# lock first, then hash: no code from these files is loaded or run before they are proven to be the reviewed ones,
# and the locks are held until this process ends, so the files that run later are the files that were hashed
try {
    $fixtureLock = Open-ReadLock $fixture
    $regressLock = Open-ReadLock $regress
} catch { Stop-Run 'a script cannot be locked against changes (missing, or another program is writing it)' }
if ((Get-StreamSha12 $fixtureLock) -ne $expectedFixtureSha) { Stop-Run 'fixture script differs from the reviewed one' }
if ((Get-StreamSha12 $regressLock) -ne $expectedRegressSha) { Stop-Run 'regression script differs from the reviewed one' }
foreach ($copy in $installed) { if ((Get-Sha12 $copy) -ne $expectedFixtureSha) { Stop-Run 'an installed fixture copy differs from the reviewed one' } }

$tokens = $null; $errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput((Read-StreamText $regressLock), [ref]$tokens, [ref]$errors)
if ($errors.Count -ne 0) { Stop-Run 'regression script does not parse' }
foreach ($fn in @('K', 'Test-Ok', 'Get-Code', 'New-Failure', 'Get-Windows', 'Read-SharedText', 'Test-OwnLog')) {
    $node = $ast.Find({ param($n) ($n -is [System.Management.Automation.Language.FunctionDefinitionAst]) -and ($n.Name -eq $fn) }, $true)
    if ($null -eq $node) { Stop-Run ('helper missing: ' + $fn) }
    . ([scriptblock]::Create($node.Extent.Text))
}
$titleText = K 0xC18C,0xB2F4,0x20,0xC2DC,0xD5D8,0xCC3D
$adCommand = (Get-Command 'agent-desktop.cmd' -CommandType Application | Select-Object -First 1).Source

# own wrapper (replaces the one in the regression script): time limit, and stderr is never shown
function Invoke-Ad([string[]]$AdArgs) {
    foreach ($a in $AdArgs) { if ($a -cnotmatch '^[A-Za-z0-9_.\-]+$') { return (New-Failure 'UNSAFE_ARGUMENT') } }
    $r = Invoke-Bounded $env:ComSpec ('/d /c ""' + $adCommand + '" ' + ($AdArgs -join ' ') + '"') 20000 $null
    if ($r.timedOut) { return (New-Failure 'CALL_TIMEOUT') }
    try { $parsed = ($r.out | ConvertFrom-Json) } catch { return (New-Failure 'UNPARSABLE_OUTPUT') }
    if ($null -eq $parsed) { return (New-Failure 'EMPTY_OUTPUT') }
    if (($r.code -ne 0) -and (Test-Ok $parsed)) { return (New-Failure ('EXIT_' + $r.code)) }
    return $parsed
}
function Get-FixtureCount { try { return @(Get-Windows).Count } catch { return -1 } }   # -1 = unknown, never zero

if ($env:AGENT_DESKTOP_HOME -cne $stateHome) { Stop-Run 'AGENT_DESKTOP_HOME is not the dedicated folder in this process' }
$mem = Get-MemoryPercent
Write-Output ('virtual memory use: ' + $mem + '%')
if ($mem -ge 90) { Stop-Run 'virtual memory use is 90% or more' }
$before = Get-FixtureCount
if ($before -ne 0) { Stop-Run ('fixture windows open or unknown (count=' + $before + ')') }

$work = Join-Path ([System.IO.Path]::GetTempPath()) ('sodam-step5-run-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $work)

# The caller takes the handle inside its own try block, so a started process is always tracked.
function Start-Fixture([string]$outPath) {
    return (Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', ('"' + $fixture + '"'), '-OutFile', ('"' + $outPath + '"'), '-AutoCloseMinutes', '1' -PassThru)
}
function Stop-Own($p) {   # only through the object of a process started here
    try { if (-not $p.HasExited) { $p.Kill(); [void]$p.WaitForExit(5000) } } catch { }
    try { return [bool]$p.HasExited } catch { return $false }
}

# ---- stage 1: refusal ------------------------------------------------------------------------------
foreach ($case in @('result-exists', 'log-exists')) {
    $out = Join-Path $work ($case + '.txt'); $log = $out + '.life.txt'
    if ($case -eq 'result-exists') { $dummy = $out; $partner = $log } else { $dummy = $log; $partner = $out }
    [System.IO.File]::WriteAllText($dummy, ('dummy-' + $case))
    $hash = Get-Sha12 $dummy
    $o = [pscustomobject]@{ exited = $false; windowSeen = $false; queries = 0; queryFailures = 0; exitCode = -999; lifeSeconds = -1; dummyUnchanged = $false; partnerAbsent = $false; windowsAfter = -1 }
    $p = $null
    try {
        $p = Start-Fixture $out
        $null = $p.Handle   # Windows PowerShell 5.1 returns no ExitCode unless the handle was taken early
        $sw = [Diagnostics.Stopwatch]::StartNew()
        do {
            $n = Get-FixtureCount
            if ($n -lt 0) { $o.queryFailures++ } else { $o.queries++; if ($n -gt 0) { $o.windowSeen = $true; break } }
            if ($p.HasExited) { break }
            Start-Sleep -Milliseconds 300
        } while ($sw.Elapsed.TotalSeconds -lt 30)
        $o.exited = [bool]$p.HasExited
        if ($o.exited) { $o.exitCode = $p.ExitCode; $o.lifeSeconds = Get-LifeSeconds $p }
    } finally {
        if ($null -ne $p) { if (-not (Stop-Own $p)) { Write-Output ('WARNING: process still running, id=' + $p.Id) } }
    }
    $o.dummyUnchanged = ((Test-Path -LiteralPath $dummy) -and ((Get-Sha12 $dummy) -eq $hash))
    $o.partnerAbsent = -not (Test-Path -LiteralPath $partner)
    Start-Sleep -Seconds 1
    $o.windowsAfter = Get-FixtureCount
    $why = @(Test-RefusalOutcome $o)
    Write-Output (('PASS', 'FAIL')[[int]($why.Count -gt 0)] + ' stage1 refusal ' + $case + ' : exit=' + $o.exitCode + ' window_seen=' + $o.windowSeen + ' queries=' + $o.queries + $(if ($why.Count) { ' reasons=' + ($why -join '; ') } else { '' }))
    if ($why.Count) { Write-Output ('STOPPED after stage 1. Dummy files kept in ' + $work); exit 1 }
    [System.IO.File]::Delete($dummy)   # our own dummy file, created above
}

# ---- stage 2: the regression script, once, with its own empty temp folder ---------------------------
$mem = Get-MemoryPercent
if (($mem -ge 90) -or ((Get-FixtureCount) -ne 0)) { Write-Output ('STOPPED before stage 2: memory=' + $mem + '% or fixture window count not zero.'); exit 1 }
$regressTemp = Join-Path $work 'regress-temp'
[void](New-Item -ItemType Directory -Path $regressTemp)
# first limit 6 min (longer than the 5 min auto-close of the fixture), then up to 5.5 min for the regression script to
# finish its own cleanup. Only after that is our own regression process ended; no other process is touched.
$regressTimeoutMs = 360000
$regressGraceMs = 330000
$run = Invoke-Bounded (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') ('-NoProfile -ExecutionPolicy Bypass -File "' + $regress + '" -ConfirmNoTyping') $regressTimeoutMs @{ TEMP = $regressTemp; TMP = $regressTemp } $regressGraceMs
if ($run.timedOut) { Write-Output ('regression was late (over ' + ($regressTimeoutMs / 1000) + ' s). Still running at the end and therefore ended by this tool: ' + $run.endedByTool + ' (process id=' + $run.id + ')') }
$safe = Select-SafeLines @($run.out -split "`r?`n")
$safe.shown | ForEach-Object { Write-Output ('  ' + $_) }
Write-Output ('hidden output lines (not shown): ' + $safe.hidden + ' / error stream characters (not shown): ' + $run.errorChars)
$left = @(Get-ChildItem -LiteralPath $regressTemp -File -Filter 'sodam-regress-*')
$left | ForEach-Object { Write-Output ('LEFT temp file (not opened, not deleted): ' + $_.FullName) }
Start-Sleep -Seconds 1
$windowsAfter = Get-FixtureCount
if ($windowsAfter -ne 0) { Write-Output ('WARNING: fixture window count=' + $windowsAfter + ' (-1 = unknown). Do not type yet: look for the test window and close it yourself, or wait for its 5 minute auto-close.') }
$why = @(Test-RegressionOutcome $run.timedOut $run.code $safe $left.Count $windowsAfter)
Write-Output (('PASS', 'FAIL')[[int]($why.Count -gt 0)] + ' stage2 regression' + $(if ($why.Count) { ' : ' + ($why -join '; ') } else { ' : exit=0, 15 checks each passed once, cleanup ok' }))
if ($why.Count) { Write-Output 'STOPPED after stage 2. Not run again.'; exit 1 }

# ---- stage 3: normal auto-close, no input and no click ----------------------------------------------
$mem = Get-MemoryPercent
Write-Output ('virtual memory use before stage 3: ' + $mem + '%')
if (($mem -ge 90) -or ((Get-FixtureCount) -ne 0)) { Write-Output 'STOPPED before stage 3: memory 90% or more, or fixture window count not zero.'; exit 1 }
$out = Join-Path $work ('normal-' + [guid]::NewGuid().ToString('N') + '.txt'); $log = $out + '.life.txt'
$o = [pscustomobject]@{ appeared = $false; proofWhileOpen = $false; exitedByItself = $false; seconds = 0; exitCode = -999; facts = (Get-LifeFacts $null); resultLength = -1; released = $false; deleted = $false; windowsAfter = -1 }
$p = $null
$ended = $false
try {
    $p = Start-Fixture $out
    $null = $p.Handle
    $sw = [Diagnostics.Stopwatch]::StartNew()
    for ($i = 1; $i -le 30; $i++) {
        Start-Sleep -Seconds 1
        try { $mine = @(Get-Windows | Where-Object { [string]$_.pid -eq [string]$p.Id }) } catch { continue }
        if ($mine.Count -eq 1) { $o.appeared = $true; break }
        if ($p.HasExited) { break }
    }
    if ($o.appeared) {
        $o.proofWhileOpen = Test-OwnLog $log $p.Id
        $o.exitedByItself = $p.WaitForExit(100000)
        $o.seconds = [math]::Round($sw.Elapsed.TotalSeconds, 0)
        if ($o.exitedByItself) { $o.exitCode = $p.ExitCode }
    }
} finally {
    if ($null -ne $p) { $ended = Stop-Own $p }
}
$o.facts = Get-LifeFacts (Read-SharedText $log)
if (Test-Path -LiteralPath $out) { $o.resultLength = (Get-Item -LiteralPath $out).Length }
if ($ended -and (Test-OwnLog $log $p.Id)) {
    try {
        foreach ($f in @($out, $log)) { $s = [System.IO.File]::Open($f, 'Open', 'ReadWrite', 'None'); $s.Dispose() }
        $o.released = $true
    } catch { }
    foreach ($f in @($out, $log)) { try { [System.IO.File]::Delete($f) } catch { } }
    $o.deleted = (-not (Test-Path -LiteralPath $out)) -and (-not (Test-Path -LiteralPath $log))
}
foreach ($f in @($out, $log)) { if (Test-Path -LiteralPath $f) { Write-Output ('LEFT temp file (not opened): ' + $f) } }
Start-Sleep -Seconds 1
$o.windowsAfter = Get-FixtureCount
$why = @(Test-NormalCloseOutcome $o)
Write-Output (('PASS', 'FAIL')[[int]($why.Count -gt 0)] + ' stage3 normal close : seconds=' + $o.seconds + ' exit=' + $o.exitCode + $(if ($why.Count) { ' reasons=' + ($why -join '; ') } else { ' life log complete, files released and deleted' }))
if ($why.Count) { exit 1 }
Write-Output 'RESULT step5: all three stages PASS'
exit 0
