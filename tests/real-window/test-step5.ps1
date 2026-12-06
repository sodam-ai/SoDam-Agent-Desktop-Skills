# Windowless tests of step5.ps1: parse, ascii, alias clashes, the gate without the switch, and the judging functions with made-up data.
$ErrorActionPreference = 'Stop'
$tool = Join-Path $PSScriptRoot 'step5.ps1'
$regressionScript = 'D:\AI_Dev_Work\2026y\26y_11m_21d_SoDam-Agent-Desktop-Skills\fixture-regression.ps1'
$script:pass = 0; $script:fail = 0
function Report([string]$name, [bool]$ok, [string]$detail = '') {
    if ($ok) { $script:pass++; $tag = 'PASS' } else { $script:fail++; $tag = 'FAIL' }
    Write-Output ($tag + ' ' + $name + $(if ($detail) { ' : ' + $detail } else { '' }))
}
function Get-Tree([string]$path) {
    $t = $null; $e = $null
    $tree = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$t, [ref]$e)
    return [pscustomobject]@{ tree = $tree; errors = @($e).Count }
}
$parsed = Get-Tree $tool
$ast = $parsed.tree
Report 'parse' ($parsed.errors -eq 0) ('errors=' + $parsed.errors)
Report 'ascii' (@([System.IO.File]::ReadAllBytes($tool) | Where-Object { $_ -gt 127 }).Count -eq 0)

# no helper may share its name with a built-in alias (an alias wins over a function)
$aliases = @(Get-Alias | ForEach-Object { $_.Name.ToLowerInvariant() })
$names = @(foreach ($tree in @($ast, (Get-Tree $PSCommandPath).tree, (Get-Tree $regressionScript).tree)) {
    $tree.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { $_.Name }
})
$clash = @($names | Where-Object { $aliases -contains $_.ToLowerInvariant() })
Report 'no function name collides with an alias (tool, tests, regression)' (($names.Count -gt 20) -and ($clash.Count -eq 0)) ('functions=' + $names.Count + ' clashes=' + ($clash -join ','))

# the gate is the first thing that runs: without the switch nothing else may happen
$text = [System.IO.File]::ReadAllText($tool)
$gateAt = $text.IndexOf("if (-not `$ConfirmNoTyping) { Stop-Run")
Report 'gate comes before any launch or query' (($gateAt -gt 0) -and ($gateAt -lt $text.IndexOf('Start-Process')) -and ($gateAt -lt $text.IndexOf('function Get-FixtureCount')))
function Get-RunFolderCount { return (@(Get-ChildItem -LiteralPath ([System.IO.Path]::GetTempPath()) -Directory -Filter 'sodam-step5-run-*').Count + @(Get-ChildItem -LiteralPath $PSScriptRoot -Directory -Filter 'run-*').Count) }
$runsBefore = Get-RunFolderCount
$out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $tool
$gateExit = $LASTEXITCODE
Report 'without -ConfirmNoTyping: NOT STARTED, exit 2, no run folder' (($gateExit -eq 2) -and (($out -join ' ') -match '^NOT STARTED') -and ((Get-RunFolderCount) -eq $runsBefore)) ('exit=' + $gateExit)

foreach ($fn in @('Format-SafeDetail', 'Select-SafeLines', 'Test-RegressionOutcome', 'Test-RefusalOutcome', 'Get-LifeFacts', 'Test-NormalCloseOutcome', 'Invoke-Bounded', 'Open-ReadLock', 'Get-StreamSha12', 'Read-StreamText', 'Get-LifeSeconds')) {
    $node = $ast.Find({ param($n) ($n -is [System.Management.Automation.Language.FunctionDefinitionAst]) -and ($n.Name -eq $fn) }, $true)
    if ($null -eq $node) { Report ('tool has function ' + $fn) $false; continue }
    . ([scriptblock]::Create($node.Extent.Text))
}
$checkIds = @('S1', 'S2', 'S3', 'S3b', 'R0', 'R1a', 'R1b', 'R1c', 'R1d', 'R2a', 'R2b', 'R2c', 'R2d', 'L1', 'C1')

# the check ids must be the ones the regression script really reports
$regSource = [System.IO.File]::ReadAllText($regressionScript)
$reported = @([regex]::Matches($regSource, "Report '([A-Z]\d[a-d]?) ") | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
Report 'check ids equal the ids in the regression script' ((($reported | Sort-Object -CaseSensitive) -join ',') -ceq (($checkIds | Sort-Object -CaseSensitive) -join ',')) ('reported=' + $reported.Count)

# order: lock, then hash the locked streams, then parse the text read from the locked stream
$lockAt = $text.IndexOf('$regressLock = Open-ReadLock $regress')
$hashAt = $text.IndexOf('(Get-StreamSha12 $regressLock) -ne $expectedRegressSha')
$fixtureHashAt = $text.IndexOf('(Get-StreamSha12 $fixtureLock) -ne $expectedFixtureSha')
$copyAt = $text.IndexOf("Stop-Run 'an installed fixture copy")
$loadAt = $text.IndexOf('Parser]::ParseInput((Read-StreamText $regressLock)')
Report 'locks come first, then hash checks, then loading project code' (($lockAt -gt 0) -and ($lockAt -lt $hashAt) -and ($lockAt -lt $fixtureHashAt) -and ($hashAt -lt $loadAt) -and ($fixtureHashAt -lt $loadAt) -and ($copyAt -gt 0) -and ($copyAt -lt $loadAt))
Report 'no second read of the regression script by path for loading' (-not $text.Contains('ParseFile($regress'))
Report 'locks are not released before the end of the run' (-not ($text -cmatch '\$(fixtureLock|regressLock)\.(Dispose|Close)\('))
Report 'run folder is in the system temp folder, not next to the tool' ($text.Contains("Join-Path ([System.IO.Path]::GetTempPath()) ('sodam-step5-run-'") -and (-not $text.Contains('Join-Path $PSScriptRoot')))

# output rebuilding
$sample = @(
    'PASS R1c result line equals expected (English) : match=True length=40',
    'FAIL R2c result line equals expected (Korean) : match=False actual_len=47 differs=name(len 7, SECRETWORD',
    'PASS S1 SECRET-IN-DESCRIPTION : ok SECRET-DETAIL name=SECRET code:SECRETlower',
    'PASS C1 cleanup verified: windows 0, launched process gone, temp files 0 : windows=0 process_alive=False files=0',
    'PASS XYZ SECRET', 'some raw SECRET line', 'RESULT: PASS (15/15) SECRET', 'virtual memory use: 80.1% SECRET',
    'KEPT (not deleted, SECRET): C:\x', 'NOT DELETED (delete failed SECRET): p', 'life log last line: SECRET')
$filtered = Select-SafeLines $sample
Report 'filter: no secret text in any shown line' ((($filtered.shown -join "`n") -cnotmatch 'SECRET') -and ($filtered.shown.Count -eq 6)) ('shown=' + $filtered.shown.Count + ' hidden=' + $filtered.hidden)
Report 'filter: allowed values are kept' (($filtered.shown -contains 'PASS R1c match=True length=40') -and ($filtered.shown -contains 'PASS C1 windows=0 process_alive=False files=0'))
Report 'filter: flags are recorded' (($filtered.flags -join ',') -ceq 'KEPT,NOT DELETED')
foreach ($bad in @('name=1234', 'name:1234', 'name=SECRET', 'name:SECRET', 'combo=SECRET', 'agree:123456', 'code=SECRET', 'query=A_SECRET', 'match=SECRET', 'length=123456', 'found=9/9', 'seconds=SECRET', 'delivery=secret', 'retry=maybe', 'zzz')) {
    Report ('filter: hidden token ' + $bad) ((Format-SafeDetail $bad) -ceq '(+1 hidden)')
}
foreach ($good_token in @('match=True', 'match=False', 'length=40', 'actual_len=47', 'expected_len=40', 'found=4/4', 'textfields=2', 'unnamed=1', 'query=ok', 'name:ok', 'agree:ok', 'fruit:TIMEOUT', 'pw:ok', 'delivery=delivered_unverified', 'retry=unsafe', 'code=POLICY_DENIED', 'seconds=7.4', 'query_errors=0', 'same_title_other_process=0', 'running=True', 'start_of_our_pid=True', 'closed=False', 'windows=0', 'process_alive=False', 'files=0')) {
    Report ('filter: shown token ' + $good_token) ((Format-SafeDetail $good_token) -ceq $good_token)
}

# regression judge
function New-Safe($ids, $failedIds, $resultLines, $flagList) { return [pscustomobject]@{ passed = @($ids); failed = @($failedIds); results = @($resultLines); flags = @($flagList) } }
$ok = New-Safe $checkIds @() @('RESULT: PASS (15/15)') @()
Report 'regression: good run passes' (@(Test-RegressionOutcome $false 0 $ok 0 0).Count -eq 0)
Report 'regression: timeout fails' (@(Test-RegressionOutcome $true 0 $ok 0 0).Count -gt 0)
Report 'regression: exit 1 fails' (@(Test-RegressionOutcome $false 1 $ok 0 0).Count -gt 0)
Report 'regression: no output at all fails' (@(Test-RegressionOutcome $false 0 (New-Safe @() @() @() @()) 0 0).Count -gt 0)
Report 'regression: only a fake C1 and a result line fail' (@(Test-RegressionOutcome $false 0 (New-Safe @('C1') @() @('RESULT: PASS (15/15)') @()) 0 0).Count -gt 0)
Report 'regression: one check missing, another twice (still 15 lines) fails' (@(Test-RegressionOutcome $false 0 (New-Safe (@($checkIds | Where-Object { $_ -ne 'R1d' }) + 'C1') @() @('RESULT: PASS (15/15)') @()) 0 0).Count -gt 0)
Report 'regression: a FAIL line fails' (@(Test-RegressionOutcome $false 0 (New-Safe $checkIds @('ABORT') @('RESULT: PASS (15/15)') @()) 0 0).Count -gt 0)
Report 'regression: 14/14 fails' (@(Test-RegressionOutcome $false 0 (New-Safe $checkIds @() @('RESULT: PASS (14/14)') @()) 0 0).Count -gt 0)
Report 'regression: two result lines fail' (@(Test-RegressionOutcome $false 0 (New-Safe $checkIds @() @('RESULT: PASS (15/15)', 'RESULT: PASS (15/15)') @()) 0 0).Count -gt 0)
Report 'regression: a KEPT flag fails' (@(Test-RegressionOutcome $false 0 (New-Safe $checkIds @() @('RESULT: PASS (15/15)') @('KEPT')) 0 0).Count -gt 0)
Report 'regression: leftover temp file fails' (@(Test-RegressionOutcome $false 0 $ok 1 0).Count -gt 0)
Report 'regression: unknown window count fails' (@(Test-RegressionOutcome $false 0 $ok 0 -1).Count -gt 0)

# time limit and environment override, with harmless child processes
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$watch = [Diagnostics.Stopwatch]::StartNew()
$slow = Invoke-Bounded $ps '-NoProfile -Command "Start-Sleep -Seconds 30"' 3000 $null
Report 'time limit: a hanging call ends and is reported' ($slow.timedOut -and ($watch.Elapsed.TotalSeconds -lt 15) -and ($null -eq (Get-Process -Id $slow.id -ErrorAction SilentlyContinue))) ('seconds=' + [math]::Round($watch.Elapsed.TotalSeconds, 1))
$quick = Invoke-Bounded $ps '-NoProfile -Command "Write-Output $env:TEMP; [Console]::Error.WriteLine(''oops''); exit 7"' 30000 @{ TEMP = 'C:\sodam-step5-marker'; TMP = 'C:\sodam-step5-marker' }
Report 'bounded call: exit code, stdout, stderr kept apart, TEMP override reaches the child' ((-not $quick.timedOut) -and ($quick.code -eq 7) -and ($quick.out.Trim() -ceq 'C:\sodam-step5-marker') -and ($quick.errorChars -gt 0)) ('code=' + $quick.code)

# refusal judge
function New-RefusalCase { return [pscustomobject]@{ exited = $true; windowSeen = $false; queries = 2; queryFailures = 0; exitCode = 3; lifeSeconds = 6.2; dummyUnchanged = $true; partnerAbsent = $true; windowsAfter = 0 } }
Report 'refusal: good case passes' (@(Test-RefusalOutcome (New-RefusalCase)).Count -eq 0)
foreach ($change in @(@('exited', $false), @('windowSeen', $true), @('queries', 0), @('queryFailures', 1), @('exitCode', 0), @('exitCode', -999), @('dummyUnchanged', $false), @('partnerAbsent', $false), @('windowsAfter', -1), @('windowsAfter', 1), @('lifeSeconds', 30.4), @('lifeSeconds', 95), @('lifeSeconds', -1))) {
    $o = New-RefusalCase; $o.($change[0]) = $change[1]
    Report ('refusal: ' + $change[0] + '=' + $change[1] + ' fails') (@(Test-RefusalOutcome $o).Count -gt 0)
}

# life log facts and normal-close judge
$stamp = '2026-12-01 00:00:00 '
$full = ($stamp + "start pid=11 ppid=2 parent_alive=True`r`n" + $stamp + "alive parent_alive=True`r`n" + $stamp + "auto-close-timer parent_alive=True`r`n" + $stamp + "closing reason=UserClosing parent_alive=True`r`n" + $stamp + "exit normally parent_alive=True`r`n")
$facts = Get-LifeFacts $full
Report 'life facts: complete log' (($facts.lines -eq 5) -and ($facts.badLines -eq 0) -and $facts.auto -and $facts.closing -and $facts.normal)
Report 'life facts: unknown line is counted as bad' ((Get-LifeFacts ($full + "typed text`r`n")).badLines -eq 1)
Report 'life facts: missing text gives all false' (-not (Get-LifeFacts $null).normal)
function New-NormalCase { return [pscustomobject]@{ appeared = $true; proofWhileOpen = $true; exitedByItself = $true; seconds = 70; exitCode = 0; facts = (Get-LifeFacts $full); resultLength = 0; released = $true; deleted = $true; windowsAfter = 0 } }
Report 'normal close: good case passes' (@(Test-NormalCloseOutcome (New-NormalCase)).Count -eq 0)
foreach ($change in @(@('appeared', $false), @('proofWhileOpen', $false), @('exitedByItself', $false), @('seconds', 10), @('exitCode', 1), @('resultLength', 5), @('resultLength', -1), @('released', $false), @('deleted', $false), @('windowsAfter', -1))) {
    $o = New-NormalCase; $o.($change[0]) = $change[1]
    Report ('normal close: ' + $change[0] + '=' + $change[1] + ' fails') (@(Test-NormalCloseOutcome $o).Count -gt 0)
}
$o = New-NormalCase; $o.facts = Get-LifeFacts ($full -replace 'exit normally', 'alive')
Report 'normal close: log without "exit normally" fails' (@(Test-NormalCloseOutcome $o).Count -gt 0)

# ---- added 2026-12-01: the three problems left by review round 2 -------------------------------------
function Test-Block([string]$name, [scriptblock]$body) { try { & $body } catch { Report ($name + ' ran without error') $false ($_.Exception.GetType().Name) } }
$o = New-RefusalCase; $o.lifeSeconds = 30
Report 'refusal: lifeSeconds=30 passes' (@(Test-RefusalOutcome $o).Count -eq 0)

# (3) the real lifetime of a process, not the time at which we happened to look at it
Test-Block 'lifetime' {
    $short = Start-Process $ps -ArgumentList '-NoProfile', '-Command', 'Start-Sleep -Seconds 4; exit 3' -WindowStyle Hidden -PassThru
    $null = $short.Handle
    Report 'lifetime: a running process gives -1' ((Get-LifeSeconds $short) -eq -1)
    [void]$short.WaitForExit(30000)
    Start-Sleep -Seconds 3
    $life = Get-LifeSeconds $short
    Report 'lifetime: counts start to exit, not the time we looked' (($life -ge 4) -and ($life -lt ((Get-Date) - $short.StartTime).TotalSeconds - 2)) ('seconds=' + [math]::Round($life, 1))
}
Report 'stage 1 passes the measured lifetime to the judge' ($text.Contains('$o.lifeSeconds = Get-LifeSeconds $p'))

# (1) a late regression parent gets a grace period to clean up; it never stays alive after the tool
Test-Block 'grace' {
    $marker = Join-Path ([System.IO.Path]::GetTempPath()) ('sodam-step5-test-' + [guid]::NewGuid().ToString('N') + '.txt')
    $late = Invoke-Bounded $ps ('-NoProfile -Command "Start-Sleep -Seconds 5; Set-Content -LiteralPath ''' + $marker + ''' -Value done"') 2000 $null 30000
    Report 'grace: a late child is reported as timed out but finishes its own work' ($late.timedOut -and (-not $late.endedByTool) -and (Test-Path -LiteralPath $marker) -and ($late.code -eq 0))
    if (Test-Path -LiteralPath $marker) { [System.IO.File]::Delete($marker) }
    $hung = Invoke-Bounded $ps '-NoProfile -Command "Start-Sleep -Seconds 60"' 2000 $null 3000
    Report 'grace: a child that never ends is ended after the grace and reported' ($hung.timedOut -and $hung.endedByTool -and ($null -eq (Get-Process -Id $hung.id -ErrorAction SilentlyContinue)))
    $fast = Invoke-Bounded $ps '-NoProfile -Command "exit 0"' 30000 $null 3000
    Report 'grace: an on-time child is not marked' ((-not $fast.timedOut) -and (-not $fast.endedByTool) -and ($fast.code -eq 0))
}
function Get-Number([string]$name) { $m = [regex]::Match($text, '(?m)^\$' + $name + ' = (\d+)\b'); if ($m.Success) { return [int]$m.Groups[1].Value } return 0 }
$autoMs = [int]([regex]::Match($regSource, "'-AutoCloseMinutes', '(\d+)'").Groups[1].Value) * 60000
Report 'grace: first limit is longer than the fixture auto-close' (($autoMs -gt 0) -and ((Get-Number 'regressTimeoutMs') -ge ($autoMs + 60000))) ('autoMs=' + $autoMs + ' limit=' + (Get-Number 'regressTimeoutMs'))
Report 'grace: second wait also covers one full auto-close' (($autoMs -gt 0) -and ((Get-Number 'regressGraceMs') -ge ($autoMs + 30000)))
Report 'grace: stage 2 uses both numbers' ($text -cmatch '\$regressTimeoutMs @\{ TEMP = \$regressTemp; TMP = \$regressTemp \} \$regressGraceMs')

# (2) while the lock is held nobody can change, delete or rename the script, yet PowerShell can still run it
Test-Block 'lock' {
    $root = Join-Path ([System.IO.Path]::GetTempPath()) ('sodam-step5-locktest-' + [guid]::NewGuid().ToString('N'))
    $inner = Join-Path $root 'inner'
    [void](New-Item -ItemType Directory -Path $inner)
    $dummyScript = Join-Path $inner 'dummy.ps1'
    [System.IO.File]::WriteAllText($dummyScript, "Write-Output 'original'; exit 7")
    $lock = Open-ReadLock $dummyScript
    try {
        Report 'lock: stream hash equals the file hash' ((Get-StreamSha12 $lock) -ceq (Get-FileHash -LiteralPath $dummyScript -Algorithm SHA256).Hash.Substring(0, 12))
        Report 'lock: text from the stream, twice the same' (((Read-StreamText $lock) -ceq "Write-Output 'original'; exit 7") -and ((Read-StreamText $lock) -ceq "Write-Output 'original'; exit 7"))
        foreach ($attempt in @(@('write', { [System.IO.File]::WriteAllText($dummyScript, 'exit 1') }), @('delete', { [System.IO.File]::Delete($dummyScript) }), @('rename', { [System.IO.File]::Move($dummyScript, $dummyScript + '.moved') }), @('rename parent folder', { [System.IO.Directory]::Move($inner, $inner + '-moved') }))) {
            $stopped = $false
            try { & $attempt[1] } catch { $stopped = $true }
            Report ('lock: ' + $attempt[0] + ' is refused while held') $stopped
        }
        $run = Invoke-Bounded $ps ('-NoProfile -ExecutionPolicy Bypass -STA -File "' + $dummyScript + '"') 60000 $null
        Report 'lock: Windows PowerShell still runs the locked script' (($run.code -eq 7) -and ($run.out.Trim() -ceq 'original')) ('code=' + $run.code)
    } finally { $lock.Dispose() }
    $writer = New-Object System.IO.FileStream($dummyScript, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
    try {
        $refused = $false
        try { $second = Open-ReadLock $dummyScript; $second.Dispose() } catch { $refused = $true }
        Report 'lock: cannot be taken while another handle can write' $refused
    } finally { $writer.Dispose() }
    [System.IO.File]::Delete($dummyScript)
    # the two empty folders made by this test stay in the system temp folder (this script deletes files only)
}

Write-Output ('RESULT: ' + $script:pass + ' pass, ' + $script:fail + ' fail')
if ($script:fail -gt 0) { exit 1 }
exit 0
