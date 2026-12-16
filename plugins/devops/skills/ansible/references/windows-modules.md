# Windows module picker

For the connection layer, fact differences, and PowerShell patterns, see `windows.md`. This file is a flat lookup: "I need to do X on Windows, which module?"

Always use FQCN. Short names like `win_service` still resolve but hide which collection they come from (and older blog examples — Jonathan Medd's series, pre-2020 docs — use them, so be aware when copying).

## Short name → FQCN cheatsheet

If you see one of these in an old example, here's the modern form:

| Short name             | FQCN                                       |
| ---------------------- | ------------------------------------------ |
| `win_ping`             | `ansible.windows.win_ping`                 |
| `win_command`          | `ansible.windows.win_command`              |
| `win_shell`            | `ansible.windows.win_shell`                |
| `win_copy`             | `ansible.windows.win_copy`                 |
| `win_file`             | `ansible.windows.win_file`                 |
| `win_template`         | `ansible.windows.win_template`             |
| `win_user`             | `ansible.windows.win_user`                 |
| `win_group`            | `ansible.windows.win_group`                |
| `win_service`          | `ansible.windows.win_service`              |
| `win_feature`          | `ansible.windows.win_feature`              |
| `win_optional_feature` | `ansible.windows.win_optional_feature`     |
| `win_reboot`           | `ansible.windows.win_reboot`               |
| `win_regedit`          | `ansible.windows.win_regedit`              |
| `win_updates`          | `ansible.windows.win_updates`              |
| `win_uri`              | `ansible.windows.win_uri`                  |
| `win_acl`              | `ansible.windows.win_acl`                  |
| `win_dsc`              | `ansible.windows.win_dsc`                  |
| `setup`                | `ansible.windows.setup` (on Windows hosts) |
| `win_psmodule`         | `community.windows.win_psmodule`           |
| `win_timezone`         | `community.windows.win_timezone`           |
| `win_environment`      | `community.windows.win_environment`        |
| `win_path`             | `community.windows.win_path`               |
| `win_disk_facts`       | `community.windows.win_disk_facts`         |
| `win_partition`        | `community.windows.win_partition`          |
| `win_format`           | `community.windows.win_format`             |
| `win_group_membership` | `community.windows.win_group_membership`   |
| `win_lineinfile`       | `community.windows.win_lineinfile`         |
| `win_firewall_rule`    | `community.windows.win_firewall_rule`      |
| `win_robocopy`         | `community.windows.win_robocopy`           |
| `win_chocolatey`       | `chocolatey.chocolatey.win_chocolatey`     |

## Files, copies, and templates

### `ansible.windows.win_copy`

Use when copying a file from the controller to a Windows host. Same role as `ansible.builtin.copy`.

```yaml
- ansible.windows.win_copy:
    src: files/app.config
    dest: C:\Program Files\App\app.config
```

Gotcha: use backslashes in `dest`, or double them in YAML if you need an escape (`'C:\\Temp\\file'` if the path has special chars).

### `ansible.windows.win_template`

Jinja2 template rendered onto a Windows host. Use for any config file with variables.

```yaml
- ansible.windows.win_template:
    src: templates/app.config.j2
    dest: C:\Program Files\App\app.config
```

Gotcha: the template runs on the controller (UTF-8 by default); if the Windows app expects UTF-16LE with BOM (some legacy XML/INI consumers do), set `newline_sequence:` and re-encode, or post-process.

### `ansible.windows.win_file`

Create directories, set state of files (present/absent/touch). Counterpart to `ansible.builtin.file`.

```yaml
- ansible.windows.win_file:
    path: C:\ProgramData\MyApp\logs
    state: directory
```

Gotcha: no `mode:` — Windows uses ACLs. Use `ansible.windows.win_acl` to set permissions.

### `community.windows.win_lineinfile`

Edit a single line in a text file. Counterpart to `ansible.builtin.lineinfile`.

```yaml
- community.windows.win_lineinfile:
    path: C:\Windows\System32\drivers\etc\hosts
    line: "10.0.0.5    appserver"
    regex: "^[0-9.]+\\s+appserver$"
```

Gotcha: respect file encoding via `encoding:` — `hosts` is ASCII, but a lot of Windows config files default to UTF-16. Mismatched encoding silently corrupts the file.

### `community.windows.win_robocopy`

Wrap `robocopy.exe` for large/recursive copies where `win_copy` would be too slow.

```yaml
- community.windows.win_robocopy:
    src: \\fileserver\share\release
    dest: C:\App\release
    recurse: true
```

## Services

### `ansible.windows.win_service`

Start/stop/configure Windows services. Counterpart to `ansible.builtin.service`.

```yaml
- ansible.windows.win_service:
    name: SNMPTRAP
    state: started
    start_mode: auto
```

Gotcha: query-only by omitting `state:` / `start_mode:` and registering the result — `win_service` returns full service info (`.exists`, `.state`, `.start_mode`) without changing anything. Useful for check-then-set.

## Users and groups

### `ansible.windows.win_user`

Local user accounts. Counterpart to `ansible.builtin.user`.

```yaml
- ansible.windows.win_user:
    name: svc_app
    password: "{{ vault_svc_app_password }}"
    state: present
    groups:
      - Administrators
    password_never_expires: true
```

Gotcha: `groups:` is the user's group membership — by default it _adds_ to existing groups. Set `groups_action: replace` (or `set`) to make it declarative.

### `ansible.windows.win_group`

Local groups.

```yaml
- ansible.windows.win_group:
    name: app_admins
    description: App administrators
    state: present
```

### `community.windows.win_group_membership`

Manage which users/groups are members of a group. The killer feature is `state: pure`, which makes membership exactly match the list (anything not listed is removed).

```yaml
- community.windows.win_group_membership:
    name: Print Operators
    members:
      - CORP\printer_admins
    state: pure
```

Gotcha: `state: present` adds, `state: absent` removes those specific entries, `state: pure` is declarative. Pick deliberately — `pure` will silently strip members you didn't list.

## Features and roles

### `ansible.windows.win_feature`

Install/uninstall Windows Server roles and features via Server Manager.

```yaml
- ansible.windows.win_feature:
    name: Remote-Desktop-Services
    state: present
    include_management_tools: true
```

Use on Windows Server. Returns a `reboot_required` field — gate `win_reboot` on it.

### `ansible.windows.win_optional_feature`

Install/uninstall Windows client features (Hyper-V on Windows 10/11, IIS-WebServerRole, etc.) via DISM.

```yaml
- ansible.windows.win_optional_feature:
    name: Microsoft-Hyper-V
    state: present
```

Distinction: `win_feature` is for Server roles (uses Server Manager); `win_optional_feature` is for everything DISM lists (use this on Windows 10/11 desktops, and for features Server Manager doesn't expose).

## Registry and environment

### `ansible.windows.win_regedit`

Create/update/delete registry keys and values.

```yaml
- ansible.windows.win_regedit:
    path: HKLM:\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters
    name: RequireSecuritySignature
    data: 1
    type: dword
```

Gotcha: `type:` matters — `dword`, `string`, `expandstring`, `multistring`, `binary`. Wrong type silently overwrites with the wrong format and breaks whatever reads the key. `path:` uses the `HKLM:\` PowerShell drive notation.

### `community.windows.win_environment`

Set environment variables at machine or user scope.

```yaml
- community.windows.win_environment:
    name: JAVA_HOME
    value: C:\Program Files\Java\jdk-21
    level: machine
```

Gotcha: changes the registry-backed environment but does **not** propagate to already-running processes. New processes (including subsequent Ansible tasks via a fresh shell) see the new value.

### `community.windows.win_path`

Manipulate PATH (or any semicolon-separated list) without rewriting the whole value. Safer than `win_environment` for PATH.

```yaml
- community.windows.win_path:
    elements: "%JAVA_HOME%"
    state: present
```

Gotcha: `elements:` is the path entry to add/remove — quote percent-expanded values in YAML.

## Timezone

### `community.windows.win_timezone`

```yaml
- community.windows.win_timezone:
    timezone: GMT Standard Time
```

Gotcha: uses Windows timezone display names (`Pacific Standard Time`, not `America/Los_Angeles`). Get the list with `Get-TimeZone -ListAvailable | Select Id`.

## Packages and PowerShell modules

### `chocolatey.chocolatey.win_chocolatey`

Install/upgrade/remove packages from the Chocolatey community feed (or a private repo).

```yaml
- chocolatey.chocolatey.win_chocolatey:
    name:
      - vscode.install
      - powershell-core
      - 7zip
    state: present
```

Gotchas:

- Will auto-install Chocolatey itself on first run (emits a warning). For unattended installs, bake choco into the image or set `choco_install_args:` to control it.
- Package IDs are not always intuitive — `vscode.install` not `vscode`, `nodejs-lts` not `node`. Check the Chocolatey community feed first.
- Some packages need dependency extensions (`chocolatey-core.extension`, `chocolatey-windowsupdate.extension`) installed before they'll succeed — install in a separate prior task if you hit a "missing extension" error.

### `community.windows.win_psmodule`

Install PowerShell modules from PS Gallery (or a private feed).

```yaml
- community.windows.win_psmodule:
    name: PSWindowsUpdate
    state: present
```

Gotcha: on stock Windows, the PSGallery repository is "untrusted" by default — first use prompts for trust. The module sets `-Force` so you usually don't see this, but if you're using a custom repo, register it first with `community.windows.win_psrepository`.

## Reboot and wait

### `ansible.windows.win_reboot`

Reboot and wait for the host to return. Synchronous.

```yaml
- ansible.windows.win_reboot:
    reboot_timeout: 600
    post_reboot_delay: 30
```

Gotcha: `test_command:` (default `whoami`) is what the module runs to confirm the host is back. If your post-boot environment takes a while to initialize a domain login, set a longer `post_reboot_delay` rather than a custom test command.

### `ansible.windows.win_wait_for`

Wait for a port or file on the Windows host itself. Use for waiting on a _local_ condition.

```yaml
- ansible.windows.win_wait_for:
    port: 80
    delay: 10
    timeout: 300
```

For waiting on a port from the **controller** (e.g., after a reboot, checking when WinRM is back), use the Linux `ansible.builtin.wait_for` with `delegate_to: localhost`. See `windows.md` "Reboot and wait patterns".

## Updates

### `ansible.windows.win_updates`

Install Windows Updates. Use sparingly — slow, sometimes flaky, and the host will usually reboot.

```yaml
- ansible.windows.win_updates:
    category_names:
      - SecurityUpdates
      - CriticalUpdates
    reboot: true
```

Gotchas:

- `reboot: true` makes it call `win_reboot` automatically when an update needs it; otherwise check the returned `reboot_required` and gate a `win_reboot` task on it.
- `category_names:` defaults are broad; narrow them in production to avoid surprise driver updates.
- Long tasks: bump `ansible_psrp_read_timeout` (or use `async:` with poll) so the connection doesn't time out mid-install.

## Disk management

### `community.windows.win_disk_facts`

Gather info about all disks. Populates `ansible_disks` fact.

```yaml
- community.windows.win_disk_facts:
```

### `community.windows.win_partition`

Create/resize partitions.

```yaml
- community.windows.win_partition:
    drive_letter: D
    partition_size: -1 # use all available space
    disk_number: 1
```

### `community.windows.win_format`

Format a partition.

```yaml
- community.windows.win_format:
    drive_letter: D
    file_system: NTFS
    new_label: Data
```

Canonical disk-init sequence: `win_disk_facts` → `win_shell: Initialize-Disk -Number {{ n }}` (no native module yet) → `win_partition` → `win_format`. Gate each step on `when: ansible_disks[n].guid is none` for idempotency. See `windows.md` "Idempotency patterns".

## Security and ACLs

### `ansible.windows.win_acl`

Set NTFS / share / registry ACLs. The Windows analogue of `ansible.builtin.file` mode + ownership — except richer (inheritance, audit ACLs, per-principal).

```yaml
- ansible.windows.win_acl:
    path: C:\App\data
    user: CORP\app_admins
    rights: FullControl
    type: allow
    state: present
    inherit: ContainerInherit, ObjectInherit
```

Gotcha: stacks — `state: present` adds an ACE, doesn't replace. Use `community.windows.win_acl_inheritance` to manage inheritance separately. If you need a fully declarative ACL, you typically combine `win_acl_inheritance` (disable + remove inherited) with a series of `win_acl` tasks to set exactly the entries you want.

### `community.windows.win_firewall_rule`

Manage Windows Firewall rules.

```yaml
- community.windows.win_firewall_rule:
    name: Allow App 8080
    localport: 8080
    action: allow
    direction: in
    protocol: tcp
    state: present
    enabled: true
```

## DSC

### `ansible.windows.win_dsc`

Run a PowerShell DSC resource. Short example and when-to-use in `windows.md` "DSC: only when it earns its keep".

## HTTP / API checks

### `ansible.windows.win_uri`

Make HTTP requests _from the Windows host_. Counterpart to `ansible.builtin.uri`.

```yaml
- ansible.windows.win_uri:
    url: https://internal-app/health
    method: GET
    status_code: 200
    return_content: true
  register: health
```

Gotcha: TLS validation defaults to enabled — `validate_certs: false` for self-signed dev environments only.

## What's not here

Big topics deliberately omitted (reach for the canonical Ansible docs):

- **Active Directory / domain join**: `microsoft.ad.*` collection (modern) or `community.windows.win_domain*` (older). Touched on via DSC example in `windows.md`.
- **IIS configuration**: `community.windows.win_iis_*` family. Lots of modules; consult the collection docs.
- **MSI installs**: `ansible.windows.win_package` for raw MSI/EXE installers when Chocolatey isn't an option.
- **Hyper-V management**: `community.windows.win_hyperv_*` — niche.
