# Secrets and credentials

Patterns for the `secrets` tag: code that handles a password, token, key, connection string, or credential.

## Where the secret comes from

A secret is never in the source: not in code, a parameter default, a comment, or an example. It arrives at run time, in this order of preference:

1. **A `[PSCredential]` parameter**, when the secret is a user name and password, or when a command the code calls takes one:

   ```powershell
   param(
       [Parameter(Mandatory)]
       [System.Management.Automation.PSCredential]
       [System.Management.Automation.Credential()]
       $Credential
   )
   ```

2. **A vault**, read with the Microsoft.PowerShell.SecretManagement module: `Get-Secret -Name 'BackupToken'` returns a `[SecureString]`, or a `[PSCredential]` for a stored credential. The vault behind it is the operator's choice.
3. **An environment variable**, for a token that a CI system or a wrapper script injects. Read it once, at the top, and fail if it is missing.
4. **A masked prompt**, for a secret a person holds and types in an attended step where no vault exists: `Read-Host -AsSecureString`, or a mandatory `[securestring]` parameter. The step that prompts is the only one that does, and it is separate from any step that runs unattended.

A password is never a `[string]` parameter: its value is visible in the process list, the command history, and transcripts.

## When it is missing

Unattended code never prompts, and never falls back to a prompt. `Get-Credential` and `Read-Host` hang a scheduled run, or fail under `-NonInteractive`. Fail with an error that names what is missing and how to supply it:

```powershell
$token = $env:BACKUP_API_TOKEN
if ([string]::IsNullOrWhiteSpace($token)) {
    throw 'BACKUP_API_TOKEN is not set. Export it before running this script.'
}
```

## Keeping it out of sight

- A secret is never written to a stream that a caller outside the script or a host can see, nor to a log, error message, or file. A helper may return it to its one caller, which captures it at once. That includes dumping `$PSBoundParameters`, a whole input object, a request's headers, or a URL whose query string carries a token.
- Pass a secret to a native executable through an environment variable or standard input, not as an argument: arguments are visible to every user who can list processes.
- Convert to plain text as late as possible, in the smallest scope, and only for an API that needs it: `ConvertFrom-SecureString -AsPlainText` on PowerShell 7, `$Credential.GetNetworkCredential().Password` on both versions. For a bare `[SecureString]` on both versions: `[System.Net.NetworkCredential]::new('', $secureValue).Password`.
- `ConvertTo-SecureString -AsPlainText` on a literal is a secret in source. PSScriptAnalyzer reports it as an error. On a value that arrived at run time it is acceptable where an API demands a `[SecureString]`; suppress the rule on that function with the reason.
- A request that carries a credential does not follow redirects blindly: the header can be sent to another host. Pass `-MaximumRedirection 0` and follow a redirect in code, to a host the code expects.

## Running code from elsewhere

- No `Invoke-Expression`, and no `[scriptblock]::Create()` on text that includes input.
- No download piped into execution, as in `Invoke-RestMethod ... | Invoke-Expression`. Download to a file, verify its hash or signature, then run it.
- `-ExecutionPolicy Bypass` is not a default. Execution policy is a safety catch, not a security boundary, but turning it off in every instruction teaches users to run unreviewed scripts. Use it only where a policy is in fact blocking a script that is trusted, and say so.
