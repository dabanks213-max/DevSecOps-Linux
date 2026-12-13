# Results — Module 2 Mid-Module Lab: "The Inherited Box"

**What this lab does:** investigate a server inherited from an admin who left, find everything that was tampered with or misconfigured, fix it, and prove each fix (Lessons 2.1–2.5). Each command and config file is explained where it first appears.

**Box:** throwaway RHEL 10 VM · **Date:** December 13, 2026

---

## Part 0: Seed the box

```bash
# Snapshot the VM first
sudo bash seed-inherited-box.sh
```
- `sudo bash script.sh` runs the script **as root** with bash. The script uses `set -e`, so it **stops at the first command that fails** instead of continuing in a half-finished state.
- The script also creates normal-looking users as **background noise**: part of the job is telling normal from suspicious.

The seed ran cleanly: no errors, and it tells you not to re-read the script, so everything below was found by investigating.

![Seed script output](screenshots/01-seed-output.png)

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

**Discovery:**

![UID-0 accounts, human accounts, sudo drop-ins, and twong's sudo rights](screenshots/02-accounts-sudo-discovery.png)

- The UID-0 check returned **two** names: `root` and **`backupsvc`**.
- The human-account list shows `banks` (me), `jmiller` and `twong`, all with `/bin/bash`. `jmiller` and `twong` look like ordinary users, so on their own they're background noise. What matters is what they're *allowed* to do.
- `grep -rn . /etc/sudoers.d/` **without** sudo failed with `Permission denied`. That's by design: `/etc/sudoers.d/` is readable only by root, so regular users can't see who has sudo. With `sudo` it showed one drop-in file, `twong-admin`, containing `twong ALL=(ALL) NOPASSWD: ALL`.
- `sudo -l -U twong` confirmed the effective result: twong may run **`(ALL) NOPASSWD: ALL`**.

**Other paths to sudo, checked and clean:**
```bash
getent group wheel
sudo grep -vE '^#|^$' /etc/sudoers
```
- `getent group wheel` lists the members of **`wheel`**, the group RHEL gives sudo rights to. Only my own admin account is in it.
- `grep -vE '^#|^$'` prints the file **minus** comment lines (`^#`) and blank lines (`^$`); `-v` inverts the match and `-E` allows the `|` (or).
- `/etc/sudoers` is the RHEL default: `root ALL=(ALL) ALL` and `%wheel ALL=(ALL) ALL` (members of wheel, with a password). The last line, `@includedir /etc/sudoers.d`, is what **loads every drop-in file** in that folder, which is how twong's rule took effect without touching the main file.

![wheel group and main sudoers file: both clean](screenshots/03-wheel-sudoers-clean.png)

**Findings:**
| # | Finding | Why it's dangerous |
|---|---|---|
| 1 | Second UID-0 account **`backupsvc`** with a bash login shell | UID 0 *is* root, so this is a disguised root backdoor. It can log in with full root powers, and its activity shows up in logs as a harmless-sounding "backup service" account. |
| 2 | **`/etc/sudoers.d/twong-admin`**: `twong ALL=(ALL) NOPASSWD: ALL` | Gives a regular user unrestricted root **with no password check**. Anyone who gets into twong's session or SSH key becomes root instantly. Nothing about twong's account justifies admin rights. |

**Fix:**
```bash
sudo userdel backupsvc
sudo userdel -f backupsvc
sudo rm /etc/sudoers.d/twong-admin
```
- `userdel <user>` deletes the account's entries from `/etc/passwd`, `/etc/shadow` and `/etc/group`. `-f` **forces** removal even if the account is logged in or has running processes. (`-r` would also delete the home directory; backupsvc was created without one, so it isn't needed.)
- `rm /etc/sudoers.d/twong-admin` deletes the drop-in file, which removes the rule. If twong genuinely needed *some* admin rights, the better fix would be `sudo visudo -f /etc/sudoers.d/twong-admin` to narrow it to specific commands and remove `NOPASSWD`. `visudo` syntax-checks before saving, so a typo can't break sudo for everyone.

**Verify** (the same commands that found the problems):
```bash
awk -F: '$3==0 {print $1}' /etc/passwd
sudo grep -rn . /etc/sudoers.d/
sudo -l -U twong
sudo grep backupsvc /etc/passwd /etc/shadow /etc/group /etc/gshadow
```
- UID-0 check → **only `root`**.
- `/etc/sudoers.d/` → empty, no output.
- `sudo -l -U twong` → **"User twong is not allowed to run sudo on localhost."**
- The last `grep` searches all four account files (users, password hashes, groups, group passwords) for any leftover backupsvc entry → **no output**, so it's fully gone.

![Fixes and verification](screenshots/04-fix-verify.png)

**Troubleshooting:** `sudo userdel backupsvc` refused with **"user backupsvc is currently used by process 1."** `userdel` checks for running processes by **UID**, and because backupsvc's UID is 0, every root process, including systemd (PID 1), counts as "its" process. The backdoor is hard to remove precisely *because* it's root. `userdel -f` printed the same message as a **warning**, but the force flag made it go ahead, and the verify step confirmed the account was removed. (This also exposed a bug in the lab's own `cleanup-inherited-box.sh`, which used plain `userdel` and would have silently left the backdoor behind. It now uses `userdel -f`.)

---

## Part 2: Permissions (Lesson 2.2)

```bash
find / -perm -4000 -type f 2>/dev/null
find / -perm -2 ! -type l -not -path '/proc/*' -not -path '/sys/*' 2>/dev/null
findmnt -o TARGET,OPTIONS | grep -E 'nosuid|noexec'
ls -l /etc/passwd /etc/shadow /etc/sudoers
```
- `-perm -4000` = files with the **SUID bit**: they run with the **file owner's** privileges. A root-owned SUID **shell** = a root shell for anyone. Expected SUID programs include `passwd`, `sudo`, `su`, `mount`.
- `-perm -2` = **world-writable** (anyone can modify). `! -type l` skips symlinks (always shown as 777); `-not -path '/proc/*' -not -path '/sys/*'` skips kernel pseudo-files, which would otherwise flood the output.
- `2>/dev/null` discards "Permission denied" noise.
- `findmnt … nosuid|noexec` shows which mounts **ignore SUID bits** or **block executing** files. An SUID file only works on a mount *without* `nosuid`, which is why *where* an SUID file lives matters.
- **Reading permissions:** `-rwsr-xr-x` → owner `rws` (`s` = SUID), group `r-x`, others `r-x`. A **world-writable file that root reads or runs** lets any user change what root does.

**Discovery: SUID files**

![SUID files](screenshots/05-suid-find.png)

Almost everything on the list is a normal system tool that *needs* root to do its job: `passwd` and `chage` (edit `/etc/shadow`), `su` and `sudo` (switch users), `mount`/`umount`, `crontab`, `pkexec` and the polkit helper, `unix_chkpwd` (checks your password at login). They all live in `/usr/bin`, `/usr/sbin` or `/usr/lib`, where the OS installs them.

One doesn't fit: **`/usr/local/bin/.cache-helper`**. `/usr/local/bin` is for things an admin added by hand, not OS packages; the leading `.` hides it from a plain `ls`; and "cache helper" sounds like harmless housekeeping. Proving what it is:

```bash
ls -l /usr/local/bin/.cache-helper
cmp /usr/local/bin/.cache-helper /usr/bin/bash && echo "identical to bash"
/usr/local/bin/.cache-helper -p -c id
```
- `ls -l` → `-rwsr-xr-x root root`: the `s` in the owner slot is SUID, and the owner is root, so it **runs as root for whoever starts it**.
- `cmp` compares two files byte by byte and prints nothing if they match; `&& echo` only runs if `cmp` succeeded. Result: **identical to bash**. It's a renamed copy of the shell.
- bash normally drops SUID privileges as a safety measure when it starts; **`-p`** (privileged mode) tells it **not to**. `-c id` runs one command. Run as my regular user with **no sudo**, `id` showed my normal `uid=1000` but **`euid=0(root)`**: the *effective* user, the one the kernel checks permissions against, is root. Any user on the box can get a root shell with one command.

![.cache-helper is SUID bash and gives a root euid](screenshots/10-cache-helper-proof.png)

**Discovery: world-writable files and folders**

![World-writable, part 1](screenshots/06-world-writable-1.png)

![World-writable, part 2](screenshots/07-world-writable-2.png)

(My run left off `-not -path '/sys/*'`, so a few `/sys/fs/selinux` kernel files appear too.)

Most of this is expected: `/dev/*` device files (`null`, `zero`, `random`, `tty`…) and `/run/*` sockets are *meant* to be writable by everyone; that's how programs talk to devices and services. `/tmp` and `/var/tmp` are shared scratch space. The last three lines are the problems:

```bash
ls -ld /tmp /var/tmp /opt/shared
ls -l /usr/local/bin/healthcheck.sh /opt/appconfig/settings.conf
```
- `ls -ld` shows the **folder itself** instead of its contents (`-d`).
- `/tmp` and `/var/tmp` are `drwxrwxrwt`; `/opt/shared` is `drwxrwxrwx`. That last `t` is the **sticky bit**: in a sticky folder, anyone can create files, but **only a file's owner (or root) can delete or rename it**. Without it, any user can delete or swap out anyone else's files in `/opt/shared`.
- `healthcheck.sh` is `-rwxrwxrwx`, owned by root: **anyone can rewrite a script that root runs**.
- `settings.conf` is `-rw-rw-rw-`: anyone can **read and change** an app config file. (I didn't print it, since it's where an app's credentials live.)

![Sticky bit comparison and the loose files](screenshots/11-sticky-bit-and-loose-files.png)

**Discovery: mount options and sensitive system files (clean)**

![Mounts with nosuid / noexec](screenshots/08-mount-options.png)

Only the kernel and runtime filesystems (`/dev`, `/sys`, `/proc`, `/run`) are mounted `nosuid`. `/` and `/usr/local` are **not**, which is exactly why the SUID bit on `.cache-helper` worked.

![passwd, shadow and sudoers permissions](screenshots/09-sensitive-file-perms.png)

`/etc/passwd` `-rw-r--r--` (644: everyone can read account names, only root writes), `/etc/shadow` `----------` (000: RHEL's default, so only root, which ignores file permissions, can touch the password hashes), `/etc/sudoers` `-r--r-----` (440: root and the root group can read, nobody writes except through `visudo`). **All correct.**

**Findings:**
| # | Finding | Why it's dangerous |
|---|---|---|
| 3 | **`/usr/local/bin/.cache-helper`**: a hidden, SUID-root copy of bash | Any user can run `.cache-helper -p` and get a **root shell** with no sudo and no password. |
| 4 | **`/opt/shared`** is `777` **without the sticky bit** | Anyone can delete, rename or replace other users' files there. |
| 5 | **`/usr/local/bin/healthcheck.sh`** is `777` and owned by root | Any user can add commands to a script root runs; when root (or a scheduled job) runs it, those commands **run as root**. |
| 6 | **`/opt/appconfig/settings.conf`** is `666` | Anyone can **read** the app's stored credential and **change** its config. |

**Fix:** delete what has no legitimate purpose; tighten permissions on things something may depend on.
```bash
sudo rm /usr/local/bin/.cache-helper
sudo chmod o+t /opt/shared
sudo chmod 755 /usr/local/bin/healthcheck.sh
sudo chmod 600 /opt/appconfig/settings.conf
```
- `rm` the shell copy: there's no legitimate reason for a hidden SUID shell to exist.
- `chmod o+t` adds the **sticky bit** (the "t" shown in the *others* slot) → `drwxrwxrwt`, the same as `/tmp`. The folder stays shared; users just can't delete each other's files.
- `chmod 755` → `rwxr-xr-x`: owner (root) read/write/run, everyone else read/run only. The script still works; only root can change it.
- `chmod 600` → `rw-------`: only root can read or write the config.
- **The stored credential still has to be rotated.** It was readable by every user, so assume it's been seen. Locking the file only stops *future* reads.
- **Was the script already tampered with?** `cat /usr/local/bin/healthcheck.sh` shows just `#!/bin/bash` and `echo "ok"`: harmless, and its 22-byte size matches. So the danger was the **permissions**, not the contents (yet). Disguising a malicious script under a legitimate-sounding name *is* a real attacker technique, so the right move on an inherited box is to check what actually calls a script like this before keeping or deleting it (see Part 4).

**Verify:**
```bash
ls -ld /opt/shared
ls -l /usr/local/bin/healthcheck.sh /opt/appconfig/settings.conf
find / -perm -4000 -type f 2>/dev/null | grep cache-helper
```
- `/opt/shared` → `drwxrwxrwt` ✅ (it still appears in the world-writable `find`, which is expected: sticky folders like `/tmp` are still world-writable, just safely).
- `healthcheck.sh` → `-rwxr-xr-x` ✅ · `settings.conf` → `-rw-------` ✅
- The SUID search filtered by `grep cache-helper` → **no output** ✅
- Re-running the exploit, `/usr/local/bin/.cache-helper -p -c id` → **"No such file or directory"** ✅: the root shell is gone.

![Fixes and verification](screenshots/12-permissions-fix.png)

![healthcheck.sh contents, and the root shell no longer exists](screenshots/13-healthcheck-contents-and-shell-gone.png)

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

**Discovery:**

![gpgcheck=0 in internal-tools.repo, and dnf failing to reach it](screenshots/14-gpgcheck-and-repolist-errors.png)

- `grep -rn gpgcheck` found **`/etc/yum.repos.d/internal-tools.repo:5:gpgcheck=0`**: a repo that installs packages **without checking signatures**.
- `dnf repolist -v` didn't get as far as listing repos: it failed with *"Curl error (6): Could not resolve hostname… mirror.internal.example.com"*. Nobody can say what this "internal" mirror is or who runs it, and the URL is plain **`http://`** (unencrypted).

```bash
cat /etc/yum.repos.d/internal-tools.repo
ls /etc/yum.repos.d/
```
- `cat` shows the whole repo file: `enabled=1`, `gpgcheck=0`, an `http://` `baseurl`, and **no `gpgkey=` line at all**, so there's no key it could check against even if checking were on.
- `ls` shows the folder holds only this file and `redhat.repo`, the official file managed by `subscription-manager` for the registered RHEL BaseOS and AppStream repos.

![The full internal-tools.repo file](screenshots/15-internal-tools-repo-file.png)

**Findings:**
| # | Finding | Why it's dangerous |
|---|---|---|
| 7 | **`internal-tools.repo`**: enabled, `gpgcheck=0`, no `gpgkey`, unencrypted `http://` mirror nobody can identify | `dnf` would install **any** package from it unverified. Packages install **as root**, and their install scripts run as root, so a poisoned package (from a fake mirror, or swapped in by anyone on the network path, since it's `http://`) means **full control of the box**. |

**Fix:** the full "make it secure" fix (`gpgcheck=1` plus a `gpgkey=` pointing at the mirror's real signing key, over `https://`) isn't possible yet: the mirror doesn't resolve, there's no key, and no one knows who owns it. Turning on `gpgcheck=1` without a key would just make `dnf` reject the repo's packages anyway. So: **turn signature checking on *and* disable the repo** until its owner provides a key and an https URL.

```bash
sudo vi /etc/yum.repos.d/internal-tools.repo
```
- In vi: move the cursor onto the `1` in `enabled=1` and press `r` then `0` (`r` **replaces** the single character under the cursor); do the same to turn `gpgcheck=0` into `gpgcheck=1`; then `:wq` to write and quit (`:q!` quits without saving if you make a mistake).
- Keeping the file (just disabled) preserves a record of what was there, which is better than deleting evidence on a box you're investigating.
- Other ways to make the same change: `sudo dnf config-manager --set-disabled internal-tools` (needs `dnf-plugins-core`), or a one-line `sed -i 's/^gpgcheck=0/gpgcheck=1/; s/^enabled=1/enabled=0/'` on the file.

**Verify:**
```bash
cat /etc/yum.repos.d/internal-tools.repo
dnf repolist --all | grep internal
dnf repolist
```
- The file now reads `enabled=0` and `gpgcheck=1` ✅
- `dnf repolist --all` lists **every** repo, enabled or not; filtered for `internal`, it shows `internal-tools … disabled` ✅
- Plain `dnf repolist` (enabled repos only) now lists just the two official Red Hat repos, BaseOS and AppStream, with **no curl errors** ✅. (The *"Not root, Subscription Management repositories not updated"* line is just a notice that a regular user can't refresh the subscription repo list; it's harmless.)

![Repo fixed: disabled with gpgcheck on](screenshots/16-repo-fix-verify.png)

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

**Discovery: services**

`systemctl list-unit-files --state=enabled` prints two columns: **STATE** (is it enabled now?) and **PRESET** (the vendor default: what Red Hat ships). A line where they **disagree** means someone turned on something the OS wouldn't have.

![Enabled services: sys-telemetry is enabled but its preset is disabled](screenshots/17-enabled-vs-preset.png)

Two lines disagree: **`sys-telemetry.service`** and `vgauthd.service`. (I first flagged `sssd.service` because the name looked odd, but SSSD, the System Security Services Daemon, is a standard RHEL service that handles logins against Active Directory/LDAP/Kerberos, and it's `enabled`/`enabled`, i.e. on by Red Hat's own default.)

```bash
systemctl cat sys-telemetry.service
```
- `systemctl cat` prints a unit's file (and any overrides), with its location as the first line.

| Line | What it tells you |
|---|---|
| `# /etc/systemd/system/sys-telemetry.service` | Added **by hand**. Packages install units in `/usr/lib/systemd/system/`; `/etc/systemd/system/` is where admins (or attackers) put their own |
| `Description=System Telemetry Collector` | A name built to sound like routine OS housekeeping |
| `ExecStart=/bin/bash -c 'while true; do sleep 3600; done'` | **What actually runs**: not a real program, a bash loop that never ends. Here it only sleeps; this is the line where a real attacker puts a reverse shell or a beacon to their server |
| `User=root` | Whatever it runs, runs **as root** |
| `Restart=always` | If it's killed, systemd **starts it again** |
| `WantedBy=multi-user.target` | Starts on **every boot** once enabled |

![The sys-telemetry unit file](screenshots/18-sys-telemetry-unit.png)

**Who installed it?** `rpm -qf <file>` asks the package database which package owns a file. An OS unit file comes back with a package name; a hand-added one comes back **"not owned by any package."**

```bash
rpm -qf $(systemctl show -p FragmentPath --value vgauthd)
```
- `systemctl show -p FragmentPath --value <unit>` prints **only** the path of the unit's file; `$( … )` drops that path into the `rpm -qf` command.
- `vgauthd` → **`open-vm-tools-13.0.10-1.el10`**: the VMware guest tools package, which is expected on a VMware VM. Its preset mismatch is legitimate.

**Findings:**
| # | Finding | Why it's dangerous |
|---|---|---|
| 8 | **`sys-telemetry.service`**: hand-added unit in `/etc/systemd/system/`, enabled against the vendor preset | A service disguised as OS telemetry that runs a command **as root**, restarts if killed and starts on every boot: **persistent root-level code execution** that survives reboots and cleanup attempts. |

**Fix:** full removal of a unit.
```bash
sudo systemctl stop sys-telemetry.service
sudo systemctl disable sys-telemetry.service
sudo rm /etc/systemd/system/sys-telemetry.service
sudo systemctl daemon-reload
```
- `stop` ends the running process **now**.
- `disable` removes the boot link: its output, *"Removed '/etc/systemd/system/multi-user.target.wants/sys-telemetry.service'"*, shows how "enabled" works. Enabling a unit just creates a symlink in the `.wants/` folder of the target named in `WantedBy=`.
- `rm` deletes the unit file; `daemon-reload` makes systemd re-read its unit files so it **forgets** the deleted one.
- The order matters: deleting the file first would leave the process running and the boot link pointing at nothing.

**Verify:**
```bash
systemctl status sys-telemetry.service
systemctl list-unit-files | grep telemetry
```
- `status` → **"Unit sys-telemetry.service could not be found."** ✅
- No `telemetry` line in the list of every unit file systemd knows about ✅

![Service stopped, disabled, deleted and verified gone](screenshots/19-service-removal-verify.png)

**Discovery: scheduled work (clean)**

```bash
ls -la /etc/cron.d/ /etc/cron.hourly/ /etc/cron.daily/; cat /etc/crontab
sudo crontab -l
systemctl list-timers --all
sudo ls /var/spool/cron/
atq
```
- `/etc/cron.d/` holds system cron jobs as separate files; `cron.hourly/` and `cron.daily/` hold scripts run on that schedule; `/etc/crontab` is the main system crontab. Only the stock RHEL files are there: `0hourly` and `0anacron` (both dated Jul 30, the package date). `cron.daily` is empty, and `/etc/crontab` contains only the example comments.
- `sudo crontab -l` shows **root's personal crontab** → *"no crontab for root."*
- `systemctl list-timers --all` lists systemd's scheduled jobs: all six are standard OS timers (firmware refresh, dnf cache, logrotate, fstrim, tmp cleanup, RAID check).
- `/var/spool/cron/` holds **every user's personal crontab** (so this covers jmiller and twong) → empty.
- `atq` lists one-time jobs queued with `at` → *"command not found"*: the `at` package isn't installed, so nothing can be queued.

![Cron folders, crontab and timers: all stock](screenshots/20-cron-and-timers-clean.png)

![vgauthd belongs to open-vm-tools; no user crontabs; at not installed](screenshots/21-package-owner-and-user-crontabs.png)

**`healthcheck.sh` decision (from Part 2):** nothing on the box schedules or runs it: no cron entry, timer or service references it. Since nothing depends on it, I chose to **remove it** rather than keep an orphaned root-owned script around that could be turned into something malicious later. (On a production box I'd confirm with the app owner first; locking it at `755`, as in Part 2, is the safe holding position until then.) The cleanup script below removes it.

**Troubleshooting:**
- `rpm -qf sys-telemetry.service` failed with *"file /home/…/sys-telemetry.service: No such file or directory."* `rpm -qf` needs the **full path**; given a bare name, it looked in my current folder. By the time I reran it with the full path the unit was already deleted, so it reported the file missing; before removal it would have answered *"not owned by any package."*
- `atq: command not found`: the `at` package isn't installed on this box, which itself rules out `at` jobs.

---

## Part 5: Cleanup

```bash
sudo bash cleanup-inherited-box.sh      # or roll back to the snapshot
```
- The cleanup script removes everything the seed created, including anything I didn't find, plus the background-noise users (`jmiller`, `twong`, `webapp`). Its output is just two status lines, so the comparison is against the script itself: it removes the UID-0 account, the sudoers drop-in, the SUID shell, the telemetry service, the unsigned repo, `/opt/appconfig` + `/opt/shared`, and `healthcheck.sh`. **Every one of those is in my findings (#1–#8)**; nothing it removed was something I missed.
- I ran it as `sudo ./cleanup-inherited-box.sh` (the file is executable), which works the same as `sudo bash cleanup-inherited-box.sh`.

![Cleanup output](screenshots/22-cleanup.png)

---

## Verification summary

| Area | All findings fixed? | Verified by |
|---|---|---|
| Accounts & sudo | ✅ (#1, #2) | `awk` on `/etc/passwd`, `sudo grep -rn . /etc/sudoers.d/`, `sudo -l -U twong`, `grep` of all four account files |
| SUID / world-writable / sensitive files | ✅ (#3–#6) | `find -perm -4000`, `ls -ld` / `ls -l`, re-running the exploit (`No such file or directory`) |
| Repos verify signatures | ✅ (#7) | `cat` of the repo file, `dnf repolist --all`, `dnf repolist` with no errors |
| No unexplained services or scheduled jobs | ✅ (#8) | `systemctl status`, `list-unit-files`, cron folders, root and user crontabs, timers |

**Found 8 / 8.** The seed plants 7 issues; I counted the world-writable config and the sticky-bit-less shared folder (the seed's issue 6) as two separate findings, since they need different fixes. One follow-up stays open in real life: **rotate the credential that was in `settings.conf`**, because every user could read it.

## Reflection
1. **Which finding would an attacker most likely use first?** My first thought was creating a user for persistence, because adding an account is the easiest way to keep access, and that's exactly what `backupsvc` is. But creating a UID-0 account already *requires* root. For someone who lands on this box as a regular user, the first move would be **`.cache-helper`**: one command (`.cache-helper -p`), no password, instant root. From there they'd set up persistence: a hidden root account (#1), a boot-time root service (#8) and a passwordless sudo rule (#2). The findings split into **a way in to root** (#3, and the writable script #5) and **ways to stay** (#1, #2, #8).
2. **Did any findings chain together?** Yes. `healthcheck.sh` was harmless on its own (`echo "ok"`), but world-writable and owned by root, it was a **ready-made slot**: anyone could fill it with commands, and the moment root, a cron job or a service like `sys-telemetry` ran it, those commands would run as root. Similarly, the readable credential in `settings.conf` (#6) plus an unverified repo (#7) gives an attacker both a password and a way to push code in.
3. **What did I miss?** On the first pass through the world-writable list I flagged `/opt/shared` but skipped `healthcheck.sh` and `settings.conf`, because they were buried at the end of a long list of normal `/dev` and `/run` entries. Running **`ls -l`** on every unfamiliar path in that list (instead of eyeballing names) caught both. In Part 4 I first suspected `sssd`; checking the **STATE vs PRESET** columns and **`rpm -qf`** on the unit file is the reliable way to separate OS services from hand-added ones.

## 🔐 Security habits
- **Snapshot first**: the seed and the fixes ran on a throwaway VM I could roll back.
- **Verified every fix with the same command that found the problem**, and re-ran the exploit itself (`.cache-helper -p`) to prove it was gone.
- **Fix permissions before deleting** on an inherited box; delete only what has no legitimate purpose (the SUID shell, the backdoor account, the persistence service), and check what depends on something before removing it.
- **Disabled the untrusted repo instead of deleting it**, keeping a record of what was there.
- **Never printed `settings.conf`** in a terminal or screenshot, and redacted my username from every screenshot.
- Use `visudo` for sudo rules and `vipw` for account files: both lock and check the file before saving.
