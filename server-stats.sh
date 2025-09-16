#!/usr/bin/env bash
# server-stats.sh — combined lightweight + portable server stats

set -euo pipefail

have() { command -v "$1" >/dev/null 2>&1; }

banner() {  # pretty section headers like your style
  local txt="$1" line
  line=$(printf '%*s' "${#txt}" '' | tr ' ' '#')
  echo "$line"
  echo "$txt"
  echo "$line"
}

# ---------- CPU usage (delta from /proc/stat over ~1s) ----------
cpu_usage_pct() {
  # sample 1
  read -r _ u1 n1 s1 i1 w1 q1 sq1 st1 _ _ < /proc/stat
  t1=$((u1+n1+s1+i1+w1+q1+sq1+st1))
  idle1=$((i1+w1))
  sleep 1
  # sample 2
  read -r _ u2 n2 s2 i2 w2 q2 sq2 st2 _ _ < /proc/stat
  t2=$((u2+n2+s2+i2+w2+q2+sq2+st2))
  idle2=$((i2+w2))
  dt=$((t2 - t1))
  didle=$((idle2 - idle1))
  if [ "$dt" -gt 0 ]; then
    awk -v busy="$((dt-didle))" -v tot="$dt" 'BEGIN{printf("Usage: %.1f%%\n",(busy*100.0)/tot)}'
  else
    echo "Usage: N/A"
  fi
}

# ---------- Memory (from /proc/meminfo) ----------
mem_stats() {
  awk '
    /MemTotal:/     { t=$2 }
    /MemAvailable:/ { a=$2 }
    END {
      used=t-a; free=a;
      printf "Total: %.1fGi\nUsed:  %.1fGi (%.2f%%)\nFree:  %.1fGi (%.2f%%)\n",
             t/1024/1024, used/1024/1024, used*100/t, free/1024/1024, free*100/t
    }' /proc/meminfo
}

# ---------- Disk (aggregate), GNU df preferred, fallback sums ----------
disk_stats() {
  if have df && df -Pk --total >/dev/null 2>&1; then
    df -Pk --total | awk '
      /total$/ {
        t=$2; u=$3; f=$4; pu=u*100/t; pf=f*100/t
        printf "Total: %.1fGi\nUsed:  %.1fGi (%.2f%%)\nFree:  %.1fGi (%.2f%%)\n",
               t/1024/1024, u/1024/1024, pu, f/1024/1024, pf
      }'
  else
    df -Pk | awk '
      NR>1 && $6!~/^\/(proc|sys|run|dev|var\/tmp|tmp)$/ { T+=$2; U+=$3; F+=$4 }
      END {
        if (T==0) { print "Total: N/A\nUsed:  N/A\nFree:  N/A"; exit }
        printf "Total: %.1fGi\nUsed:  %.1fGi (%.2f%%)\nFree:  %.1fGi (%.2f%%)\n",
               T/1024/1024, U/1024/1024, U*100/T, F/1024/1024, F*100/T
      }'
  fi
}

# ---------- Top processes ----------
top5_by_cpu() {
  # PID, COMMAND, %CPU, %MEM
  ps -eo pid,comm,%cpu,%mem --sort=-%cpu | awk 'NR==1{printf "%-8s %-25s %6s %6s\n","PID","COMMAND","%CPU","%MEM"; next} NR<=6{printf "%-8s %-25s %6s %6s\n",$1,$2,$3,$4}'
}
top5_by_mem() {
  ps -eo pid,comm,%mem,%cpu --sort=-%mem | awk 'NR==1{printf "%-8s %-25s %6s %6s\n","PID","COMMAND","%MEM","%CPU"; next} NR<=6{printf "%-8s %-25s %6s %6s\n",$1,$2,$3,$4}'
}

# ---------- Stretch: OS, uptime/load, users, failed logins ----------
os_info() {
  if [ -r /etc/os-release ]; then . /etc/os-release; echo "${PRETTY_NAME:-Unknown}"; else uname -a; fi
}
uptime_block() {
  uptime 2>/dev/null || echo "uptime not available"
}
users_block() {
  if have who; then who | awk '{printf "%-12s %-16s %-20s\n",$1,$2,$3" "$4}'; else echo "who not available"; fi
}
failed_logins_block() {
  if have lastb && [ -r /var/log/btmp ]; then
    lastb -a | head -n 10 || true
  else
    echo "Unavailable (need 'lastb' and readable /var/log/btmp)."
  fi
}

# ================= Output =================
banner "System Uptime Info"
uptime_block
echo

banner "OS Version"
os_info
echo

banner "Total CPU Usage"
cpu_usage_pct
echo

banner "Total Memory Usage"
mem_stats
echo

banner "Total Disk Usage (aggregate)"
disk_stats
echo

banner "Top 5 Processes by Memory Usage"
top5_by_mem
echo

banner "Top 5 Processes by CPU Usage"
top5_by_cpu
echo

banner "Logged-in Users"
users_block
echo

banner "Recent Failed Login Attempts"
failed_logins_block
echo

