# Debugging

Ansible failures fall into four categories. Identifying the category first cuts diagnosis time in half — the wrong category leads to checking the wrong things.

| Category       | Symptoms                                                                     | First check                                 |
| -------------- | ---------------------------------------------------------------------------- | ------------------------------------------- |
| Connection     | `UNREACHABLE`, SSH errors, timeouts                                          | `ssh -v user@host` outside Ansible          |
| Authentication | `Permission denied`, `Missing sudo password`, `sudo: a password is required` | SSH keys, sudoers config                    |
| Module         | `MODULE FAILURE`, traceback in module output                                 | Module name, parameters, target environment |
| Syntax         | `ERROR! Syntax Error`, YAML parse errors, "did not find expected"            | Line number in error, indentation           |

## Verbosity ladder

Increase one level at a time. Don't reach for `-vvvv` first — it's mostly noise.

```bash
ansible-playbook playbook.yml -v        # task results in full
ansible-playbook playbook.yml -vv       # + module argument values
ansible-playbook playbook.yml -vvv      # + SSH connection details
ansible-playbook playbook.yml -vvvv     # + plugin internals (very noisy)
```

`-vvv` is the sweet spot for connection problems — it shows the actual SSH command Ansible ran.

## Connection errors (UNREACHABLE)

Symptom:

```
fatal: [host1]: UNREACHABLE! => {"changed": false, "msg": "Failed to connect to the host via ssh: ..."}
```

Diagnosis:

```bash
# Can you SSH outside Ansible at all?
ssh -v user@host

# Is the port reachable?
nc -zv host 22

# What does Ansible think the host is?
ansible-inventory --host host1

# Try the ping module with explicit options
ansible host1 -m ping -u user --private-key ~/.ssh/specific_key -vvv
```

Common causes:

- Wrong IP or hostname in inventory.
- Wrong SSH user. Verify with `ansible-inventory --host`.
- Firewall blocking port 22 (or whatever's set as `ansible_port`).
- SSH key has wrong permissions. Private keys must be `0600`; the parent directory must not be world-writable.
- The host's SSH host key changed and `host_key_checking = True`. Either accept the new key (`ssh user@host` once interactively) or set `host_key_checking = False` in `ansible.cfg`.
- `ansible_python_interpreter` is wrong or missing — Ansible needs Python on the target. Try `ansible_python_interpreter=/usr/bin/python3`. Diagnosis: the error message often says "/usr/bin/python: not found" buried deep.

## Authentication errors

Symptom:

```
fatal: [host1]: FAILED! => {"msg": "Missing sudo password"}
```

This means Ansible connected fine, ran `sudo`, and sudo wanted a password Ansible didn't have. Options:

```bash
# Prompt for the sudo password at the start of the run
ansible-playbook playbook.yml --ask-become-pass    # short: -K

# Or configure NOPASSWD on the target
echo "deploy ALL=(ALL) NOPASSWD:ALL" | sudo tee /etc/sudoers.d/deploy
sudo chmod 0440 /etc/sudoers.d/deploy
```

Symptom:

```
fatal: [host1]: UNREACHABLE! => {"msg": "Failed to connect ... Permission denied (publickey,password)."}
```

This is an SSH-level auth failure, not sudo. Check:

```bash
# Is your key in the agent?
ssh-add -l

# Is the key in authorized_keys on the target?
ssh user@host "grep $(cat ~/.ssh/id_rsa.pub | cut -d' ' -f2 | head -c 20) ~/.ssh/authorized_keys"

# Permissions on the target's authorized_keys
ssh user@host "ls -la ~/.ssh/authorized_keys"
# Should be 0600, owned by user, in 0700 ~/.ssh
```

## Module errors

Symptom:

```
fatal: [host1]: FAILED! => {"msg": "MODULE FAILURE\nSee stdout/stderr for the exact error", ...}
```

Run again with `-vvv` to see the full traceback. Common causes:

- The module needs a Python library that isn't installed on the target. E.g., `apt` needs `python3-apt`. The error usually says so directly.
- A required parameter is missing or mistyped. Compare to `ansible-doc <module>`.
- The module ran fine but the operation it tried to perform failed. E.g., `service: state=started` for a service that's not installed. Read the actual stderr, not just the `msg`.
- Module is from a collection that isn't installed. `ansible-galaxy collection list` shows what's available.

`ansible-doc` is faster than guessing:

```bash
ansible-doc ansible.builtin.copy
ansible-doc -s ansible.builtin.copy    # short, parameters only
ansible-doc -l | grep -i firewall      # search by name
```

## Variable errors

Symptom:

```
fatal: [host1]: FAILED! => {"msg": "The task includes an option with an undefined variable. The error was: 'my_var' is undefined"}
```

The cited line and column point to where the rendering tried to happen. Approaches:

```yaml
# Defensive: supply a default
"{{ my_var | default('fallback') }}"

# Diagnostic: print what's defined
- name: Show all vars
  ansible.builtin.debug:
    var: vars

# Or show specific scopes
- name: Show host facts
  ansible.builtin.debug:
    var: ansible_facts

- name: Show group_vars/host_vars merged
  ansible.builtin.debug:
    var: hostvars[inventory_hostname]
```

If the variable should be defined but isn't, check (in this order):

1.  `-e` on the command line — was it actually passed?
2.  The file where it's supposed to live — is the path right? Is the filename right (`group_vars/all.yml`, not `group_vars/all` or `group_vars/all.yaml`)?
3.  Inventory groups — is this host actually in the group whose `group_vars/` define the var? `ansible-inventory --host host1` shows merged vars.
4.  Typo in the variable name. Easy to miss; happens often.

### Local role edits not taking effect

Symptom: editing `roles/foo/defaults/main.yml` (or any file in a local role) and the playbook still behaves as if the edit didn't happen. The error message's `Origin:` line points at `/Users/<you>/.ansible/roles/<namespace>.<rolename>/...`, **not** at the local working tree.

Cause: the role was previously installed via `ansible-galaxy install` into `~/.ansible/roles/`, which sits earlier in the default `roles_path` than the local checkout. When a playbook references the role by its Galaxy name (`namespace.rolename`), Ansible resolves the installed copy first and never looks at the working tree.

Fix — replace the installed copy with a symlink to your working tree:

```sh
rm -rf ~/.ansible/roles/<namespace>.<rolename>
ln -sfn /path/to/working/tree ~/.ansible/roles/<namespace>.<rolename>
```

Alternatives: reference the role by its bare directory name (`role: <rolename>`) and set `ANSIBLE_ROLES_PATH` to the parent directory, or use `--roles-path` on the command line. The `Origin:` path in error messages is the fastest way to detect this — it always names the file that was actually loaded.

## Syntax errors

Symptom:

```
ERROR! Syntax Error while loading YAML.
  did not find expected <block end>

The error appears to be in '/path/to/playbook.yml': line 12, column 5
```

Run a syntax check before a full play:

```bash
ansible-playbook --syntax-check playbook.yml
```

The error is almost always one of:

- A tab character somewhere indentation is supposed to be spaces. YAML rejects tabs.
- Inconsistent indentation. Two spaces or four spaces, pick one, use it everywhere.
- A value containing `: ` (colon-space) that isn't quoted, e.g., `msg: Hello: world` should be `msg: "Hello: world"`.
- A list item starting at the wrong indent level.

Useful: paste suspect YAML into `yamllint` or `python -c "import yaml,sys; yaml.safe_load(sys.stdin)" < file.yml`.

## Iteration commands worth knowing

```bash
# Just check syntax, don't run
ansible-playbook --syntax-check playbook.yml

# Dry run — show what would happen, no changes
ansible-playbook --check playbook.yml

# Dry run with diffs of file changes
ansible-playbook --check --diff playbook.yml

# Step through one task at a time, prompting
ansible-playbook --step playbook.yml

# Start at a specific task (skip everything before it)
ansible-playbook --start-at-task "Task name" playbook.yml

# Only run on specific hosts/groups
ansible-playbook --limit host1 playbook.yml
ansible-playbook --limit 'webservers:&production' playbook.yml

# Only tasks with these tags
ansible-playbook --tags install,config playbook.yml

# Skip tasks with these tags
ansible-playbook --skip-tags slow playbook.yml

# Show what tags are defined
ansible-playbook --list-tags playbook.yml

# Show what tasks would run
ansible-playbook --list-tasks playbook.yml
```

`--check --diff` is the single most useful pair. Run it before any real run on a new playbook.

## Inventory inspection

```bash
# Show the parsed inventory
ansible-inventory --list

# Show as a tree
ansible-inventory --graph

# Show the merged variables for one host (group_vars + host_vars + inventory)
ansible-inventory --host hostname

# Test connectivity to all hosts
ansible all -m ping
```

`ansible-inventory --list` reveals what Ansible actually sees, which is often different from what the files look like — especially when group inheritance is involved.

## Performance debugging

If a play is slow, the fix is usually one of these:

```ini
# ansible.cfg
[defaults]
forks = 20                              # parallel hosts (default 5)
gathering = smart                       # skip fact gathering if cached
fact_caching = jsonfile
fact_caching_connection = /tmp/ansible_facts
fact_caching_timeout = 86400

callback_whitelist = profile_tasks      # shows per-task timing

[ssh_connection]
pipelining = True                       # ~2x faster, requires no requiretty in sudoers
control_path = /tmp/ansible-%%h-%%r     # SSH multiplexing
```

Per-play:

```yaml
- hosts: all
  gather_facts: no # skip if you don't need facts
  serial: 10 # batch hosts (rolling update style) — not for speed but for safety
```

`profile_tasks` is especially useful — turn it on and it'll tell you exactly which tasks are slow.

## A diagnostic checklist for "this should be working"

When nothing obvious is wrong but the play isn't doing what you expect:

1.  `ansible-playbook --syntax-check` — eliminate YAML problems first.
2.  `ansible all -m ping` — eliminate connection problems.
3.  `ansible-inventory --host <hostname>` — confirm the variables you think are set really are set.
4.  `ansible-playbook --check --diff` — see what _would_ change. Often reveals "oh, the file is already in the state I want" or "oh, this task wouldn't actually do what I thought."
5.  `ansible-playbook -vvv` — read the actual module arguments and SSH commands.
6.  Reproduce manually on the target: SSH in, run the underlying command Ansible is trying to run, see what happens.

## Windows hosts

Windows debugging follows the same ladder as Linux — connection first, modules second — but the failure modes are different. Most "the play doesn't work" reports against Windows are connection-layer problems disguised as module errors.

### `ansible <host> -m ansible.windows.win_ping` fails

Run before anything else. The error message narrows the cause.

| Error                                                        | Cause                                                                                          | Fix                                                                                                                                                |
| ------------------------------------------------------------ | ---------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ModuleNotFoundError: No module named 'winrm'` (or `pypsrp`) | Controller missing client library                                                              | `pip install pywinrm` (or `pip install pypsrp` for `psrp` connection).                                                                             |
| `the specified credentials were rejected by the server`      | Wrong password, wrong domain, or NTLM blocked on target                                        | Verify creds against the host outside Ansible (`evil-winrm` or PowerShell on Windows). Check `ansible_winrm_transport` matches what target allows. |
| `certificate verify failed`                                  | HTTPS WinRM with self-signed cert and no `_server_cert_validation: ignore`                     | Set `ansible_winrm_server_cert_validation: ignore` (lab only) or import the cert into the controller's trust store.                                |
| `unable to find any Kerberos credentials`                    | `transport: kerberos` but no valid TGT on controller                                           | `kinit user@REALM`, confirm `klist` shows a ticket, check `/etc/krb5.conf` has the right realm/KDC.                                                |
| `connect ECONNREFUSED ... :5986`                             | WinRM listener not configured for HTTPS on target                                              | On target: `winrm quickconfig -transport:https` or run `Configure-RemotingForAnsible.ps1` from `ansible/ansible` repo (lab-friendly bootstrap).    |
| `read operation timed out`                                   | Wrong port (5985 vs 5986) or firewall                                                          | Confirm `ansible_port`, confirm Windows Firewall allows the port from the controller's IP.                                                         |
| Connects but `win_ping` says `unauthorized`                  | UAC remote restrictions, or non-Administrators member trying to use WinRM                      | Add the user to the `Remote Management Users` local group on target, or set `LocalAccountTokenFilterPolicy` registry tweak.                        |
| Hangs forever                                                | TLS handshake mismatch (controller offering only TLS 1.2, target locked to 1.3, or vice versa) | Test with `openssl s_client -connect host:5986`. Mismatch means upgrading one side or relaxing the cipher list.                                    |

### `win_ping` works, but `setup` / a real module fails

The connection is fine; PowerShell execution on the target is broken.

- **`The term 'Invoke-AnsibleModule' is not recognized`** — host has PowerShell execution policy blocking script execution. On target: `Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine`.
- **`The system cannot find the file specified`** when using `ansible_connection: ssh` to a Windows host — `ansible_shell_type` isn't set to `powershell`. The OpenSSH default shell on Windows is `cmd.exe`, which can't dispatch Ansible's PowerShell modules.
- **`A required privilege is not held by the client`** — user isn't actually a local admin, or UAC is filtering the token. Confirm with `whoami /priv` on target after logging in interactively as that user.

### Kerberos clock skew

If you got Kerberos working once and now it's silently failing: check clock drift between controller and target/KDC. Default Kerberos max skew is 5 minutes. Symptoms: `clock skew too great` in `kinit -V`, or random "credentials rejected" only on long-running plays. Fix: NTP on all three (controller, target, domain controller).

### `gather_facts` is slow on Windows

Expected. The `ansible.windows.setup` module is heavier than its Linux counterpart (queries WMI for several minutes of data on first run). If you don't need facts, `gather_facts: false`. If you need only some, use `gather_subset:`:

```yaml
- name: Targeted Windows facts
  ansible.windows.setup:
    gather_subset:
      - "!all"
      - network
```

### Capturing what Ansible actually sent

`ansible-playbook -vvv` shows the PowerShell wrapper script that gets dispatched. On `psrp`, you can also set `ANSIBLE_PSRP_LOG_LEVEL=DEBUG` to dump the runspace traffic — verbose, but invaluable when a module is silently misbehaving.

### Pointer

For setup details (transports, ports, vars, fact layout, reboot patterns), see `windows.md` — that's the reference; this section is just the failure-mode lookup.
