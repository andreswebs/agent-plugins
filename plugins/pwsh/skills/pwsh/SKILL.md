---
name: pwsh
description: >
  PowerShell conventions and defensive patterns for writing, reviewing, and
  modifying scripts, functions, and modules, with a verify script that parses
  and lints each file with PSScriptAnalyzer. Use when authoring or changing a
  `.ps1`, `.psm1`, or `.psd1` file, when code must run on Windows PowerShell
  5.1, when linting PowerShell or clearing PSScriptAnalyzer findings, when
  writing Pester tests, or when launching `pwsh` from another shell or a CI
  step.
compatibility: >
  Requires PowerShell 7.4 or later as `pwsh`, and the PSScriptAnalyzer module
  for verification; without it the verify script only parses and reports the
  files as unverified. The tests reference needs Pester 6.
---

# PowerShell Scripting

Most scripts need the Floor and nothing else. Everything beyond it is gated: each feature has exactly one trigger, and a feature whose trigger has not fired is a defect, not a nicety.

Work in this order: find the target, triage, write to the Floor, load only the references whose tags fired, verify.

## Target

Every file is written for one PowerShell version, its target, and uses nothing the target lacks.

- The target is what the project declares: a `#Requires -Version` line, or the `PowerShellVersion` and `CompatiblePSEditions` keys of the module manifest.
- With no declaration, write for PowerShell 7.6, the current LTS release, and say that the target was assumed.
- Windows PowerShell 5.1 is a target only when declared or when the user names it. It fires the `desktop` tag.
- A script that is run directly declares its target on its first line, after a shebang if it has one: `#Requires -Version 7.6`.

## Triage

Walk this column before writing and name the tags that fire. Each trigger is an observable fact about what the code does, not a judgement about how important it is.

| If the code...                                              | Tag              | Pattern                        |
| ----------------------------------------------------------- | ---------------- | ------------------------------ |
| defines a function called from outside its script or module | `function`       | `references/functions.md`      |
| accepts pipeline input                                      | `pipeline`       | `references/functions.md`      |
| changes state outside its own output                        | `whatif`         | `references/functions.md`      |
| catches an error, or must keep going after one item fails   | `errors`         | `references/errors.md`         |
| targets Windows PowerShell 5.1                              | `desktop`        | `references/desktop.md`        |
| must run on more than one operating system                  | `cross-platform` | `references/cross-platform.md` |
| handles a password, token, key, or credential               | `secrets`        | `references/secrets.md`        |
| is a `.psm1` or `.psd1` file, or a file a module loads      | `module`         | `references/modules.md`        |
| has a test file, or the task asks for tests                 | `tests`          | `references/pester.md`         |
| is launched from another shell, a CI step, or a scheduler   | `invocation`     | `references/invocation.md`     |

State the result in one line before writing, absences included:

```text
Target 7.6. Floor + whatif + invocation. No function, no pipeline, no errors, no desktop, no cross-platform, no secrets, no module, no tests.
```

Naming the absences makes the decision auditable: it records that the missing machinery was considered and declined, not forgotten.

Line count, anticipated growth, symmetry with a sibling script, and the script feeling important are not triggers. A linear script that only reads needs no tags, and is not deficient for lacking comment-based help, `ShouldProcess`, or a `process` block.

Re-run triage on each change, for the triggers that change could have crossed. Tags accumulate; one firing does not pull in another, and a tag is owed by the code that fired it, not by the whole file.

## The Floor

What every script owes, whatever its tags.

### Script shape

```powershell
#Requires -Version 7.6

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$LiteralPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
```

- Inputs arrive through a typed `param()` block, never `$args` and never `Read-Host`. A flag is a `[switch]`. The one prompt allowed is for a secret in an attended step, under the `secrets` tag.
- Strict mode and the `Stop` preference follow the `param()` block in a script that is run directly. A file that a module loads sets neither; that is the `module` tag.
- A helper, a function called only from its own script or module, has a typed `param()` block and takes what it needs as parameters. It does not read the script's parameters through scope: derive a top-level value, or pass the value in. It reports failure with `throw`.
- Comments explain why, where the code does not. Comment-based help is owed by the `function` tag, not by every script or helper.

### Strict mode

Under `Set-StrictMode -Version Latest` these are errors, so write the form on the right:

| Fails under strict mode                             | Write                                                 |
| --------------------------------------------------- | ----------------------------------------------------- |
| reading a variable before assigning it              | assign every variable on every path before reading it |
| `.Count` or an index on a result that may be empty  | `@(Get-ChildItem ...).Count`                          |
| `$object.Missing` for a property that may not exist | `$object.PSObject.Properties['Missing']`              |
| `$table.missing` for a hashtable key that is absent | `$table.ContainsKey('missing')`, `$table['missing']`  |

### Failure

A script fails loudly and exits non-zero, or it succeeds.

- With the `Stop` preference, a failing cmdlet ends the script, and `pwsh -File` exits `1`.
- A function from a script module does not see the script's preference when the script is itself called from another script. Pass `-ErrorAction Stop` to such a function when its failure must stop the work. A compiled cmdlet, which is every built-in one, follows the script's preference.
- A native executable never raises an error by itself. Test `$LASTEXITCODE` on the line after each call, and fail with the reason.
- `pwsh -File` exits `0` even when the script's last native command failed. A script that reports a native tool's status ends with `exit $LASTEXITCODE`, or its own `exit <code>`.

```powershell
$gitArguments = @('-C', $repository, 'fetch', '--prune')
& git @gitArguments
if ($LASTEXITCODE -ne 0) {
    throw "git fetch failed with exit code $LASTEXITCODE"
}
```

Pass native arguments as an array, one item per argument. Never build a command line as one string, and never run text with `Invoke-Expression`.

### Output

- The success stream carries data only: objects, one at a time, not formatted text. `Format-*` and `Out-*` belong to whoever calls the script.
- Progress and status go to `Write-Verbose`, `Write-Warning`, or `Write-Information`. `Write-Host` is for a console interface a human asked for.
- `Write-Information` shows nothing by default. A line the operator must see is written with `-InformationAction Continue`.
- A value returned by a call made for its side effect leaks into the output. Discard it: `$null = $list.Add($item)`.

### Names

- Full command names and named parameters: `Get-ChildItem -LiteralPath $directory`, never `gci`, `ls`, `%`, or `?`.
- A function is `Verb-Noun` with a verb that `Get-Verb` lists and a singular noun.
- Automatic variables are never assigned or reused as names: `$args`, `$input`, `$matches`, `$error`, `$host`, `$home`, `$pid`, `$profile`, `$_`.
- Variable names are case-insensitive, so a local variable never takes the name of a parameter: `$path = ...` overwrites `-Path`.

### Paths and files

- `-LiteralPath` for a path that names one item, and always for a path held in a variable. `-Path` is for wildcard patterns, and for `New-Item`, which has no `-LiteralPath`.
- Build paths with `Join-Path`. Locate the script's own files from `$PSScriptRoot`, never from the current location.
- A .NET method resolves a relative path against the process's working directory, which `Set-Location` does not change. Pass it an absolute path.
- State the encoding whenever a file is written: `-Encoding utf8NoBOM`.
- Keep the source ASCII, apart from string literals that need more. A file with other characters and no byte order mark is misread by Windows PowerShell.

### Idiom

- `$null` goes on the left of a comparison: `$null -eq $value`. On the right, a collection is filtered instead of tested.
- A collection is built by assigning the output of a loop or pipeline. An array is never grown with `+=` in a loop.
- Single quotes for a string that expands nothing.
- Formatted with four spaces, the opening brace on the line that starts the block, and no backtick line continuation: shorten a long call with splatting.
- A long string is built in two statements, with `-join`, or as a here-string. An expression continued on an indented line after `+` or `-f` fails the bundled indentation rule.

## Verify

A script is done when it is verified: `scripts/verify.ps1`, in this skill's directory, has parsed and linted it and exited `0`.

```sh
pwsh -NoProfile -File scripts/verify.ps1 ./build.ps1 ./src
```

- It takes files and directories, and reports one finding per line as `<file>:<line>:<column>: <severity> <rule>: <message>`, then one summary line. A finding repeated in a file is one line, ending with its count and the other line numbers: fix the cause once.
- Exit `0`: clean. Exit `1`: a parse error, or a finding of severity Warning or Error. Exit `2`: the check could not run. `UNVERIFIED` in the summary means PSScriptAnalyzer is not installed and the files were only parsed: report them as unverified and give the install command the summary prints.
- A file whose `#Requires -Version` is below 6 is also checked against a Windows PowerShell compatibility profile. `-Target 5.1` forces that for files with no such line.
- `-Fix` rewrites the files with PSScriptAnalyzer's corrections for layout, casing, and aliases, and no others. A rename is made by hand, at the definition and every call.
- A project's own `PSScriptAnalyzerSettings.psd1`, in the directory the command runs from, replaces the bundled settings.

Fix a finding in the source. Where a rule is wrong for one function or script, suppress it there, with the reason, and never in the settings file:

```powershell
[Diagnostics.CodeAnalysis.SuppressMessageAttribute(
    'PSAvoidUsingWriteHost', '', Justification = 'Console banner for an interactive tool.')]
[CmdletBinding()]
param()
```

Report what was run and what it printed. A clean lint proves the shape of the code, not its behaviour: say so when nothing executed it.

A script that drives a native tool can be run where the tool is absent, with a stub executable of the same name first on `PATH` that prints canned output and exits with a chosen code. That proves the script's own branching, exit codes, and reruns. It proves nothing about the real tool or about another PowerShell version: report it as a stub run.

## Reviewing Existing Scripts

Run `scripts/verify.ps1` first; it finds aliases, unused variables, `$null` on the right, plain-text passwords, and `Invoke-Expression` mechanically. The rest needs reading.

Always, regardless of tags:

1. a script run directly without strict mode and the `Stop` preference
2. a native call with no `$LASTEXITCODE` test, or a script whose exit code hides a native failure
3. a function from a script module inside `try` without `-ErrorAction Stop`
4. `.Count`, an index, or a property read that fails under strict mode
5. text, `Format-*` output, or a leaked return value on the success stream
6. a path in a variable passed to `-Path`, or a relative path passed to a .NET method
7. a feature the declared target does not have

Then triage the code as written and check only what its tags owe:

| Tag              | Check                                                                                               |
| ---------------- | --------------------------------------------------------------------------------------------------- |
| `function`       | `throw` in a function called from outside; results collected and returned at the end                |
| `pipeline`       | a pipeline parameter read outside `process`                                                         |
| `whatif`         | a change, prompt, or wait reachable under `-WhatIf`; a module function called without passing it on |
| `errors`         | an empty `catch`; output written inside `try`                                                       |
| `desktop`        | PowerShell 7 syntax or parameters; an encoding left to the default                                  |
| `cross-platform` | `$env:USERNAME`, `$env:TEMP`, a hand-built path separator, a Windows-only command                   |
| `secrets`        | a secret in source, in a `[string]` parameter, or in a stream a caller or host sees                 |
| `module`         | a wildcard in `FunctionsToExport`; `$ErrorActionPreference` set in module code                      |
| `tests`          | a mock with no assertion on it; a test that passes when the function emits nothing                  |
| `invocation`     | `-Command` carrying a script; a `$` that the outer shell expands                                    |

Finally, the reverse check: machinery present whose trigger never fired. `SupportsShouldProcess` on a function that only reads, a `process` block with no pipeline parameter, comment-based help and built error records on a helper, or a logging framework in a linear script is a finding in its own right.
