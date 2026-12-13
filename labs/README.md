# Labs — Module 02 (Linux)

Hands-on work done on a RHEL 10 VM. The scripts in [`scripts/`](./scripts) are the ones I wrote and debugged while learning — each carries a lesson I learned the hard way (in the comments). Drop in your own VM versions anytime; these are the clean, working reference copies.

---

## Scripts

### `svc-check.sh` — service health reporter
Loops a list of critical services and reports active/down.
**Lesson lived:** my first version put the `is-active` check *outside* the loop, so it only ever reported on the **last** service in the array. The fix — keep the check **inside** the loop — is the classic shell loop-scope bug.
```bash
./scripts/svc-check.sh
# [OK]   sshd is active
# [DOWN] firewalld is NOT active
```

### `conf-backup.sh` — timestamped config backup (cron-ready)
`find` the `*.conf` files, stage them, `tar` into a dated archive.
**Lessons lived:**
- Compute the date stamp **once** at the top (`STAMP=$(date +%F)`) — not inline, or a run spanning midnight splits across two names.
- **`mkdir -p` the staging and destination dirs first** — don't assume they exist.
- `set -e` + `2>/dev/null` hid a failure until I added the dir checks — *silent death* (see note 2.8).
```bash
./scripts/conf-backup.sh /etc /backup
# Backup written to /backup/conf-backup-2026-11-20.tar.gz
```

### `auth-watch.sh` — SSH brute-force detector
Pulls failed SSH logins from the auth log and ranks the source IPs.
**Lessons lived:**
- The IP regex is `[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+` — escape the **dots** (`\.`), they're not commas.
- **`sort` BEFORE `uniq -c`** — `uniq` only collapses *adjacent* lines, so unsorted input miscounts. Then `sort -rn` to rank highest first.
```bash
sudo ./scripts/auth-watch.sh /var/log/secure
# Top failed-login source IPs:
#      42 203.0.113.9
#      17 198.51.100.4
```

---

## Investigation lab — "The Inherited Box"

A mid-module integration lab: you're handed a server someone else set up and told to find what's wrong. It chains the whole module. Things to find and fix:

| Finding | Lesson | How I found it |
|---|---|---|
| Hidden **UID-0** second account | 2.3 | `awk -F: '$3==0' /etc/passwd` |
| **NOPASSWD** sudoers rule | 2.3 | `grep -r NOPASSWD /etc/sudoers*` |
| **SUID** shell dropped in `/tmp` | 2.2 | `find / -perm -4000 -type f 2>/dev/null` |
| Malicious **systemd** persistence unit (`Restart=always`, `User=root`) | 2.5 | `systemctl list-unit-files --state=enabled`, inspect `ExecStart` |
| Repo with **`gpgcheck=0`** | 2.4 | `grep -r gpgcheck /etc/yum.repos.d/` |
| **World-writable** files | 2.2 | `find / -perm -2 -type f 2>/dev/null` |
| **Volatile** (non-persistent) journal | 2.9 | no `/var/log/journal/` |
| SELinux **permissive/disabled** | 2.10 | `getenforce` |

**The point:** an attacker only needs **one** foothold to survive; a defender has to find them **all**. Baseline, enumerate every persistence location, and fix the control (don't just delete the symptom).
