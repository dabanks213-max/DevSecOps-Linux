# Results — Module 2 End-of-Module Lab: "Secure the Baseline"

**What this lab does:** take an inherited, deliberately misconfigured RHEL 10 box (`baseline-01`) and bring it to a **known-good, documented, defensible baseline**: find what's wrong, fix it, and prove each fix. Each command and each config file is explained where it first appears.

**Box:** `baseline-01` (RHEL 10, throwaway VM) · **Run 1 date:** December 13, 2026 · **Run 2 date:** _<fill in>_

> **How to use this file (run 1):** for each task, run the commands, then fill in the 📝 slots: what you **found**, the **fix** you applied, how you **verified** it, any **troubleshooting**, and your **screenshots**. Delete the `_<…>_` placeholders as you go. Keep real secrets (passwords, keys) out of this file and out of screenshots.
>
> **Run 2** (no screenshots): repeat the lab from a fresh snapshot and add only your **questions and new findings** to the "Run 2 notes" section at the bottom.

---

## Part 0: Seed the box

```bash
# On the VM: take a snapshot first (VirtualBox: Machine → Take Snapshot)
sudo -i
bash /path/to/setup-baseline.sh
```
- **Snapshot first** so you can roll back to a clean box (and start run 2 from the same point).
- `sudo -i` opens a **root login shell**: root's environment and home directory, not just one command as root. The script refuses to run without root.
- `bash setup-baseline.sh` seeds the misconfigurations. **Don't read the script first**; investigate like you inherited the box.

- I copied the script into my home folder on the VM, so the path was `~banks/setup-baseline.sh` (`~user/` = that user's home folder, which works even from root's shell). `exit` leaves the root shell afterwards.

![Seed output](screenshots/01-seed-output.png)

---

## Part 1: User & sudo audit (Lesson 2.3)

**Find accounts with root's powers:**
```bash
awk -F: '$3==0 {print $1}' /etc/passwd
```
- `/etc/passwd` has one line per account, fields separated by `:` → `name:x:UID:GID:comment:home:shell`.
- `awk -F:` splits each line on `:`; `$3==0` matches lines whose **3rd field (the UID) is 0**; `{print $1}` prints the **username**.
- **UID 0 *is* root.** The kernel checks the number, not the name, so any other account with UID 0 has full root powers. Only `root` should appear.

**Find risky sudo rules:**
```bash
grep -rn NOPASSWD /etc/sudoers /etc/sudoers.d/
grep -rnE 'vi|vim|less|more|find|awk|python|bash' /etc/sudoers.d/
sudo -l -U <user>            # what a given user may run with sudo
```
- `grep -rn` searches **recursively**, printing the file name and **line number** of each match. `-E` enables "this|or|that" patterns.
- `/etc/sudoers.d/` holds drop-in rule files that are read **in addition to** `/etc/sudoers`. Attackers and sloppy admins like to hide rules there.
- `sudo -l -U user` lists exactly what a user can run, after all files are combined.

**How a sudoers rule reads:**
```
alice   ALL=(ALL)   NOPASSWD: ALL
#user   host=(run-as)  tags:  commands
```
| Part | What it allows or limits |
|---|---|
| `alice` | **Who** the rule applies to (`%group` for a group) |
| `ALL=` | On **which hosts** (almost always `ALL`) |
| `(ALL)` | **As which user** they may run commands (`ALL` = any user, including root) |
| `NOPASSWD:` | **No password prompt**. A stolen session or a script can escalate silently |
| `ALL` (last) | **Which commands**. `ALL` = everything |

- **Shell-capable tools are full root in disguise.** A rule like `(ALL) /usr/bin/vi` or `/usr/bin/find` looks limited, but `vi` can run `:!bash`, `less` can run `!bash`, and `find` can run `-exec /bin/bash`. Granting them = granting root.

**Password aging:**
```bash
chage -l <user>              # show current aging settings
chage -M 90 -W 7 <user>      # max 90 days between changes, warn 7 days before
chage -d 0 <user>            # force a password change at next login
```

**Discovery:**

![UID-0 accounts, NOPASSWD rules and shell-capable sudo rules](screenshots/02-uid0-and-sudo-rules.png)

- UID-0 check → `root` and **`backupsvc`**.
- `NOPASSWD` search → two hits. `/etc/sudoers:110` begins with **`#`**, so it's a **comment** (the example `%wheel … NOPASSWD` line RHEL ships) and has no effect. The real hit is **`/etc/sudoers.d/90-ops`: `operator ALL=(ALL) NOPASSWD: ALL`**.
- Shell-capable tools search → **`/etc/sudoers.d/91-deploy`: `deploy ALL=(ALL) /usr/bin/less, /usr/bin/vi`**.
- `sudo -l -U operator` confirms the effective rights: `(ALL) NOPASSWD: ALL`.

**Digging deeper:**
```bash
sudo -l -U deploy
getent passwd backupsvc operator deploy
sudo passwd -S backupsvc
```
- `getent passwd` prints the full account lines. `backupsvc` → UID 0, GID 0, home **`/root`**, shell `/bin/bash`. `operator` → **UID 11, GID 0, shell `/usr/sbin/nologin`**: this is RHEL's **built-in `operator` system account** (the seed's `useradd operator` failed silently because it already existed, so the sudo rule landed on a system account). `deploy` → UID 1001, a normal user with bash.
- `passwd -S` prints an account's **password status without showing the hash**: `P` = a usable password is set (`L` = locked, `NP` = no password), followed by the last change date and the aging values. `backupsvc` → **`P`**: it has a real password. (I used this instead of reading `/etc/shadow`, so no hash appears on screen.)

![deploy's sudo rights, the three account lines, and backupsvc's password status](screenshots/03-deploy-rights-accounts-pwstatus.png)

**Findings:**
| # | Finding | Why it's dangerous |
|---|---|---|
| 1 | **`backupsvc`**: UID 0, home `/root`, bash shell, **password set** | A login-ready second root account. Anyone who knows or guesses its password can log in as root (`su`, or SSH: sshd's `PermitRootLogin` applies to *any* UID-0 account), and its activity is logged under a harmless-sounding name. |
| 2 | **`/etc/sudoers.d/90-ops`**: `operator ALL=(ALL) NOPASSWD: ALL` | Passwordless, unrestricted root for a **system** account that is also in group 0. Its `nologin` shell blocks normal logins, so an attacker first needs to run something *as* operator, but no system account should hold this, and it hides among accounts nobody reviews. |
| 3 | **`/etc/sudoers.d/91-deploy`**: `deploy ALL=(ALL) /usr/bin/less, /usr/bin/vi` | Looks limited, but it's **full root**: both tools run as root and can spawn a shell (`!bash` in `less`, `:!bash` or `:shell` in `vi`), and root-`vi` can edit `/etc/shadow` or `/etc/sudoers` directly. (No `NOPASSWD`, so deploy needs their own password first.) |

**Fix:**
```bash
sudo userdel -f backupsvc
sudo rm /etc/sudoers.d/90-ops /etc/sudoers.d/91-deploy
sudo chage -l deploy
sudo chage -M 90 -W 7 deploy
sudo chage -l deploy
```
- `userdel -f` removes the account even though its UID (0) is "in use": it prints the *"currently used by process 1"* warning, then removes it anyway.
- `rm` of the two drop-in files removes both rules. If deploy genuinely needs to edit one root-owned file, the safe rule is **`deploy ALL=(ALL) sudoedit /path/to/file`** (written with `visudo -f`): `sudoedit` copies the file, opens the editor **as deploy**, and writes the result back as root, so the editor never runs as root and no root shell is possible.
- `chage` sets password aging in `/etc/shadow`. `-l` lists the settings; **`-M 90`** = the password must be changed at least every 90 days; **`-W 7`** = warn 7 days before it expires. Before: *Password expires: never*, max **99999** days (effectively forever). After: *Password expires: Mar 13, 2027*, max **90**.
- `chage -d 0` (force a password change at next login) wasn't needed: deploy is a new account with no compromised password to rotate.

![Fixes, and password aging before the change](screenshots/04-fixes-and-chage.png)

**Verify:**
```bash
awk -F: '$3==0 {print $1}' /etc/passwd
sudo grep -rn . /etc/sudoers.d/
sudo -l -U operator; sudo -l -U deploy
```
- UID-0 check → **only `root`** ✅ (and `cat /etc/passwd | grep backupsvc` returned nothing).
- `/etc/sudoers.d/` → empty ✅
- operator and deploy → **"not allowed to run sudo on localhost"** ✅
- `chage -l deploy` → max 90 days, expires Mar 13, 2027 ✅

![Password aging applied, and everything verified](screenshots/05-aging-and-verify.png)

**Troubleshooting:**
- `ls /etc/sudoers.d/` as my regular user → `Permission denied`: the folder is root-only so regular users can't see who has sudo. `sudo ls` works.
- `chage -M 90 -W -7 deploy` → *"invalid numeric argument '-7'"*: the warning value is a plain number of days, so `-W 7`, not `-W -7` (the extra `-` made chage read `-7` as a negative number). Rerunning as `-W 7` worked.

---

## Part 2: Permission sweep (Lesson 2.2)

```bash
find / -perm -4000 -type f 2>/dev/null       # SUID files
find / -perm -2 ! -type l -not -path '/proc/*' -not -path '/sys/*' 2>/dev/null   # world-writable (not symlinks)
ls -l /etc/shadow /etc/passwd
```
- `find /` searches the whole filesystem. `2>/dev/null` throws away the "Permission denied" noise (stderr).
- `-perm -4000` = files with the **SUID bit** set. SUID programs run with the **file owner's** privileges, so an SUID copy of a shell owned by root is an instant root shell. Expected ones include `passwd`, `sudo`, `su`, `mount`; anything else, especially in `/tmp`, `/home` or `/opt`, is suspect.
- `-perm -2` = **world-writable** (the "other: write" bit). `! -type l` skips symlinks, which always show as 777; `-not -path '/proc/*' -not -path '/sys/*'` skips kernel pseudo-files that would flood the output. A world-writable **script that root runs** lets any user change what root executes.
- `-type f` = regular files only.

**Reading a permission string:** `-rwsr-xr-x root root /usr/bin/passwd` → owner `rws` (the `s` = SUID), group `r-x`, other `r-x`. `-rwxrwxrwx` = everyone can read, write and execute.

**Discovery: SUID files**

![SUID files](screenshots/06-suid-find.png)

Every entry is a standard tool in `/usr/bin`, `/usr/sbin` or `/usr/lib` (`passwd`, `su`, `sudo`, `mount`, `crontab`, `pkexec`…), except the first: **`/tmp/.sysupdate`**: hidden (leading `.`), named like a system updater, and sitting in **`/tmp`**, a folder **every user can write to**.

**Discovery: world-writable**

![World-writable, part 1](screenshots/07-world-writable-1.png)

![World-writable, part 2, and the passwd/shadow permissions](screenshots/08-world-writable-2-and-perms.png)

Expected: `/dev/*` device files, `/run/*` sockets, and `/tmp`, `/var/tmp` (sticky shared scratch space). The one outlier is **`/opt/deploy.sh`**. `/etc/passwd` is `644` and `/etc/shadow` is `000` (RHEL's default): **correct**.

**Proving what they are:**
```bash
ls -l /tmp/.sysupdate
cmp /tmp/.sysupdate /usr/bin/bash && echo "identical to bash"
/tmp/.sysupdate -p -c id
findmnt /tmp
ls -l /opt/deploy.sh
cat /opt/deploy.sh
```
- `ls -l` → `-rwsr-xr-x root root`: SUID (`s`), owned by root.
- `cmp` (byte-by-byte compare, silent when identical) → **identical to bash**: a renamed copy of the shell.
- `-p` stops bash from dropping its SUID privileges; `-c id` runs one command. As my regular user, no sudo: **`euid=0(root)`**: a root shell for anyone.
- **`findmnt /tmp` printed nothing**: `/tmp` is **not a separate mount**, just a folder on `/`, and `/` isn't mounted `nosuid`, so the SUID bit is honored there. That's the root cause that let this work.
- `/opt/deploy.sh` → `-rwxrwxrwx root root`, contents `#!/bin/bash` / `echo deploy`: harmless **today**, but **anyone can rewrite a root-owned script**.

![.sysupdate is SUID bash giving euid=0; /tmp isn't a separate mount; deploy.sh is world-writable](screenshots/09-sysupdate-proof-and-deploy-sh.png)

**Findings:**
| # | Finding | Why it's dangerous |
|---|---|---|
| 4 | **`/tmp/.sysupdate`**: a hidden, SUID-root copy of bash in a world-writable folder | Any user gets a **root shell** with `/tmp/.sysupdate -p`: no sudo, no password. |
| 5 | **`/opt/deploy.sh`**: `777`, owned by root | Any user can put commands in it; if root or a scheduled job runs it, those commands **run as root** (see Part 4). |

**Fix:**
```bash
sudo rm /tmp/.sysupdate
sudo chmod 755 /opt/deploy.sh
```
- `rm` the shell copy: a hidden SUID shell has no legitimate purpose.
- `chmod 755` (`rwxr-xr-x`) closes the hole **without breaking anything**: everyone can still run it, only root can change it. I didn't delete it yet; first I need to know whether something calls it (Part 4).
- **Recommended hardening:** mount `/tmp` as its own filesystem with **`nosuid,nodev,noexec`** (a CIS benchmark item; on RHEL, `systemctl enable --now tmp.mount` gives `/tmp` a tmpfs with `nosuid,nodev`). Then an SUID file dropped in `/tmp` can't grant root even if one appears.

**Verify:**
```bash
find / -perm -4000 -type f 2>/dev/null | grep sysupdate
/tmp/.sysupdate -p -c id
ls -l /opt/deploy.sh
```
- SUID search filtered for `sysupdate` → **nothing** ✅
- Re-running the exploit → **"No such file or directory"** ✅
- `deploy.sh` → `-rwxr-xr-x` ✅

![Fix and verification](screenshots/10-permission-fix-verify.png)

**Troubleshooting:** my world-writable `find` used `-not -path 'sys/*'` (no leading `/`), so the `/sys/fs/selinux` kernel files still appeared. `-path` matches against the **full path**, which always starts with `/`, so the pattern has to be `'/sys/*'`.

---

## Part 3: Package & supply-chain integrity (Lesson 2.4)

```bash
grep -rn gpgcheck /etc/yum.repos.d/
sudo rpm -Va 2>/dev/null | grep -v '^.......T'
```
- Repo definitions live in `/etc/yum.repos.d/*.repo`. **`gpgcheck=0`** means packages from that repo are installed **without verifying their signature**, so a tampered or spoofed package installs silently.
- `rpm -Va` **verifies every installed package** against the RPM database. Each changed file gets a flag string: `5` = file contents changed (checksum), `S` = size, `M` = mode/permissions, `T` = modification time, `U`/`G` = owner/group. A `c` means it's a config file (often changed on purpose). A `.` means that test **passed**. I ran it with `sudo` (so it can read every file) and `grep -v '^.......T'` to hide lines where **only** the timestamp differs (`T` in the 8th position), which is just noise.

**How a repo file reads:**
```ini
[myrepo]
name=My Repo
baseurl=https://repo.example.com/el10/
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-example
```
| Line | What it allows or limits |
|---|---|
| `baseurl` | Where packages are downloaded from |
| `enabled=1` | The repo is used by `dnf` |
| `gpgcheck=1` | **Reject** any package whose signature doesn't verify |
| `gpgkey` | Which public key signatures are checked against |

**Discovery:**

![gpgcheck=0 in internal-tools.repo; rpm -Va flags only /var/lib/fwupd](screenshots/11-gpgcheck-and-rpm-va.png)

- **`/etc/yum.repos.d/internal-tools.repo:5:gpgcheck=0`**: a repo that installs packages without checking their signatures. Its `baseurl` is **`http://repo.internal.example/tools/`**: unencrypted, with no `gpgkey=` line, pointing at a host nobody can identify.
- `rpm -Va` printed **one line**: `.M.......  /var/lib/fwupd`. Reading it position by position: only the 2nd test (**`M`, mode/permissions**) failed. Contents, size, owner and group all match, and there's no `c` (it isn't a config file). It's a **directory**, not a program.

**Investigating `/var/lib/fwupd`:**
```bash
rpm -qf /var/lib/fwupd
rpm -qlv fwupd | grep ' /var/lib/fwupd$'
ls -ld /var/lib/fwupd
```
- `rpm -qf` → owned by **`fwupd-2.1.6-1.el10`**, the firmware updater (its `fwupd-refresh.timer` runs on a schedule).
- `rpm -qlv <package>` lists the package's files **`ls -l` style**, so the expected permissions can be compared directly. `grep ' /var/lib/fwupd$'` keeps just that directory (`$` = end of line, so its subfolders don't match).
- **Expected:** `drwx------` (700, root only). **On disk:** `drwxr-xr-x` (755): **looser**, everyone can list and read it. **Not writable** by anyone but root.
- Verdict: **explained, not a finding.** The directory holds firmware-update metadata (nothing secret), nobody but root can write to it, and its timestamp matches the firmware refresh job running, not the seed script. Services managed by systemd commonly have their state directory re-created with a default `755` mode when they run, which overrides the package's `700`. (If I wanted it back to spec: `sudo rpm --setperms fwupd`, though the service would likely change it again.)

![fwupd's state directory: package expects 700, disk shows 755](screenshots/13-fwupd-expected-vs-actual.png)

**What `rpm -Va` *can't* see:** this box had a backdoor shell, rogue sudo rules, a rogue repo file and (next part) a rogue service, yet `rpm -Va` was nearly clean. It only checks **files that belong to an installed package**. Files an attacker **adds** (`/tmp/.sysupdate`, sudoers drop-ins, a new `.repo` or unit file) aren't in the RPM database, so they're invisible to it. It catches **tampered OS files** (a modified `/usr/bin/sudo` would show `5`), not new ones, which is why it's one check among several.

**Findings:**
| # | Finding | Why it's dangerous |
|---|---|---|
| 6 | **`internal-tools.repo`**: enabled, `gpgcheck=0`, no `gpgkey`, unencrypted `http://` mirror of unknown origin | `dnf` installs packages **as root** and runs their install scripts as root; an unverified repo (or anyone on the network path, since it's `http://`) can deliver a poisoned package and take over the box. |

**Fix:** the full fix (`gpgcheck=1` + the mirror's real `gpgkey` over `https://`) isn't possible without the key or a reachable mirror, and `gpgcheck=1` with no key would just make `dnf` refuse the repo's packages anyway. So: **turn signature checking on *and* disable the repo** until its owner supplies a key.
```bash
sudo vi /etc/yum.repos.d/internal-tools.repo
sudo cat /etc/yum.repos.d/internal-tools.repo
```
- In vi: cursor on the value, `r` + the new character to replace it (`enabled=1` → `0`, `gpgcheck=0` → `1`), then `:wq`.
- The file is kept (disabled) as a record of what was there.

**Verify:** the file now reads **`enabled=0`** and **`gpgcheck=1`** ✅

![internal-tools.repo disabled with gpgcheck on](screenshots/12-repo-fix.png)

---

## Part 4: Persistence hunt (Lesson 2.5, G1)

```bash
systemctl list-unit-files --state=enabled
systemctl cat <suspect>.service
ls -la /etc/cron.d/ /etc/cron.hourly/ /etc/cron.daily/; cat /etc/crontab
sudo ls /var/spool/cron/; sudo crontab -l
systemctl list-timers --all
```
- `list-unit-files --state=enabled` lists everything set to **start automatically**. Look for names that try to blend in.
- `systemctl cat` shows a unit's file **and any drop-in overrides**.
- `/var/spool/cron/` holds **every user's personal crontab** (one file per user); `sudo crontab -l` prints root's. Both need `sudo`: regular users can't read other people's crontabs.
- The `at` queue (`atq`) is the other one-off scheduler; the `at` package isn't installed on this box (checked in the mid-module lab), so there's nothing to queue.
- Scheduled work can hide in **five places**: user crontabs, `/etc/crontab`, `/etc/cron.d/`, the `cron.hourly/daily/…` folders, the **`at` queue** (`atq`), and **systemd timers**.

**How a service unit reads:**
```ini
[Unit]
Description=…
[Service]
ExecStart=/usr/local/bin/something
Restart=always
User=root
[Install]
WantedBy=multi-user.target
```
| Line | What it means |
|---|---|
| `ExecStart` | **What actually runs.** Check that this path exists and what it does |
| `Restart=always` | systemd **restarts it whenever it stops**, including if you `kill` it |
| `User=root` | It runs **as root** |
| `WantedBy=multi-user.target` | It **starts at every boot** (when enabled) |

**How a cron line reads:** `*/5 * * * * root /path/script` → minute, hour, day-of-month, month, day-of-week, (user, in `/etc/crontab` and `/etc/cron.d/` only), command. `*/5` = every 5 minutes.

**Full removal (a unit):**
```bash
systemctl stop X.service && systemctl disable X.service
rm /etc/systemd/system/X.service && systemctl daemon-reload
```
- `stop` ends it now; `disable` removes the boot-time link; deleting the file + **`daemon-reload`** makes systemd forget it. Skipping any step leaves it able to come back.

**Discovery: services.** The listing has two columns: **STATE** (enabled now?) and **PRESET** (Red Hat's shipped default). Two lines disagree: **`sys-health.service`** and `vgauthd.service`. `vgauthd` belongs to `open-vm-tools`, the VMware guest tools (confirmed with `rpm -qf` in the mid-module lab), so it's legitimate on a VMware VM.

![Enabled units: sys-health is enabled against a disabled preset](screenshots/14-enabled-units.png)

**Discovery: scheduled work.**

![Cron folders and /etc/crontab](screenshots/15-cron-folders.png)

- **`/etc/cron.d/` has a new file: `0cleanup`**, dated **Dec 13 16:05** (when the seed ran). The stock `0hourly` beside it is dated **Jul 30**, the package build date. The `0` prefix copies the stock naming so it blends in.
- `cron.daily` is empty; `cron.hourly` has only the stock `0anacron`; `/etc/crontab` is just the example comments.

![Root's crontab, user crontabs and timers: clean](screenshots/16-root-crontab-and-timers.png)

- `/var/spool/cron/` is **empty** (no user crontabs) and root has none. All six timers are standard OS jobs.

**What the two suspects run:**
```bash
systemctl cat sys-health.service
cat /etc/cron.d/0cleanup
```

![The sys-health unit, and the 0cleanup cron line](screenshots/17-sys-health-unit-and-0cleanup.png)

- `sys-health.service`: lives in **`/etc/systemd/system/`** (hand-added; packages install to `/usr/lib/systemd/system/`), `Description=System Health Helper`, **`User=root`**, **`ExecStart=/bin/bash -c 'while true; do sleep 3600; done'`** (an endless loop: the slot where a real attacker puts a reverse shell or beacon), **`Restart=always`** (comes back if killed), **`WantedBy=multi-user.target`** (starts every boot).
- `0cleanup`: **`*/10 * * * * root /opt/deploy.sh >/dev/null 2>&1`**. Reading the fields: `*/10` = every 10 minutes, then `* * * *` = every hour, day, month and weekday, then **`root`** = the user it runs as (files in `/etc/cron.d/` have this extra user field), then the command. `>/dev/null 2>&1` throws away **all output and errors** (`2>&1` sends errors to the same place as normal output), so nothing is ever displayed or mailed to root.

**This is the chain from Part 2:** `deploy.sh` was **world-writable**, and root runs it **every 10 minutes**. Any user could have added a line to the script and had it **run as root within 10 minutes**. The Part 2 `chmod 755` closed that hole; this is the proof it mattered.

**Evidence before removing anything:**
```bash
rpm -qf /etc/systemd/system/sys-health.service /etc/cron.d/0cleanup
sudo grep -E '0cleanup|deploy.sh' /var/log/cron | tail -3
```
- `rpm -qf` (with full paths this time) → both **"not owned by any package"**: neither came from the OS.
- **`/var/log/cron`** is where `crond` logs every job it starts (`CMD`) and finishes (`CMDEND`). `grep -E` matches either pattern; `tail -3` keeps the last three lines. Result: **`(root) CMD (/opt/deploy.sh …)`** at 17:30 and `CMDEND` at 17:20 and 17:30: proof the job **actually ran as root** every 10 minutes, not just that it was configured to.

![Not owned by any package, and the cron log proving root ran deploy.sh](screenshots/18-not-owned-and-cron-log.png)

**Findings:**
| # | Finding | Why it's dangerous |
|---|---|---|
| 7 | **`sys-health.service`**: hand-added unit, root, `Restart=always`, enabled at boot against the vendor preset | Disguised **persistent root-level code execution**: survives reboots and comes back if killed. |
| 8 | **`/etc/cron.d/0cleanup`**: runs `/opt/deploy.sh` as **root every 10 minutes**, output hidden | Paired with the world-writable `deploy.sh` (#5), it let **any user run commands as root**; on its own, it's a scheduled root foothold disguised as a stock cron file. |

**Fix:** `deploy.sh` is only called by the rogue cron job, so both go.
```bash
sudo systemctl stop sys-health.service
sudo systemctl disable sys-health.service
sudo rm /etc/systemd/system/sys-health.service
sudo systemctl daemon-reload
sudo rm /etc/cron.d/0cleanup /opt/deploy.sh
```
- `stop` (now) → `disable` (removes the `multi-user.target.wants/` boot link, as its output shows) → `rm` the unit → `daemon-reload` (systemd forgets it). In that order, nothing is left running or pointing at a missing file.
- `crond` re-checks `/etc/cron.d/` for changes by itself, so deleting the file is enough: no reload needed.

![Persistence removed](screenshots/19-persistence-removal.png)

**Verify:**
```bash
systemctl status sys-health.service
systemctl list-unit-files | grep health
ls /etc/cron.d/
ls -l /opt/deploy.sh
```
- **"Unit sys-health.service could not be found"** ✅ · no `health` unit file ✅
- `/etc/cron.d/` → **only `0hourly`** ✅ · `/opt/deploy.sh` → **"No such file or directory"** ✅

![Persistence verified gone](screenshots/20-persistence-verify.png)

---

## Part 5: SSH & firewall hardening (Lesson 2.6)

```bash
sudo sshd -T | grep -Ei 'permitrootlogin|passwordauthentication|pubkeyauthentication'
sudo ls /etc/ssh/sshd_config.d/
sudo firewall-cmd --list-all
```
- **`sshd -T`** prints the **effective** configuration after every file and drop-in is combined. That's what actually applies, so verify with this, not by reading one file.
- `/etc/ssh/sshd_config.d/*.conf` drop-ins are read **before** the main file's settings, and for most options **the first value read wins**, so a drop-in can silently override what you set in `sshd_config`.
- `-i` = case-insensitive; `-E` = "this|or|that". All three commands need `sudo`: `sshd -T` reads the host keys, and the drop-in folder is root-only.

**The settings and what they allow:**
| Setting | Hardened value | Why |
|---|---|---|
| `PermitRootLogin` | `no` | Nobody can log in directly as root; admins log in as themselves and use sudo (an audit trail) |
| `PasswordAuthentication` | `no` | No password guessing or brute force; keys only |
| `PubkeyAuthentication` | `yes` | Key-based login allowed |

After editing: `sshd -t` (**syntax check**, lowercase t) → `systemctl reload sshd`. **Keep your current session open** and test a new login in a second terminal before closing it.

**firewalld:**
```bash
firewall-cmd --permanent --remove-service=<unneeded>
firewall-cmd --permanent --add-service=ssh
firewall-cmd --reload
firewall-cmd --list-all
```
- Without `--permanent`, a change applies **now but is lost on reload or reboot**. With `--permanent` only, it's **saved but not active** until `--reload`. Do both.

**Discovery:**

![Effective SSH settings, the drop-in folder, and the firewall zone](screenshots/21-ssh-firewall-discovery.png)

- Effective config: **`permitrootlogin yes`** and **`passwordauthentication yes`**.
- Drop-ins: `40-redhat-crypto-policies.conf`, `50-redhat.conf`, and **`99-insecure.conf`**.
- Firewall zone `public` allows **`cockpit dhcpv6-client ssh`**.

**Where the bad values live:**
```bash
sudo grep -rniE '^\s*(permitrootlogin|passwordauthentication)' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/
sudo sh -c 'cat /etc/ssh/sshd_config.d/*.conf'
```
- `^\s*` = the setting must be at the **start of the line** (after optional spaces), which skips the commented-out `#PermitRootLogin` examples in the main file. Only **`99-insecure.conf`** sets them: `PermitRootLogin yes` (line 1) and `PasswordAuthentication yes` (line 2).
- `99-insecure.conf` sorts **last**, yet it wins: for these options **the first value read wins**, and RHEL's own `40`/`50` files don't set them, so the 99 file is the first to.
- `sh -c '…'` runs the whole command, including the `*`, **as root** (see troubleshooting).
- RHEL's `50-redhat.conf` already sets `ChallengeResponseAuthentication no` (no second password prompt method). It also has `X11Forwarding yes`; turning that off is a further hardening step benchmarks recommend on servers with no GUI use.

![Only 99-insecure.conf sets the two options; full contents of the drop-ins](screenshots/22-where-settings-live.png)

**Firewall:** **Cockpit** is RHEL's web admin console (port 9090). `cockpit.socket` wasn't in the enabled units (Part 4), so the port was open with nothing behind it: pointless exposure. `dhcpv6-client` is a RHEL default for IPv6 addressing, kept.

**Findings:**
| # | Finding | Why it's dangerous |
|---|---|---|
| 9 | **`99-insecure.conf`**: `PermitRootLogin yes` + `PasswordAuthentication yes` | Anyone on the network can **guess passwords**, including root's, and the root login is direct (no personal account, no sudo audit trail). sshd's `PermitRootLogin` applies to **any UID-0 account**, so combined with `backupsvc` (#1) it was a remote root door with a known password. |
| 10 | **firewalld allows `cockpit`** with nothing using it | An open port with no purpose = attack surface for no benefit. |

**Before the fix: key-based login.** `PasswordAuthentication no` would lock out a password-only admin, and I logged in with a password. So first, from Git Bash on Windows:
```bash
ssh-keygen -t ed25519 -f ~/.ssh/rhel_vm
cat ~/.ssh/rhel_vm.pub | ssh <user>@<vm-ip> 'mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys'
ssh -i ~/.ssh/rhel_vm -o PasswordAuthentication=no <user>@<vm-ip>
```
- `ssh-keygen -t ed25519` makes a key pair: the **private** key stays on my PC; only the **`.pub`** (public) half goes to the server. `-f` names the file.
- The second line pipes the public key over SSH (one last password login) and appends it to **`~/.ssh/authorized_keys`**, the list of keys allowed to log in as that user. `700`/`600` matter: sshd **ignores** keys in a folder or file other users could write to.
- The test logs in with password auth **forced off**: if it works, the key works.

**Fix:** delete the insecure drop-in and add one that sorts **first**, so my values win no matter what drop-ins appear later.
```bash
sudo rm /etc/ssh/sshd_config.d/99-insecure.conf
sudo vi /etc/ssh/sshd_config.d/01-hardening.conf
sudo sshd -t && sudo systemctl reload sshd
sudo cat /etc/ssh/sshd_config.d/01-hardening.conf
```
`01-hardening.conf`:
```
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
```
| Setting | What it allows or limits |
|---|---|
| `PermitRootLogin no` | No direct login as root (or any UID-0 account): admins log in as themselves and use `sudo`, which is logged |
| `PasswordAuthentication no` | No passwords over SSH at all, so **no brute force or password guessing** |
| `PubkeyAuthentication yes` | Key-based login is allowed (the only way in now) |

- `sshd -t` (lowercase) **syntax-checks** the config; `&&` only reloads if it passed, so a typo can't take sshd down. `reload` re-reads the config **without dropping open sessions**; I kept my original session open until the new login was tested.

![The hardening drop-in, syntax-checked and reloaded](screenshots/23-hardening-dropin.png)

```bash
sudo firewall-cmd --permanent --remove-service=cockpit
sudo firewall-cmd --reload
sudo firewall-cmd --list-all
```
- `--permanent` saves the change to disk; `--reload` makes the saved config **active**. (Without `--permanent` it'd be lost on reboot; with only `--permanent` it wouldn't apply until a reload.) Services now: **`dhcpv6-client ssh`**.

![Cockpit removed from the firewall](screenshots/24-firewall-fix.png)

**Verify:**
```bash
sudo sshd -T | grep -Ei 'permitrootlogin|passwordauthentication|pubkeyauthentication|kbdinteractive'
ls -Zd ~/.ssh ~/.ssh/authorized_keys
```
- Effective: **`permitrootlogin no`**, **`passwordauthentication no`**, `pubkeyauthentication yes`, and **`kbdinteractiveauthentication no`** (the other way to type a password over SSH) ✅
- `ls -Z` shows **SELinux labels**: both are **`ssh_home_t`**, the label sshd is allowed to read. That matters for Part 6: once SELinux is **enforcing**, a mislabeled `authorized_keys` would silently block key logins (`restorecon -Rv ~/.ssh` fixes it). ✅

![Effective SSH settings after the fix, and the .ssh SELinux labels](screenshots/25-sshd-effective-and-labels.png)

From a **second** terminal on my PC (IPs and names redacted):
```bash
ssh -i ~/.ssh/rhel_vm <user>@<vm-ip>
ssh -o PubkeyAuthentication=no <user>@<vm-ip>
ssh -o PubkeyAuthentication=no root@<vm-ip>
```
- Key login → **works** ✅ (and greets me with *"1 device has a firmware upgrade available"*: that's the `fwupd` service from Part 3 doing its job).
- With keys turned off, as myself **and** as root → **`Permission denied (publickey,gssapi-keyex,gssapi-with-mic)`** ✅. That list is the server's **remaining allowed methods**: `password` and `keyboard-interactive` are gone; only keys and Kerberos (GSSAPI, which needs a Kerberos ticket this machine doesn't have) remain.

![Key login works; password and root logins refused](screenshots/26-login-tests.png)

**Troubleshooting:**
- `ls /etc/ssh/sshd_config.d/` → `Permission denied` as a regular user: the folder is root-only. `sudo ls` works.
- `sudo cat /etc/ssh/sshd_config.d/*.conf` → *"No such file or directory."* **My** shell expands `*` **before** `sudo` runs, and as a regular user it can't read the folder, so the pattern stayed a literal `*`. `sudo sh -c 'cat /etc/ssh/sshd_config.d/*.conf'` makes **root's** shell expand it.
- Same for reading my new drop-in: `cat` → `Permission denied`, `sudo cat` works.

---

## Part 6: SELinux enforcing (Lesson 2.10)

```bash
getenforce
sestatus
grep ^SELINUX= /etc/selinux/config
sudo ausearch -m avc -ts recent
```
- `getenforce` shows the **current** mode: `Enforcing` (blocks and logs), `Permissive` (only **logs** what it would block), `Disabled`.
- `/etc/selinux/config` `SELINUX=` is the mode **at boot**. `setenforce 1` changes the **running** mode. You need both.
- `ausearch -m avc -ts recent` lists recent **AVC denials**: SELinux blocking (or, in permissive, *would* block) an access.

**Fix denials properly, never by turning SELinux off:**
```bash
restorecon -Rv /path              # reset file labels to the policy's defaults
getsebool -a | grep <keyword>     # find the relevant boolean
setsebool -P <boolean> on         # -P = persistent across reboots
semanage fcontext -a -t <type> '/path(/.*)?' && restorecon -Rv /path   # custom path labels
```

**Discovery:**

![SELinux permissive at runtime and at boot; no recent denials](screenshots/27-selinux-discovery.png)

- `getenforce` → **Permissive**. `sestatus` → `Current mode: permissive` **and** `Mode from config file: permissive`; `SELINUX=permissive` in `/etc/selinux/config`. So SELinux is **logging but blocking nothing**, and would stay that way after a reboot.
- `sestatus` still says **`SELinux status: enabled`**, which is what makes this easy to miss: the policy (`targeted`) is loaded, it just isn't enforced.

**Is it safe to enforce?** Before switching, check that nothing legitimate would be blocked:
```bash
sudo ausearch -m avc -ts today | tail -20
sudo restorecon -Rnv /etc /home /opt
```
- `-ts today` widens the denial search to everything since midnight, which covers the whole time since the seed ran → **`<no matches>`**: nothing has done anything SELinux would block.
- **`restorecon -Rnv`** = a **dry run** (`-n`) that walks the folders (`-R`) and lists (`-v`) every file whose label **would** change to match the policy. It printed **nothing**: every label under `/etc`, `/home` and `/opt` is already correct. (Files created while SELinux isn't enforcing can end up mislabeled; this is the check for that.)

![No denials today, and no mislabeled files](screenshots/28-avc-and-label-check.png)

**Findings:**
| # | Finding | Why it's dangerous |
|---|---|---|
| 11 | **SELinux permissive**, both running and at boot | SELinux confines what each service can touch, even when it runs as root: a compromised web server, for example, can't read files outside its label. **Permissive** turns all of that off while still reporting "enabled", so it's a quiet way to disable a whole layer of defense. |

**Fix:**
```bash
sudo vi /etc/selinux/config
sudo setenforce 1
```
- In `vi`, change `SELINUX=permissive` to **`SELINUX=enforcing`** (the mode **at boot**).
- `setenforce 1` switches the **running** mode to enforcing right away, no reboot needed. Both are required: `setenforce` alone is lost at the next reboot, and the config alone doesn't apply until one.

**Verify:**
```bash
getenforce
sestatus | grep -i mode
grep ^SELINUX= /etc/selinux/config
```
- `getenforce` → **Enforcing** ✅ · current mode **and** config file mode → **enforcing** ✅ · `SELINUX=enforcing` ✅

![SELinux enforcing, running and at boot](screenshots/29-selinux-enforcing.png)

The real-world test: a fresh **key login from my PC still works under enforcing**, because `~/.ssh` and `authorized_keys` carry the correct `ssh_home_t` label (checked in Part 5) ✅

![Key login still works with SELinux enforcing](screenshots/30-key-login-under-enforcing.png)

**Troubleshooting:** `sudo ausearch -m avc ts recent` → *"ts is an unsupported option."* The flag is **`-ts`** (with the dash); without it, `ausearch` read `ts` as an unknown argument.

---

## Part 7: Logging & time (Lesson 2.9)

```bash
ls -ld /var/log/journal
sudo grep -i 'Storage' /etc/systemd/journald.conf /usr/lib/systemd/journald.conf 2>/dev/null
journalctl --list-boots
systemctl status chronyd --no-pager
timedatectl
```
- **`Storage=`** in `journald.conf` (or a drop-in) decides where logs live: `volatile` = **RAM only, lost at reboot**; `persistent` = written to `/var/log/journal/`; `auto` = persistent **only if** that folder exists.
- On RHEL 10 the shipped defaults live in **`/usr/lib/systemd/journald.conf`** (`/etc/systemd/journald.conf` may not exist); a line starting with `#` only *documents* the default, it isn't a setting.
- `journalctl --list-boots` shows how many boots of history you have. One boot only = logs aren't surviving reboots.
- `--no-pager` prints the status straight to the terminal instead of opening it in a scrollable viewer.
- **Time matters for security:** without synced time, log timestamps can't be correlated across systems, and TLS and Kerberos can fail. `chronyc sources` lists time servers; `^*` marks the one currently synced to.

**Fix pattern:**
```bash
mkdir -p /var/log/journal
# set Storage=persistent in journald.conf (and check drop-ins!)
systemctl restart systemd-journald
systemctl enable --now chronyd
```
- `enable --now` = start it **now** *and* at **every boot**.

**Discovery:**

![No /var/log/journal, Storage=auto, one boot of history, chronyd disabled and dead](screenshots/31-journal-and-time-discovery.png)

- `/var/log/journal` → **doesn't exist**. The only `Storage` line is the commented default **`#Storage=auto`**, and `auto` = persistent **only if** that folder exists. So the journal lived in **RAM only** (`/run/log/journal/`).
- `--list-boots` → **one boot** (index `0`, from 13:20): a reboot would have wiped every log line on the box, including the evidence of everything found today.
- (The seed also tried to write `Storage=volatile` into `/etc/systemd/journald.conf`, but that file doesn't exist on RHEL 10, so that edit silently did nothing. Deleting the folder was enough on its own.)
- **chronyd**: **`disabled`** (preset: `enabled`) and **`inactive (dead)`**; its own log shows it being **stopped at 16:05:44**, the minute the seed ran.
- `timedatectl` still said **`System clock synchronized: yes`**: a leftover flag from when chrony last ran, not a live check. **`NTP service: inactive`** is the true state, and the clock would drift from here.

**Findings:**
| # | Finding | Why it's dangerous |
|---|---|---|
| 12 | **Journal not persistent** (`/var/log/journal` deleted, `Storage=auto`) | Logs are lost at every reboot, so an attacker can erase their tracks just by rebooting, and incident responders have nothing to investigate. |
| 13 | **chronyd stopped and disabled** | Without time sync the clock drifts: log timestamps stop lining up across systems (breaking incident timelines and SIEM correlation), and TLS and Kerberos, which check time, start failing. |

**Fix: persistent journal.** Set it explicitly in a drop-in rather than relying on `auto`:
```bash
sudo mkdir -p /etc/systemd/journald.conf.d
sudo vi /etc/systemd/journald.conf.d/10-persistent.conf
sudo systemctl restart systemd-journald
sudo journalctl --flush
ls -ld /var/log/journal
```
`10-persistent.conf`:
```ini
[Journal]
Storage=persistent
```
| Line | What it does |
|---|---|
| `[Journal]` | The section journald reads its settings from. **Case-sensitive** |
| `Storage=persistent` | Always write logs to disk under `/var/log/journal/`, creating the folder if needed |

- **`journalctl --flush`** tells journald to move what's in RAM (`/run/log/journal/`) onto persistent storage. At boot, `systemd-journal-flush.service` does this automatically; after a mid-session `restart`, it had to be asked. Result: `/var/log/journal` exists (`drwxr-xr-x`, with a subfolder named after this machine's ID).

![The fix that worked: journalctl --flush created /var/log/journal](screenshots/34-journal-flush.png)

**Fix: chrony.**
```bash
sudo systemctl enable --now chronyd
chronyc sources
timedatectl
```
- `enable --now` = start it **now** *and* at **every boot** (the output shows the `multi-user.target.wants/` symlink being created).
- `chronyc sources` lists the time servers chrony is polling. The first column marks each: **`^*`** = the server it's **currently synced to** (`t1.time.gq1.yahoo.com`), `^+` = a good candidate, `^-` = usable but not chosen. `Last sample` = how far off this clock was from that server (here, under 5 ms).
- `timedatectl` → **`NTP service: active`** ✅

![chronyd enabled and synced](screenshots/35-chrony-enabled-synced.png)

**Verify, with a reboot** (the one test that proves nothing reverts on restart, covering Parts 5–7 together):
```bash
sudo reboot
journalctl --list-boots
getenforce
systemctl is-active chronyd
sudo sshd -T | grep -Ei 'permitrootlogin|passwordauthentication'
sudo firewall-cmd --list-services
```
- `--list-boots` → **two boots**: `-1` (the previous boot, 13:20–18:38) and `0` (this one). **Logs survived the reboot** ✅
- `getenforce` → **Enforcing** ✅ · chronyd → **active** ✅ · `permitrootlogin no`, `passwordauthentication no` ✅ · firewall → **`dhcpv6-client ssh`** ✅
- Bonus proof: reconnecting from PowerShell **without** my key (`ssh <user>@<vm-ip>`) → **`Permission denied (publickey,…)`**; with `-i ~/.ssh/rhel_vm` → logged in.

![After a reboot: two boots of logs, enforcing, chrony active, SSH and firewall hardening intact](screenshots/36-reboot-verify.png)

**Troubleshooting:**
- **`[journal]` in lowercase** → the folder never appeared. systemd section headers are **case-sensitive**, so journald ignored an "unknown section" and kept the default. Fixed to `[Journal]`.

![Lowercase [journal]: setting ignored](screenshots/32-journal-lowercase-header.png)

- **Header fixed, folder still missing** after `systemctl restart systemd-journald`: journald starts out logging to RAM and only moves to disk when told to **flush**. `sudo journalctl --flush` created it (screenshot above).

![Header fixed, but the folder still isn't created until a flush](screenshots/33-journal-header-fixed-still-missing.png)

- `timedatctl` → *"command not found"* (missing an **e**: `timedatectl`).

**Off-box plan:** a persistent journal still lives **on the box**, so an attacker with root can delete it. The fix is to send logs somewhere they can't reach:
- Ship the journal plus `/var/log/secure`, `/var/log/cron` and `/var/log/audit/audit.log` to **CloudWatch Logs** with the **CloudWatch agent** (Lesson 5.5), or forward them with rsyslog to a **SIEM** (Splunk, Microsoft Sentinel…).
- Give the instance role permission to **write** logs (`logs:CreateLogStream`, `logs:PutLogEvents`) but **not delete** them. Root on the box can then stop *new* logs, but can't erase what was already shipped.
- **CloudTrail is the complement, not the answer:** it records **AWS API calls** (who stopped the instance, who deleted the log group), not what happens *inside* the server. My first answer was CloudTrail; CloudWatch Logs is the service for OS logs.

---

## Part 8: Storage & encryption (Lesson 2.7, G3)

```bash
lsblk
pvcreate /dev/sdb && vgcreate vg01 /dev/sdb && lvcreate -L 2G -n lv01 vg01
mkfs.xfs /dev/vg01/lv01
mkdir -p /data
blkid /dev/vg01/lv01             # get the UUID
# add to /etc/fstab:  UUID=<uuid>  /data  xfs  defaults  0 0
mount -a && lsblk -f && findmnt /data
```
- **LVM layers:** `pvcreate` marks the disk as a **physical volume** → `vgcreate` pools PVs into a **volume group** → `lvcreate -L 2G -n lv01` carves a 2 GiB **logical volume** out of it. LVs can be resized later without repartitioning.
- `mkfs.xfs` puts an XFS filesystem on the LV.
- **Mount by UUID**: device names like `/dev/sdb` can change between boots; a filesystem's UUID doesn't.

**How an fstab line reads:** `UUID=…  /data  xfs  defaults  0 0`
| Field | Meaning |
|---|---|
| `UUID=…` | **Which** filesystem |
| `/data` | **Where** it's mounted |
| `xfs` | Filesystem type |
| `defaults` | Mount options |
| `0 0` | Dump (backup flag, unused) and fsck order (`0` = don't check at boot; XFS checks itself) |

- `mount -a` mounts everything in fstab **now**. If it errors, fix fstab **before** rebooting, or the box may stop at boot.

**(Bonus) LUKS:** `cryptsetup luksFormat /dev/vg01/lv01` → `cryptsetup open … data_crypt` → `mkfs.xfs /dev/mapper/data_crypt`, plus `/etc/crypttab` + fstab entries. The data is unreadable without the passphrase or key, even if someone steals the disk.

**The new disk:** I added a 5 GB virtual disk in VMware (VM → Settings → Add → Hard Disk). It didn't appear in `lsblk` until a reboot; then it showed up as **`/dev/sda`** (5G, no partitions). The system disk is NVMe (`nvme0n1`), so the new SCSI disk got the `sda` name. Every command below targets `/dev/sda`, confirmed first, since `pvcreate` on the wrong disk would wipe it.

![The new 5G disk appears as sda after a reboot](screenshots/37-new-disk-lsblk.png)

**Build the LVM stack:**
```bash
sudo pvcreate /dev/sda
sudo vgcreate vg01 /dev/sda
sudo lvcreate -L 2G -n lv01 vg01
sudo pvs; sudo vgs; sudo lvs
sudo mkfs.xfs /dev/vg01/lv01
sudo mkdir -p /data
sudo blkid /dev/vg01/lv01
```
- `pvs` / `vgs` / `lvs` summarize each layer: `/dev/sda` is a PV in **`vg01`** (<5 GiB, **<3 GiB still free**, left on purpose for the LUKS volume); **`lv01`** is 2 GiB. The `rhel` VG and its `root`/`swap` LVs are the OS install, untouched.
- `blkid` prints the new filesystem's **UUID** (`1f548893-…`) for fstab.

![LVM stack, XFS and the UUID](screenshots/38-lvm-stack-mkfs-blkid.png)

**Mount by UUID:**
```bash
sudo vi /etc/fstab
sudo systemctl daemon-reload
sudo findmnt --verify
sudo mount -a
findmnt /data
lsblk -f /dev/sda
```
Line added to `/etc/fstab`:
```
UUID=1f548893-0044-4631-9cbc-82a77c659298  /data  xfs  defaults  0 0
```
- `systemctl daemon-reload`: systemd turns fstab lines into **mount units**, so it has to re-read fstab after an edit.
- **`findmnt --verify`** checks fstab for mistakes **before** anything is mounted → *"Success, no errors or warnings detected."* A bad fstab line can stop the next boot, so this is the safety check.
- `mount -a` mounts everything in fstab now; `findmnt /data` → mounted from `/dev/mapper/vg01-lv01` (LVM's device-mapper name for `vg01/lv01`).
- `lsblk -f` shows the whole stack in one view: `sda` (`LVM2_member`) → `vg01-lv01` (`xfs`, the same UUID) → `/data`.

![fstab entry, verified, mounted](screenshots/39-fstab-uuid-mount.png)

**Bonus: LUKS encryption.** A second volume, encrypted, set up so a **remote reboot never hangs** waiting for a passphrase at the console.

```bash
sudo dnf install -y cryptsetup
sudo lvcreate -L 1G -n lv_secure vg01
sudo cryptsetup luksFormat /dev/vg01/lv_secure
sudo cryptsetup open /dev/vg01/lv_secure secure_data
sudo mkfs.xfs /dev/mapper/secure_data
sudo mkdir -p /secure
sudo blkid /dev/vg01/lv_secure
```
- `cryptsetup` wasn't installed (minimal install), so it came from the official Red Hat repos, which **verify package signatures** (Part 3's fix in action).
- **`luksFormat`** turns the volume into an encrypted LUKS container, erasing what was on it; it makes you type `YES` in capitals because there's no undo. The passphrase is never displayed.
- **`open`** unlocks it with the passphrase and creates a **decrypted view** at **`/dev/mapper/secure_data`**. The filesystem goes on *that*; everything written to the disk underneath is ciphertext.
- `blkid` on the raw volume → **`TYPE="crypto_LUKS"`** and the container's UUID (`ecc18a0d-…`).

![LUKS container created, unlocked, formatted](screenshots/42-luks-format-open-mkfs.png)

**Register it, but not at boot:**
```bash
sudo vi /etc/crypttab
sudo vi /etc/fstab
sudo systemctl daemon-reload
sudo findmnt --verify
sudo mount /secure
findmnt /secure
lsblk -f /dev/sda
```
`/etc/crypttab`:
```
secure_data  UUID=ecc18a0d-e4a2-4f27-9360-98b87d4ab24e  none  noauto
```
`/etc/fstab`:
```
/dev/mapper/secure_data  /secure  xfs  noauto,nofail  0 0
```
| Field | What it does |
|---|---|
| `secure_data` (crypttab) | The name the unlocked device gets under `/dev/mapper/` |
| `UUID=…` | Which LUKS container |
| `none` | No key file: unlock with the passphrase |
| `noauto` (crypttab) | **Don't try to unlock at boot**, so a reboot over SSH never sits waiting at the console |
| `noauto` (fstab) | Don't mount at boot (it's locked anyway) |
| `nofail` (fstab) | If it isn't available, **don't fail the boot** |

- `/etc/crypttab` is root-only (`grep` without `sudo` → `Permission denied`): it can point to key files.
- Result: `sda` → `vg01-lv_secure` (**`crypto_LUKS 2`**) → `secure_data` (`xfs`) → `/secure`, beside `vg01-lv01` → `/data`.

![crypttab and fstab entries, verified, mounted](screenshots/43-crypttab-fstab-mount.png)

**Prove the lock works:**
```bash
sudo umount /secure && sudo cryptsetup close secure_data
lsblk -f /dev/sda
```
- `close` removes the decrypted view: only `vg01-lv_secure  crypto_LUKS` remains, with no `secure_data` under it and no mount. A copy of that volume is **ciphertext only**. `/data` is unaffected.

![LUKS closed: only the encrypted container remains](screenshots/44-luks-closed.png)

**Verify across a reboot:**
```bash
sudo reboot
findmnt /data
findmnt /secure
lsblk -f /dev/sda
sudo cryptsetup open /dev/vg01/lv_secure secure_data && sudo mount /secure && findmnt /secure
```
- `/data` → **mounted automatically** from fstab by UUID ✅
- `/secure` → **nothing**: it stayed **locked**, and the boot **didn't hang** waiting for a passphrase ✅
- Unlocking on demand (passphrase, then `mount`) → `/secure` mounted ✅. `&&` runs each step only if the previous one succeeded.

![After reboot: /data auto-mounted, /secure locked until unlocked by hand](screenshots/45-reboot-data-auto-secure-locked.png)

**Troubleshooting:**
- **`cryptsetup: command not found`**: not part of this install; `sudo dnf install -y cryptsetup` (without `sudo`, `dnf install` refuses: installing software needs root).

![cryptsetup installed](screenshots/40-cryptsetup-install.png)

- **"Password quality check failed: … based on a dictionary word."** On RHEL, `cryptsetup` checks passphrases against the system's **`pwquality`** rules. The weak passphrase was rejected, so **`luksFormat` stopped before writing anything**, which is why the next `open` said *"not a valid LUKS device."* A longer passphrase not built on a dictionary word worked.

![Dictionary-word passphrase rejected, so the volume was never encrypted](screenshots/41-luks-weak-passphrase-rejected.png)

- Plain `reboot` → *"Interactive authentication required."* Over SSH, a regular user needs `sudo` to reboot.

---

## Verification summary

| Control | State | Verified by |
|---|---|---|
| No rogue UID-0 / NOPASSWD / shell-capable sudo | ✅ (#1–#3) | `awk`, `grep -rn . /etc/sudoers.d/`, `sudo -l -U`; password aging on `deploy` (`chage -l`) |
| No unexpected SUID / world-writable | ✅ (#4, #5) | `find -perm -4000` / `-perm -2`, re-running the exploit |
| All enabled repos verify signatures; `rpm -Va` explained | ✅ (#6) | repo file `enabled=0`, `gpgcheck=1`; the one `rpm -Va` line (`/var/lib/fwupd`) explained |
| No unexplained persistence | ✅ (#7, #8) | units (STATE vs PRESET), `rpm -qf`, cron folders, `/var/log/cron`, user crontabs, timers |
| SSH hardened (effective config); firewall persistent | ✅ (#9, #10) | `sshd -T`, refused password/root logins, `firewall-cmd`, all **after a reboot** |
| SELinux enforcing (now and at boot), no AVCs | ✅ (#11) | `getenforce`, `sestatus`, `ausearch -ts today`, `restorecon -Rnv`, after a reboot |
| Journal persistent, time synced | ✅ (#12, #13) | **two boots** in `journalctl --list-boots`, `chronyc sources` `^*`, `chronyd` active after reboot |
| New volume mounts by UUID, survives reboot | ✅ (+ LUKS bonus) | `findmnt --verify`, `mount -a`, `findmnt /data` after reboot; `/secure` stays locked until unlocked |

**13 findings, all fixed and verified, plus the storage build and the LUKS bonus.** The seed planted 12 of them (#1–#9 and #11–#13); **#10**, the unused `cockpit` firewall opening, was a baseline gap that came with the default install. Several findings were worse together than apart: see the reflection.

## Reflection
1. **Which findings chained together?**
   - **`deploy.sh` + the `0cleanup` cron job (#5 + #8):** the script was harmless and world-writable; the cron job ran it **as root every 10 minutes**, automatically. Together: any user could write a command into the script and have root run it within 10 minutes, with output hidden. `/var/log/cron` proved the job really was running as root.
   - **`backupsvc` + the SSH settings (#1 + #9):** `backupsvc` kept persistence by hiding as an ordinary-looking account that *is* root (UID 0), and it had a **password**. `PermitRootLogin yes` (which applies to any UID-0 account) plus `PasswordAuthentication yes` turned that into a **remote root login** for anyone who knew or guessed the password. Fixing either side breaks the chain; I fixed both.
   - A third, quieter one: **SELinux permissive (#11) + a non-persistent journal (#12)**. One removed a layer that could have contained a compromised service; the other meant a single reboot would erase the evidence.
2. **Biggest "aha":** SELinux can be set to **just watch and not block anything**. Permissive mode still loads the policy, still logs, and `sestatus` still says **"enabled"**, so a box can look protected while a whole defense layer is switched off. The real state is in `getenforce` (now) and `SELINUX=` in `/etc/selinux/config` (at boot); both have to say enforcing.
3. **Mapping to CIS / DISA STIG, and what to automate:** almost every control in this lab is a line item in those baselines (no extra UID-0 accounts, no NOPASSWD, `gpgcheck=1`, SSH root and password login off, SELinux enforcing, persistent logging, time sync, `/tmp` mounted `nosuid`). Doing it by hand on one VM is practice; in production you **automate the configuration of new instances so they start hardened**:
   - **Define it once as code:** an **Ansible** playbook (or the RHEL System Roles) that applies these settings, kept in Git and reviewed like any other change.
   - **Bake it in:** build a hardened **golden AMI** (EC2 Image Builder or Packer) so every new instance launches already compliant.
   - **Keep it that way:** **SSM State Manager** re-applies the baseline on a schedule, and **AWS Config** / **Amazon Inspector** flag instances that drift.
   - **Prove it:** an **OpenSCAP** scan (`oscap` with the CIS or STIG profile from `scap-security-guide`) produces a compliance report per instance instead of a manual checklist.

## 🔐 Security habits
- **Snapshot first**, and the same snapshot is the starting point for run 2.
- **Verified the effective state, not one file:** `sshd -T` instead of reading `sshd_config`, `sudo -l -U` instead of reading one sudoers file, `getenforce` *and* the config file.
- **Collected evidence before deleting** (`rpm -qf`, `/var/log/cron`), and checked what called `deploy.sh` before removing it.
- **Never cut off my own access:** set up and tested key login *before* `PasswordAuthentication no`, kept the original session open, and tested every new login from a second terminal.
- **Checked before enforcing:** `ausearch` and a `restorecon -n` dry run before switching SELinux on, and `findmnt --verify` before every `mount -a`.
- **Proved persistence with a reboot**, not just a restart.
- **Kept secrets out of sight:** `passwd -S` instead of reading `/etc/shadow`, the LUKS passphrase never on screen, and my username, PC name and VM IP redacted from every screenshot.

---

## Run 2 notes (no screenshots)

_<Date, anything you did differently, anything you missed or found faster, and every question you want clarified.>_
