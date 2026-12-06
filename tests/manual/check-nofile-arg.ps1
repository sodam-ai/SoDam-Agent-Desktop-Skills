# Windowless check: does an empty -OutFile ('""') reach fixture-window.ps1 as "no file" and create nothing,
# when started the same way the skill starts it (Start-Process -ArgumentList ... -File) from THIS tool's shell?
# Run it once in each tool (Claude Code, Codex, Antigravity) BEFORE launching a real fixture window.
# Use -Fixture to point at the installed copy of fixture-window.ps1 that the tool really uses.
#
# Safety:
# - No window is created. Only the part of fixture-window.ps1 before any window code is copied and run.
# - The fixture file is read ONCE as bytes; the SHA256 of those same bytes must be the approved one, and only
#   those bytes are used (no second read), otherwise nothing is run (CANNOT-RUN).
# - The original script is only read, never changed or run.
# - The work folder is created only under this script's own folder (_nofile-work\<random>). Neither that folder, nor
#   any of its parent folders up to the drive root, may be a junction/symlink (reparse point), otherwise nothing is run.
# - The copy that is run is held open read-only until the child ends (it cannot be changed, renamed or deleted meanwhile)
#   and its bytes are compared with the intended bytes before and after the run (copyIntact). The lock is released only
#   after the child is known to be finished; on a timeout (90 s) or any uncertainty the lock is kept (global variable)
#   and the result is FAIL-OR-UNCONFIRMED (no summary line). Write/lock/start failures end with a single
#   "RESULT: CANNOT-RUN (...)" line (no summary line).
# - Residual limit: the original fixture is read by path once more at the end only to detect a change; a folder-level
#   replacement of parents cannot be fully prevented by a script, so run this only where you trust the parent folders.
# - TEMP/TMP of the child are pointed at an isolated folder inside it, so nothing is written to the real %TEMP%.
# - The report path is passed to the child by an environment variable, not written into the copied code.
# - The child's exit code must be 0. Output is a short summary only: the report content is compared with the
#   expected text and only True/False is printed.
# - The work folder is NOT deleted by this script (contents: a copy of the script prefix and a one-line report,
#   no personal data); delete it yourself in Explorer if you want.
param([string]$Fixture = (Join-Path $PSScriptRoot '..\..\sodam-desktop\assets\fixture-window.ps1'))
$ErrorActionPreference = 'Stop'
$approvedHash = 'D7FF2A5EAB36FF2A7F05CF7C12833915AD973EDBB94171F70208984762A57202'
try { $orig = (Resolve-Path -LiteralPath $Fixture).Path } catch { 'RESULT: CANNOT-RUN (fixture script not found)'; return }
try { $bytes = [IO.File]::ReadAllBytes($orig) } catch { 'RESULT: CANNOT-RUN (cannot read fixture script)'; return }
$sha = [Security.Cryptography.SHA256]::Create()
$hashBefore = (($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('X2') }) -join '')
if ($hashBefore -ne $approvedHash) { 'RESULT: CANNOT-RUN (fixture script hash is not the approved one; this check is only valid for the approved script)'; return }
$text = [Text.Encoding]::UTF8.GetString($bytes)
$cut = $text.IndexOf('Add-Type -AssemblyName System.Windows.Forms')
if ($cut -lt 0) { 'RESULT: CANNOT-RUN (cut point not found)'; return }
$prefix = $text.Substring(0, $cut)
if ($prefix -match 'Windows\.Forms|ShowDialog|Application\]::Run') { 'RESULT: CANNOT-RUN (window code before cut point)'; return }
function Test-Reparse([string]$p) { return [bool]((Get-Item -LiteralPath $p -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) }
$rootFull = (Resolve-Path -LiteralPath $PSScriptRoot).Path
$anc = $rootFull
while ($anc) {
    if (Test-Reparse $anc) { 'RESULT: CANNOT-RUN (the script folder or one of its parent folders is a junction or symlink)'; return }
    $up = Split-Path -Parent $anc
    if ([string]::IsNullOrEmpty($up) -or $up -eq $anc) { break }
    $anc = $up
}
$root = Join-Path $rootFull '_nofile-work'
try { New-Item -ItemType Directory -Path $root -Force | Out-Null } catch { 'RESULT: CANNOT-RUN (cannot create work folder here)'; return }
if (Test-Reparse $root) { 'RESULT: CANNOT-RUN (work root is a junction or symlink)'; return }
$work = Join-Path $root ([guid]::NewGuid().ToString('N'))
try { New-Item -ItemType Directory -Path $work | Out-Null } catch { 'RESULT: CANNOT-RUN (cannot create work folder here)'; return }
$workFull = (Resolve-Path -LiteralPath $work).Path
if ((Test-Reparse $workFull) -or -not $workFull.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) { 'RESULT: CANNOT-RUN (work folder is not a plain folder under the script folder)'; return }
$temp = Join-Path $workFull 'temp'
$report = Join-Path $workFull 'report.txt'
$tail = "`r`n[IO.File]::WriteAllText(`$env:SODAM_NOFILE_REPORT, ('state=' + `$script:files.state + ' empty=' + (`$resultPath -eq '')))`r`n"
$copy = Join-Path $workFull 'fixture-prefix.ps1'
$copyBytes = (New-Object Text.UTF8Encoding($false)).GetBytes($prefix + $tail)
$hold = $null
try {
    New-Item -ItemType Directory -Path $temp | Out-Null
    [IO.File]::WriteAllBytes($copy, $copyBytes)
    # Keep the copy open read-only (others may only read) until the end, so it cannot be changed, renamed or deleted meanwhile.
    $hold = [IO.File]::Open($copy, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
} catch {
    if ($hold) { $hold.Dispose() }
    'RESULT: CANNOT-RUN (cannot write or lock the work files here)'; return
}
function Test-CopyIntact {
    try {
        $buf = New-Object byte[] $copyBytes.Length
        $null = $hold.Seek(0, [IO.SeekOrigin]::Begin)
        $n = $hold.Read($buf, 0, $buf.Length)
        return (($hold.Length -eq $copyBytes.Length) -and ($n -eq $copyBytes.Length) -and ([Convert]::ToBase64String($buf) -ceq [Convert]::ToBase64String($copyBytes)))
    } catch { return $false }
}
if (-not (Test-CopyIntact)) { $hold.Dispose(); 'RESULT: CANNOT-RUN (the copy does not match what was meant to be run)'; return }
$argsOk = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', ('"' + $copy + '"'), '-OutFile', '""', '-AutoCloseMinutes', '30')
$oldTemp = $env:TEMP; $oldTmp = $env:TMP; $oldRep = $env:SODAM_NOFILE_REPORT
$exit = $null; $done = $false; $started = $true; $p = $null
try {
    $env:TEMP = $temp; $env:TMP = $temp; $env:SODAM_NOFILE_REPORT = $report
    $p = Start-Process powershell.exe -ArgumentList $argsOk -PassThru
    $null = $p.Handle
    $done = $p.WaitForExit(90000)
    if ($done) { $exit = $p.ExitCode }
} catch { $started = $false } finally { $env:TEMP = $oldTemp; $env:TMP = $oldTmp; $env:SODAM_NOFILE_REPORT = $oldRep }
# The lock on the copy may be released ONLY when the child process is known to be finished (or was never started).
# If it may still be running (timeout, an exception after start, or the state cannot be read), keep the lock: it is
# kept in a global variable so it lasts until this PowerShell session ends. The check copy has NO auto-close timer:
# normally the child ends within seconds. Known limit: if the calling shell itself ends first (one-shot run after a
# timeout) the lock is released although the child may still run; treat such a result as not passed.
$alive = $false
try { if ($p -and -not $p.HasExited) { $alive = $true } } catch { $alive = $true }
if ($alive) {
    $global:SodamNofileHold = $hold
    'RESULT: FAIL-OR-UNCONFIRMED (the check process may still be running; the copy stays locked until it ends or this session closes; do not launch a real window with an empty -OutFile in this tool)'; return
}
if (-not $started) { $hold.Dispose(); 'RESULT: CANNOT-RUN (could not start the check process)'; return }
$copyIntact = Test-CopyIntact
$hold.Dispose()
$repOk = $false
try { if (Test-Path -LiteralPath $report) { $repOk = ([IO.File]::ReadAllText($report) -ceq 'state=no_disk empty=True') } } catch { $repOk = $false }
$defaultMade = $true; $filesInTemp = -1
try {
    $defaultMade = Test-Path -LiteralPath (Join-Path $temp 'sodam-fixture-out.txt')
    $filesInTemp = @(Get-ChildItem -LiteralPath $temp -Recurse -File -Force).Count
} catch { $defaultMade = $true; $filesInTemp = -1 }
$unchanged = $false
try {
    $afterHash = (($sha.ComputeHash([IO.File]::ReadAllBytes($orig)) | ForEach-Object { $_.ToString('X2') }) -join '')
    $unchanged = ($afterHash -eq $hashBefore)
} catch { $unchanged = $false }
"finished=$done exitCode=$exit reportMatches=$repOk defaultFileMade=$defaultMade filesInIsolatedTemp=$filesInTemp copyIntact=$copyIntact originalUnchanged=$unchanged"
if ($done -and $exit -eq 0 -and $repOk -and -not $defaultMade -and $filesInTemp -eq 0 -and $copyIntact -and $unchanged) { 'RESULT: PASS' } else { 'RESULT: FAIL-OR-UNCONFIRMED (do not launch a real window with an empty -OutFile in this tool)' }
