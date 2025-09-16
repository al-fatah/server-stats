#!/usr/bin/env bash
# server-stats.sh — quick server performance snapshot
# Works on most Linux systems with standard tools: awk, ps, df, free, uptime, who, lastb (optional)

set -euo pipefail

# ---------- helpers ----------
have() { command -v "$1" >/dev/null 2>&1; }

hr() { printf '%*s\n' "${COLUMNS:-80}" '' | tr ' ' '-'; }

title() { echo; hr; echo "$1"; hr; }

# ---------- CPU usage (delta over ~1 second from /proc/stat) ----------
cpu_usage() {
  # read first sample
  read -r cpu user nice system idle iowait irq softirq steal guest guest_nice < /proc/stat
  total1=$((user+nice+system+idle+iowait+irq+softirq+steal))
  idle1=$((idle+iowait))
  sleep 1
  # second sample
  read -r cpu user nice system idle iowait irq softirq steal guest guest_nice < /proc/stat
  total2=$((user+nice+system+idle+iowait+irq+softirq+steal))
  idle2=$((idle+iowait))
  dt=$((total2-total1))
  didle=$((idle2-idle1))
  # usage %
  if [ "$dt" -gt 0 ]; then
    # scale to 1 decimal using awk
    awk -v busy="$((dt-didle))" -v tot="$dt" 'BEGIN { printf("%.1f%%\n", (busy*100.0)/tot) }'
  else
    echo "N/A"
  fi
}

# ---------- Memory usage (from /proc/meminfo) ----------
mem_usage() {
  awk '
    /MemTotal:/     { total=$2 } 
    /MemAvailable:/ { avail=$2 }
    END {
      used=total-avail
      pct=used*100/total
      # Convert KiB to GiB with 1 decimal
      printf "Used: %.1f GiB  Free: %.1f GiB  Total: %.1f GiB  (%.1f%% used)\n",
             used/1024/1024, avail/1024/1024, total/1024/1024, pct
    }
  ' /proc/meminfo
}

# ---------- Disk usage (aggregate of all mounted filesystems) ----------
disk_usage() {
  if have df && df -Pk --total >/dev/null 2>&1; then
    # GNU df provides a convenient --total line
    df -Pk --total | awk '
      /total$/ {
        total=$2; used=$3; avail=$4; pct=$5
        printf "Used: %.1f GiB  Free: %.1f GiB  Total: %.1f GiB  (%s used)\n",
               used/1024/1024, avail/1024/1024, total/1024/1024, pct
      }'
  else
    # Fallback: sum all non-temp mounts
    df -Pk | awk 'NR>1 && $6!~/^\/(proc|sys|run|dev|var\/tmp|tmp)$/ {t+=$2; u+=$3; a+=$4}
      END {
        if (t==0) { print "N/A"; exit }
        pct=int(u*100/t)"%"
        printf "Used: %.1f GiB  Free: %.1f GiB  Total: %.1f GiB  (%s used)\n",
               u/1024/1024, a/1024/1024, t/1024/1024, pct
      }'
  fi
}

# ---------- Top processes ----------
top5_cpu() {
  ps -eo pid,comm,%cpu,%mem --sort=-%cpu | awk 'NR==1 || NR<=6 {printf "%-8s %-25s %6s %6s\n",$1,$2,$3,$4}'
}
top5_mem() {
  ps -eo pid,comm,%mem,%cpu --sort=-%mem | awk 'NR==1 || NR<=6 {printf "%-8s %-25s %6s %6s\n",$1,$2,$3,$4}'
}

# ---------- Stretch: OS, uptime, load, users, failed logins ----------
os_info() {
  if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "${PRETTY_NAME:-Unknown}"
  else
    uname -a
  fi
}

uptime_info() {
  if have uptime; then
    # Show human friendly and raw load averages
    printf "%s\n" "$(uptime -p 2>/dev/null || true)"
    printf "Load averages (1m,5m,15m): %s\n" "$(uptime | awk -F'load average: ' '{print $2}')"
  else
    echo "uptime not available"
  fi
}

logged_in_users() {
  if have who; then
    who | awk '{printf "%-12s %-16s %-20s\n",$1,$2,$3" "$4}'
  else
    echo "who not available"
  fi
}

failed_logins() {
  if have lastb && [ -r /var/log/btmp ]; then
    echo "(showing recent failed login attempts)"
    # Limit for brevity; adjust as needed
    lastb -a | head -n 10 || true
  else
    echo "Failed login data unavailable (need 'lastb' and readable /var/log/btmp)."
  fi
}

# ---------- Output ----------
title "BASIC SERVER PERFORMANCE STATS"

echo "Hostname: $(hostname)"
echo "Time:     $(date)"
echo "OS:       $(os_info)"

title "CPU USAGE (overall)"
printf "Total CPU usage: %s\n" "$(cpu_usage)"

title "MEMORY USAGE"
mem_usage

title "DISK USAGE (aggregate)"
disk_usage

title "TOP 5 PROCESSES BY CPU"
printf "%-8s %-25s %6s %6s\n" "PID" "COMMAND" "%CPU" "%MEM"
top5_cpu

title "TOP 5 PROCESSES BY MEMORY"
printf "%-8s %-25s %6s %6s\n" "PID" "COMMAND" "%MEM" "%CPU"
top5_mem

title "UPTIME & LOAD"
uptime_info

title "LOGGED-IN USERS"
logged_in_users

title "FAILED LOGIN ATTEMPTS"
failed_logins

echo
