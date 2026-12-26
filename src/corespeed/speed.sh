#!/bin/bash
# 管处理器速度的小驱动 CoreSpeed：开机时装入，套用选好的设置。由系统运行，不用理它
#   boot 开机时    set "名字=值 ..." 装入并套用    keep "名字=值 ..." 以后每次开机都这样用
PATH=/usr/bin:/bin:/usr/sbin:/sbin; LC_ALL=en_US.UTF-8; export PATH LC_ALL
D=/Library/NullMoth/corespeed; ID=local.y9000p.corespeed
ME=$(sysctl -n kern.bootsessionuuid 2>/dev/null)
log()   { printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$D/log"; }
there() { sysctl -n debug.corespeed.on >/dev/null 2>&1; }
load() {   # 出过几次事就不再装：上次装入以后电脑没有正常关机，算一次
  local n
  there && return 0
  [ ! -e "$D/off" ] || { echo "switched off"; return 1; }
  if [ -s "$D/trying" ] && [ "$(cat "$D/trying")" != "$ME" ]; then
    n=$(cat "$D/strikes" 2>/dev/null); case "$n" in ''|*[!0-9]*) n=0;; esac; n=$((n + 1)); echo "$n" > "$D/strikes"; log "the last start with it did not end well: $n"
    if [ "$n" -ge "$1" ]; then : > "$D/off"; rm -f "$D/trying"; sync; log "not used any more"; echo "switched off"; return 1; fi
  fi
  printf '%s\n' "$ME" > "$D/trying"; sync
  kmutil load -b "$ID" 2>&1; there || kextload -b "$ID" 2>&1
  there && { log "loaded"; return 0; }
  rm -f "$D/trying"; log "it does not load"; echo "it does not load"; return 1
}
known() { printf '%s\n' "$1" | grep -Eq '^(debug\.corespeed\.(hook|on|own|epp_fast|epp_slow|floor|full)|machdep\.xcpm\.[a-z_0-9]+)=-?[0-9]{1,5}$' || { echo "not allowed: $1"; return 1; }; }   # 只认这几个名字
use() {
  local x r=0; set -f
  for x in $1; do known "$x" && sysctl "$x" 2>&1 || r=1; done
  set +f; return "$r"
}
needs() { case "$1" in *debug.corespeed.*) return 0;; esac; return 1; }
case "$1" in
boot)
  [ -s "$D/use" ] || exit 0
  x=$(head -n 1 "$D/use"); trap 'rm -f "$D/trying"; exit 0' TERM INT HUP   # 正常关机、重启
  if needs "$x"; then   # 刚开机的时候系统可能还没准备好，多等几次
    n=0; while ! load 2 > "$D/last" 2>&1; do n=$((n + 1)); [ "$n" -lt 10 ] && [ ! -e "$D/off" ] || exit 0; sleep 3; done
  fi
  use "$x" >> "$D/last" 2>&1 && log "in use: $x" || log "not all of it: $x"
  sleep 90 & wait $!; rm -f "$D/trying" "$D/strikes";;
set)
  if needs "$2"; then load 1 || exit 1; fi; use "$2";;
keep)
  set -f; for x in $2; do known "$x" || exit 1; done; set +f
  if [ -n "$2" ]; then printf '%s\n' "$2" > "$D/use.new" && mv -f "$D/use.new" "$D/use"; else rm -f "$D/use"; fi; sync; log "kept: ${2:-nothing}";;
esac
