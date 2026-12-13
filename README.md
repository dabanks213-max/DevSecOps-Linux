# DevSecOps Learning Journey — Module 02: Linux

> **How Linux really works underneath — and how a security engineer hardens it.**

Part of my hands-on journey into **DevSecOps & Cloud Security**. Every topic pairs the core Linux skill with its **security and cloud dimensions** — because in DevSecOps the OS *is* the attack surface.

![Platform](https://img.shields.io/badge/platform-RHEL%2010-blue) ![Focus](https://img.shields.io/badge/focus-DevSecOps-purple)

---

## 📌 Overview

Most people learn Linux as a list of commands to memorize. This module goes under the hood:

> **The kernel is the thing that enforces every rule — permissions, processes, memory, the network — and security is about understanding and controlling those gates.**

Everything here I worked **hands-on** on a RHEL 10 VM: breaking things, hardening them, writing scripts, and investigating a compromised box. Each lesson carries its security "why" and its AWS cloud parallel, because the same principles (least privilege, deny-by-default, defense in depth, verify-before-trust) run from a Linux file permission all the way to an IAM policy.

---

## 🧠 What I learned (Lessons 2.1–2.10)

| # | Lesson | Core idea | Security angle |
|---|---|---|---|
| 2.1 | Kernel, user space & the instance | The kernel enforces permissions; the distro just ships defaults | IMDS is reached over the network, so any process can grab role creds — only **IMDSv2 + least-privilege IAM** protect them |
| 2.2 | Filesystem & permissions | Kernel checks owner→group→other, first-match-wins; need `x` on every dir in a path | SUID/SGID, sticky bit, `nosuid` mounts, ACLs — the layers attackers abuse |
| 2.3 | Users, groups & sudo | `sudo` = temporary, scoped, logged; two gates: **authN** vs **authZ** | Default-deny; `sudo vi`/`less`/`find` = full root; sudo logs tie every `uid=0` action to a person |
| 2.4 | Package management & supply-chain trust | A GPG signature proves **integrity + authenticity**; `rpm -V` detects tampering | A per-repo `gpgcheck=0` overrides the global default — audit *every* repo file (verify-before-trust) |
| 2.5 | Processes, services & systemd | `active` (now) vs `enabled` (boot) are independent | A malicious `.service` with `Restart=always` + `User=root` is a **reboot-surviving root backdoor** — hunt by baselining units |
| 2.6 | Networking & SSH | Client's **private key** proves identity against the public key in `authorized_keys`; the private key never travels | Trust `sshd -T` (effective config); drop-ins load first, first-match-wins; SG (stateful) vs NACL (stateless) |
| 2.7 | Storage, LVM & encryption | Stack: disk → PV → VG → LV → filesystem → mount (LUKS before the fs) | Encryption (LUKS / EBS) protects data **at rest**; permissions protect it **while running** |
| 2.8 | Shell scripting, variables & secrets | Shebang = interpreter (absolute path) + execute bit; exit code 0 = truth | Secrets worst→best: hardcoded (lives in git history forever) → env var → `0600` file → secrets manager |
| 2.9 | Logs, journals & time | `journald` (binary, `journalctl`) + `rsyslog` (text, `grep`); make the journal persistent | **Off-box log shipping** is the real tamper defense (→ CloudTrail/CloudWatch); accurate time (chrony) is a security control |
| 2.10 | SELinux & hardening | **MAC on top of DAC** — both gates must pass; SELinux only *further* restricts | `restorecon` fixes the "`mv` keeps the old label" trap; keep it **enforcing**, fix labels, don't disable (STIG/CIS) |

## 🧩 Gap sprint (G1–G6)
Extra Linux administration ground beyond the core lessons: **G1** scheduling (cron/at/timers) · **G2** essential tools (find/tar/links/redirection) · **G3** storage round-out (parted/swap/filesystems) · **G4** networking (nmcli/hostname/DNS) · **G5** NFS & autofs · **G6** system round-out + Flatpak (chage/tuned/flatpak — the RHEL 10 app path).

See [`notes/`](./notes) for the full per-lesson breakdown.

---

## 🔧 Hands-on labs

See [`labs/`](./labs). Highlights — scripts I wrote and debugged on a RHEL VM:
- **`svc-check.sh`** — service health reporter (debugged a loop-scope bug that only checked the last service)
- **`conf-backup.sh`** — `find` + `tar` config backup, cron-ready (learned the hard way: `set -e` + `2>/dev/null` = *silent death*; make dirs first; compute the date once)
- **`auth-watch.sh`** — SSH brute-force detector (`grep | sort | uniq -c | sort -rn`) — and *why* you sort **before** `uniq -c`

Plus the **"Inherited Box"** investigation lab: see the mid-module lab section below.

---

## 🕵️ Mid-module lab

**"The Inherited Box"** (Lessons 2.1–2.5): I take over a server from an admin who left and investigate it as possibly compromised. **Found and fixed 8/8 planted issues**: a hidden UID-0 backdoor account, a passwordless sudo rule, a SUID-root copy of bash (proved with `euid=0`), a world-writable root script and config, a shared folder missing its sticky bit, an unsigned package repo, and a disguised root persistence service. Each fix is verified with the command that found it. See [`mid-module-lab/RESULTS.md`](./mid-module-lab/RESULTS.md).

---

## 🎯 End-of-module lab

**"Secure the Baseline"** — handed a messy RHEL box, I harden it to a security baseline *and* investigate what's wrong, chaining every lesson: user/sudo audit, permission sweep, package integrity, persistence hunt, SSH hardening, SELinux enforcing, persistent logging, and LVM/encryption. See [`end-of-module-lab/`](./end-of-module-lab).

---

## ⚡ Command reference (the greatest hits)

| Area | Command | What it does |
|---|---|---|
| Permissions | `chmod 2770 dir` / `setfacl -m u:x:rwx f` | SGID collaborative dir / ACL grant |
| Users | `useradd -u 5500 -s /sbin/nologin x` · `chage -d 0 x` | UID + no-login · force password change |
| Sudo | `visudo -f /etc/sudoers.d/x` | Safely edit a sudoers drop-in |
| Packages | `rpm -V <pkg>` · `dnf repolist` | Detect modified files · list repos |
| systemd | `systemctl enable --now x` · `systemctl is-enabled x` | Start + persist · check boot state |
| SSH | `sshd -T` | Show the EFFECTIVE sshd config |
| Storage | `pvcreate` → `vgcreate` → `lvcreate` → `mkfs.xfs` → `lvextend` + `xfs_growfs` | Build & grow the LVM stack |
| SELinux | `semanage port -a -t http_port_t -p tcp 8530` · `restorecon -v f` | Label a port · relabel a file |
| Scheduling | `crontab -e` · `logger -t TAG` + `journalctl -t TAG` | User cron · log + watch |

---

## 🔐 Security & cloud takeaways

| Linux concept | Security / cloud mapping |
|---|---|
| File permissions enforced by the kernel | IMDSv2 + least-privilege IAM protect role credentials |
| Default-deny sudo | IAM default-deny (and any explicit **Deny** wins) |
| GPG package signatures / `rpm -V` | Supply-chain trust → signed artifacts, image signing |
| systemd persistence hunting | Baseline + detect footholds (one is enough) |
| SG (stateful) vs NACL (stateless) | AWS network layering |
| LUKS encryption at rest | EBS / KMS encryption |
| Off-box log shipping + chrony | CloudTrail / CloudWatch (attacker can't delete) |
| SELinux enforcing, STIG/CIS | OpenSCAP, Config rules, compliance-as-code |

---

## 🧭 About this journey

I'm transitioning into a **Cloud Security Engineer / DevSecOps** role, learning security-first and building in the open. This repo is Module 2 of a structured path.

- **Certifications:** AWS Cloud Practitioner · CompTIA Security+ · Microsoft Azure Fundamentals *(working toward AWS Solutions Architect – Associate, AWS CloudOps, HashiCorp Terraform Associate)*
- **Other modules:** `devsecops-03-git` (Git), and more to come

*Built with signed commits and a PR-gated `main` — the repo's own history is part of the demonstration.*
