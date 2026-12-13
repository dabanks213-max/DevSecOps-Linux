#!/bin/bash
# setup-baseline.sh — seeds a throwaway RHEL 10 VM with misconfigurations and
# footholds for the "Secure the Baseline" end-of-module lab.
#
#   RUN AS ROOT, ON A SNAPSHOTTED THROWAWAY VM ONLY.
#   Don't study it first — run it, then investigate with
#   end-of-module-lab/README.md and fill in RESULTS.md.
#
# Nothing here is actually harmful (the "backdoor" just sleeps; the SSH and
# SELinux changes only LOOSEN the box, they won't lock you out) — but it is
# deliberately insecure, so keep it off anything real.
set -uo pipefail   # intentionally NOT -e: push through minor failures

[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo -i)."; exit 1; }
echo "[*] Seeding baseline-01 ..."

### 1. Users & sudo ---------------------------------------------------------
# rogue second UID-0 account
useradd -o -u 0 -g 0 -M -d /root -s /bin/bash backupsvc 2>/dev/null || true
echo 'backupsvc:Changeme123!' | chpasswd
# NOPASSWD sudo for everything
useradd -m operator 2>/dev/null || true
printf 'operator ALL=(ALL) NOPASSWD: ALL\n' > /etc/sudoers.d/90-ops
# sudo scoped to shell-capable tools (really full root)
useradd -m deploy 2>/dev/null || true
printf 'deploy ALL=(ALL) /usr/bin/less, /usr/bin/vi\n' > /etc/sudoers.d/91-deploy
chmod 440 /etc/sudoers.d/90-ops /etc/sudoers.d/91-deploy

### 2. Permissions ----------------------------------------------------------
# SUID shell hidden in /tmp
cp /bin/bash /tmp/.sysupdate && chmod 4755 /tmp/.sysupdate
# world-writable script
printf '#!/bin/bash\necho deploy\n' > /opt/deploy.sh && chmod 0777 /opt/deploy.sh

### 3. Package / supply-chain ----------------------------------------------
cat > /etc/yum.repos.d/internal-tools.repo <<'EOF'
[internal-tools]
name=Internal Tools
baseurl=http://repo.internal.example/tools/
enabled=1
gpgcheck=0
EOF

### 4. Persistence ----------------------------------------------------------
# malicious-looking systemd unit (benign ExecStart — it only sleeps)
cat > /etc/systemd/system/sys-health.service <<'EOF'
[Unit]
Description=System Health Helper

[Service]
Type=simple
User=root
ExecStart=/bin/bash -c 'while true; do sleep 3600; done'
Restart=always

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now sys-health.service 2>/dev/null || true
# cron persistence
printf '*/10 * * * * root /opt/deploy.sh >/dev/null 2>&1\n' > /etc/cron.d/0cleanup

### 5. SSH (loosened — will NOT lock you out) ------------------------------
mkdir -p /etc/ssh/sshd_config.d
cat > /etc/ssh/sshd_config.d/99-insecure.conf <<'EOF'
PermitRootLogin yes
PasswordAuthentication yes
EOF
systemctl reload sshd 2>/dev/null || systemctl restart sshd 2>/dev/null || true

### 6. SELinux (set permissive) --------------------------------------------
setenforce 0 2>/dev/null || true
sed -i 's/^SELINUX=enforcing/SELINUX=permissive/' /etc/selinux/config 2>/dev/null || true

### 7. Logging & time ------------------------------------------------------
# make the journal volatile (lost on reboot)
rm -rf /var/log/journal 2>/dev/null || true
sed -i 's/^#\?Storage=.*/Storage=volatile/' /etc/systemd/journald.conf 2>/dev/null || true
systemctl restart systemd-journald 2>/dev/null || true
# kill time sync
systemctl disable --now chronyd 2>/dev/null || true

echo "[*] Done. baseline-01 is now suitably messy."
echo "[*] Investigate with end-of-module-lab/README.md. Good hunting."
