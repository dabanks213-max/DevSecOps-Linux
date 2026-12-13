#!/bin/bash
# svc-check.sh — report whether critical services are active.
# Lesson: keep the is-active check INSIDE the loop, or it only
# ever reports on the last service in the array (loop-scope bug).
set -euo pipefail

services=(sshd chronyd firewalld)

for svc in "${services[@]}"; do
    if systemctl is-active --quiet "$svc"; then
        echo "[OK]   $svc is active"
    else
        echo "[DOWN] $svc is NOT active"
    fi
done
