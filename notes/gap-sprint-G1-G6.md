# Gap Sprint — G1 through G6

Extra Linux administration topics beyond the core lessons. Shorter notes, each with the security/cloud angle where it fits.

---

## G1 — Scheduling: cron, at & systemd timers
- **crontab fields:** `MIN HOUR DOM MON DOW cmd` (minute, hour, day-of-month, month, day-of-week). `crontab -e` (user), `/etc/crontab` + `/etc/cron.d/` (system).
- The **daemons must be running:** `crond` for cron, `atd` for `at`. A perfect crontab does nothing if `crond` is dead.
- **`at`** = run **once** at a future time (`at 3pm tomorrow`); `atq` lists, `atrm` removes.
- **systemd timers** are the modern alternative (`.timer` + `.service`), with logging and dependencies.
- **Security:** scheduled jobs are a top **persistence** location — hunt cron (`/etc/cron*`, user crontabs), `at` queue, **and** timers. `logger -t TAG "msg"` writes to the journal; read with `journalctl -t TAG` (handy to prove a job ran).

## G2 — Essential tools: find, tar, links, redirection
- **`find`** = criteria + action: `find /etc -name '*.conf' -type f -mtime -7 -exec cp {} /bak \;`. Criteria `-name -type -size -perm -user -mtime`; actions `-exec`, `-delete`, `-print`.
- **`tar`:** `czf` create+gzip, `xzf` extract+gzip, `tzf`/`tf` list. Letter picks compression: **z** gzip, **j** bzip2, **J** xz. (`tar czf out.tar.gz dir/`).
- **Links:** **hard link** = another name for the same **inode** (same data, survives original's deletion, same filesystem only). **Soft/symlink** = a pointer to a **path** (breaks if target moves/deletes, can cross filesystems). `ln` vs `ln -s`.
- **Redirection:** `0` stdin, `1` stdout, `2` stderr. `>` overwrite, `>>` append, `2>&1` merge stderr into stdout, `2>/dev/null` discard errors (careful — see 2.8 silent-death note).

## G3 — Storage round-out: parted, swap, filesystems
- **`parted`:** `mklabel gpt` (partition table) → `mkpart primary xfs 1MiB 2GiB`. Run **`partprobe`** so the kernel re-reads the table.
- **Filesystems:** **XFS** grow-only (`xfs_growfs`), **ext4** grow+shrink (`resize2fs`), **vfat** for EFI/interop. `mkfs.xfs`, `mkfs.ext4`.
- **Swap:** `mkswap /dev/sdX` → `swapon /dev/sdX` → add to **`/etc/fstab`** (`... swap swap defaults 0 0`). `free -h`, `swapon --show`.
- Pairs with Lesson 2.7 (LVM). Mount by **UUID**, `mount -a` before reboot.

## G4 — Networking: nmcli, hostname, DNS
- **`nmcli`** manages connections: `nmcli con show`, `nmcli con mod "<con>" ipv4.addresses 192.168.1.50/24 ipv4.gateway ... ipv4.dns ... ipv4.method manual`, then `nmcli con up "<con>"`.
  - **Gotcha:** the method is **`manual`** (not "static") for a fixed IP; `auto` = DHCP.
- **`hostnamectl set-hostname host.example.com`** sets the static hostname.
- **Name resolution order:** **`/etc/hosts` is consulted first**, then DNS (`/etc/resolv.conf`, managed by NetworkManager). A stray `/etc/hosts` entry overrides DNS — a real gotcha and a tampering vector.
- **Do networking changes from the console**, not over the SSH session you're about to reconfigure — one bad `nmcli` and you've cut your own connection.

## G5 — NFS & autofs
- **Server:** `/etc/exports` → `/home 192.168.70.0/24(rw,sync)` — **no space before the options** (a space changes the meaning). Apply with **`exportfs -rav`** (`exportfs` is a **command**, not a service); the **`nfs-server`** service reads `/etc/exports` on start. `showmount -e <server>` lists exports. Drop-ins live in **`/etc/exports.d/`**.
- **Client (autofs):** master map `/etc/auto.master.d/home.autofs` points at a map file; the map uses a **wildcard indirect** entry: `* -rw server:/home/&` where **`*` = any key (the username)** and **`&` = substitute that key**. On-demand mount, unmounts when idle. Restart **`autofs`** after master-map edits (it's cached).
- Export the **parent** (`/home`) **once** — you do **not** add a per-user line or make a dir per user on the server. `useradd -M` skips creating a local home (it comes from NFS).
- **`root_squash`** (default) maps remote root → `nfsnobody` (safer); `no_root_squash` is dangerous.
- **Security/cloud:** NFS traffic is unauthenticated/plaintext by default — network-restrict it. **AWS EFS = managed NFS** (mount targets + security groups + encryption).

## G6 — System round-out + Flatpak (chage, tuned, flatpak)
- **`chage`** — password **aging**: `-M` max days, `-m` min, `-W` warn, `-I` inactive-lock after expiry, `-E` **account** expiry (takes a **DATE**: `chage -E $(date -d "+90 days" +%F) user`), `-d 0` **force change at next login**, `-l` list. Defaults for new users in **`/etc/login.defs`**. (Password expiry ≠ account expiry — different fields.)
- **`tuned`** — performance profiles: `tuned-adm active`, `tuned-adm list`, `tuned-adm profile throughput-performance` (persists).
- **`flatpak`** (RHEL 10 app path, exam task 21b): `flatpak remote-add --if-not-exists flathub <url>` → `flatpak install flathub <reverse-dns-app-id>` → `flatpak list`. App IDs are reverse-DNS (`org.gnome.gedit`).
- **Security/cloud:** chage = credential rotation (→ **IAM key rotation / STS short-lived creds**); tuned = right-sizing (→ **EC2 instance family**); flatpak sandboxing + signed remotes = **signed container images**.

---

### Sprint one-liner
> cron needs `crond` running; `find` = criteria+action; hard link = same inode / symlink = path; parted→partprobe, XFS grows-only; nmcli method is **manual**; `/etc/hosts` beats DNS; NFS exports the parent once + autofs `*`/`&` wildcard; `chage -E` takes a date; flatpak is the RHEL 10 app path.
