# Errors

Patterns for the `errors` tag: code that catches an error, or that must keep going after one item fails.

## The two kinds of error

- A **terminating** error stops the current statement and can be caught: `throw`, `$PSCmdlet.ThrowTerminatingError()`, an exception from a .NET method, or any error while the preference is `Stop`.
- A **non-terminating** error is written to the error stream and the command carries on: `Write-Error`, `$PSCmdlet.WriteError()`, and most cmdlet failures such as a file that is not found.

`catch` sees only terminating errors. Inside `try`, pass `-ErrorAction Stop` to every command whose failure the `catch` must see:

```powershell
try {
    $content = Get-Content -LiteralPath $configPath -Raw -ErrorAction Stop
} catch [System.Management.Automation.ItemNotFoundException] {
    # A missing file means first run: start from the defaults.
    $content = '{}'
}
```

- A `catch` is never empty and never hides the error. To tolerate one expected failure, catch that exception type and say why in a comment. Anything else propagates.
- In `catch`, the error is `$_`. Do not read `$Error[0]`.
- Release resources in `finally`, and assign before `try` every variable that `finally` reads.
- Write output after the `try` block, not inside it. An error raised by a command further down the pipeline is otherwise caught by this `catch`.

## Reporting failure from an advanced function

Inside a function with `[CmdletBinding()]`, report failure through `$PSCmdlet`:

| Situation                                        | Use                                                                 |
| ------------------------------------------------ | ------------------------------------------------------------------- |
| The function cannot continue                     | `$PSCmdlet.ThrowTerminatingError($errorRecord)`                     |
| One item failed, the rest can still be processed | `$PSCmdlet.WriteError($errorRecord)`, then `continue`               |
| Re-raising what a called command reported        | `$PSCmdlet.ThrowTerminatingError($_)` in `catch`, keeping the error |

`throw` is for places where `$PSCmdlet` does not exist: top-level script code, class methods, and plain script blocks. In an advanced function `throw` obeys the caller's `-ErrorAction`: called with `-ErrorAction SilentlyContinue`, the function does not stop at the `throw` and runs the statements after it. `ThrowTerminatingError` stops the function whatever the caller passed.

An error the function detects itself becomes an `ErrorRecord` with its own identifier and category, so a caller can tell it apart:

```powershell
$exception = [System.IO.FileNotFoundException]::new("'$item' is not a file.", $item)
$category = [System.Management.Automation.ErrorCategory]::ObjectNotFound
$errorRecord = [System.Management.Automation.ErrorRecord]::new($exception, 'FileNotFound', $category, $item)
$PSCmdlet.WriteError($errorRecord)
```

The caller then chooses: by default the error is shown and work continues, `-ErrorAction Stop` turns it into a terminating error, and `-ErrorVariable` collects it. To add context to a failure, wrap the original exception as the inner exception of a new one. Never rethrow an error as a string: that discards its type, identifier, and stack.

## Native executables

A non-zero exit code is not a PowerShell error. Test `$LASTEXITCODE` on the line after the call, before anything else can overwrite it.

In code that targets PowerShell 7.4 or later, the preference below turns a non-zero exit into a terminating error, a `NativeCommandExitException`, while the error preference is `Stop`:

```powershell
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
```

It is off by default. Do not turn it on for a script that calls a tool whose non-zero exit is not a failure, such as `grep`, `diff`, or `robocopy`; test `$LASTEXITCODE` against the codes that tool documents instead.

`$LASTEXITCODE` says nothing about a cmdlet or a function. Their failure is an error, handled as above.

## What the process exits with

Measured on PowerShell 7.6:

| Script run with `pwsh -File` ends by...            | Exit code |
| -------------------------------------------------- | --------- |
| running to the end                                 | `0`       |
| running to the end after a non-terminating error   | `0`       |
| running to the end after a failed native command   | `0`       |
| an uncaught terminating error                      | `1`       |
| `exit 5`                                           | `5`       |
| not starting: file not found                       | `64`      |

So a script whose callers read its exit code runs under the `Stop` preference, tests `$LASTEXITCODE` after native calls, and uses `exit` with a documented code for each failure a caller must tell apart.
