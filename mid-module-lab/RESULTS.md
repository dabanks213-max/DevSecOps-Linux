# Results — Module 2 Mid-Module Lab: "The Inherited Box"

**What this lab does:** investigate a server inherited from an admin who left, find everything that was tampered with or misconfigured, fix it, and prove each fix (Lessons 2.1–2.5). Each command and config file is explained where it first appears.

**Box:** throwaway RHEL 10 VM · **Date:** _<fill in>_

> **How to use this file:** run the commands in each part, then fill in the 📝 slots: what you **found**, **why it's dangerous**, the **fix**, how you **verified** it, any **troubleshooting**, and **screenshots**. Delete the `_<…>_` placeholders as you go. Keep passwords and keys out of this file and your screenshots.

---

## Part 0: Seed the box

```bash
# Snapshot the VM first
sudo bash seed-inherited-box.sh
```
- `sudo bash script.sh` runs the script **as root** with bash. The script uses `set -e`, so it **stops at the first command that fails** instead of continuing in a half-finished state.
- The script also creates normal-looking users as **background noise**: part of the job is telling normal from suspicious.

📸 _<screenshot: the seed script's output>_

---

## Part 1: Accounts & sudo (Lesson 2.3)

```bash
awk -F: '$3==0 {print $1}' /etc/passwd
getent passwd | awk -F: '$3>=1000 {print $1, $3, $7}'
grep -rn . /etc/sudoers.d/
sudo -l -U <user>
```
- `/etc/passwd` fields (separated by `:`) → `name:x:UID:GID:comment:home:shell`.
- `awk -F: '$3==0 {print $1}'` prints every account whose **UID is 0**. **UID 0 *is* root**: the kernel checks the number, not the name, so any other name here has full root powers.
- `getent passwd` lists all accounts; `$3>=1000` keeps **human accounts** (regular users start at UID 1000), printing name, UID and **login shell**. `/sbin/nologin` = can't log in interactively (normal for service accounts).
- `grep -rn . /etc/sudoers.d/` prints **every line of every sudo drop-in file**, with file name and line number. Drop-ins are read in addition to `/etc/sudoers`, which makes them a good hiding place.
- `sudo -l -U <user>` shows what a user can actually run with sudo, after all files are combined.

**How a sudoers rule reads:** `user  ALL=(ALL)  NOPASSWD: ALL`
| Part | What it allows or limits |
|---|---|
| `user` (or `%group`) | **Who** |
| `ALL=` | On which hosts |
| `(ALL)` | **As which user** (`ALL` includes root) |
| `NOPASSWD:` | No password prompt |
| last `ALL` | **Which commands** (`ALL` = anything) |

📝 **Findings:**
| # | Finding | Why it's dangerous |
|---|---|---|
| | _<…>_ | _<…>_ |

📝 **Fix & verify:** _<e.g. `userdel`, `visudo -f /etc/sudoers.d/<file>`, then the same commands showing it's gone>_
- Edit sudo rules with **`visudo`**: it **syntax-checks before saving**, so a typo can't break sudo for everyone.

📝 **Troubleshooting:** _<…>_

📸 _<screenshots>_

---

## Part 2: Permissions (Lesson 2.2)

```bash
find / -perm -4000 -type f 2>/dev/null
find / -perm -2 ! -type l -not -path '/proc/*' 2>/dev/null
findmnt -o TARGET,OPTIONS | grep -E 'nosuid|noexec'
ls -l /etc/passwd /etc/shadow /etc/sudoers
```
- `-perm -4000` = files with the **SUID bit**: they run with the **file owner's** privileges. A root-owned SUID **shell** = a root shell for anyone. Expected SUID programs include `passwd`, `sudo`, `su`, `mount`.
- `-perm -2` = **world-writable** (anyone can modify). `! -type l` skips symlinks (always shown as 777); `-not -path '/proc/*'` skips kernel pseudo-files.
- `2>/dev/null` discards "Permission denied" noise.
- `findmnt … nosuid|noexec` shows which mounts **ignore SUID bits** or **block executing** files. An SUID file only works on a mount *without* `nosuid`, which is why *where* an SUID file lives matters.
- **Reading permissions:** `-rwsr-xr-x` → owner `rws` (`s` = SUID), group `r-x`, others `r-x`. A **world-writable file that root reads or runs** lets any user change what root does.

📝 **Findings:** _<unexpected SUID files, world-writable files/dirs, loose sensitive files, and why each matters>_

📝 **Fix & verify:** _<`rm`, `chmod u-s`, `chmod o-w`, `chmod 644` …, then the same `find`/`ls` returning only expected results>_

📝 **Troubleshooting:** _<…>_

📸 _<screenshots>_

---

## Part 3: Packages (Lesson 2.4)

```bash
grep -rn gpgcheck /etc/yum.repos.d/
dnf repolist -v | grep -E 'Repo-id|Repo-baseurl'
```
- Repo files in `/etc/yum.repos.d/*.repo` tell `dnf` where to download packages. **`gpgcheck=0`** = install packages **without verifying their signatures**, so a tampered package installs silently.
- `dnf repolist -v` shows every enabled repo and **where it points**.

**How a repo file reads:**
| Line | What it allows or limits |
|---|---|
| `baseurl=` | Where packages come from |
| `enabled=1` | `dnf` uses this repo |
| `gpgcheck=1` | **Reject** packages whose signature doesn't verify |
| `gpgkey=` | The public key signatures are checked against |

📝 **Findings:** _<…>_

📝 **Fix & verify:** _<`gpgcheck=1`, or disable/remove an untrusted repo; `grep` again>_

📸 _<screenshots>_

---

## Part 4: Services & scheduled work (Lesson 2.5)

```bash
systemctl list-unit-files --state=enabled
systemctl list-units --type=service --state=running
systemctl cat <suspect>.service
ls -la /etc/cron.d/ /etc/cron.hourly/ /etc/cron.daily/ /usr/local/bin/ ; cat /etc/crontab
systemctl list-timers --all
```
- `list-unit-files --state=enabled` = everything set to **start at boot**; `list-units … running` = what's running **now**. Look for names designed to blend in.
- `systemctl cat` prints the unit file and any overrides.
- Scheduled work can hide in `/etc/crontab`, `/etc/cron.d/`, the `cron.hourly/daily/…` folders, user crontabs (`crontab -l -u <user>`), the `at` queue (`atq`) and **systemd timers**.
- **Check what each job runs**: if root runs a script that **others can write to**, anyone can make root run anything.

**How a service unit reads:**
| Line | What it means |
|---|---|
| `ExecStart=` | **What actually runs.** Check the path and what it does |
| `Restart=always` | Restarted whenever it stops, even if you `kill` it |
| `User=` | Who it runs as (missing = **root**) |
| `WantedBy=multi-user.target` | Starts at every boot when enabled |

**Full removal of a unit:** `systemctl stop X && systemctl disable X && rm /etc/systemd/system/X.service && systemctl daemon-reload`. `stop` = now; `disable` = not at boot; delete + `daemon-reload` = systemd forgets it.

📝 **Findings:** _<each suspicious service/job: where, what it ran, why it's a risk>_

📝 **Fix & verify:** _<removal or permission fix, then the same listing showing it's gone>_

📝 **Troubleshooting:** _<…>_

📸 _<screenshots>_

---

## Part 5: Cleanup

```bash
sudo bash cleanup-inherited-box.sh      # or roll back to the snapshot
```
- The cleanup script removes everything the seed created, including anything you didn't find. **Compare** its output with your findings list. Anything it removed that you missed goes in the reflection.

📸 _<screenshot: cleanup output>_

---

## Verification summary

| Area | All findings fixed? | Verified by |
|---|---|---|
| Accounts & sudo | _<✅/❌>_ | `awk` on `/etc/passwd`, `sudo -l -U` |
| SUID / world-writable / sensitive files | _<✅/❌>_ | `find`, `ls -l` |
| Repos verify signatures | _<✅/❌>_ | `grep -r gpgcheck` |
| No unexplained services or scheduled jobs | _<✅/❌>_ | `systemctl`, cron/timer audit |

**Found _<N>_ issues** _<before cleanup revealed the full list: N found / N total>_

## Reflection
1. _<Which finding would an attacker most likely have used first, and why?>_
2. _<Did any findings chain together (one making another worse)?>_
3. _<What did you miss, and what command would have caught it?>_

## 🔐 Security habits
- _<snapshot first, visudo for sudo edits, verified each fix with the command that found it, no secrets in screenshots>_
