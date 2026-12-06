# Read-only check: runs step5.ps1's own lock -> hash -> load statements on the real files, then the real regression
# script WITHOUT -ConfirmNoTyping while those locks are held. No window is launched. No project file is written.
$ErrorActionPreference = 'Stop'
$tool = Join-Path $PSScriptRoot 'step5.ps1'
$t = $null; $e = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($tool, [ref]$t, [ref]$e)
foreach ($statement in $ast.EndBlock.Statements) {
    if (($statement -is [System.Management.Automation.Language.AssignmentStatementAst]) -and ($statement.Left.Extent.Text -match '^\$(project|fixture|regress|expectedFixtureSha|expectedRegressSha|stateHome|installed)$')) { . ([scriptblock]::Create($statement.Extent.Text)) }
}
foreach ($fn in @('Invoke-Bounded', 'Format-SafeDetail', 'Select-SafeLines', 'Open-ReadLock', 'Get-StreamSha12', 'Read-StreamText', 'Get-Sha12', 'Stop-Run')) {
    . ([scriptblock]::Create($ast.Find({ param($n) ($n -is [System.Management.Automation.Language.FunctionDefinitionAst]) -and ($n.Name -eq $fn) }, $true).Extent.Text))
}
$text = [System.IO.File]::ReadAllText($tool)
$from = $text.IndexOf('# lock first, then hash')
$to = $text.IndexOf('$adCommand = (Get-Command')
if (($from -lt 0) -or ($to -le $from)) { 'gate block not found'; exit 1 }
. ([scriptblock]::Create($text.Substring($from, $to - $from)))
try {
    'gate block of the tool ran to its end: True'
    'locks held (fixture, regression): ' + ($fixtureLock.CanRead -and $regressLock.CanRead)
    'helpers loaded from the locked text: ' + @(@('K', 'Test-Ok', 'Get-Code', 'New-Failure', 'Get-Windows', 'Read-SharedText', 'Test-OwnLog') | Where-Object { Test-Path ('function:' + $_) }).Count + '/7'
    $temp = Join-Path ([System.IO.Path]::GetTempPath()) ('sodam-step5-runner-' + [guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $temp)
    $run = Invoke-Bounded (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') ('-NoProfile -ExecutionPolicy Bypass -File "' + $regress + '"') 60000 @{ TEMP = $temp; TMP = $temp }
    $safe = Select-SafeLines @($run.out -split "`r?`n")
    'real regression script under lock, no switch: timed out ' + $run.timedOut + ' / exit ' + $run.code + ' / flags ' + ($safe.flags -join ',')
    'files created in the isolated temp folder: ' + @(Get-ChildItem -LiteralPath $temp -Recurse -File).Count
} finally {
    $fixtureLock.Dispose(); $regressLock.Dispose()
}
