# Targeting Windows hosts

Windows targets are not drop-in replacements for Linux in Ansible. Three things change at once: the **connection plugin** (no SSH by default), the **module namespace** (`ansible.windows.*` / `community.windows.*` / `chocolatey.chocolatey.*` instead of `ansible.builtin.*`), and **fact gathering** (different keys, slower, often skipped). Get the connection layer right first — every other problem looks like a connection problem until you can run `win_ping`.

For module choice, see `windows-modules.md` (this file is the _how to talk to Windows_ reference; that file is the _which module do I pick_ reference).

## Connectivity ladder

Before writing any task, run this in order. Stop at the first failure and fix it before moving on.

1.  **Controller has the WinRM client library** — `pip install pywinrm` (for `winrm` connection) or `pip install pypsrp` (for `psrp` connection). Without one of these, every Windows task fails with an import error, not a connection error.
2.  **Inventory points at the right port and transport** — see "Inventory variables" below.
3.  **`ansible windows -m ansible.windows.win_ping`** succeeds. This is the Windows analogue of `-m ping`. If it fails, see "Common WinRM failures" in `debugging.md`.
4.  **`ansible windows -m ansible.windows.setup`** returns facts. Confirms the host can actually execute modules, not just respond to the ping.

If step 3 passes and step 4 fails, the cause is almost always a missing or broken WinRM listener / PowerShell execution policy on the target — not Ansible.

## Connection plugins: pick one

There are three real options. Use exactly one per host.

### `winrm` (default for Windows targets)

The historical default. Mature, well-documented, works with every supported Windows version.

```yaml
# group_vars/windows.yml
ansible_connection: winrm
ansible_port: 5986
ansible_winrm_transport: ntlm
ansible_winrm_server_cert_validation: ignore # only for lab/self-signed
ansible_user: Administrator
ansible_password: "{{ vault_windows_admin_password }}"
```

Transport options (`ansible_winrm_transport`):

| Transport     | When to use                                                                                          | Notes                                                                                       |
| ------------- | ---------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------- |
| `basic`       | Lab only, local accounts, HTTPS strongly recommended                                                 | Plaintext password over the wire if not HTTPS; disabled by default on modern Windows.       |
| `ntlm`        | Workgroup or domain hosts where Kerberos is not configured on the controller                         | Most common choice outside of joined-controllers; no DNS/Kerberos plumbing required.        |
| `kerberos`    | Domain hosts, controller has working Kerberos ticket                                                 | Requires `pip install pywinrm[kerberos]`, working `/etc/krb5.conf`, and `kinit user@REALM`. |
| `credssp`     | Need credential delegation for double-hop scenarios (e.g., accessing SMB shares from a Windows task) | Requires `pip install pywinrm[credssp]`. Enable CredSSP on the Windows side.                |
| `certificate` | Passwordless auth via client certs                                                                   | Requires generating and importing a cert into the target's `Cert:\LocalMachine\Root`.       |

Ports: `5985` is HTTP, `5986` is HTTPS. Prefer HTTPS even with `ignore` cert validation in labs — `basic` over HTTP is sniffable.

### `psrp` (modern, lower overhead)

Same wire protocol (WinRM/PowerShell Remoting), different Python library (`pypsrp`). Faster than `winrm` for plays with many tasks because it reuses a single PowerShell runspace instead of spinning a new process per task. **Recommended** if you have any choice — the only reason to stay on `winrm` is if a quirk of your environment specifically requires it.

```yaml
ansible_connection: psrp
ansible_port: 5986
ansible_psrp_protocol: https
ansible_psrp_auth: ntlm # basic | ntlm | kerberos | credssp | certificate | negotiate
ansible_psrp_cert_validation: ignore
ansible_user: Administrator
ansible_password: "{{ vault_windows_admin_password }}"
```

The auth options mirror `winrm` transports. `negotiate` (default) tries Kerberos and falls back to NTLM.

`psrp` exposes a few options `winrm` doesn't:

- `ansible_psrp_message_encryption: always|auto|never` — controls whether the runspace traffic is encrypted at the protocol level on top of TLS.
- `ansible_psrp_proxy: http://...` — proxy support.
- `ansible_psrp_read_timeout: 30` — useful for long-running tasks where the default 30s read timeout fires mid-task.

### `ssh` (OpenSSH on Windows)

Windows Server 2019+ and Windows 10/11 can run the OpenSSH Server feature. If installed and configured, you can use the standard `ssh` connection plugin and skip WinRM entirely.

```yaml
ansible_connection: ssh
ansible_shell_type: powershell # critical — without this, builtin `command` modules fail
ansible_user: Administrator
ansible_ssh_private_key_file: ~/.ssh/id_ed25519
```

Tradeoffs:

- **Pro**: same connection plugin as Linux; works through SSH bastions; no pywinrm/pypsrp install on the controller.
- **Con**: `ansible.windows.*` modules still expect PowerShell on the target. `ansible_shell_type: powershell` makes the shell module behave; without it, you'll see cryptic "the system cannot find the file specified" errors when modules try to dispatch.
- **Con**: OpenSSH Server must be installed _and_ its default shell set to PowerShell (`New-ItemProperty -Path "HKLM:\SOFTWARE\OpenSSH" -Name DefaultShell -Value "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"`). The OpenSSH-default `cmd.exe` will break most modules.
- **Practical use**: SSH-on-Windows is a good fit for mixed Linux/Windows fleets where you already have SSH key infrastructure and don't want to maintain a parallel WinRM credential store. It is a poor fit if you need Kerberos/CredSSP delegation — those are WinRM concepts.

## Inventory layout

Group Windows hosts separately so the connection vars don't leak onto Linux hosts.

```ini
# inventory
[linux]
web01.example.com
db01.example.com

[windows]
ws01.example.com
ws02.example.com

[windows:vars]
ansible_connection=psrp
ansible_port=5986
ansible_psrp_protocol=https
ansible_psrp_cert_validation=ignore
ansible_user=Administrator
```

Put the password in `group_vars/windows/vault.yml` (encrypted) and reference it from `group_vars/windows/vars.yml` — same vars/vault split documented in `production.md`.

## Module namespaces

Three collections cover almost everything:

- **`ansible.windows`** — Microsoft-maintained, the canonical home for the core Windows modules. `win_ping`, `win_service`, `win_shell`, `win_command`, `win_copy`, `win_file`, `win_template`, `win_user`, `win_group`, `win_reboot`, `win_feature`, `win_optional_feature`, `win_regedit`, `win_dsc`, `win_updates`, `win_uri`, `win_acl`, `setup`.
- **`community.windows`** — community-maintained extras. `win_psmodule`, `win_timezone`, `win_environment`, `win_path`, `win_disk_facts`, `win_partition`, `win_format`, `win_group_membership`, `win_lineinfile`, `win_robocopy`, `win_firewall_rule`, lots more.
- **`chocolatey.chocolatey`** — Chocolatey package manager. `win_chocolatey`, `win_chocolatey_source`, `win_chocolatey_config`, `win_chocolatey_facts`.

Always use FQCN: `ansible.windows.win_service`, not `win_service`. The short names still resolve for backward compatibility, but you'll see them in older blog posts (Jonathan Medd's series, pre-collection examples) and they hide which collection a module comes from. Cheatsheet for short → FQCN is in `windows-modules.md`.

Install collections via `requirements.yml`:

```yaml
---
collections:
  - name: ansible.windows
  - name: community.windows
  - name: chocolatey.chocolatey
```

## Fact gathering on Windows

`gather_facts: true` on a Windows host runs `ansible.windows.setup`, not `ansible.builtin.setup`. The fact keys are different:

| Linux fact                              | Windows equivalent                                           |
| --------------------------------------- | ------------------------------------------------------------ |
| `ansible_facts['distribution']`         | `ansible_facts['os_name']` / `ansible_facts['distribution']` |
| `ansible_facts['distribution_version']` | `ansible_facts['os_version']`                                |
| `ansible_facts['os_family']`            | `ansible_facts['os_family']` (value: `Windows`)              |
| `ansible_facts['kernel']`               | `ansible_facts['kernel']` (NT version)                       |
| `ansible_facts['default_ipv4']`         | `ansible_facts['ip_addresses']` (list)                       |
| `ansible_facts['mounts']`               | `ansible_facts['drives']` (from `win_disk_facts`)            |

Fact gathering on Windows is **noticeably slower** than Linux (10–30s on first run is common). Set `gather_facts: false` at the play level unless you need facts; gather selectively via `ansible.windows.setup: gather_subset:` when you do.

`inject_facts_as_vars = False` (which the rest of the skill recommends) works the same way on Windows — keep using `ansible_facts['<key>']`.

## Reboot and wait patterns

Windows reboots are first-class because so many config changes require them.

```yaml
- name: Reboot if pending
  ansible.windows.win_reboot:
    reboot_timeout: 600
    post_reboot_delay: 30
    test_command: whoami
  when: pending_reboot.reboot_required | default(false)
```

`win_reboot` is synchronous — it issues the reboot, waits for the host to come back, and runs `test_command` to confirm liveness. Default timeout 600s; bump it for slow VMs or after heavy update installs.

For non-reboot waits (e.g., waiting for RDP after a manual reboot, or for WinRM to come back when reboot was triggered by another mechanism):

```yaml
- name: Wait for WinRM (HTTPS)
  ansible.builtin.wait_for:
    host: "{{ inventory_hostname }}"
    port: 5986
    delay: 15
    timeout: 600
  delegate_to: localhost
```

`delegate_to: localhost` matters — the controller checks the port, since the target obviously can't check its own WinRM from inside while it's still rebooting. Use `ansible.windows.win_wait_for` only when waiting for _another_ host's port from a Windows host (rare).

## Running PowerShell from Ansible

Four patterns, in order of preference.

### 1. Use a real module if one exists

`ansible.windows.win_service` is always better than a `Set-Service` shell-out. Check `windows-modules.md` first; only fall back to PowerShell when there's no module for the thing you need.

### 2. Inline single-line `win_shell`

```yaml
- name: Disable IPv6 on the loopback
  ansible.windows.win_shell: Set-Net6to4Configuration -State Disabled
  changed_when: false
```

Always set `changed_when:` explicitly — `win_shell` / `win_command` are `changed: true` by default, just like Linux `shell`/`command`. The second-run idempotency check will fail otherwise.

### 3. Multi-line `win_shell` block

```yaml
- name: Stamp a build marker
  ansible.windows.win_shell: |
    $marker = "C:\ProgramData\build.txt"
    if (-not (Test-Path $marker)) {
        Set-Content -Path $marker -Value (Get-Date -Format o)
    }
  args:
    creates: C:\ProgramData\build.txt
```

`creates:` makes the task skip on subsequent runs — Windows equivalent of the same Linux pattern.

### 4. Stage a `.ps1` file and execute

When the script is more than ~10 lines or you want it under version control as a real file:

```yaml
- name: Stage the script
  ansible.windows.win_copy:
    src: "{{ playbook_dir }}/files/Configure-IIS.ps1"
    dest: C:\Temp\Configure-IIS.ps1

- name: Run the script
  ansible.windows.win_shell: C:\Temp\Configure-IIS.ps1
  register: configure_iis
  changed_when: "'Changed' in configure_iis.stdout"
  failed_when: configure_iis.stderr | length > 0
```

The `failed_when: stderr | length > 0` pattern is the canonical way to surface PowerShell errors — by default `win_shell` only fails on non-zero exit codes, and PowerShell scripts often write to stderr without setting `$LASTEXITCODE`.

### Capturing & parsing output

`Write-Host` output is **invisible** to Ansible unless you `register:` the task. Use `Write-Output` (or just emit objects) so the result lands in `result.stdout`.

```yaml
- name: Get VM list
  ansible.windows.win_shell: Get-VM | ForEach-Object { "VM: $($_.Name)" }
  register: vms_raw

- name: Parse VM names
  ansible.builtin.set_fact:
    vms: "{{ vms_raw.stdout | regex_findall('(?<=VM: )(.*)') }}"
```

For structured output, have PowerShell emit JSON and parse with `from_json`:

```yaml
- name: Get VM details
  ansible.windows.win_shell: Get-VM | Select-Object Name, State | ConvertTo-Json
  register: vm_details

- name: Use parsed details
  ansible.builtin.set_fact:
    vm: "{{ vm_details.stdout | from_json }}"
```

Gotcha: `ConvertTo-Json` returns a single object for one item but a list for multiple. Defensive code checks `vm is mapping` vs `vm is sequence`, or forces a list with `ConvertTo-Json -AsArray` (PS 7+) or wrapping in `@()` before piping.

Useful fields on the registered result: `result.stdout`, `result.stdout_lines`, `result.stderr`, `result.rc`.

## DSC: only when it earns its keep

`ansible.windows.win_dsc` runs an existing PowerShell DSC resource. The case for it is narrow: there's a mature DSC resource on the PowerShell Gallery (e.g., `xActiveDirectory.xADUser`) that does something complex you'd rather not re-implement as Ansible tasks.

```yaml
- name: Install xActiveDirectory module
  community.windows.win_psmodule:
    name: xActiveDirectory
    state: present

- name: Create domain user
  ansible.windows.win_dsc:
    resource_name: xADUser
    DomainName: corp.example.com
    UserName: jdoe
    Password_password: "{{ vault_jdoe_password }}"
    Password_username: dummy # PSCredential needs a username field, value unused for new accounts
    Ensure: present
    Path: "OU=Users,DC=corp,DC=example,DC=com"
```

Convention: a DSC `PSCredential` property `Foo` becomes two Ansible params, `Foo_password` and `Foo_username`. Everything else maps 1:1 from the DSC resource's parameter list.

When **not** to use DSC: anything an `ansible.windows.*` or `community.windows.*` module already covers natively. DSC adds an extra dependency layer (PS Gallery, module install) and obscures what's happening — prefer native modules.

## Idempotency patterns

Windows-specific idempotency techniques worth knowing:

- **Gate on fact state**: `when: ansible_disks[disk_number].guid is none` skips disk-init steps if the disk already has a GUID. Pattern works for any "is this resource initialized?" check that maps to a fact.
- **`state: pure`** on `community.windows.win_group_membership` makes the member list declarative — anything not listed is removed. `state: present` is additive only. Use `pure` when you want the group to _be_ exactly this set, not _include_ this set.
- **Check-then-set**: register `ansible.windows.win_service` info first, then act on `service_info.exists` / `service_info.state`. Avoids unnecessary changes and gives you a clean conditional for downstream tasks.
- **`changed_when: false`** on read-only `win_shell` invocations (queries, gets) so they don't pollute the changed-task count.

## Secrets

Never hardcode `win_user` passwords or domain admin credentials. Use the same vars/vault split as Linux (see `production.md`):

```yaml
# group_vars/windows/vars.yml (plaintext)
local_admin_password: "{{ vault_local_admin_password }}"

# group_vars/windows/vault.yml (encrypted with ansible-vault)
vault_local_admin_password: SuperSecret123!
```

For one-off testing, `--extra-vars` from the CLI is acceptable. For anything that runs unattended (cron, CI, AAP/AWX), use Vault or an external secrets manager.

## Quick reference: what to load when

| Task                                   | Read                                  |
| -------------------------------------- | ------------------------------------- |
| Picking a module                       | `windows-modules.md`                  |
| `win_ping` fails / WinRM won't connect | `debugging.md` (Windows section)      |
| Translating a PowerShell script        | `conversion.md` (Linux→Windows table) |
| Setting up CI / Molecule for Windows   | `testing.md` (Windows note)           |
| Variable precedence, Vault, secrets    | `variables.md`, `production.md`       |
