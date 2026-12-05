#Requires -Version 7.4

<#
.SYNOPSIS
Parses and lints PowerShell files, adding compatibility rules for files that target Windows PowerShell.

.DESCRIPTION
Each .ps1, .psm1, and .psd1 file is parsed, then analysed with PSScriptAnalyzer. A file whose target
is below PowerShell 6 is also checked against a Windows PowerShell compatibility profile: syntax,
commands, parameters, and types that the target does not have. The target is -Target when passed,
otherwise the file's own #Requires -Version line.

Settings come from -Settings, else PSScriptAnalyzerSettings.psd1 in the current directory, else the
file bundled beside this script.

Output is one line per finding, sorted by file, line, column, and rule:

    <file>:<line>:<column>: <severity> <rule>: <message>

followed by one summary line. Findings are text because the reader is an agent or a CI log.
Findings of one rule with one message in one file are reported on a single line, at the first
position, with the count and the other line numbers appended. The summary counts every finding.

Exit codes: 0 every file is clean; 1 at least one parse error, or finding of severity Warning or
Error; 2 the check could not run (a path is missing, or PSScriptAnalyzer is not installed, in which
case the files are parsed only and reported as unverified).

.PARAMETER Path
Files or directories to check. Directories are searched recursively.

.PARAMETER Target
PowerShell version every file is written for, such as 5.1. Overrides #Requires -Version.

.PARAMETER Settings
Path of a PSScriptAnalyzer settings file.

.PARAMETER CompatibilityProfile
Name of the PSScriptAnalyzer compatibility profile used for files that target Windows PowerShell.
The default is Windows PowerShell 5.1 on Windows Server 2019.

.PARAMETER Fix
Rewrites the files with PSScriptAnalyzer's corrections for layout, casing, and aliases, then reports
what is left. No other rule's correction is applied.

.EXAMPLE
pwsh -NoProfile -File scripts/verify.ps1 ./build.ps1 ./src

.EXAMPLE
pwsh -NoProfile -File scripts/verify.ps1 -Target 5.1 ./Invoke-Backup.ps1
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0, ValueFromRemainingArguments)]
    [string[]]$Path,

    [Parameter()]
    [version]$Target,

    [Parameter()]
    [string]$Settings,

    [Parameter()]
    [string]$CompatibilityProfile = 'win-8_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework',

    [Parameter()]
    [switch]$Fix
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$exitClean = 0
$exitFindings = 1
$exitCannotRun = 2
$maximumRestarts = 2
$failingSeverities = @('Warning', 'Error', 'ParseError')
# The only corrections -Fix applies. Other rules also offer one, and PSUseSingularNouns renames a
# function's definition without its call sites, which leaves a file that parses and fails when run.
$fixableRules = @(
    'PSPlaceOpenBrace'
    'PSPlaceCloseBrace'
    'PSUseConsistentIndentation'
    'PSUseConsistentWhitespace'
    'PSUseCorrectCasing'
    'PSAvoidUsingCmdletAliases'
)

$restartArguments = [System.Collections.Generic.List[string]]::new()
if ($PSBoundParameters.ContainsKey('Target')) {
    $restartArguments.AddRange([string[]]@('-Target', "$Target"))
}
if ($PSBoundParameters.ContainsKey('Settings')) {
    $restartArguments.AddRange([string[]]@('-Settings', $Settings))
}
$restartArguments.AddRange([string[]]@('-CompatibilityProfile', $CompatibilityProfile))
if ($Fix) {
    $restartArguments.Add('-Fix')
}
$restartArguments.AddRange($Path)

function Get-RelativeName {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$FullName
    )

    $relative = [System.IO.Path]::GetRelativePath($PWD.ProviderPath, $FullName)
    if ($relative.StartsWith('..')) {
        return $FullName
    }
    $relative
}

# PSScriptAnalyzer 1.25.0 intermittently fails on a file it analyses cleanly the next time: with a
# NullReferenceException, which a second call in the same process survives, or with "Get-Command is
# not recognized", which no later call in that process survives. Hence the retry here, then a
# restart of the whole check in a new process. An uncaught failure leaves the process hanging at
# exit, so nothing from the analyser is allowed to propagate.
function Invoke-Analyzer {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)]
        [string]$File,

        [Parameter(Mandatory)]
        [hashtable]$AnalyzerSettings,

        [Parameter()]
        [switch]$ApplyFix
    )

    $analyzerParameters = @{
        Path = $File
        Settings = $AnalyzerSettings
        Fix = $ApplyFix
        ErrorAction = 'Stop'
    }
    $lastError = $null
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            $records = @(Invoke-ScriptAnalyzer @analyzerParameters | Sort-Object -Property Line, Column, RuleName)
            return , $records
        } catch {
            $lastError = $_
        }
    }
    Invoke-VerifyInNewProcess -Reason "PSScriptAnalyzer could not analyse ${File}: $lastError"
}

function Invoke-VerifyInNewProcess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Reason
    )

    $restarts = 0
    if ($env:PWSH_VERIFY_RESTARTS) {
        $restarts = [int]$env:PWSH_VERIFY_RESTARTS
    }
    if ($restarts -ge $maximumRestarts) {
        [Console]::Error.WriteLine("verify: $Reason")
        [System.Environment]::Exit($exitCannotRun)
    }

    $env:PWSH_VERIFY_RESTARTS = $restarts + 1
    # Written straight to the console: this function's output is captured by its caller.
    & pwsh -NoLogo -NoProfile -NonInteractive -File $PSCommandPath @restartArguments |
        ForEach-Object -Process { [Console]::Out.WriteLine($_) }
    [System.Environment]::Exit($LASTEXITCODE)
}

function Test-ByteOrderMark {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$File
    )

    $stream = [System.IO.File]::OpenRead($File)
    try {
        $head = [byte[]]::new(3)
        $read = $stream.Read($head, 0, 3)
    } finally {
        $stream.Dispose()
    }
    $read -eq 3 -and $head[0] -eq 0xEF -and $head[1] -eq 0xBB -and $head[2] -eq 0xBF
}

$files = [System.Collections.Generic.List[string]]::new()
foreach ($item in $Path) {
    if (Test-Path -LiteralPath $item -PathType Container) {
        $found = @(Get-ChildItem -LiteralPath $item -Recurse -File |
                Where-Object -Property Extension -In -Value '.ps1', '.psm1', '.psd1' |
                Sort-Object -Property FullName)
        foreach ($file in $found) {
            $files.Add($file.FullName)
        }
    } elseif (Test-Path -LiteralPath $item -PathType Leaf) {
        $files.Add((Convert-Path -LiteralPath $item))
    } else {
        [Console]::Error.WriteLine("verify: no such file or directory: $item")
        exit $exitCannotRun
    }
}

if ($files.Count -eq 0) {
    [Console]::Error.WriteLine('verify: no .ps1, .psm1, or .psd1 file found')
    exit $exitCannotRun
}

$analyzer = @(Get-Module -ListAvailable -Name PSScriptAnalyzer | Sort-Object -Property Version -Descending)
$baseSettings = $null
if ($analyzer.Count -gt 0) {
    Import-Module -Name PSScriptAnalyzer -RequiredVersion $analyzer[0].Version

    if ($Settings) {
        $settingsPath = Convert-Path -LiteralPath $Settings
    } elseif (Test-Path -LiteralPath './PSScriptAnalyzerSettings.psd1' -PathType Leaf) {
        $settingsPath = Convert-Path -LiteralPath './PSScriptAnalyzerSettings.psd1'
    } else {
        $skillRoot = Split-Path -Path $PSScriptRoot -Parent
        $settingsPath = Join-Path -Path $skillRoot -ChildPath 'assets/PSScriptAnalyzerSettings.psd1'
    }
    $baseSettings = Import-PowerShellDataFile -LiteralPath $settingsPath
}

$report = [System.Collections.Generic.List[string]]::new()
$failures = 0
$desktopFiles = 0
foreach ($file in $files) {
    $name = Get-RelativeName -FullName $file
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$tokens, [ref]$parseErrors)

    if (@($parseErrors).Count -gt 0) {
        foreach ($parseError in $parseErrors) {
            $start = $parseError.Extent
            $report.Add(('{0}:{1}:{2}: ParseError {3}: {4}' -f $name, $start.StartLineNumber,
                    $start.StartColumnNumber, $parseError.ErrorId, $parseError.Message))
            $failures++
        }
        continue
    }

    $fileTarget = $Target
    if ($null -eq $fileTarget -and $null -ne $ast.ScriptRequirements) {
        $fileTarget = $ast.ScriptRequirements.RequiredPSVersion
    }
    $isDesktop = $null -ne $fileTarget -and $fileTarget.Major -lt 6

    if ($null -eq $baseSettings) {
        continue
    }

    $fileSettings = $baseSettings.Clone()
    if ($isDesktop) {
        $desktopFiles++
        $rules = @{}
        if ($baseSettings.ContainsKey('Rules')) {
            $rules = $baseSettings['Rules'].Clone()
        }
        $syntaxVersion = '{0}.{1}' -f $fileTarget.Major, [Math]::Max($fileTarget.Minor, 0)
        $rules['PSUseCompatibleSyntax'] = @{ Enable = $true; TargetVersions = @($syntaxVersion) }
        $rules['PSUseCompatibleCommands'] = @{ Enable = $true; TargetProfiles = @($CompatibilityProfile) }
        $rules['PSUseCompatibleTypes'] = @{ Enable = $true; TargetProfiles = @($CompatibilityProfile) }
        $fileSettings['Rules'] = $rules
    }

    $reportIndex = @{}
    $hadByteOrderMark = Test-ByteOrderMark -File $file
    if ($Fix) {
        $fixSettings = $fileSettings.Clone()
        $fixSettings['IncludeRules'] = $fixableRules
        $null = Invoke-Analyzer -File $file -AnalyzerSettings $fixSettings -ApplyFix
        # -Fix saves the file with a UTF-8 byte order mark, which breaks a shebang line.
        if (-not $hadByteOrderMark -and (Test-ByteOrderMark -File $file)) {
            $bytes = [System.IO.File]::ReadAllBytes($file)
            [System.IO.File]::WriteAllBytes($file, $bytes[3..($bytes.Length - 1)])
        }
    }
    $findings = Invoke-Analyzer -File $file -AnalyzerSettings $fileSettings
    $reported = @{}
    foreach ($finding in $findings) {
        if ("$($finding.Severity)" -in $failingSeverities) {
            $failures++
        }
        $key = '{0}|{1}' -f $finding.RuleName, $finding.Message
        if ($reported.ContainsKey($key)) {
            $reported[$key].Add($finding.Line)
            continue
        }
        $reported[$key] = [System.Collections.Generic.List[int]]::new()
        $report.Add(('{0}:{1}:{2}: {3} {4}: {5}' -f $name, $finding.Line, $finding.Column, $finding.Severity,
                $finding.RuleName, $finding.Message))
        $reportIndex[$key] = $report.Count - 1
    }
    foreach ($key in $reported.Keys) {
        $otherLines = $reported[$key]
        if ($otherLines.Count -gt 0) {
            $suffix = ' [{0} findings; also at lines {1}]' -f ($otherLines.Count + 1), ($otherLines -join ', ')
            $report[$reportIndex[$key]] += $suffix
        }
    }
}

$report

if ($null -eq $baseSettings) {
    $command = 'Install-PSResource -Name PSScriptAnalyzer -Scope CurrentUser -TrustRepository'
    "verify: UNVERIFIED: $($files.Count) file(s) parsed only, $failures parse error(s). " +
    "PSScriptAnalyzer is not installed; install it with: $command"
    exit $exitCannotRun
}

"verify: $($files.Count) file(s), $desktopFiles checked for Windows PowerShell, $failures failing finding(s)"
if ($failures -gt 0) {
    exit $exitFindings
}
exit $exitClean
