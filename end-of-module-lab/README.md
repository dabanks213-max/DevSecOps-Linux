# End-of-Module Lab — "Secure the Baseline"

**Module 2 (Linux) capstone.** You're handed a freshly provisioned — and sloppily configured — RHEL box. Your job is to **harden it to a security baseline** *and* **investigate** what's already wrong, chaining every lesson in the module into one workflow. This mirrors the real DevSecOps task: take an unknown system and bring it to a known-good, defensible state.

> Run this on a **throwaway RHEL 10 VM** (snapshot first). Some steps intentionally create footholds for you to find; don't do this on anything real.

---

## Scenario
A teammate left. You inherit `baseline-01`. Before it goes into service, you must certify it against a minimal baseline and document any findings.

---

## Tasks

### 1. User & sudo audit  *(2.3)*
- Find any **UID-0** account other than `root`.
- Find **NOPASSWD** sudo rules and any sudo granted to shell-capable tools (`vi`, `less`, `find`).
- Enforce password aging on human accounts (`chage -M 90 -W 7`), force a reset where needed (`chage -d 0`).

### 2. Permission sweep  *(2.2)*
- Enumerate **SUID** binaries: `find / -perm -4000 -type f 2>/dev/null` — flag anything not expected.
- Find **world-writable** files/dirs: `find / -perm -2 ! -type l 2>/dev/null`.
- Confirm sensitive files (`/etc/shadow` = `0000`/`0640` per distro, keys `0600`).

### 3. Package & supply-chain integrity  *(2.4)*
- Audit **every** repo for `gpgcheck=0`: `grep -r gpgcheck /etc/yum.repos.d/`.
- Run `rpm -Va` and investigate files that changed (`5`/`M` flags) on security-relevant packages.

### 4. Persistence hunt  *(2.5, G1)*
- List enabled units: `systemctl list-unit-files --state=enabled`; inspect any unexpected `ExecStart`, especially `Restart=always` + `User=root`.
- Check **all** scheduled-job locations: user crontabs, `/etc/cron*`, `at` queue (`atq`), and systemd **timers**.
- Fully remove anything malicious: stop + disable + delete unit + `daemon-reload`.

### 5. SSH & firewall hardening  *(2.6)*
- Set and verify via `sshd -T`: `PermitRootLogin no`, `PasswordAuthentication no`, `PubkeyAuthentication yes`. Check drop-ins in `/etc/ssh/sshd_config.d/`.
- firewalld: only required services open, rules **`--permanent`** then `--reload`.

### 6. SELinux enforcing  *(2.10)*
- `getenforce` → set **enforcing** (`/etc/selinux/config` + `setenforce 1`).
- Resolve any AVC denials by **fixing labels** (`restorecon`) or policy (booleans/`semanage`) — not by disabling.

### 7. Logging & time  *(2.9)*
- Make the journal **persistent** (`/var/log/journal/` + `Storage=persistent`).
- Confirm **chrony** is active and synced (`chronyc sources`).
- (Bonus) Describe how you'd ship logs off-box (CloudWatch/SIEM).

### 8. Storage & encryption  *(2.7, G3)*
- Add a disk, build the LVM stack, put a filesystem on it, mount by **UUID** in `/etc/fstab`, `mount -a`.
- (Bonus) Put the volume on **LUKS** before the filesystem.

### 9. Document it
- Write up findings + fixes + verification in [`RESULTS.md`](./RESULTS.md).

---

## Success criteria
- No unexpected UID-0 accounts, SUID binaries, or world-writable files.
- No `gpgcheck=0`; `rpm -Va` explained.
- No unexplained enabled units / scheduled jobs; persistence removed cleanly.
- `sshd -T` shows the hardened values; firewall rules persistent.
- `getenforce` = **Enforcing**, no outstanding AVCs.
- Journal persistent, chrony synced.
- New volume mounts by UUID and survives `mount -a` / reboot.
- `RESULTS.md` documents each finding, the fix, and how you verified it.

## What this proves
That I can take an unknown Linux system and bring it to a **known-good, documented, defensible baseline** — the core DevSecOps skill, and exactly what a cloud or security engineering role demands.
