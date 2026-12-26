
# ==================== 系统部分：显示、处理器、硬盘。做进同一份驱动集合，只重启一次 ====================
idof()  { case "$1" in NVRMFB) echo com.nullmoth.NVRMFB;; CoreSpeed) echo "$CSI";; DiskWake) echo "$DWI";; esac; }
title() { case "$1" in NVRMFB) echo "显示驱动";; CoreSpeed) echo "处理器的小驱动 CoreSpeed";; DiskWake) echo "硬盘的小驱动 DiskWake";; esac; }
unfit() { grep -qx "$1" "$KIT/unfit" 2>/dev/null; }   # 在这台电脑上试过或量过，用不到
fbok()  { had fb && hasid "$KC" "$(fbid "$(st fb)")"; }
fbwant() { [ "$PART" = 0 ] && ! fbok && { old fb || had fb; }; }
cswant() { [ "$HY" = 1 ] && ! kext CoreSpeed && [ ! -e "$CS/off" ] && ! unfit CoreSpeed; }
dwwant() { [ "$NVME" = 1 ] && ! kext DiskWake && [ ! -e "$DW/off" ] && ! unfit DiskWake; }
probe() {   # 硬盘有没有“读完了不通知系统”的毛病：最多量三遍
  local i over=0 slow=0 times=0 long=0
  for i in 1 2 3; do
    reads "probe-$i" 8 || return 1; times=$((times + TIMES)); over=$((over + OVER)); slow=$((slow + SLOW)); [ "$LONG" -le "$long" ] || long=$LONG
    [ "$slow" -lt 3 ] || break
  done; rec "disk: slow $slow over $over of $times worst $long"
  if [ "$slow" -ge 3 ] || { [ "$slow" -ge 1 ] && [ $((over * 100)) -ge $((times * 3)) ]; }; then say "读 ${times} 次，有 ${over} 次要多等，最久 $(secs "$long") 秒：有这个毛病，要装"; return 0; fi
  say "读 ${times} 次，没有这个毛病，不用装"; echo DiskWake >> "$KIT/unfit"; return 1
}
ids() { sudo kmutil inspect -a x86_64 -A "$1" 2>/dev/null | grep -oE '[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+){2,}' | grep -E '^[A-Za-z]' | sort -u; }
stage() {   # 哪个驱动：在旁边准备好这一版
  local d="$W/kx/$1.kext"; rm -rf "${d:?}"; mkdir -p "$W/kx"
  if [ "$1" = NVRMFB ]; then cp -R "$EXT/NVRMFB.kext" "$W/kx/" && delta make fb "$FB" "$WANT" "$W/new.fb" 2>> "$LOG" && cat "$W/new.fb" > "$d/Contents/MacOS/NVRMFB"; else cp -R "$W/$1.kext" "$W/kx/" && codesign -f -s - "$d" >> "$LOG" 2>&1; fi
  mine "$1" "$d/Contents/MacOS/$1"
}
repo() {   # 试做用的驱动文件夹：现在装着的，加上这次的
  local x n; sudo rm -rf "${RP:?}/repo"; sudo mkdir "$RP/repo" || return 1
  for x in "$EXT"/*.kext; do [ -d "$x" ] || continue; n=$(basename "$x" .kext); has "$NEWK $GONE" "$n" || sudo cp -R "$x" "$RP/repo/" || return 1; done
  for n in $NEWK; do sudo cp -R "$W/kx/$n.kext" "$RP/repo/" || return 1; done
  sudo chown -R root:wheel "$RP/repo" && sudo chmod -R go-w "$RP/repo"
}
build() {   # 驱动文件夹 输出：把里面的驱动编成一份集合
  local a n r; a=(--allow-missing-kdk); [ ! -f "$KRN" ] || a+=(--kernel "$KRN"); if [ "$NAMED" = 1 ]; then for n in $NEWK; do a+=(-p "$1/$n.kext"); done; fi; sudo rm -f "$2"
  limit 400 sudo kmutil create -n aux --volume-root / "${a[@]}" -B "$KB" -S "$KS" --repository "$1" ${MORE[@]+"${MORE[@]}"} -A "$2" -z > "$W/kmutil.txt" 2>&1; r=$?
  { echo "== $1:$NEWK exit $r"; tail -n 40 "$W/kmutil.txt"; } >> "$O/kext.txt"; [ "$r" = 0 ] && sudo test -s "$2"
}
whole() {   # 原来有的都在，新的在、而且是这一版，要拿掉的不在了
  local n; ids "$1" > "$W/ids.new"; [ -s "$W/ids.old" ] && [ -z "$(comm -23 "$W/ids.old" "$W/ids.new")" ] || return 1
  for n in $NEWK; do grep -qx "$(idof "$n")" "$W/ids.new" && mine "$n" "$1" || return 1; done
  for n in $GONE; do ! grep -qx "$(idof "$n")" "$W/ids.new" || return 1; done
}
collection() {
  local id ver path rest n x all="$NEWK" last=- good=0; MORE=()
  ids "$KC" > "$W/ids.now"; { cat "$W/ids.now"; spctl kext-consent status; csrutil status; ls -la "$EXT" "$KCD"; } >> "$O/kext.txt" 2>&1; grep -qx com.nullmoth.NVRM "$W/ids.now" || { rec "the collection does not show the graphics driver"; return 1; }
  cp "$W/ids.now" "$W/ids.old"; for n in $GONE; do grep -vx "$(idof "$n")" "$W/ids.old" > "$W/ids.x"; mv -f "$W/ids.x" "$W/ids.old"; done
  sudo kmutil inspect -a x86_64 -A "$KC" --show-extension-info > "$W/info" 2>/dev/null
  while IFS=$'\t' read -r id ver path rest; do   # 集合里来自别处的驱动要一起保留
    case "$path" in *.kext) ;; *) continue;; esac; case "$path" in "$EXT"/*|/System/*) continue;; esac; [ ! -d "$EXT/$(basename "$path")" ] || continue
    [ -d "$path" ] || { rec "missing: $id $path"; return 1; }; MORE+=(-p "$path")
  done < "$W/info"
  RP=$(sudo mktemp -d /private/var/tmp/nvall.XXXXXX) || return 1
  for x in none DiskWake CoreSpeed "DiskWake CoreSpeed"; do   # 先在旁边试做。有一个小驱动编不进去就不要它，其他的照装
    NEWK=""; for n in $all; do has "$x" "$n" || NEWK="$NEWK $n"; done; [ "$NEWK" != "$last" ] && [ -n "$NEWK$GONE" ] || continue; last=$NEWK
    NAMED=0; repo || return 1; if build "$RP/repo" "$RP/try.kc" && whole "$RP/try.kc"; then good=1; break; fi
    NAMED=1; if build "$RP/repo" "$RP/try.kc" && whole "$RP/try.kc"; then good=1; break; fi   # 没编进去：点名再编一次
  done; [ "$good" = 1 ] || return 1
  sudo touch "$S/kc" || return 1; for n in $GONE $NEWK; do sudo rm -rf "${EXT:?}/$n.kext"; done
  for n in $NEWK; do sudo cp -R "$W/kx/$n.kext" "$EXT/" && sudo chown -R root:wheel "$EXT/$n.kext" && sudo chmod -R 755 "$EXT/$n.kext" || return 1; done
  build "$EXT" "$KCD/nvall-new.kc" && whole "$KCD/nvall-new.kc" && sudo mv -f "$KCD/nvall-new.kc" "$KC" && whole "$KC"
}
daemon() {   # 开机时装入小驱动、套用设置的那一项。现在还没有设置，它什么都不做；重启以后挑好了才有
  case "$1" in
  CoreSpeed) sudo mkdir -p "$CS" && sudo rm -f "$CS/use" "$CS/trying" "$CS/strikes" && sudo install -o root -g wheel -m 755 "$W/speed.sh" "$CS/speed.sh" && plist "$CSI" /bin/bash "$CS/speed.sh" boot > "$W/c.plist" && plutil -lint "$W/c.plist" >> "$LOG" 2>&1 && sudo install -o root -g wheel -m 644 "$W/c.plist" "$CSD" && [ -s "$CSD" ];;
  DiskWake) sudo mkdir -p "$DW" && sudo rm -f "$DW/use" "$DW/trying" "$DW/strikes" && sudo install -o root -g wheel -m 755 "$W/wake.sh" "$DW/wake.sh" && sudo install -o root -g wheel -m 755 "$DT" "$DW/disktest" && plist "$DWI" /bin/bash "$DW/wake.sh" boot > "$W/c.plist" && plutil -lint "$W/c.plist" >> "$LOG" 2>&1 && sudo install -o root -g wheel -m 644 "$W/c.plist" "$DWD" && [ -s "$DWD" ];;
  esac
}
kernel() {   # NEWK 要放上去的，GONE 要拿掉的：做一份新的驱动集合，重启以后生效
  local n r=0 all="$NEWK"
  [ -s "$KC" ] && [ -s "$KB" ] && [ -s "$KS" ] || { note "找不到系统的驱动集合，这部分没有动"; return 1; }
  arm; : > "$O/kext.txt"; for n in $NEWK; do stage "$n" || { note "准备新文件时出错，这部分没有动"; return 1; }; done
  sudo cp -p "$KC" "$BK/aux.kc" && sudo cmp -s "$KC" "$BK/aux.kc" || { note "备份没有成功，这部分没有动"; return 1; }
  for n in $NEWK $GONE; do if [ -d "$EXT/$n.kext" ]; then sudo cp -Rp "$EXT/$n.kext" "$BK/ext/" || { note "备份没有成功，这部分没有动"; return 1; }; fi; echo "$n" | sudo tee -a "$BK/kexts" >/dev/null; done
  BUSY=1; collection || r=1; if [ "$r" = 0 ]; then for n in $NEWK; do [ "$n" = NVRMFB ] || daemon "$n" || r=1; done; fi
  case "$RP" in /private/var/tmp/nvall.*) sudo rm -rf "${RP:?}"; RP="";; esac
  if [ "$r" = 1 ]; then kcback || die "驱动集合没有恢复好，先不要重启，把窗口截图发回来"; NEWK=""; BUSY=0; note "这部分没有装上，已经恢复原样，其他的不受影响"; return 1; fi; BUSY=0
  for n in $all; do has "$NEWK" "$n" || note "$(title "$n")：在这个系统里编不进去，没有装，其他的照装"; done; AGAIN=1
}
drivers() {
  local n x=""; NEWK=""; GONE=""; WANT=final; ! fbwant || NEWK=NVRMFB; ! cswant || NEWK="$NEWK CoreSpeed"
  if dwwant; then step "硬盘：量一下，约半分钟"; ! probe || NEWK="$NEWK DiskWake"; fi; [ -n "$NEWK" ] || return 0
  step "系统部分：做一份新的驱动集合，约 1 分钟，别关窗口"; kernel || { NEWK=""; return 1; }
  for n in $NEWK; do x="${x}${x:+、}$(title "$n")"; [ "$n" != NVRMFB ] || LOOKED=1; done; ok "${x}：已经放好，重启以后生效"
}

# ==================== 重启以后：打开小驱动，挑设置，验证 ====================
ask() {   # speed|wake 动作 [设置]：请守护程序做；有管理员权限就自己做。成功是 0
  local k r n=0 t="$1"; shift; N=$((N + 1)); k="$t-$$-$N"
  if [ "$ROOT" = 1 ]; then
    if [ "$t" = speed ]; then sudo bash "$CS/speed.sh" "$1" "$2"; else sudo bash "$DW/wake.sh" $1; fi > "$W/ask" 2>&1; echo "exit $?" >> "$W/ask"
  else
    printf '%s\n' "$*" > "$W/k" && mv -f "$W/k" "$FLAG/$k"
    while [ ! -e "$S/out/$k" ] && [ $n -lt 120 ]; do sleep 0.5; n=$((n + 1)); done; cat "$S/out/$k" > "$W/ask" 2>/dev/null || echo "no answer" > "$W/ask"
  fi
  { echo "-- $t $*"; cat "$W/ask"; } >> "$LOG"; r=$(tail -n 1 "$W/ask"); [ "$r" = "exit 0" ]
}
refused() { grep -qi approv "$W/ask"; }   # 系统要用户自己点“允许”
fewer() { [ $(($1 * 1000)) -le $(($2 * $6)) ] || [ $(($1 * $5 * $4)) -le $(($3 * $2)) ]; }   # 开着时几次 共几次 关着时几次 共几次 要降到几分之一 本来就难免的千分之几
judge() {   # 硬盘的小驱动关上、打开各量两三遍。留着用是 0。A/AN 关上时多等几次/读了几次，B/BN 打开时，SA、SB 等得特别久的，AL、BL 最久几毫秒
  local i; A=0; AN=0; SA=0; B=0; BN=0; SB=0; AL=0; BL=0
  for i in 1 2 3; do
    ask wake off; reads "off-$i" 8 && { A=$((A + OVER)); SA=$((SA + SLOW)); AN=$((AN + TIMES)); [ "$LONG" -le "$AL" ] || AL=$LONG; }
    ask wake on || return 1; reads "on-$i" 10 && { B=$((B + OVER)); SB=$((SB + SLOW)); BN=$((BN + TIMES)); [ "$LONG" -le "$BL" ] || BL=$LONG; }; sysctl -n debug.diskwake.info >> "$LOG" 2>&1
    [ $i -lt 2 ] || [ "$A" = 0 ] || break
  done; rec "judge: off $A $SA of $AN worst $AL, on $B $SB of $BN worst $BL"
  [ "$BN" -gt 0 ] && fewer "$B" "$BN" "$A" "$AN" 2 50 || return 1   # 至少少了一半；关着的时候本来就没碰上，也留着
  if [ "$SA" = 0 ]; then [ "$SB" -le 2 ]; else fewer "$SB" "$BN" "$SA" "$AN" 2 2; fi
}
disk() {
  if ask wake load && judge && ask wake "keep kext"; then tell "硬盘：没开小驱动时读 ${AN} 次，有 ${A} 次要多等$([ "$A" = 0 ] || echo "，最久 $(secs "$AL") 秒")；开着它读 ${BN} 次，$([ "$B" = 0 ] && echo "一次都不用等" || echo "${B} 次要多等，最久 $(secs "$BL") 秒")"; return 0; fi
  if refused; then NEEDOK="${NEEDOK}${NEEDOK:+ 和 }DiskWake"; return 1; fi
  ask wake off; ask wake "keep none"; echo DiskWake >> "$KIT/unfit"; note "硬盘的小驱动在这台电脑上没有起作用，已经关上，不会再装入"
}
energy() { sysctl -n debug.corespeed.info 2>/dev/null | awk '/^msr /{for (i = 2; i <= NF; i++) {split($i, a, "="); if (a[1] == "606") u = a[2]; if (a[1] == "611") e = a[2]} print u, e; exit}'; }
round() {   # 名字：这个设置下，干轻活、闲着、放片子各是什么样。结果：LOST 一共丢几张画面，FIRST 轻活的速度，SEEN 放成了几遍
  local x a b; light "$1"; a=$(energy); if [ -n "$a" ]; then sleep 4; b=$(energy); [ -z "$b" ] || perl -e 'my ($u, $x, $v, $y) = map {hex} @ARGV; printf "IDLE watts %.1f\n", (($y - $x) & 0xffffffff) / 2 ** ($u >> 8 & 31) / 4' $a $b >> "$LOG"; fi
  LOST=0; SEEN=0; for x in "$ONE" "$TWO"; do [ -n "$x" ] || continue; ! play "$1-$SEEN" "$x" || { SEEN=$((SEEN + 1)); LOST=$((LOST + MISS)); }; done; rec "round $1 lost $LOST in $SEEN first $FIRST"
}
quick() { [ "$FIRST" -gt 0 ] && [ "$1" -gt 0 ] && [ $((FIRST * 10)) -ge $(($1 * 12)) ]; }   # 干轻活快了两成以上
speed() {   # 先关着量，再从最省电的设置开始试：干轻活快了、放片子不丢画面就停
  local f0 pf bl best="" last="" x i=0; f0=0
  if ! ask speed set "debug.corespeed.on=0 debug.corespeed.hook=1"; then
    if refused; then NEEDOK="${NEEDOK}${NEEDOK:+ 和 }CoreSpeed"; else ask speed keep ""; echo CoreSpeed >> "$KIT/unfit"; note "处理器的小驱动在这台电脑上装不进去，没有启用"; fi; return 1
  fi
  round off; f0=$FIRST; pf=$FIRST; bl=$LOST
  while IFS= read -r x <&3; do
    i=$((i + 1)); last=$x; ask speed set "$x" || { rec "set $i is not taken"; continue; }; sleep 2; round "set$i"
    if [ "$SEEN" = 0 ]; then ! quick "$f0" || { best=$x; pf=$FIRST; break; }; continue; fi   # 没有片子可放：只看干轻活的速度
    if [ "$LOST" -lt "$bl" ] || { [ -z "$best" ] && [ "$LOST" -le $((bl + 2)) ] && quick "$f0"; }; then best=$x; bl=$LOST; pf=$FIRST; fi
    [ "$LOST" -gt $((SEEN * 2)) ] || [ -z "$best" ] || break
  done 3<<'SETS'
debug.corespeed.own=1 debug.corespeed.full=1 debug.corespeed.floor=0 debug.corespeed.epp_fast=64 debug.corespeed.epp_slow=64 debug.corespeed.on=1
debug.corespeed.own=1 debug.corespeed.full=1 debug.corespeed.floor=2000 debug.corespeed.epp_fast=32 debug.corespeed.epp_slow=32 debug.corespeed.on=1
debug.corespeed.own=1 debug.corespeed.full=1 debug.corespeed.floor=3200 debug.corespeed.epp_fast=0 debug.corespeed.epp_slow=0 debug.corespeed.on=1
SETS
  rec "speed: $best"
  if [ -z "$best" ]; then ask speed set "debug.corespeed.on=0 debug.corespeed.hook=0"; ask speed keep ""; echo CoreSpeed >> "$KIT/unfit"; note "处理器：这台电脑本来就跑得够快，小驱动没有启用"; return 1; fi
  [ "$last" = "$best" ] || ask speed set "$best"
  ask speed keep "debug.corespeed.hook=1 $best" || { note "处理器的设置没有存好，再运行一次同样的那一行"; return 1; }
  tell "处理器：干轻活时的速度 $(ghz "$f0") → $(ghz "$pf") GHz，以后每次开机自动生效"
}
watch() {   # 每部片子放两遍，看还卡不卡
  local i x p=0 h=0; for i in 1 2; do for x in "$ONE" "$TWO"; do [ -n "$x" ] || continue; ! play "end-$i-$p" "$x" || { p=$((p + 1)); h=$((h + BAD)); }; done; done
  rec "plays $p stalls $h"; [ "$p" = 0 ] || tell "播放器：把你电脑里的片子放了 ${p} 遍，$([ "$h" = 0 ] && echo "一遍都没有卡" || echo "${h} 遍会卡")"
}
ctr() { sysctl -n "debug.$1" 2>/dev/null || echo 0; }
display() {   # 放片子的时候直接上屏几次 被拒绝几次
  kmutil showloaded --list-only 2>/dev/null | grep 'com\.nullmoth\.NVRMFB ' | grep -qi "$(fbid "$(st fb)")" || { note "显示：新的显示驱动没有在运行"; return 1; }
  if [ "$1" -gt 0 ]; then tell "显示：桌面每一帧直接上屏，放片子时 ${1} 次，$([ "$2" = 0 ] && echo "没有一次被拒绝" || echo "${2} 次被拒绝")"; else tell "显示：新的显示驱动在运行"; fi
}
picture() {   # 换过画面的驱动：最后请人看一眼
  local x r=1 n=0; say "看一眼桌面、壁纸和窗口：有没有花、闪、缺一块，或者两个鼠标？"; say "没有就直接按回车；有就输入 1 再按回车"; read -r x; [ "$x" = 1 ] || return 0
  rec "the picture is not right"
  if [ "$ROOT" = 1 ]; then back $(awk '{print $2}' "$BK/sums" 2>/dev/null) && kcback && unadd && r=0
  else : > "$FLAG/undo"; while [ ! -e "$S/out/undo.txt" ] && [ $n -lt 90 ]; do sleep 1; n=$((n + 1)); done; [ "$(cat "$S/out/undo.txt" 2>/dev/null)" != 0 ] || r=0; fi
  if [ "$r" = 0 ]; then note "已经全部换回原来的，再重启一次就恢复"; else note "没有换回，把窗口截图发回来"; fi; : > "$DONE"; return 1
}
results() {
  local l; step "========== 结果 =========="; while IFS= read -r l; do printf '\033[32m  [好] %s\033[0m\n' "$l"; done < "$DONE"; hints
  [ -z "$NEEDOK" ] || note "还差一步：打开“系统设置 → 隐私与安全性”，往下翻，找到 ${NEEDOK}，点“允许”，重启以后再运行一次同样的那一行"
}
after() {
  local kind look new f q R r=0; kind=$(field 3); look=$(field 4); new=$(field 5 | tr , ' '); : > "$FLAG/ok"; mark after; [ "$(seen)" -lt 3 ] || rm -f "$AGENT"; touch "$REP/began"
  R=$(cat "$S/restored" 2>/dev/null)
  if [ -n "$R" ]; then
    step "已经自动换回原来的样子"; note "$R"; pack && step "把桌面上的 ${OUT}.zip 发回来，我再改" || step "没能打包，把窗口截图发回来"
    mark "end restored"; rm -f "$AGENT"; : > "$FLAG/done"; exit 1
  fi
  if [ "$kind" = undo ]; then mark "end undo"; rm -f "$AGENT"; : > "$FLAG/done"; ok "已经是原版驱动，之前改的都拿掉了"; exit 0; fi
  step "重启以后自动验证，约 4 分钟"; SHOW=1
  ps -axww -o command= 2>/dev/null | grep -F "$S/guard.sh" | grep -qv grep || pass   # 守护程序是管理员运行的，pgrep 看不到它的参数
  say "别碰键盘鼠标，中间会自己弹出几次视频窗口"; say "万一电脑死机：长按电源键关掉再开就行，它会自动停用出事的那一样"
  caffeinate -dims -w $$ >/dev/null 2>&1 & CAF=$!; card; machine; look; films; calm 15 60
  ! has "$new" DiskWake || disk; [ -s "$S/restored" ] || ! has "$new" CoreSpeed || speed
  if [ ! -s "$S/restored" ]; then f=$(ctr nvaccel_iop_flips); q=$(ctr nvaccel_iop_flip_refused); watch; ! has "$new" NVRMFB || display $(($(ctr nvaccel_iop_flips) - f)) $(($(ctr nvaccel_iop_flip_refused) - q)); fi; halt "$CAF"; CAF=""
  R=$(cat "$S/restored" 2>/dev/null)
  if [ -n "$R" ]; then note "中间${R}，已经自动换回原来的，再重启一次就恢复"; r=1; elif [ "$look" = 1 ]; then picture || r=1; fi
  [ "$r" = 1 ] || results
  if ! pack; then step "没能打包，把窗口截图发回来"; elif [ "$r" = 1 ]; then step "把桌面上的 ${OUT}.zip 发回来，我再改"; else step "都做完了。记录在桌面上的 ${OUT}.zip，哪里不对就把它发回来"; fi
  mark "end after"; rm -f "$AGENT"; SHOW=0; : > "$FLAG/done"; [ "$ROOT" = 0 ] || { disarm; sudo rm -f "$CS/trying" "$DW/trying"; }; exit "$r"
}
