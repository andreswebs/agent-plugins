# Launching PowerShell from another program

Patterns for the `invocation` tag: `pwsh` started from Bash or zsh, a CI step, a scheduler, a container entry point, or an agent's shell tool.

## The command line

```sh
pwsh -NoLogo -NoProfile -NonInteractive -File ./scripts/Invoke-Backup.ps1 -LiteralPath "${BACKUP_DIR}" -Verbose
```

- `-NoProfile` keeps the user's profile from changing what the script sees. An unattended run always passes it.
- `-NonInteractive` turns a prompt into an error. A missing mandatory parameter then fails with exit code `1` and a message that names it, instead of waiting for input forever.
- `-File` comes last: everything after the script path is passed to the script.
- Do not add `-ExecutionPolicy Bypass` by habit. `references/secrets.md` says when it is warranted.

## `-File`, not `-Command`

Anything longer than one short expression goes in a `.ps1` file and runs with `-File`. `-Command` takes a string, and that string is parsed twice: first by the outer shell, then by PowerShell.

| Outer shell writes                         | PowerShell receives                 |
| ------------------------------------------ | ----------------------------------- |
| `pwsh -Command "Write-Output $HOME"`       | the shell's `$HOME`, already pasted |
| `pwsh -Command "$x = 1; $x"`               | ` = 1; ` and a syntax error         |
| `pwsh -Command '$x = 1; $x'`               | the script as written               |

When `-Command` is unavoidable, wrap the script in single quotes in a POSIX shell, so that every `$` reaches PowerShell. A script that itself needs single quotes, here-strings, JSON, or a regular expression has outgrown `-Command`: write a file. Never stack quoting across more than one interpreter.

To pipe a script in, as from a heredoc, use `-Command -`, which reads the script from standard input.

## Arguments

- `-File` passes each argument as one string. An array cannot be passed as `a,b`: the script receives the single string `a,b`. Declare such a parameter with `ValueFromRemainingArguments`, or accept one delimited string and split it.
- A switch is passed by name. To pass an explicit false, quote it from the outer shell: `'-Force:$false'`.
- Values the script needs are parameters or environment variables, never text spliced into the script.

## Exit codes

The caller reads `$?` in a POSIX shell. `references/errors.md` has the full table; what matters at the boundary:

- With `-File`, the exit code is the script's `exit` value, `1` for an uncaught terminating error, and `0` otherwise, including after a non-terminating error or a failed native command. The script, not the launcher, has to make failure visible.
- With `-Command`, the exit code is `1` when the last statement failed and `0` otherwise: a native program's own exit code is flattened to `1`. To pass a code through, end with `exit $LASTEXITCODE`.

## In CI

- GitHub Actions: `shell: pwsh` runs the step's script as a file on PowerShell 7, on every runner operating system. `shell: powershell` is Windows PowerShell 5.1, on Windows runners only.
- Pin the tools a step depends on, such as PSScriptAnalyzer and Pester, to a version, and install them in a step of their own so that the cache and the failure are both easy to see.
- Print `$PSVersionTable.PSVersion` once per job. When a step behaves differently from a local run, the version is the first thing to compare.

## From an agent's shell tool

- Write the PowerShell to a file and run it with `-File`. That removes the quoting problem and leaves something a human can read and rerun.
- Check the exit code and read the error stream; a zero exit after red text means a non-terminating error went by.
- PowerShell decorates errors with ANSI colour codes. When output is parsed or logged, set `$PSStyle.OutputRendering = 'PlainText'` at the top of the script, or the `NO_COLOR` environment variable for the process.
