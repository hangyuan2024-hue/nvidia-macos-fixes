#!/bin/bash
# 改了显卡驱动以后的自动守护（开机时由系统运行，不用理它）：
# 驱动没起来、进不了桌面，或者系统的画面程序崩溃，就把这次改的全部换回去，再重启一次。确认正常以后它会把自己删掉。
PATH=/usr/bin:/bin:/usr/sbin:/sbin; LC_ALL=en_US.UTF-8; export PATH LC_ALL
S=/Library/NullMoth/repair/all; BK="$S/backup"; FLAG=/Users/Shared/.nvall; NAME=local.nvall.guard; ME="/Library/LaunchDaemons/$NAME.plist"
CS=/Library/NullMoth/corespeed; CSD=/Library/LaunchDaemons/local.y9000p.corespeed.plist; DW=/Library/NullMoth/diskwake; DWD=/Library/LaunchDaemons/local.y9000p.diskwake.plist
KCD=/Library/KernelCollections; KC="$KCD/AuxiliaryKernelExtensions.kc"; EXT=/Library/Extensions; GB=/Library/GPUBundles
HERE=$(sysctl -n kern.bootsessionuuid 2>/dev/null)
log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$S/guard.log"; }
sha() { shasum -a 256 "$1" 2>/dev/null | awk '{print $1}'; }
back() {   # 原因：这次改过的全部换回去。全部换回才算数
  local h k f n r=0
  while read -r h k f; do
    [ -n "$f" ] && [ "$(sha "$f")" != "$h" ] || continue
    cp "$BK/$k" "$f.nvall-new" && touch -r "$BK/$k" "$f.nvall-new" && chown root:wheel "$f.nvall-new" && chmod 755 "$f.nvall-new" && [ "$(sha "$f.nvall-new")" = "$h" ] && mv -f "$f.nvall-new" "$f" || { rm -f "$f.nvall-new"; r=1; }
  done < <(cat "$BK/sums" 2>/dev/null)
  rm -f "$KCD/nvall-new.kc"
  if [ -e "$S/kc" ]; then   # 驱动集合和几个驱动要对得上，不然系统开机时会自己重做一份集合
    if cmp -s "$BK/aux.kc" "$KC" || { cp -p "$BK/aux.kc" "$KCD/nvall-new.kc" && cmp -s "$BK/aux.kc" "$KCD/nvall-new.kc" && mv -f "$KCD/nvall-new.kc" "$KC"; }; then
      for n in $(cat "$BK/kexts" 2>/dev/null); do
        rm -rf "${EXT:?}/$n.kext"; if [ -d "$BK/ext/$n.kext" ]; then cp -Rp "$BK/ext/$n.kext" "$EXT/" || r=1; continue; fi
        case "$n" in CoreSpeed) rm -f "$CSD" "$CS/use" "$CS/trying";; DiskWake) rm -f "$DWD" "$DW/use" "$DW/trying";; esac
      done; rm -f "$S/kc"
    else rm -f "$KCD/nvall-new.kc"; log "the collection did not go back"; r=1; fi
  fi
  while IFS= read -r f; do case "$f" in "$GB"/nvmtl/libnvgame.dylib|"$GB"/nvmtl/nvgame.conf) rm -f "$f";; esac; done < <(cat "$BK/added" 2>/dev/null)
  rm -rf /private/var/tmp/nvall.??????; sync; [ "$r" != 0 ] || printf '%s\n' "$1" > "$S/restored"; log "back: $1 (result $r)"; return "$r"
}
again() { log "restarting"; sync; shutdown -r now; exit 0; }
bye() {
  if [ "$(cat "$S/kind" 2>/dev/null)" = undo ] && [ -e "$S/ready" ] && [ ! -s "$S/restored" ] && [ -e "$S/desk" ]; then   # 全部拿掉：原版已经正常运行，剩下的也可以删了
    rm -f "$CSD" "$DWD" "$GB/nvmtl/libnvgame.dylib" "$GB/nvmtl/nvgame.conf"; rm -rf "${CS:?}" "${DW:?}"; log "everything is taken away"
  fi
  rm -f "$ME" "$S/armed" "$S/ready" "$S/tries" "$S/known" "$S/now" "$S/desk" "$S/shown"; log "finished"; launchctl bootout "system/$NAME" >/dev/null 2>&1; exit 0
}
quit() {   # 正常关机、重启：小驱动不算出事；登录画面已经安稳地显示着的，这次开机也不算失败
  rm -f "$CS/trying" "$DW/trying"; [ ! -e "$S/shown" ] || echo $((n - 1)) > "$S/tries"; log "the computer is shut down normally"; exit 0
}
reports() { find /Library/Logs/DiagnosticReports -maxdepth 2 \( -name 'WindowServer*.ips' -o -name 'WindowServer*.crash' -o -name 'WindowServer*watchdog*' \) 2>/dev/null | sed 's|.*/||' | sort -u; }
crashed() { reports > "$S/now"; [ -n "$(comm -13 "$S/known" "$S/now" | head -n 1)" ]; }   # 这次开机以后，画面程序有没有新的崩溃报告
there() {   # 哪几个显卡驱动：现在是不是都装入了。查不出来就当它们在
  local l k; l=$(kmutil showloaded --list-only 2>/dev/null); case "$l" in *com.apple.kpi.bsd*) ;; *) return 0;; esac
  for k; do case "$l" in *"$k ("*) ;; *) return 1;; esac; done; return 0
}
[ -s "$S/armed" ] || bye
[ "$HERE" != "$(cat "$S/armed")" ] || { log "not restarted yet"; exit 0; }
n=$(cat "$S/tries" 2>/dev/null); case "$n" in ''|*[!0-9]*) n=0;; esac; n=$((n + 1)); rm -f "$S/desk" "$S/shown"; trap quit TERM INT HUP
for d in "$CS" "$DW"; do   # 试小驱动的时候死机了：以后不再用它。后面要是还死机，就全部换回
  if [ -s "$d/trying" ] && [ "$(cat "$d/trying")" != "$HERE" ]; then : > "$d/off"; rm -f "$d/trying" "$d/use"; log "the computer stopped with ${d##*/}: it is not used any more"; fi
done
reports > "$S/known"; echo "$n" > "$S/tries"; sync; log "start number $n after the change"
if [ ! -s "$S/restored" ]; then
  if [ ! -e "$S/ready" ]; then back "没有装完，电脑就重启了" && again
  elif { [ "$n" -ge 2 ] && [ ! -f "$FLAG/ok" ]; } || [ "$n" -ge 3 ]; then back "上一次开机没有正常进入桌面" && again
  else
    i=0; while ! there com.nullmoth.NVRM && [ "$i" -lt 30 ]; do i=$((i + 1)); sleep 2; done
    if [ "$i" -ge 30 ]; then back "显卡驱动没有装入" && again; fi
  fi
  last=""; moves=0; calm=0; same=0; all=0; late=0
  while :; do   # 直到确认进了桌面：桌面上的程序运行起来了，或者登录以后安稳了 3 分钟
    p=$(pgrep -x WindowServer | head -n 1); if [ -n "$p" ] && [ "$p" != "$last" ]; then [ -z "$last" ] || moves=$((moves + 1)); last=$p; calm=0; same=0; fi; same=$((same + 1)); [ -z "$p" ] || [ "$same" -lt 15 ] || : > "$S/shown"
    if crashed || [ "$moves" -ge 2 ]; then log "the compositor stopped, changes of its number: $moves"; back "系统的画面程序出错了" && again; break; fi
    if [ "$all" = 0 ]; then   # 别的几个要等显卡准备好才装入：有的主板上要两三分钟
      if there $(cat "$S/loaded" 2>/dev/null); then all=1; log "all of the graphics driver is loaded"; else late=$((late + 1)); [ "$late" -lt 150 ] || { back "显卡驱动没有全部装入" && again; break; }; sleep 2; continue; fi
    fi
    if [ -f "$FLAG/ok" ]; then log "the desktop is there"; : > "$S/desk"; : > "$S/shown"; break; fi
    if pgrep -x Finder >/dev/null && pgrep -x Dock >/dev/null; then calm=$((calm + 1)); [ "$calm" -lt 10 ] || : > "$S/desk"; [ "$calm" -lt 90 ] || { log "calm for three minutes"; break; }; fi
    sleep 2
  done
else : > "$S/desk"; : > "$S/shown"; fi
if [ "$(cat "$S/kind" 2>/dev/null)" = undo ] || { [ ! -e "$S/ready" ] && [ -s "$S/restored" ]; }; then bye; fi   # 后面没有别的步骤了
mkdir -p "$S/out"; chmod 755 "$S/out"; at=0
while [ "$at" -lt 2400 ]; do   # 帮“重启以后”的那一步做需要管理员的几件事，最多 40 分钟
  for f in "$FLAG"/speed-[0-9]* "$FLAG"/wake-[0-9]*; do   # 只认 speed.sh 和 wake.sh 里列出的那几个字
    k=$(printf '%s' "${f##*/}" | tr -cd 'a-z0-9-'); [ -f "$f" ] && [ ! -L "$f" ] && [ ! -e "$S/out/$k" ] || continue
    x=$(head -c 400 "$f" | head -n 1); r=9; : > "$S/out/tmp.$k"
    [ -s "$S/restored" ] || case "$k $x" in   # 已经换回了就不再替小驱动存设置
      speed-*" set "*|speed-*" keep "*) bash "$CS/speed.sh" "${x%% *}" "${x#* }" > "$S/out/tmp.$k" 2>&1; r=$?;;
      wake-*" on"|wake-*" off"|wake-*" load"|wake-*" keep kext"|wake-*" keep none") bash "$DW/wake.sh" $x > "$S/out/tmp.$k" 2>&1; r=$?;;
    esac
    echo "exit $r" >> "$S/out/tmp.$k"; chmod 644 "$S/out/tmp.$k"; mv -f "$S/out/tmp.$k" "$S/out/$k"; log "$x: $r"
  done
  if [ -f "$FLAG/undo" ] && [ ! -e "$S/out/undo.txt" ]; then back "画面不对，按你说的换回来了"; echo "$?" > "$S/out/undo.tmp"; chmod 644 "$S/out/undo.tmp"; mv -f "$S/out/undo.tmp" "$S/out/undo.txt"; fi
  if [ $((at % 5)) = 0 ] && [ ! -s "$S/restored" ] && crashed; then back "系统的画面程序出错了"; fi
  if [ "$at" = 900 ]; then rm -f "$S/armed" "$S/tries"; sync; fi   # 登录以后安稳了 15 分钟：不再需要守护
  [ ! -f "$FLAG/done" ] || break
  sleep 1; at=$((at + 1))
done
rm -f "$CS/trying" "$DW/trying"; bye
