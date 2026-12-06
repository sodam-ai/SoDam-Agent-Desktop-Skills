# Read-only preflight: runs step5.ps1's own query wrapper and start conditions for real. Launches no window.
$ErrorActionPreference = 'Stop'
$tool = Join-Path $PSScriptRoot 'step5.ps1'
function Get-Tree([string]$path) { $t = $null; $e = $null; return [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$t, [ref]$e) }
$ast = Get-Tree $tool
# the assignments of fixed values (paths, expected hashes) are taken from the tool itself
foreach ($statement in $ast.EndBlock.Statements) {
    if (($statement -is [System.Management.Automation.Language.AssignmentStatementAst]) -and ($statement.Left.Extent.Text -match '^\$(project|fixture|regress|expectedFixtureSha|expectedRegressSha|stateHome|installed)$')) { . ([scriptblock]::Create($statement.Extent.Text)) }
}
$regAst = Get-Tree $regress
foreach ($fn in @('K', 'Test-Ok', 'Get-Code', 'New-Failure', 'Get-Windows', 'Read-SharedText', 'Test-OwnLog')) {
    . ([scriptblock]::Create($regAst.Find({ param($n) ($n -is [System.Management.Automation.Language.FunctionDefinitionAst]) -and ($n.Name -eq $fn) }, $true).Extent.Text))
}
$adCommand = (Get-Command 'agent-desktop.cmd' -CommandType Application | Select-Object -First 1).Source
foreach ($fn in @('Invoke-Bounded', 'Invoke-Ad', 'Get-FixtureCount', 'Get-Sha12', 'Get-MemoryPercent')) {
    . ([scriptblock]::Create($ast.Find({ param($n) ($n -is [System.Management.Automation.Language.FunctionDefinitionAst]) -and ($n.Name -eq $fn) }, $true).Extent.Text))
}
$titleText = K 0xC18C,0xB2F4,0x20,0xC2DC,0xD5D8,0xCC3D
'fixture hash matches reviewed: ' + ((Get-Sha12 $fixture) -eq $expectedFixtureSha)
'regression hash matches reviewed: ' + ((Get-Sha12 $regress) -eq $expectedRegressSha)
'installed copies match: ' + @($installed | Where-Object { (Get-Sha12 $_) -eq $expectedFixtureSha }).Count + '/3'
'state folder variable: ' + ($env:AGENT_DESKTOP_HOME -ceq $stateHome)
$status = Invoke-Ad @('status')
'agent-desktop status: ' + (Get-Code $status)
'fixture window count through the tool wrapper (-1 means unknown): ' + (Get-FixtureCount)
$bad = Invoke-Ad @('list-windows', '--no-such-option')
'a failing command is reported as not ok, code: ' + (Get-Code $bad)
'virtual memory use: ' + (Get-MemoryPercent) + '%'
