# Read-only: looks for PowerShell processes that run the test scripts. It never ends or changes anything.
# SAFE is printed only after TWO CLEAN LISTS IN A ROW. A clean list has no test script and no PowerShell process
# whose command line cannot be read. Other programs start very short PowerShell processes that are unreadable while
# they exit, so it asks up to 10 times. A test script in any list = NOT SAFE. Never two clean lists = UNKNOWN.
$ErrorActionPreference = 'Stop'
$pattern = 'fixture-window\.ps1|fixture-regression\.ps1'
$cleanInRow = 0
$asked = 0
$lastUnreadable = 0
try {
    while (($asked -lt 10) -and ($cleanInRow -lt 2)) {
        if ($asked -gt 0) { Start-Sleep -Seconds 3 }
        $all = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'")
        if (@($all | Where-Object { $_.ProcessId -eq $PID }).Count -ne 1) { throw 'query did not include this process' }
        $asked++
        $others = @($all | Where-Object { $_.ProcessId -ne $PID })
        $found = @($others | Where-Object { $_.CommandLine -match $pattern }).Count
        if ($found -gt 0) {
            Write-Output ((Get-Date -Format 'HH:mm:ss') + ' test script processes: ' + $found)
            Write-Output 'NOT SAFE: do NOT type. If a test window is visible, close it with the mouse, then check again.'
            exit 1
        }
        $lastUnreadable = @($others | Where-Object { [string]::IsNullOrEmpty($_.CommandLine) }).Count
        if ($lastUnreadable -eq 0) { $cleanInRow++ } else { $cleanInRow = 0 }
    }
} catch {
    Write-Output 'UNKNOWN: the process list could not be read. Do NOT type. Wait and check again.'
    exit 2
}
Write-Output ((Get-Date -Format 'HH:mm:ss') + ' test script processes: 0 / lists asked: ' + $asked + ' / clean in a row: ' + $cleanInRow)
if ($cleanInRow -ge 2) { Write-Output 'SAFE: no test script is running.'; exit 0 }
Write-Output ('UNKNOWN: some PowerShell processes could not be read (' + $lastUnreadable + ' in the last list). Do NOT type. Wait and check again.')
exit 2
