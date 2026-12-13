#!/bin/bash
# auth-watch.sh — rank source IPs of failed SSH logins.
# Usage: sudo ./auth-watch.sh [LOGFILE]   (default: /var/log/secure)
#
# Lessons lived:
#   - escape the dots in the IP regex (\.), they are not commas
#   - sort BEFORE uniq -c: uniq only collapses ADJACENT duplicates,
#     so unsorted input miscounts. Then sort -rn to rank highest first.
set -euo pipefail

LOG="${1:-/var/log/secure}"

echo "Top failed-login source IPs:"
grep "Failed password" "$LOG" \
  | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' \
  | sort \
  | uniq -c \
  | sort -rn \
  | head
