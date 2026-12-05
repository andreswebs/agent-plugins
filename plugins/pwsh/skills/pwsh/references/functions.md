# Functions, pipeline input, and state changes

Patterns for the `function`, `pipeline`, and `whatif` tags. Each section is owed only by its own tag.

## `function`: the advanced function

A function called from outside its script or module is an advanced function: it behaves like a cmdlet, so callers get `-ErrorAction`, `-Verbose`, and the rest for free. A helper, called only from its own file or module, owes none of this section: the Floor covers it.

```powershell
function Get-FileDigest {
    <#
    .SYNOPSIS
    Gets the SHA-256 digest of files.

    .DESCRIPTION
    Emits one object for each file. A path that is not a file is reported as a non-terminating
    error and the remaining paths are still processed.

    .PARAMETER LiteralPath
    One or more file paths. Wildcard characters are not expanded.

    .EXAMPLE
    Get-FileDigest -LiteralPath './build/app.zip'

    .EXAMPLE
    Get-ChildItem -LiteralPath './build' -File | Get-FileDigest

    .INPUTS
    System.String. File paths, or objects with a FullName property.

    .OUTPUTS
    Example.FileDigest. An object with Path, Algorithm, and Hash properties.
    #>
    [CmdletBinding()]
    [OutputType('Example.FileDigest')]
    param(
        [Parameter(Mandatory, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [string[]]$LiteralPath
    )

    process {
        foreach ($item in $LiteralPath) {
            if (-not (Test-Path -LiteralPath $item -PathType Leaf)) {
                $exception = [System.IO.FileNotFoundException]::new("'$item' is not a file.", $item)
                $category = [System.Management.Automation.ErrorCategory]::ObjectNotFound
                $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                    $exception, 'FileNotFound', $category, $item)
                $PSCmdlet.WriteError($errorRecord)
                continue
            }

            try {
                $digest = Get-FileHash -LiteralPath $item -Algorithm SHA256 -ErrorAction Stop
            } catch {
                $PSCmdlet.ThrowTerminatingError($_)
            }

            [PSCustomObject]@{
                PSTypeName = 'Example.FileDigest'
                Path = $digest.Path
                Algorithm = $digest.Algorithm
                Hash = $digest.Hash
            }
        }
    }
}
```

What the shape carries:

- **Help first.** The comment block is the first thing in the body, with `.SYNOPSIS`, one `.PARAMETER` per parameter, an `.EXAMPLE`, `.INPUTS`, and `.OUTPUTS`. It describes what the code does: no version numbers, dates, or claims the code does not back.
- **`[CmdletBinding()]` and a typed `param()` block.** Validate with attributes (`ValidateSet`, `ValidateRange`, `ValidatePattern`) so a bad value fails at binding. A default value is not validated, so it must itself be valid.
- **`[OutputType()]` names what is emitted.** For a custom object, name the type as a string and set `PSTypeName` on the object, so callers and formatters can recognise it.
- **Objects are emitted as they are produced.** Collecting results in a list and returning it at the end makes the caller wait and holds everything in memory.
- **Errors go through `$PSCmdlet`**, not `throw`. `references/errors.md` has the reason and the patterns.
- **No preference variables are set.** The function inherits them from its caller. The one exception is the native-call workaround for Windows PowerShell in `references/desktop.md`.

Reuse the standard parameter names where they fit: `Path`, `LiteralPath`, `Name`, `Id`, `Credential`, `Force`, `PassThru`. A function that changes something emits nothing by default and returns the changed object under `-PassThru`.

State kept between calls lives in a `$script:` variable. `$global:` variables are never created.

## `pipeline`: accepting pipeline input

- A parameter marked `ValueFromPipeline` or `ValueFromPipelineByPropertyName` is read only inside `process`. In `begin` it is not bound yet, and in `end` it holds only the last item.
- Declare it as an array and loop over it in `process`, as `Get-FileDigest` does. Piped input then arrives one item per `process` call and a directly passed array arrives whole, and both give the same result.
- A function that reduces its input to one result, such as a sum, collects in `process` and emits in `end`.
- `return` in a `begin` block ends only that block: `process` and `end` still run. To stop there, call `$PSCmdlet.ThrowTerminatingError()`.
- Bind by property name, with an `[Alias()]` for the property that upstream commands emit, so `Get-ChildItem | Get-FileDigest` works without glue.

## `whatif`: changing state

Code that creates, changes, or removes anything outside its own output supports `-WhatIf` and `-Confirm`, and guards each change:

```powershell
function Remove-StaleFile {
    <#
    .SYNOPSIS
    Removes files older than a number of days from a directory.

    .PARAMETER LiteralPath
    The directory to clean.

    .PARAMETER Days
    Files last written more than this many days ago are removed.

    .EXAMPLE
    Remove-StaleFile -LiteralPath './logs' -Days 30 -WhatIf

    .INPUTS
    None.

    .OUTPUTS
    None.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory)]
        [string]$LiteralPath,

        [Parameter(Mandatory)]
        [ValidateRange(1, 3650)]
        [int]$Days
    )

    try {
        $root = Convert-Path -LiteralPath $LiteralPath -ErrorAction Stop
        $cutoff = (Get-Date).AddDays(-$Days)
        $stale = @(Get-ChildItem -LiteralPath $root -File -ErrorAction Stop |
                Where-Object -FilterScript { $_.LastWriteTime -lt $cutoff })
    } catch {
        $PSCmdlet.ThrowTerminatingError($_)
    }

    foreach ($file in $stale) {
        if ($PSCmdlet.ShouldProcess($file.FullName, 'Remove file')) {
            try {
                Remove-Item -LiteralPath $file.FullName -ErrorAction Stop
            } catch {
                $PSCmdlet.WriteError($_)
            }
        }
    }
}
```

- `ShouldProcess(target, action)` sits directly around the change, once per item, so `-WhatIf` lists exactly what would change.
- `ConfirmImpact = 'High'` is for a destructive change: the command then asks before each one unless the caller passes `-Confirm:$false`. An unattended caller must pass it.
- A function that only reads, such as one with the verb `Get`, `Test`, or `Find`, does not declare `SupportsShouldProcess`.
- A helper that makes the change declares `[CmdletBinding(SupportsShouldProcess)]` so that it has `$PSCmdlet.ShouldProcess`, and the lint requires it on a verb such as `Set`, `New`, or `Remove`. That does not fire the `function` tag: the helper keeps `throw` and owes no help block.

A script supports the same switches by declaring them on its own `param()` block: `[CmdletBinding(SupportsShouldProcess)]`. Built-in cmdlets that the script calls then honour `-WhatIf` without further code.

**`-WhatIf` does not reach every module function.** `-WhatIf` sets `$WhatIfPreference` in the scope of the code that received it. A function from a module looks the preference up in its own module's scope chain, so when the script was called from another script, the module function does not see it and makes its change. Pass it on explicitly to every state-changing command that comes from a module:

```powershell
Remove-StaleFile -LiteralPath $logDirectory -Days 30 -WhatIf:$WhatIfPreference -Confirm:$false
```

The reverse also matters: `-WhatIf` applies to every cmdlet the code calls, including ones that must still run, such as writing a log or a report of what would change. Pass `-WhatIf:$false` to those.

A dry run finishes at once, asks nothing, and reports success:

- `ShouldProcess` comes before any prompt that feeds the change, so a dry run does not ask for a value it will not use.
- A wait or a polling loop that precedes the change is skipped when `$WhatIfPreference` is true.
- The script exits `0` after a dry run, not with the code that means work is left.
