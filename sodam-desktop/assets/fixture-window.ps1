param(
    [string]$OutFile = (Join-Path $env:TEMP 'sodam-fixture-out.txt'),
    [int]$AutoCloseMinutes = 20
)

# A hidden launch cannot answer a prompt, so nothing here is mandatory, and out-of-range minutes are clamped.
$AutoCloseMinutes = [Math]::Min(240, [Math]::Max(1, $AutoCloseMinutes))

# ---- output files: never overwrite or reuse a file that already exists ------------------------------
# Rule: field values go to disk only if BOTH files (result file and lifecycle log) are brand-new and the start
# line was written. This script NEVER deletes a file (deleting by name could hit a file swapped in meanwhile), so a
# partial setup can leave an empty new file behind; it never holds field values.
# Both stay open while the window runs; other programs may read them, but cannot write, delete or rename them.
# Exit code 3 = refused because something already exists at one of the two paths (no existing file is touched).

function Test-PathTaken([string]$path) {
    return ([System.IO.File]::Exists($path) -or [System.IO.Directory]::Exists($path))
}

# CreateNew fails if the file exists, so checking and creating are one step.
function Open-NewFile([string]$path) {
    try {
        $stream = New-Object System.IO.FileStream($path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
        return @{ stream = $stream; taken = $false }
    } catch {
        return @{ stream = $null; taken = (Test-PathTaken $path) }
    }
}

function Close-Stream($stream) {
    try { $stream.Dispose() } catch { }
}

# state: 'reserved' (both files are ours), 'refused' (something already exists), 'no_disk' (cannot create).
function Open-FilePair([string]$resultPath, [string]$logPath) {
    $pair = @{ state = 'no_disk'; result = $null; log = $null }
    if ((Test-PathTaken $resultPath) -or (Test-PathTaken $logPath)) { $pair.state = 'refused'; return $pair }
    $first = Open-NewFile $resultPath
    if ($null -eq $first.stream) {
        if ($first.taken) { $pair.state = 'refused' }
        return $pair
    }
    $second = Open-NewFile $logPath
    if ($null -eq $second.stream) {
        Close-Stream $first.stream
        if ($second.taken) { $pair.state = 'refused' }
        return $pair
    }
    $pair.state = 'reserved'
    $pair.result = $first.stream
    $pair.log = $second.stream
    return $pair
}

function Add-StreamText($stream, [string]$text) {
    try {
        $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($text)
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush()
        return $true
    } catch { return $false }
}

function Set-StreamText($stream, [string]$text) {
    try {
        $stream.SetLength(0)
        $stream.Position = 0
    } catch { return $false }
    return (Add-StreamText $stream $text)
}

# The start line is the proof of ownership that cleanup relies on. Without it, no field value is written to disk.
function Start-FileRecord($pair, [string]$startLine) {
    if ($pair.state -ne 'reserved') { return $pair }
    if (-not (Add-StreamText $pair.log $startLine)) {
        Close-Stream $pair.result
        Close-Stream $pair.log
        $pair.state = 'no_disk'
        $pair.result = $null
        $pair.log = $null
    }
    return $pair
}

function Format-LifeLine([string]$text, [int]$parentProcessId) {
    $alive = 'unknown'
    if ($parentProcessId -gt 0) { $alive = [bool](Get-Process -Id $parentProcessId -ErrorAction SilentlyContinue) }
    $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    return ($stamp + ' ' + $text + ' parent_alive=' + $alive + "`r`n")
}

$resultPath = ''
$lifePath = ''
try {
    if (-not [string]::IsNullOrWhiteSpace($OutFile)) {
        $resultPath = [System.IO.Path]::GetFullPath($OutFile)
        $lifePath = $resultPath + '.life.txt'
    }
} catch { $resultPath = ''; $lifePath = '' }

$script:files = @{ state = 'no_disk'; result = $null; log = $null }
if ($resultPath -ne '') { $script:files = Open-FilePair $resultPath $lifePath }
if ($script:files.state -eq 'refused') {
    Write-Output 'NOT STARTED: the result file or the lifecycle log already exists. No existing file was changed or removed.'
    exit 3
}

# Lifecycle log (evidence only): times, process ids and the close reason. It never records field values.
# If the window vanishes, the last "alive" line shows when, and "closing"/"exit" lines show why (a hard kill leaves none).
$script:parentId = 0
try { $script:parentId = [int](Get-CimInstance Win32_Process -Filter ('ProcessId=' + $PID)).ParentProcessId } catch { }
$script:files = Start-FileRecord $script:files (Format-LifeLine ('start pid=' + $PID + ' ppid=' + $script:parentId) $script:parentId)
function Write-Life([string]$text) {
    if ($script:files.state -ne 'reserved') { return }
    try { [void](Add-StreamText $script:files.log (Format-LifeLine $text $script:parentId)) } catch { }
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# This file must stay ASCII-only: Windows PowerShell 5.1 reads BOM-less UTF-8 as CP949 and garbles Korean text.
# Korean strings are built from Unicode code points instead.
# Test window for the sodam-desktop skill: title "so-dam test window" (Korean), fields, a result line.
function K([int[]]$codes) { return (-join ($codes | ForEach-Object { [char]$_ })) }

$titleText    = K 0xC18C,0xB2F4,0x20,0xC2DC,0xD5D8,0xCC3D
$nameText     = K 0xC774,0xB984
$agreeText    = K 0xB3D9,0xC758
$fruitText    = K 0xACFC,0xC77C
$appleText    = K 0xC0AC,0xACFC
$pearText     = K 0xBC30
$grapeText    = K 0xD3EC,0xB3C4
$passwordText = K 0xC554,0xD638
$okText       = K 0xD655,0xC778

$form = New-Object System.Windows.Forms.Form
$form.Text = $titleText
$form.Width = 420
$form.Height = 320
$form.StartPosition = 'Manual'
$form.Location = New-Object System.Drawing.Point(40, 40)

$labelName = New-Object System.Windows.Forms.Label
$labelName.Text = $nameText
$labelName.Location = New-Object System.Drawing.Point(15, 20)
$labelName.AutoSize = $true

$textName = New-Object System.Windows.Forms.TextBox
$textName.Location = New-Object System.Drawing.Point(90, 16)
$textName.Width = 280
$textName.AccessibleName = $nameText

$check = New-Object System.Windows.Forms.CheckBox
$check.Text = $agreeText
$check.AccessibleName = $agreeText
$check.Location = New-Object System.Drawing.Point(90, 55)
$check.AutoSize = $true

$combo = New-Object System.Windows.Forms.ComboBox
$combo.DropDownStyle = 'DropDownList'
$combo.Location = New-Object System.Drawing.Point(90, 90)
$combo.Width = 280
$combo.AccessibleName = $fruitText
[void]$combo.Items.Add($appleText)
[void]$combo.Items.Add($pearText)
[void]$combo.Items.Add($grapeText)

$labelPw = New-Object System.Windows.Forms.Label
$labelPw.Text = $passwordText
$labelPw.Location = New-Object System.Drawing.Point(15, 130)
$labelPw.AutoSize = $true

$textPw = New-Object System.Windows.Forms.TextBox
$textPw.Location = New-Object System.Drawing.Point(90, 126)
$textPw.Width = 280
$textPw.UseSystemPasswordChar = $true
$textPw.AccessibleName = $passwordText

$button = New-Object System.Windows.Forms.Button
$button.Text = $okText
$button.AccessibleName = $okText
$button.Location = New-Object System.Drawing.Point(90, 170)
$button.Width = 120

$resultPrefix = (K 0xACB0,0xACFC) + ': '
$labelResult = New-Object System.Windows.Forms.Label
$labelResult.Text = $resultPrefix + '-'
$labelResult.Location = New-Object System.Drawing.Point(15, 215)
$labelResult.AutoSize = $true
$labelResult.MaximumSize = New-Object System.Drawing.Size(380, 0)

$button.Add_Click({
    $line = 'name=' + $textName.Text + ';agree=' + $check.Checked + ';combo=' + $combo.Text + ';pw_len=' + $textPw.Text.Length
    $saved = $false
    if ($script:files.state -eq 'reserved') { $saved = Set-StreamText $script:files.result $line }
    if (-not $saved) { $line = $line + ';file=fail' }
    $labelResult.Text = $resultPrefix + $line
})

$form.Controls.AddRange(@($labelName, $textName, $check, $combo, $labelPw, $textPw, $button, $labelResult))

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = $AutoCloseMinutes * 60 * 1000
$timer.Add_Tick({ Write-Life 'auto-close-timer'; $form.Close() })
$timer.Start()

$form.Add_FormClosing({ param($sender, $e) Write-Life ('closing reason=' + $e.CloseReason) })

$heartbeat = New-Object System.Windows.Forms.Timer
$heartbeat.Interval = 30000
$heartbeat.Add_Tick({ Write-Life 'alive' })
$heartbeat.Start()

[System.Windows.Forms.Application]::Run($form)
Write-Life 'exit normally'
if ($script:files.state -eq 'reserved') {
    try { $script:files.result.Dispose() } catch { }
    try { $script:files.log.Dispose() } catch { }
}
