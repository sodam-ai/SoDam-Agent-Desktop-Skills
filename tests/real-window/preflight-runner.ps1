# Runs the REAL regression script through step5.ps1's bounded runner WITHOUT -ConfirmNoTyping.
# The script must stop at its first gate (exit 2) before anything is launched.
$ErrorActionPreference = 'Stop'
$tool = Join-Path $PSScriptRoot 'step5.ps1'
$regress = 'D:\AI_Dev_Work\2026y\26y_11m_21d_SoDam-Agent-Desktop-Skills\fixture-regression.ps1'
$t = $null; $e = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($tool, [ref]$t, [ref]$e)
foreach ($fn in @('Invoke-Bounded', 'Format-SafeDetail', 'Select-SafeLines')) {
    . ([scriptblock]::Create($ast.Find({ param($n) ($n -is [System.Management.Automation.Language.FunctionDefinitionAst]) -and ($n.Name -eq $fn) }, $true).Extent.Text))
}
$source = [System.IO.File]::ReadAllText($regress)
$gate = $source.IndexOf('if (-not $ConfirmNoTyping)')
'regression gate comes before its launch: ' + (($gate -gt 0) -and ($gate -lt $source.IndexOf('$proc = Start-Process')))
$temp = Join-Path ([System.IO.Path]::GetTempPath()) ('sodam-step5-runner-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $temp)
$run = Invoke-Bounded (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') ('-NoProfile -ExecutionPolicy Bypass -File "' + $regress + '"') 60000 @{ TEMP = $temp; TMP = $temp }
$safe = Select-SafeLines @($run.out -split "`r?`n")
'timed out: ' + $run.timedOut + ' / exit: ' + $run.code + ' / error stream chars: ' + $run.errorChars
'rebuilt lines: ' + ($safe.shown -join ' | ') + ' / flags: ' + ($safe.flags -join ',') + ' / hidden: ' + $safe.hidden
'files created in the isolated temp folder: ' + @(Get-ChildItem -LiteralPath $temp -Recurse -File).Count
