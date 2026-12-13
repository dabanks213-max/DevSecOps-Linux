# Results — Module 2 End-of-Module Lab: "Secure the Baseline"

**What this lab does:** take an inherited, deliberately misconfigured RHEL 10 box (`baseline-01`) and bring it to a **known-good, documented, defensible baseline**: find what's wrong, fix it, and prove each fix. Each command and each config file is explained where it first appears.

**Box:** `baseline-01` (RHEL 10, throwaway VM) · **Run 1 date:** _<fill in>_ · **Run 2 date:** _<fill in>_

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

📸 _<screenshot: the script's "Done … suitably messy" output>_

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

📝 **Findings:**
| # | Finding | Why it's dangerous |
|---|---|---|
| 1 | _<…>_ | _<…>_ |
| 2 | _<…>_ | _<…>_ |

📝 **Fix & verify:** _<commands you ran (e.g. `userdel`, editing with `visudo -f /etc/sudoers.d/<file>`) and the output that proves it's fixed>_
- Always edit sudo rules with **`visudo`** (or `visudo -f <file>`): it **syntax-checks before saving**, so a typo can't lock everyone out of sudo.

📝 **Troubleshooting:** _<anything that didn't work the first time>_

📸 _<screenshots: findings, fix, verification>_

---

## Part 2: Permission sweep (Lesson 2.2)

```bash
find / -perm -4000 -type f 2>/dev/null       # SUID files
find / -perm -2 ! -type l 2>/dev/null        # world-writable (not symlinks)
ls -l /etc/shadow /etc/passwd
```
- `find /` searches the whole filesystem. `2>/dev/null` throws away the "Permission denied" noise (stderr).
- `-perm -4000` = files with the **SUID bit** set. SUID programs run with the **file owner's** privileges, so an SUID copy of a shell owned by root is an instant root shell. Expected ones include `passwd`, `sudo`, `su`, `mount`; anything else, especially in `/tmp`, `/home` or `/opt`, is suspect.
- `-perm -2` = **world-writable** (the "other: write" bit). `! -type l` skips symlinks, which always show as 777. A world-writable **script that root runs** lets any user change what root executes.
- `-type f` = regular files only.

**Reading a permission string:** `-rwsr-xr-x root root /usr/bin/passwd` → owner `rws` (the `s` = SUID), group `r-x`, other `r-x`. `-rwxrwxrwx` = everyone can read, write and execute.

📝 **Findings:** _<unexpected SUID files, world-writable files, and why each matters>_

📝 **Fix & verify:** _<`rm`/`chmod u-s`/`chmod o-w` …, then the same `find` returning only expected results>_

📝 **Troubleshooting:** _<…>_

📸 _<screenshots>_

---

## Part 3: Package & supply-chain integrity (Lesson 2.4)

```bash
grep -rn gpgcheck /etc/yum.repos.d/
rpm -Va | head -30
```
- Repo definitions live in `/etc/yum.repos.d/*.repo`. **`gpgcheck=0`** means packages from that repo are installed **without verifying their signature**, so a tampered or spoofed package installs silently.
- `rpm -Va` **verifies every installed package** against the RPM database. Each changed file gets a flag string: `5` = file contents changed (checksum), `S` = size, `M` = mode/permissions, `T` = modification time, `U`/`G` = owner/group. A `c` means it's a config file (often changed on purpose).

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

📝 **Findings:** _<which repo(s) had gpgcheck=0; which `rpm -Va` lines you investigated and what they turned out to be>_

📝 **Fix & verify:** _<edit → `gpgcheck=1` (or disable/remove an untrusted repo), then `grep` again>_

📝 **Troubleshooting:** _<…>_

📸 _<screenshots>_

---

## Part 4: Persistence hunt (Lesson 2.5, G1)

```bash
systemctl list-unit-files --state=enabled
systemctl cat <suspect>.service
crontab -l; for u in $(cut -d: -f1 /etc/passwd); do crontab -l -u "$u" 2>/dev/null | sed "s/^/$u: /"; done
ls -la /etc/cron.d/ /etc/cron.hourly/ /etc/cron.daily/; cat /etc/crontab
atq
systemctl list-timers --all
```
- `list-unit-files --state=enabled` lists everything set to **start automatically**. Look for names that try to blend in.
- `systemctl cat` shows a unit's file **and any drop-in overrides**.
- The `for` loop prints **every user's crontab**, prefixed with the username (`cut -d: -f1` takes the first field of `/etc/passwd`; `sed` adds the prefix).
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

📝 **Findings:** _<each persistence mechanism found: where, what it ran, how often / when>_

📝 **Fix & verify:** _<removal steps, then the same listing showing it's gone, after a reboot if you can>_

📝 **Troubleshooting:** _<…>_

📸 _<screenshots>_

---

## Part 5: SSH & firewall hardening (Lesson 2.6)

```bash
sshd -T | grep -Ei 'permitrootlogin|passwordauthentication|pubkeyauthentication'
ls /etc/ssh/sshd_config.d/
firewall-cmd --list-all
```
- **`sshd -T`** prints the **effective** configuration after every file and drop-in is combined. That's what actually applies, so verify with this, not by reading one file.
- `/etc/ssh/sshd_config.d/*.conf` drop-ins are read **before** the main file's settings, and for most options **the first value read wins**, so a drop-in can silently override what you set in `sshd_config`.
- `-i` = case-insensitive; `-E` = "this|or|that".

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

📝 **Findings:** _<effective values before; where the loosened setting(s) lived; open services/ports>_

📝 **Fix & verify:** _<what you changed, `sshd -T` after, `firewall-cmd --list-all` after>_

📝 **Troubleshooting:** _<…>_

📸 _<screenshots>_

---

## Part 6: SELinux enforcing (Lesson 2.10)

```bash
getenforce
sestatus
grep ^SELINUX= /etc/selinux/config
setenforce 1
ausearch -m avc -ts recent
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

📝 **Findings:** _<mode before, boot setting, any AVC denials and their cause>_

📝 **Fix & verify:** _<`getenforce` = Enforcing, config set, no outstanding AVCs>_

📝 **Troubleshooting:** _<…>_

📸 _<screenshots>_

---

## Part 7: Logging & time (Lesson 2.9)

```bash
ls /var/log/journal/
grep -i '^Storage' /etc/systemd/journald.conf /etc/systemd/journald.conf.d/*.conf 2>/dev/null
journalctl --list-boots
systemctl status chronyd
chronyc sources
timedatectl
```
- **`Storage=`** in `journald.conf` (or a drop-in) decides where logs live: `volatile` = **RAM only, lost at reboot**; `persistent` = written to `/var/log/journal/`; `auto` = persistent **only if** that folder exists.
- `journalctl --list-boots` shows how many boots of history you have. One boot only = logs aren't surviving reboots.
- **Time matters for security:** without synced time, log timestamps can't be correlated across systems, and TLS and Kerberos can fail. `chronyc sources` lists time servers; `^*` marks the one currently synced to.

**Fix pattern:**
```bash
mkdir -p /var/log/journal
# set Storage=persistent in journald.conf (and check drop-ins!)
systemctl restart systemd-journald
systemctl enable --now chronyd
```
- `enable --now` = start it **now** *and* at **every boot**.

📝 **Findings:** _<journal storage before; chronyd state before>_

📝 **Fix & verify:** _<journal persistent (survives a reboot); chronyc shows a `^*` source>_

📝 **Off-box plan:** _<how you'd ship these logs off the box, e.g. the CloudWatch agent (Lesson 5.5) or a SIEM, so an attacker with root can't erase them>_

📸 _<screenshots>_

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

📝 **Result:** _<`lsblk -f` / `findmnt` output; survived `mount -a` and a reboot; LUKS bonus done?>_

📝 **Troubleshooting:** _<…>_

📸 _<screenshots>_

---

## Verification summary

| Control | State | Verified by |
|---|---|---|
| No rogue UID-0 / NOPASSWD / shell-capable sudo | _<✅/❌>_ | `awk`, `grep`, `sudo -l -U` |
| No unexpected SUID / world-writable | _<✅/❌>_ | `find` |
| All repos `gpgcheck=1`; `rpm -Va` explained | _<✅/❌>_ | `grep -r gpgcheck`, `rpm -Va` |
| No unexplained persistence | _<✅/❌>_ | unit / cron / at / timer audit |
| SSH hardened (effective config); firewall persistent | _<✅/❌>_ | `sshd -T`, `firewall-cmd --list-all` |
| SELinux enforcing (now and at boot), no AVCs | _<✅/❌>_ | `getenforce`, config, `ausearch` |
| Journal persistent, time synced | _<✅/❌>_ | `journalctl --list-boots`, `chronyc sources` |
| New volume mounts by UUID, survives reboot | _<✅/❌>_ | `mount -a`, `findmnt`, reboot |

## Reflection
1. _<Which findings chained together into a bigger risk (e.g. one weakness that made another worse)?>_
2. _<Your biggest "aha" in this lab.>_
3. _<How does this map to hardening a cloud instance to a CIS Benchmark or DISA STIG baseline, and what would you automate (Ansible, golden AMI, SSM)?>_

## 🔐 Security habits
- _<e.g. snapshot first, visudo for every sudo edit, verified effective config instead of trusting one file, kept a second SSH session open, no secrets in screenshots>_

---

## Run 2 notes (no screenshots)

_<Date, anything you did differently, anything you missed or found faster, and every question you want clarified.>_
