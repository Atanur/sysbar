/// The fixed script run on a remote machine (`ssh host sh -s`, script on standard input). Nothing
/// is installed there and nothing user-supplied is ever interpolated into it. It prints
/// `key=value` lines that `RemoteMetricsParser` reads; byte counters are cumulative so the app can
/// compute rates from two samples.
///
/// Commands that might read standard input are given `</dev/null`, because `sh -s` reads the rest
/// of the script from the same stream.
public enum RemoteScript {
    public static let source = #"""
    LC_ALL=C
    export LC_ALL
    pick() {
      printf '%s\n' "$1" | sort -k1,1nr | head -n 8
      printf '%s\n' "$1" | sort -k2,2nr | head -n 8
    }
    os=$(uname -s </dev/null)
    echo "os=$os"
    if [ "$os" = "Linux" ]; then
      echo "cores=$(getconf _NPROCESSORS_ONLN </dev/null 2>/dev/null)"
      awk 'NR==1 {printf "cpu=%.0f %.0f %.0f %.0f %.0f %.0f %.0f %.0f\n", $2, $3, $4, $5, $6, $7, $8, $9}' /proc/stat
      awk '/^MemTotal:/ {t=$2} /^MemAvailable:/ {a=$2} END {print "mem=" t, a}' /proc/meminfo
      awk '{print "load=" $1, $2, $3}' /proc/loadavg
      awk '{print "uptime=" $1}' /proc/uptime
      awk -F'[: ]+' 'NR>2 && $2!="lo" && $2 !~ /^(docker|veth|br-|virbr|cni|flannel|cali)/ {rx+=$3; tx+=$11} END {printf "net=%.0f %.0f\n", rx, tx}' /proc/net/dev
      df -Pk / </dev/null 2>/dev/null | awk 'NR==2 {printf "space=%.0f %.0f\n", $4*1024, $2*1024}'
      awk '$3 ~ /^(sd[a-z]+|vd[a-z]+|xvd[a-z]+|nvme[0-9]+n[0-9]+|mmcblk[0-9]+)$/ {r+=$6; w+=$10} END {printf "disk=%.0f %.0f\n", r*512, w*512}' /proc/diskstats
      if command -v nvidia-smi >/dev/null 2>&1; then
        nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits </dev/null 2>/dev/null | head -n 1 | awk '{print "gpu=" $1}'
      fi
      if ! command -v nvidia-smi >/dev/null 2>&1; then
        for d in /sys/class/drm/card*/device/gpu_busy_percent; do
          if [ -r "$d" ]; then echo "gpu=$(cat "$d" 2>/dev/null)"; break; fi
        done
      fi
      groups=$(ps -eo pcpu=,rss=,comm= </dev/null 2>/dev/null | awk '
        { c = $1; m = $2; sub(/^[ ]*[^ ]+[ ]+[^ ]+[ ]+/, ""); cpu[$0] += c; mem[$0] += m }
        END { for (n in cpu) if (cpu[n] > 0 || mem[n] > 0) printf "%.1f %.0f %s\n", cpu[n], mem[n], n }')
      pick "$groups" | awk 'NF && !seen[$0]++' | sed 's/^/proc=/'
      # Cumulative TCP bytes of each connection that leaves the machine, keyed by its socket. Only root
      # sees every process's sockets, so others get no Net column rather than a partial one.
      if [ "$(id -u)" = 0 ] && command -v ss >/dev/null 2>&1; then
        io=$(ss -tinpeH state established </dev/null 2>/dev/null | awk '
          /^[^ \t]/ { key = ""; if ($4 ~ /^(127\.|\[::1\]|\[::ffff:127\.)/) next
            if (match($0, /users:\(\("[^"]*"/)) name = substr($0, RSTART + 9, RLENGTH - 10); else next
            if (match($0, /ino:[0-9]+/)) key = substr($0, RSTART + 4, RLENGTH - 4)
            next }
          key != "" { rx = 0; tx = 0
            if (match($0, /bytes_received:[0-9]+/)) rx = substr($0, RSTART + 15, RLENGTH - 15)
            if (match($0, /bytes_acked:[0-9]+/)) tx = substr($0, RSTART + 12, RLENGTH - 12)
            print "pnet=" key, rx, tx, name; key = "" }')
        printf '%s\n' "$io"
        awk '{printf "clock=%.0f\n", $1 * 1e9}' /proc/uptime
        # CPU and memory of every app with such counters, so the table can sort by them.
        { printf '%s\n' "$io"; echo '--'; printf '%s\n' "$groups"; } | awk '
          $0 == "--" { s = 1; next }
          s == 0 { sub(/^[^ ]+ [^ ]+ [^ ]+ /, ""); counted[$0] = 1; next }
          { n = $0; sub(/^[^ ]+ [^ ]+ /, "", n); if (n in counted) print "ioproc=" $0 }'
      fi
      t=""
      for h in /sys/class/hwmon/hwmon*; do
        case "$(cat "$h/name" 2>/dev/null)" in
          coretemp|k10temp|zenpower|cpu_thermal|cpu-thermal|soc_thermal)
            t=$(cat "$h"/temp*_input 2>/dev/null | sort -n | tail -n 1); break ;;
        esac
      done
      if [ -z "$t" ]; then
        for z in /sys/class/thermal/thermal_zone*; do
          case "$(cat "$z/type" 2>/dev/null)" in
            x86_pkg_temp|cpu*|soc*|*cpu-thermal*) t=$(cat "$z/temp" 2>/dev/null); break ;;
          esac
        done
      fi
      if [ -n "$t" ]; then echo "temp=$t"; fi
    elif [ "$os" = "Darwin" ]; then
      echo "cores=$(sysctl -n hw.logicalcpu </dev/null)"
      t=$(top -l 2 -s 1 -n 4000 -stats pid,cpu,mem </dev/null 2>/dev/null)
      printf '%s\n' "$t" | grep '^CPU usage' | tail -n 1 | sed 's/^/cpuline=/'
      echo "memtotal=$(sysctl -n hw.memsize </dev/null)"
      vm_stat </dev/null | sed 's/^/vm=/'
      echo "load=$(sysctl -n vm.loadavg </dev/null | tr -d '{}')"
      echo "boottime=$(sysctl -n kern.boottime </dev/null | sed 's/^{ sec = \([0-9]*\),.*/\1/')"
      echo "now=$(date +%s)"
      # Chip power in mW (CPU, GPU, ANE) needs root; only read when sudo works without a password.
      pw=$(sudo -n powermetrics --samplers cpu_power -i 300 -n 1 </dev/null 2>/dev/null | awk '/^CPU Power:/ {c=$3} /^GPU Power:/ {g=$3} /^ANE Power:/ {a=$3} END {if (c != "") print c, g + 0, a + 0}')
      if [ -n "$pw" ]; then echo "power=$pw"; fi
      # The battery's registry entry as a base64 property list; absent on a Mac without a battery.
      bat=$(ioreg -arn AppleSmartBattery </dev/null 2>/dev/null | base64 | tr -d '\n')
      if [ -n "$bat" ]; then echo "battery=$bat"; fi
      # Disk bytes read and written, summed over the storage drivers; GPU load from the accelerator. Neither needs root.
      ioreg -rd1 -c IOBlockStorageDriver -w0 </dev/null 2>/dev/null | grep -o '"Bytes (Read)"=[0-9]*\|"Bytes (Write)"=[0-9]*' | awk -F= '/Read/ {r+=$2} /Write/ {w+=$2} END {printf "disk=%.0f %.0f\n", r, w}'
      # Room left on the data volume, as This Mac counts it: what macOS can free on its own is included.
      # Foundation is reached through the built-in osascript; `df` reads lower, so it is only the fallback.
      space=$(osascript -l JavaScript -e 'ObjC.import("Foundation"); var u = $.NSURL.fileURLWithPath("/System/Volumes/Data"); function g(k) { var r = Ref(); return u.getResourceValueForKeyError(r, k, null) && r[0] ? ObjC.unwrap(r[0]) : 0 } g($.NSURLVolumeAvailableCapacityForImportantUsageKey) + " " + g($.NSURLVolumeTotalCapacityKey)' </dev/null 2>/dev/null)
      case "$space" in
        [1-9]*" "[1-9]*) echo "space=$space" ;;
        *) df -Pk /System/Volumes/Data </dev/null 2>/dev/null | awk 'NR==2 {printf "space=%.0f %.0f df\n", $4*1024, $2*1024}' ;;
      esac
      ioreg -r -d1 -c IOAccelerator -w0 </dev/null 2>/dev/null | grep -o '"Device Utilization %"=[0-9]*' | head -n 1 | awk -F= '{print "gpu=" $2}'
      netstat -ibn </dev/null | awk '$1 ~ /^en[0-9]+$/ && $3 ~ /^<Link/ {rx+=$(NF-4); tx+=$(NF-1)} END {printf "net=%.0f %.0f\n", rx, tx}'
      # "<pid> <app>": helpers fold into their app.
      apps=$(ps -Ao pid=,comm= </dev/null 2>/dev/null | awk '{ p = $1; sub(/^[ ]*[0-9]+[ ]+/, ""); n = $0
        if (match(n, /[^\/]*\.app\//)) n = substr(n, RSTART, RLENGTH - 5)
        else { sub(/ +-.*/, "", n); if (n !~ /^\//) sub(/ .*/, "", n); sub(/:$/, "", n); sub(/.*\//, "", n) }
        print p, n }')
      groups=$({ printf '%s\n' "$apps"; echo '--'; printf '%s\n' "$t" | awk '/^PID/ {n++; next} n == 2'; } | awk '
        $0 == "--" { s = 1; next }
        s == 0 { p = $1; sub(/^[^ ]+ /, ""); app[p] = $0; next }
        NF >= 3 && ($1 in app) { m = $3; sub(/[+-]$/, "", m); u = substr(m, length(m)); v = substr(m, 1, length(m) - 1) + 0
          k = (u == "K") ? v : ((u == "M") ? v * 1024 : ((u == "G") ? v * 1048576 : ((u == "T") ? v * 1073741824 : v / 1024)))
          cpu[app[$1]] += $2; mem[app[$1]] += k }
        END { for (n in cpu) if (cpu[n] > 0 || mem[n] > 0) printf "%.1f %.0f %s\n", cpu[n], mem[n], n }')
      pick "$groups" | awk 'NF && !seen[$0]++' | sed 's/^/proc=/'
      # Cumulative network bytes and GPU time per process; neither needs root. nettop's process
      # column is "name.pid", followed by two empty columns. GPU time is in the accelerator's client entries.
      io=$({ printf '%s\n' "$apps"; echo '--'
        nettop -P -L 1 -x -n -t external </dev/null 2>/dev/null | awk -F, '{ for (i = 1; i + 4 <= NF; i++)
          if ($i ~ /\.[0-9]+$/ && $(i+1) == "" && $(i+2) == "" && $(i+3) ~ /^[0-9]+$/) { p = $i; sub(/.*\./, "", p); print "pnet", p, $(i+3), $(i+4); break } }'
        ioreg -r -c IOAccelerator -l -w0 </dev/null 2>/dev/null | awk '
          function flush() { if (pid != "" && seen) total[pid] += ns; pid = ""; seen = 0; ns = 0 }
          /\+-o / { flush() }
          /"IOUserClientCreator" = "pid [0-9]+/ { pid = $0; sub(/.*"pid /, "", pid); sub(/[^0-9].*/, "", pid) }
          /"AppUsage" = / { seen = 1; line = $0
            while (match(line, /"accumulatedGPUTime"=[0-9]+/)) { ns += substr(line, RSTART + 21, RLENGTH - 21); line = substr(line, RSTART + RLENGTH) } }
          END { flush(); for (p in total) printf "pgpu %s %.0f\n", p, total[p] }'
      } | awk '
        $0 == "--" { s = 1; next }
        s == 0 { p = $1; sub(/^[^ ]+ /, ""); app[p] = $0; next }
        $2 in app { if ($1 == "pnet") print "pnet=" $2, $3, $4, app[$2]; else print "pgpu=" $2, $3, app[$2] }')
      printf '%s\n' "$io"
      # This machine's clock at that reading, so rates do not depend on how long the reply takes.
      perl -MTime::HiRes=clock_gettime,CLOCK_MONOTONIC -e 'printf "clock=%.0f\n", clock_gettime(CLOCK_MONOTONIC) * 1e9' </dev/null 2>/dev/null
      # CPU and memory of every app with such counters, so the table can sort by them.
      { printf '%s\n' "$io"; echo '--'; printf '%s\n' "$groups"; } | awk '
        $0 == "--" { s = 1; next }
        s == 0 { if (/^pnet=/) sub(/^[^ ]+ [^ ]+ [^ ]+ /, ""); else sub(/^[^ ]+ [^ ]+ /, ""); counted[$0] = 1; next }
        { n = $0; sub(/^[^ ]+ [^ ]+ /, "", n); if (n in counted) print "ioproc=" $0 }'
    fi
    """#
}
