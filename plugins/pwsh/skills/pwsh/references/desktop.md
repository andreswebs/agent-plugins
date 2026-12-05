# Windows PowerShell 5.1

Patterns for the `desktop` tag: code whose declared target is Windows PowerShell 5.1.

Windows PowerShell 5.1 ships with Windows and receives no new features. Treat it as a compatibility target: write the code so that it also runs on PowerShell 7, and declare it:

```powershell
#Requires -Version 5.1
```

## What can be checked, and where

`scripts/verify.ps1` runs on PowerShell 7, on any operating system, and for a file that targets 5.1 it adds PSScriptAnalyzer's compatibility rules. They compare the file with a recorded profile of Windows PowerShell 5.1 and report:

- syntax that 5.1 cannot parse;
- commands and parameters that the profile does not have;
- .NET types and members that the profile does not have.

The default profile is Windows PowerShell 5.1 on Windows Server 2019. Pass `-CompatibilityProfile` for another; the profile names are the file names in the `compatibility_profiles` directory of the PSScriptAnalyzer module:

| Target                                 | Profile                                                               |
| -------------------------------------- | --------------------------------------------------------------------- |
| Windows PowerShell 5.1, Server 2016    | `win-8_x64_10.0.14393.0_5.1.14393.2791_x64_4.0.30319.42000_framework` |
| Windows PowerShell 5.1, Server 2019    | `win-8_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework`  |
| Windows PowerShell 5.1, Windows 10 Pro | `win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework` |

A function the file defines under a name that a recorded profile also holds, such as `Write-Log`, is reported as unavailable at every call. Rename the function.

The lint does not see automatic variables that 5.1 lacks, such as `$IsWindows`, commands from modules outside the profile, or behaviour that differs between versions. Only a run on Windows PowerShell 5.1 proves the script works there. When no such machine is at hand, say that the script was linted for 5.1 and not run on it, and build the script so its first run can be a safe one: a `-WhatIf` pass, or a preflight that checks its preconditions and changes nothing.

## Not available in 5.1

Syntax cannot be gated behind a version test: a file that contains it does not parse on 5.1 at all.

| PowerShell 7 only                              | Write for 5.1                                                                     |
| ---------------------------------------------- | --------------------------------------------------------------------------------- |
| Ternary `a ? b : c`, `??`, `??=`, `?.`, `?[]`  | `if` and `else`                                                                   |
| Pipeline chain operators `&&` and `\|\|`       | Separate statements that test `$?` or `$LASTEXITCODE`                             |
| `ForEach-Object -Parallel`                     | Sequential code, or `Start-Job`                                                   |
| `$IsWindows`, `$IsLinux`, `$IsMacOS`           | `$PSVersionTable.PSVersion.Major -lt 6 -or $IsWindows`                            |
| `Join-Path` with more than one child path      | Nested `Join-Path` calls                                                          |
| `-Encoding utf8NoBOM`, `utf8BOM`               | `[System.IO.File]::WriteAllText()` with `[System.Text.UTF8Encoding]::new($false)` |
| `ConvertFrom-Json -AsHashtable`, `-Depth`      | Read properties from the object `ConvertFrom-Json` returns                        |
| `Test-Json`                                    | `ConvertFrom-Json` inside `try` and `catch`                                       |
| `Get-Content -AsByteStream`                    | `Get-Content -Encoding Byte`                                                      |
| `clean { }` block, `Get-Error`, `$PSStyle`     | `try` and `finally` in place of `clean`                                           |
| `$PSNativeCommandUseErrorActionPreference`     | Test `$LASTEXITCODE` after every native call                                      |
| `Invoke-WebRequest` without `-UseBasicParsing` | Pass `-UseBasicParsing` in unattended code                                        |

A parameter that only some versions have is detected on the command, not from the version number:

```powershell
$canSkipHttpErrorCheck = (Get-Command -Name Invoke-WebRequest).Parameters.ContainsKey('SkipHttpErrorCheck')
```

## Behaviour that differs

None of these raises a parse error or a lint finding.

- **File encoding.** In 5.1 the default depends on the command: `Out-File` and the `>` redirection write UTF-16, `Set-Content` writes the system's ANSI code page, and `-Encoding utf8` writes a byte order mark. Pass `-Encoding` on every write, and where a file must be UTF-8 without a byte order mark, write it with `[System.IO.File]::WriteAllText()`.
- **Source encoding.** 5.1 reads a script file that has no byte order mark as ANSI, so a non-ASCII character in a string literal arrives corrupted. Keep the source ASCII, or save the file as UTF-8 with a byte order mark.
- **A native command's error stream.** On 5.1, with the `Stop` preference, redirecting a native command's error stream, as in `2>&1`, turns the first line the command writes there into a terminating error, whatever its exit code. In the function that makes the call, set `$ErrorActionPreference = 'Continue'` before it, with a comment giving this reason, and test `$LASTEXITCODE` after it. The assignment is local to the function. In top-level script code, restore the preference in `finally`.
- **Native arguments.** 5.1 rebuilds the command line of a native executable from the argument array, and arguments that contain double quotes or end in a backslash can be split or merged. Keep such values out of native arguments where possible, pass them through a file or standard input, and test the exact call on 5.1.
- **`.Count` on a single object.** A scalar that is not a collection may have no `Count` on 5.1, which is an error under strict mode. Wrap the result in `@()` first, as the Floor requires.
- **Web requests.** A 4xx or 5xx reply is thrown as a `WebException` on 5.1, with the reply on the exception. On 7 it is an `HttpResponseException`, unless `-SkipHttpErrorCheck` is passed.
- **TLS.** Where a server requires TLS 1.2 and an old system does not offer it by default, add it to `[System.Net.ServicePointManager]::SecurityProtocol` once, before the first request, without removing the protocols already set.
- **Module installation.** 5.1 has `Install-Module`; `Install-PSResource` exists there only after Microsoft.PowerShell.PSResourceGet has been installed.

## Commands that exist only in Windows PowerShell

When the same code must also run on PowerShell 7, use the replacement, which works on both:

| Windows PowerShell only             | Works on both                         |
| ----------------------------------- | ------------------------------------- |
| `Get-WmiObject`, `Invoke-WmiMethod` | `Get-CimInstance`, `Invoke-CimMethod` |
| `Get-EventLog`                      | `Get-WinEvent`                        |
| `New-WebServiceProxy`               | `Invoke-RestMethod`                   |

## Launching

Windows PowerShell is `powershell.exe`; PowerShell 7 is `pwsh.exe`. Installing PowerShell 7 does not change what `powershell.exe` runs. The `#Requires -Version 5.1` line admits any later version, so it does not pin the script to 5.1: the launcher does.
