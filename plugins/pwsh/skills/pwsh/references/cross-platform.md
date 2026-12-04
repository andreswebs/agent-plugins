# More than one operating system

Patterns for the `cross-platform` tag: code that must run on more than one of Windows, Linux, and macOS.

## Detecting the platform

On PowerShell 7, test `$IsWindows`, `$IsLinux`, and `$IsMacOS`. Code that works on some systems only tests for them before its first platform-specific operation and fails with an error that names the systems it supports:

```powershell
if (-not $IsWindows) {
    throw [System.PlatformNotSupportedException]::new('This script requires Windows.')
}
```

Branch on the platform only for what truly differs. Most of the differences below disappear when the portable form is used everywhere.

## What differs

| Windows habit                                 | Portable form                                                          |
| --------------------------------------------- | ---------------------------------------------------------------------- |
| `$env:USERNAME`, `$env:COMPUTERNAME`          | `[System.Environment]::UserName`, `[System.Environment]::MachineName`  |
| `$env:TEMP`                                   | `[System.IO.Path]::GetTempPath()`                                      |
| `$env:USERPROFILE`, `$env:APPDATA`            | `$HOME`, `[System.Environment]::GetFolderPath()`                       |
| `"$directory\$name"`                          | `Join-Path -Path $directory -ChildPath $name`                          |
| `$env:PATH -split ';'`                        | `$env:PATH -split [System.IO.Path]::PathSeparator`                     |
| `tool.exe`                                    | `tool`, resolved with `Get-Command -Name tool -CommandType Application` |
| `Get-CimInstance`, the registry, services     | No equivalent: guard with a platform test                              |

`$env:USERNAME` and `$env:TEMP` are empty on Linux and macOS, so a path built from them silently points somewhere else.

- **Case.** File systems on Linux are case-sensitive, and names of environment variables are too. Write every file name, module name, and variable name in the casing it has on disk. `Import-Module ./mymodule.psm1` finds `MyModule.psm1` on Windows and nothing on Linux.
- **Aliases that are not there.** On Linux and macOS, `ls`, `cp`, `mv`, `rm`, `cat`, `sort`, `sleep`, and others are not aliases: the name runs the native program, with different arguments and text output. Full cmdlet names, which the Floor requires, behave the same everywhere.
- **Line endings.** A here-string carries the line endings of the source file, and `[System.Environment]::NewLine` differs by platform. Normalise before comparing text that came from a file, and state the ending when a consumer needs a particular one.
- **Encoding.** PowerShell 7 writes UTF-8 without a byte order mark on every platform. State the encoding anyway, as the Floor requires, so that the file is the same when the code runs elsewhere.
- **Executable scripts.** On Linux and macOS a script that is run by name starts with a shebang, has the executable bit set, and is saved without a byte order mark, which would hide the shebang from the kernel:

```powershell
#!/usr/bin/env pwsh
#Requires -Version 7.6
```

## Proving it

A lint cannot show that code runs on another system. Run the tests on each system the code must support; in CI that is one job per operating system, each running the same `pwsh` commands. When only one system was exercised, say which.
