# Tests with Pester

Patterns for the `tests` tag. Written for Pester 6, which runs on Windows PowerShell 5.1 and PowerShell 7.4 or later. Check the installed version before writing tests, and follow the syntax of the major version the project already uses:

```powershell
Get-Module -ListAvailable -Name Pester | Select-Object -Property Name, Version
```

## A test file

A test file is named `<Subject>.Tests.ps1` and loads what it tests in `BeforeAll`. Code at the top level of the file, or directly inside `Describe`, runs during discovery, before any test: keep only `-ForEach` data there.

```powershell
BeforeAll {
    $manifest = Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath 'MyModule', 'MyModule.psd1'
    Import-Module -Name $manifest -Force
}

AfterAll {
    Remove-Module -Name MyModule
}

Describe 'Get-Widget' {
    It 'normalises <Given> to <Expected>' -ForEach @(
        @{ Given = ' Bolt '; Expected = 'bolt' }
        @{ Given = 'NUT'; Expected = 'nut' }
    ) {
        (Get-Widget -Name $Given).Name | Should -BeExactly $Expected
    }

    It 'stamps the widget with the current time' {
        Mock -CommandName Get-Date -ModuleName MyModule -MockWith { [datetime]'2026-01-02' }
        (Get-Widget -Name 'bolt').Created | Should -Be ([datetime]'2026-01-02')
        Should -Invoke -CommandName Get-Date -ModuleName MyModule -Times 1 -Exactly
    }

    It 'emits one widget per name from the pipeline' {
        $result = @('a', 'b', 'c' | Get-Widget)
        $result | Should -HaveCount 3
    }
}

Describe 'ConvertTo-WidgetName' {
    It 'trims and lowercases' {
        InModuleScope -ModuleName MyModule {
            ConvertTo-WidgetName -Name ' X ' | Should -BeExactly 'x'
        }
    }
}
```

- A script that defines functions is loaded by dot-sourcing it in `BeforeAll`: `. (Join-Path -Path $PSScriptRoot -ChildPath 'Get-FileDigest.ps1')`. A module is imported by its manifest, with `-Force` so that the current source is what runs.
- Each file is self-contained. Pester 6 discovers and runs one file at a time, so a file cannot rely on a module or data that another test file set up.
- Files and directories a test needs are created under `$TestDrive`, which Pester removes afterwards. A test never writes into the repository or reads a file from the developer's machine.

## What to cover

For each function: the documented output including its type name, each parameter set, pipeline input and an array argument giving the same result, each validation failure, and each error path. For the `whatif` tag: that the change happens, and that nothing changes under `-WhatIf`.

```powershell
It 'reports a missing file and continues' {
    $missing = Join-Path -Path $TestDrive -ChildPath 'missing.txt'
    $digestParameters = @{
        LiteralPath = $missing, $file
        ErrorVariable = 'problems'
        ErrorAction = 'SilentlyContinue'
    }
    $result = @(Get-FileDigest @digestParameters)
    $result | Should -HaveCount 1
    $problems[0].FullyQualifiedErrorId | Should -Be 'FileNotFound,Get-FileDigest'
}

It 'stops on a missing file when the caller asks' {
    { Get-FileDigest -LiteralPath 'nope.txt' -ErrorAction Stop } |
        Should -Throw -ErrorId 'FileNotFound,Get-FileDigest'
}

It 'removes nothing under -WhatIf' {
    Remove-StaleFile -LiteralPath $TestDrive -Days 30 -WhatIf
    Test-Path -LiteralPath $old | Should -BeTrue
}
```

## Assertions that cannot pass by accident

- Assert on a value the test computed itself, not on one read back from the code under test.
- A function that emits nothing passes any assertion made inside a `ForEach-Object` over its output. Assert the count first, with `Should -HaveCount`.
- `Should -Throw` with no argument passes on any error, including a typo in the test. Name the error: `-ErrorId`, or `-ExceptionType`.
- `Should -Be` compares strings without regard to case. Use `Should -BeExactly` where case matters.
- Wrap a result in `@()` before counting it, as under strict mode anywhere else.

## Mocks

- A mock replaces a command only for calls made from the scope it names. To mock a command that a module function calls, pass `-ModuleName`, on `Mock` and on `Should -Invoke` alike.
- Every mock is followed by an assertion that it was called, with `Should -Invoke -Times <n> -Exactly`. A mock nobody asserts on proves nothing.
- Pester 6 does not fall through to the real command. When some calls will not match a `-ParameterFilter`, add a default `Mock` without a filter for the rest.
- Mock the boundary, such as the network, the clock, or a native tool, and let the function's own logic run. A test that mocks the function's own helpers tests the mocks.
- `Assert-MockCalled` and `Assert-VerifiableMock` are gone in Pester 6: use `Should -Invoke` and `Should -InvokeVerifiable`.

## Other Pester 6 rules

- An empty or `$null` `-ForEach` is an error, not a silent skip. Where the data can be empty on purpose, add `-AllowNullOrEmptyForEach`.
- A block has at most one `BeforeAll`, one `BeforeEach`, one `AfterAll`, and one `AfterEach`.
- Everything inside `<...>` in a test name is evaluated as an expression. Escape a literal `<` with a backtick.

## Running

Run through a configuration object, so that a failing test fails the process:

```powershell
$configuration = New-PesterConfiguration
$configuration.Run.Path = Join-Path -Path $PSScriptRoot -ChildPath 'tests'
$configuration.Run.Exit = $true
$configuration.Output.Verbosity = 'Detailed'
Invoke-Pester -Configuration $configuration
```

`Run.Exit` makes `pwsh -File` exit non-zero when a test fails. The work is done when the tests pass and `scripts/verify.ps1` exits `0` on the code and the test files alike; report both commands and their results.
