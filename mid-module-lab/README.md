# Mid-Module Lab — "The Inherited Box" (Lessons 2.1–2.5)

**Scenario:** you've just taken over a server from an admin who left the company. Security suspects it may have been tampered with. Investigate and find **everything** wrong, using Lessons 2.1–2.5: users and sudo, permissions, packages, and systemd.

> Run this on a **throwaway RHEL 10 VM**. **Snapshot first.** The seed script is contained and reversible, and `cleanup-inherited-box.sh` undoes it.

## Setup
```bash
sudo bash seed-inherited-box.sh
```
Then investigate **without reading the seed script**. It also creates a few normal accounts and files as background noise, so not everything unusual-looking is a finding.

## Tasks
1. **Accounts & sudo** (2.3): find any account with root's powers that isn't `root`, and any sudo rule that grants more than it should.
2. **Permissions** (2.2): find dangerous SUID files, world-writable files or directories, and sensitive files with loose permissions.
3. **Packages** (2.4): check every repo for signature verification.
4. **Services & scheduled work** (2.5): find anything set to start or run automatically that shouldn't, and anything root runs that others can modify.
5. **Fix and verify** each finding, then document it in [`RESULTS.md`](./RESULTS.md).
6. **Clean up** with `sudo bash cleanup-inherited-box.sh`, or roll back to your snapshot.

## Success criteria
- Every planted issue found, with **why it's dangerous** in one line.
- Each one fixed, and **verified** with the same command that found it.
- `RESULTS.md` filled in, with screenshots (account details and secrets kept out).

## What this proves
That I can investigate an unfamiliar, possibly compromised Linux system methodically: users, privileges, files, packages and services, and explain each risk in plain language.
