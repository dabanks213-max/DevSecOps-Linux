#!/bin/bash
# ============================================================
# Cleanup for the Module 2 Mid-Module Integration Lab
# Run as: sudo bash cleanup-inherited-box.sh
# Removes everything the seed script created.
# ============================================================

echo "[*] Cleaning up the inherited-box scenario..."

# Issue 4: stop, disable, remove the persistence service
systemctl disable --now sys-telemetry.service 2>/dev/null || true
rm -f /etc/systemd/system/sys-telemetry.service
systemctl daemon-reload

# Issue 1: remove the hidden UID-0 account
# -f is required: UID 0 is "in use" by every root process, so plain userdel refuses
userdel -f backupsvc 2>/dev/null || true

# Issue 2: remove the over-broad sudoers rule
rm -f /etc/sudoers.d/twong-admin

# Issue 3: remove the SUID shell
rm -f /usr/local/bin/.cache-helper

# Issue 5: remove the insecure repo
rm -f /etc/yum.repos.d/internal-tools.repo

# Issue 6 & 7: remove the loose files/dirs
rm -rf /opt/appconfig /opt/shared
rm -f /usr/local/bin/healthcheck.sh

# Background-noise users
userdel -r jmiller 2>/dev/null || true
userdel -r twong   2>/dev/null || true
userdel webapp     2>/dev/null || true

echo "[*] Cleanup complete."
