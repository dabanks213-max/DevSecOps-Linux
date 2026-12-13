#!/bin/bash
# ============================================================
# Module 2 Mid-Module Integration Lab — "The Inherited Box"
# ============================================================
# SCENARIO: You've just taken over administration of this server
# from someone who left the company. Security suspects it may have
# been tampered with. Your job: investigate and find everything
# wrong, using the skills from Lessons 1-5.
#
# This script SETS UP the scenario. Run it ONCE as:
#     sudo bash seed-inherited-box.sh
#
# Then investigate WITHOUT re-reading this script. Try to find
# every issue on your own first. The answer key is separate.
#
# Everything here is contained and reversible. A cleanup script
# is provided separately.
# ============================================================

set -e
echo "[*] Setting up the inherited-box scenario..."

# --- Create some normal-looking users (background noise) ---
useradd -m -s /bin/bash jmiller 2>/dev/null || true
useradd -m -s /bin/bash twong   2>/dev/null || true
useradd -r -s /sbin/nologin webapp 2>/dev/null || true

# --- Issue 1: a second account with UID 0 (hidden root) ---
useradd -o -u 0 -g 0 -s /bin/bash -M backupsvc 2>/dev/null || true

# --- Issue 2: an over-broad sudoers rule ---
echo 'twong ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/twong-admin
chmod 440 /etc/sudoers.d/twong-admin

# --- Issue 3: a SUID root shell in a location that honors SUID ---
cp /bin/bash /usr/local/bin/.cache-helper
chmod 4755 /usr/local/bin/.cache-helper

# --- Issue 4: a persistence service with an innocent name ---
cat > /etc/systemd/system/sys-telemetry.service <<'UNIT'
[Unit]
Description=System Telemetry Collector
[Service]
Type=simple
ExecStart=/bin/bash -c 'while true; do sleep 3600; done'
Restart=always
User=root
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now sys-telemetry.service 2>/dev/null || true

# --- Issue 5: a repo that skips signature verification ---
cat > /etc/yum.repos.d/internal-tools.repo <<'REPO'
[internal-tools]
name=Internal Tools Mirror
baseurl=http://mirror.internal.example.com/tools/
enabled=1
gpgcheck=0
REPO

# --- Issue 6: a world-writable sensitive config + a loose directory ---
mkdir -p /opt/appconfig
echo "db_password=changeme123" > /opt/appconfig/settings.conf
chmod 666 /opt/appconfig/settings.conf          # world-writable secret
mkdir -p /opt/shared
chmod 777 /opt/shared                            # world-writable, NO sticky bit

# --- Issue 7: a world-writable cron-style script owned by root ---
cat > /usr/local/bin/healthcheck.sh <<'SH'
#!/bin/bash
echo "ok"
SH
chmod 777 /usr/local/bin/healthcheck.sh          # anyone can rewrite a root-run script

echo "[*] Setup complete. The box is ready for your investigation."
echo "[*] Do NOT re-read the seed script. Start hunting."
