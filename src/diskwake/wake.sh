#!/bin/bash
# 硬盘的小驱动 DiskWake：开机时装入并打开。由系统运行，不用理它
#   boot 开机时    on、off 打开、关上    poke、nopoke 备用的办法：不停地轻读一下硬盘    keep kext|poke|none 以后每次开机用哪个
PATH=/usr/bin:/bin:/usr/sbin:/sbin; LC_ALL=en_US.UTF-8; export PATH LC_ALL
D=/Library/NullMoth/diskwake; ID=local.y9000p.diskwake; PLIST="/Library/LaunchDaemons/$ID.plist"
ME=$(sysctl -n kern.bootsessionuuid 2>/dev/null)
log()   { printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$D/log"; }
there() { sysctl -n debug.diskwake.on >/dev/null 2>&1; }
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
blamed() {   # 用上它以后，有没有哪份死机记录写着是它引起的
  local l; l=$(find /Library/Logs/DiagnosticReports -maxdepth 2 -type f -name '*.panic' -newer "$D/use" 2>/dev/null | head -n 20); [ -n "$l" ] || return 1
  printf '%s\n' "$l" | tr '\n' '\0' | xargs -0 perl -0777 -ne 'BEGIN {$x = 1} $x = 0 if /Extensions in backtrace:(.*?)(?:last started|last loaded|loaded kexts|Process name|$)/s && $1 =~ /y9000p\.diskwake/; END {$? = $x}' && { : > "$D/off"; log "a report of a crash names it: not used any more"; return 0; }; return 1
}
turn()  { sysctl "debug.diskwake.on=$1" 2>&1; [ "$(sysctl -n debug.diskwake.on 2>/dev/null)" = "$1" ]; }
quiet() { [ ! -s "$D/poke.pid" ] || { kill "$(cat "$D/poke.pid")" 2>/dev/null; rm -f "$D/poke.pid"; }; return 0; }
case "$1" in
boot)
  case "$(cat "$D/use" 2>/dev/null)" in
  kext)
    ! blamed || exit 0
    trap 'rm -f "$D/trying"; exit 0' TERM INT HUP   # 正常关机、重启
    n=0; while ! load 2 > "$D/last" 2>&1; do n=$((n + 1)); [ "$n" -lt 10 ] && [ ! -e "$D/off" ] || exit 0; sleep 3; done   # 刚开机的时候系统可能还没准备好，多等几次
    turn 1 >> "$D/last" 2>&1 && log "on" || log "it does not switch on"
    sleep 90 & wait $!; rm -f "$D/trying" "$D/strikes"
    ! blamed || turn 0 >> "$D/last" 2>&1;;   # 死机记录有时候开机以后才写出来
  poke) exec "$D/disktest" poke "$D/disk.bin";;
  esac;;
on)     load 1 && turn 1;;
off)    there || exit 0; turn 0;;
load)   load 1;;
poke)   quiet; "$D/disktest" poke "$D/disk.bin" >/dev/null 2>&1 & echo $! > "$D/poke.pid"; sleep 1; kill -0 "$!" 2>/dev/null;;
nopoke) quiet;;
keep)
  case "$2" in kext|poke) printf '%s\n' "$2" > "$D/use.new" && mv -f "$D/use.new" "$D/use" || exit 1;; none) rm -f "$D/use";; *) exit 1;; esac
  sync; log "kept: $2"; rm -f "$D/trying"
  if [ "$2" = poke ]; then quiet; launchctl bootout "system/$ID" >/dev/null 2>&1; launchctl bootstrap system "$PLIST" 2>&1 || launchctl load "$PLIST" 2>&1; fi;;
*) exit 1;;
esac
