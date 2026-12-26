
# ==================== 这台电脑上有什么 ====================
look() { delta state > "$W/state" 2>> "$LOG"; cat "$W/state" >> "$LOG"; }
st()   { awk -v k="$1" '$1 == k {print $2}' "$W/state"; }   # 哪个驱动文件：现在是什么版本
had()  { case "$1 $(st "$1")" in *" final"|"pl ws"|"pl ro") return 0;; "fb fifteen") [ "${SYS%%.*}" = 15 ];; *) return 1;; esac; }   # 已经是改好的
old()  { ! had "$1" || return 1; case "$(st "$1")" in ''|unknown|missing) return 1;; esac; return 0; }   # 认得，还没有改好
hasid() { perl -e 'local $/; open(F, "<:raw", $ARGV[0]) or exit 1; $_ = <F>; exit(index($_, pack("H*", $ARGV[1])) < 0 ? 1 : 0)' "$1" "$(printf '%s' "$2" | tr -d -)"; }
fbid() { case "$1" in stock) echo "$FBS";; fifteen) echo "${FBU}1";; *) echo "${FBU}2";; esac; }   # 显示驱动哪个版本的编号
mine() {   # 哪个驱动 在哪个文件里：是不是这一版
  case "$1" in NVRMFB) hasid "$2" "$(fbid "$WANT")";; CoreSpeed) env LC_ALL=C grep -qaF "corespeed 1.0.0 state" "$2";; DiskWake) env LC_ALL=C grep -qaF "DiskWake 1.1.0: loaded" "$2";; esac
}
kext()  { [ -f "$EXT/$1.kext/Contents/MacOS/$1" ] && mine "$1" "$EXT/$1.kext/Contents/MacOS/$1" && mine "$1" "$KC"; }   # 小驱动装好了没有：文件和集合里都是这一版
args()  { nvram boot-args 2>/dev/null | sed 's/^boot-args[[:space:]]*//'; }
machine() {   # 处理器、硬盘、是不是笔记本
  "$VT" cpu > "$O/cpu.txt" 2>> "$LOG"; cat "$O/cpu.txt" >> "$LOG"; CPU=$(sysctl -n machdep.cpu.brand_string 2>/dev/null); HY=0; NVME=0; BOOK=0
  [ "$(number "$O/cpu.txt" CPU intel)$(number "$O/cpu.txt" CPU hybrid)$(number "$O/cpu.txt" CPU hwp)$(number "$O/cpu.txt" CPU virtual)" != 1110 ] || HY=1
  ! ioreg -r -c IONVMeController -d 1 -w 0 2>/dev/null | grep -q 'class IONVMeController' || NVME=1
  ! pmset -g batt 2>/dev/null | grep -q InternalBattery || BOOK=1
}
running() { local l; l=$(kmutil showloaded --list-only 2>/dev/null); case "$l" in *com.apple.kpi.bsd*) ;; *) return 0;; esac; case "$l" in *"com.nullmoth.NVRM ("*) return 0;; esac; return 1; }   # 显卡驱动在不在运行。查不出来就当它在
missing() {   # 启动参数和系统保护里缺什么
  local a x m=""; a=$(args); for x in nvfb=1 nvaccel=1; do has "$a" "$x" || m="$m $x"; done
  case " $a " in *" amfi_get_out_of_my_way="*|*" amfi="*) ;; *) m="$m amfi_get_out_of_my_way=0x1 amfi=0x80";; esac
  [ -z "$m" ] || say "OpenCore 的 boot-args 里少了：${m# }"
  ! csrutil status 2>/dev/null | grep -Eq 'status: enabled\.|Filesystem Protections: enabled' || say "OpenCore 的 csr-active-config 要改成 430A0000"
}
hints() {   # 要自己在 OpenCore 里改的，只提醒，不替你改
  local a r; a=$(args)
  ! has "$a" -nvrmnoflip || say "可以更顺：OpenCore 的 boot-args 里有 -nvrmnoflip，它让桌面每一帧多复制一遍。删掉试试，要是画面闪就加回来"
  [ "$BOOK" = 0 ] || has "$a" nvrmtgp=1 || say "可以更快：笔记本在 OpenCore 的 boot-args 里加上 nvrmtgp=1，插着电时显卡才用得满功耗"
  r=$(limit 25 system_profiler SPDisplaysDataType 2>/dev/null | awk '/Resolution:/ {if ($2 + 0 > m) m = $2 + 0} END {print m + 0}')
  [ "$r" -lt 2560 ] || has "$a" nvfbhidpi=1 || say "可以更清楚：屏幕是 2.5K 以上的，在 OpenCore 的 boot-args 里加上 nvfbhidpi=1，就能用 HiDPI（“系统设置 → 显示器”里没有的话，再用 one-key-hidpi 打开）"
}

# ==================== 守护：换到一半断电、重启后进不了桌面，都会自动换回 ====================
arm() {   # 开始改之前：放好守护程序，备份从这里开始
  [ "$ARMED" = 0 ] || return 0
  plist "$NAME" /bin/bash "$S/guard.sh" > "$W/d.plist"; echo "$SESSION" > "$W/armed"; kmutil showloaded --list-only 2>/dev/null | grep -oE 'com\.nullmoth\.[A-Za-z0-9]+' | sort -u > "$W/loaded"
  sudo rm -rf "${S:?}"; ARMED=1; sudo mkdir -p "$BK/ext" "$S/out" && sudo chmod 755 "$S" "$S/out" && sudo install -o root -g wheel -m 755 "$W/guard.sh" "$S/guard.sh" && sudo install -o root -g wheel -m 644 "$W/loaded" "$S/loaded" && sudo install -o root -g wheel -m 644 "$W/armed" "$S/armed" \
    && plutil -lint "$W/d.plist" >> "$LOG" 2>&1 && sudo install -o root -g wheel -m 644 "$W/d.plist" "$DAEMON" && [ -s "$DAEMON" ] && [ -s "$S/armed" ] || die "放不下守护程序，什么都没改"
}
added() { printf '%s\n' "$1" | sudo tee -a "$BK/added" >/dev/null; }   # 这次新放上去的文件：换回的时候要删掉
unfinished() {   # 上一次装到一半窗口就关了：先换回去
  [ -e "$S/armed" ] || return 0
  rec "an earlier run did not finish"; back $(awk '{print $2}' "$BK/sums" 2>/dev/null) && kcback || die "上一次没装完，也没能换回，把窗口截图发回来"; unadd; disarm; look
}
unadd() { local f; while IFS= read -r f; do case "$f" in "$GB"/*|/Library/LaunchDaemons/local.y9000p.*) sudo rm -f "$f";; esac; done < <(sudo cat "$BK/added" 2>/dev/null); }

# ==================== 图形：显卡驱动里画画面的那两个文件 ====================
scene() { limit $(( $2 * 2 + 75 )) "$G" "$1" "$2" "$W/$3" > "$W/$3.txt" 2> "$W/$3.err"; local r=$?; { echo "== $3 exit $r"; grep -E '^(RESULT|CHECK|STOP)' "$W/$3.txt"; head -c 1500 "$W/$3.err"; } >> "$O/tests.txt"; return "$r"; }
oks()   { sed -n 's/^RESULT check \([0-9]*\) of.*/\1/p' "$W/$1.txt" 2>/dev/null | grep . || echo 0; }
same()  { "$G" same "$W/$1.bgra" "$W/$2.bgra" >> "$O/tests.txt" 2>&1; }
screen() { limit 120 "$MT" compositor > "$O/screen-$1.txt" 2>&1; local r=$?; { echo "exit $r"; } >> "$O/screen-$1.txt"; { echo "-- screen $1"; cat "$O/screen-$1.txt"; } >> "$LOG"; return "$r"; }   # 装成系统的画面程序，照它的方式画
right() { grep -Eq "^$2 .*wrong 0( |\$)" "$O/screen-$1.txt"; }
shaders() { limit 150 "$MT" shaders "$LIBF" "$CORE" > "$O/shaders-$1.txt" 2> "$O/shaders-$1.err"; local r=$?; echo "exit $r" >> "$O/shaders-$1.txt"; cat "$O/shaders-$1.txt" >> "$LOG"; return "$r"; }
total() { awk '/^SHADERS /{v = $2} END {print v + 0}' "$O/shaders-$1.txt"; }
count() { awk '/^SHADERS /{v = $4 - $10 - $14} END {print v + 0}' "$O/shaders-$1.txt"; }   # 能加载、也能用起来的个数
drawn() { ! grep -q '^SCALING .*WRONG' "$O/shaders-$1.txt" && { ! grep -q '^HDR way' "$O/shaders-$1.txt" || grep -q '^HDR way .* right$' "$O/shaders-$1.txt"; }; }
prof()  { limit 25 system_profiler SPDisplaysDataType > "$W/prof" 2>&1; grep -q Metal "$W/prof"; }
faster() { awk -v a="$1" -v b="$2" 'BEGIN {exit !(b > 0 && b < a * 0.85)}'; }
one()   { awk -v v="$1" 'BEGIN {printf "%.1f", v}'; }
ours() {   # 测试程序用到的是不是 N 卡：电脑里还有别的显卡时，系统可能默认用那一块
  local d; scene check 1 card || { sleep 2; scene check 1 card; }; d=$(sed -n 's/^device //p' "$W/card.txt" | head -n 1); rec "the card in use: $d"; case "$d" in *NVMTL*) return 0;; esac
  if [ -n "$d" ]; then note "系统现在默认用的是另一块显卡（${d}），N 卡测不了"; say "图形、视频、游戏这三部分先保持原来的。把显示器接到 N 卡上，再运行一次这一行"
  else note "测试程序现在用不了显卡，图形、视频、游戏这三部分先保持原来的"; fi; return 1
}
trial() {   # 画面部分哪一份、显卡部分用不用新的、名字。结果在 BAD：空的就是全对
  local h p; BAD=""
  if old pl; then swap pl "$1" "$BK/pl" || { BAD=put; return 1; }; fi
  if old vk; then if [ "$2" = 1 ]; then swap vk final "$BK/vk"; else back vk; fi || { BAD=put; return 1; }; fi
  scene check 1 "$3.chk" || { sleep 2; scene check 1 "$3.chk"; } || { BAD=base; return 1; }
  [ "$(oks "$3.chk")" -ge "$(oks pre.chk)" ] || { BAD=base; return 1; }
  if [ -s "$W/pre.bgra" ]; then scene world 2 "$3" && same pre "$3" || { BAD=base; return 1; }; fi
  prof || [ "$PROF" = 0 ] || { BAD=base; return 1; }
  screen "$3"; h=$?
  for p in "READONLY big" "MANY big" "EIGHTBIT eight" "TENBIT ten"; do if right before "${p% *}" && ! right "$3" "${p% *}"; then BAD=${p#* }; return 1; fi; done
  [ "$h" -le 1 ] && { [ "$h" = 0 ] || [ "$C0" != 0 ]; } && [ "$(number "$O/screen-$3.txt" MANY made)" -ge "$(number "$O/screen-before.txt" MANY made)" ] || { BAD=big; return 1; }
  if [ -n "$S0" ] && [ "$1" = final ]; then shaders "$3"; h=$?; [ "$h" -le 1 ] && [ "$(count "$3")" -ge "$S0" ] && drawn "$3" || { BAD=shaders; return 1; }; fi
}
graphics() {
  local i r0 r1 e0 e1 x which=final use=1 ok=0; [ "$PART" = 0 ] || return 0; old pl || old vk || return 0; old vk || use=0
  step "图形：新旧对比，约 2 分钟"
  screen before; C0=$?; scene check 1 pre.chk || { sleep 2; scene check 1 pre.chk; } || { note "测试程序现在就用不了显卡，图形部分保持原来的"; return 1; }
  scene world 2 pre; PROF=0; ! prof || PROF=1
  S0=""; LIBF=$(find /Applications "$HOME/Applications" -maxdepth 6 -name libVEMtl.metallib -type f 2>/dev/null | head -n 1); CORE=""; [ -z "$LIBF" ] || CORE="$(dirname "$LIBF")/libVEMtlCore_clamp_dy.metallib"
  if [ -n "$LIBF" ] && [ -f "$CORE" ]; then shaders before; S0=$(count before); fi
  arm; begin "pl vk" || die "备份没有成功，什么都没改"
  for i in 1 2 3 4 5 6; do   # 不对就先不要显卡那一份，还不对再把画面那一份改得少一些
    trial "$which" "$use" "try$i" && { ok=1; break; }
    rec "trial $i: $which $use: $BAD"
    case "$BAD $use" in "big 1"|"base 1") use=0; old pl || break; continue;; esac
    case "$BAD $which" in "base final"|"shaders final") which=ws;; "base ws"|"eight final"|"eight ws"|"ten final"|"ten ws") which=ro;; *) break;; esac
    [ "$BAD" != base ] || ! old vk || use=1
  done
  if [ "$ok" = 0 ]; then back pl vk || die "没有换回，把窗口截图发回来"; fine; look; note "图形：新的在这台电脑上测试没有通过，已经换回原来的，其他的照常"; return 1; fi
  fine; look; AGAIN=1; LOOKED=1; x=""
  r0=$(value "$O/screen-before.txt" READONLY whole_ms); r1=$(value "$O/screen-try$i.txt" READONLY whole_ms); e0=$(value "$O/screen-before.txt" EIGHTBIT whole_ms); e1=$(value "$O/screen-try$i.txt" EIGHTBIT whole_ms)
  ! faster "$r0" "$r1" || x="系统刷新一次大图 $(one "$r0") → $(one "$r1") 毫秒"; ! faster "$e0" "$e1" || x="${x}${x:+，}8 位视频每帧 $(one "$e0") → $(one "$e1") 毫秒"
  tell "图形：换好了，画面和原来一个点都不差${x:+。}${x}"
  [ -z "$S0" ] || [ "$which" != final ] || tell "剪映自带的画面程序：能用的 ${S0} → $(count "try$i") 个，一共 $(total "try$i") 个"
}

# ==================== 视频：解码和编码 ====================
entry() { case "$1" in d5) echo "NVDecHEVC_CreateInstance hevc";; d4|d6) echo "NVDecH264_CreateInstance h264";; e4|t4|b4) echo "NVEncH264_CreateInstance h264";; e5|t5|b5) echo "NVEncHEVC_CreateInstance hevc";; esac; }
dec() {   # 名字 库 入口 编码 格式：编 36 张 4K，再用显卡解四遍，和处理器解的逐点比。全对是 0，速度在 FPS
  local f="$O/dec-$1.txt" r; limit 90 "$VT" dec "$2" "$3" "$4" "$5" 0 > "$f" 2>&1; r=$?; { echo "-- dec $1 exit $r"; cat "$f"; } >> "$LOG"; FPS=$(number "$f" DEC fps)
  [ "$r" = 0 ] && { [ "$2" = - ] || [ "$(number "$f" DEC used)" -gt 0 ]; } && [ "$(number "$f" DEC pictures)" -gt 0 ] && [ "$(number "$f" DEC wrong)$(number "$f" DEC lost)$(number "$f" DEC refused)" = 000 ]
}
enc() {   # 名字 库 入口 编码 格式 毫秒：要 60 兆，编一段 4K，再解出来和原画比。结果在 FPS、MB（实际给了多少兆）、DB（清晰度）、GOOD、WHOSE（是谁编的）
  local r; limit 60 env NVENCVT_CONF=/dev/null "$VT" "$2" "$3" "$4" "$5" cpu 0 "$6" 60 > "$O/enc-$1.txt" 2>&1; r=$?
  FPS=0; MB=0; DB=0; GOOD=0; WHOSE=""; read -r FPS MB DB GOOD WHOSE <<< "$(awk '/^ENC /{w = $2; f = $4; n = $10; e = $12; m = $15} /^CHECK /{c = $2; l = $4; d = $6; y = $8; u = $12} END {g = 0; if (n + 0 >= 8 && e == "0" && c + 0 >= 8 && l == "0" && y + 0 >= 35 && u + 0 >= 37) g = 1; print f + 0, m + 0, d + 0, g, w}' "$O/enc-$1.txt")"
  [ "$r" = 0 ] || GOOD=0; { grep -E '^(ENC|CHECK|encoder|library|registration|decoder|note|no )' "$O/enc-$1.txt"; echo "enc $1: exit $r fps $FPS mbit $MB luma $DB good $GOOD"; } >> "$LOG"
}
programs() {   # 名字：照普通程序的用法，让系统自己挑解码和编码，各来一遍。结果在 PLAYS（对了几样）
  local x; PLAYS=0; for x in "h264 nv12" "hevc nv12" "hevc x420"; do ! dec "$1-${x% *}-${x#* }" - - ${x% *} ${x#* } || PLAYS=$((PLAYS + 1)); done
  for x in h264 hevc; do enc "$1-$x" - - "$x" nv12 1200; PLAYS=$((PLAYS + GOOD)); done; rec "programs $1: $PLAYS of 5"
}
decoders() {   # 驱动自己的解码器：给足时间，解坏的自动重解
  local k e f fps="" n=0; for k in $OWN; do
    old "$k" || continue; e=$(entry "$k"); delta make "$k" "$(where "$k")" final "$W/new.$k" 2>> "$LOG" || continue
    if dec "$k-new" "$W/new.$k" $e nv12 && { f=$FPS; [ "$k" != d5 ] || dec "$k-ten" "$W/new.$k" $e x420; }; then
      arm; begin "$k" && swap "$k" final || { back "$k"; fine; note "视频解码：有一个没能换上，保持原来的"; continue; }; fine; n=$((n + 1)); fps="${fps}${fps:+，}$(echo "${e#* }" | sed 's/h264/H.264/; s/hevc/HEVC/') 每秒 ${f} 张"
    elif dec "$k-old" "$(where "$k")" $e nv12; then note "视频解码：新的在这台电脑上不对，保持原来的"
    else rec "this card does not use $k"; fi
  done; [ "$n" = 0 ] || tell "视频解码：换好了 ${n} 个，解坏的那一张会自动重解，不会花屏。4K 解码 ${fps}"
}
better() { awk -v a="$1" -v b="$2" -v v="$3" -v w="$4" -v m="$5" -v n="$6" 'BEGIN {exit !(w >= v * 0.7 && ((n >= m * 2 && b >= a - 0.1) || (n > m && b >= a + 0.5)))}'; }   # 码率确实听话了，画面没有变差，速度没有明显变慢
encoder() {   # 哪一个：新旧对比，确实更好才换
  local k="$1" e c who f0 m0 d0 f1 m1 d1; old "$k" || return 0; e=$(entry "$k"); c=${e#* }; who=$(echo "$c" | sed 's/h264/H.264/; s/hevc/HEVC/')
  delta make "$k" "$(where "$k")" final "$W/new.$k" 2>> "$LOG" || return 0
  enc "$k-old" - - "$c" nv12 1800; f0=$FPS; m0=$MB; d0=$DB; case "$WHOSE" in com.nvmtl.videoencoder.*) ;; *) rec "$k: programs use another encoder here: $WHOSE"; return 0;; esac   # RTX 40 系和有的 GTX 16 系，软件用的是另一个编码器，本来就对
  enc "$k-new" "$W/new.$k" $e nv12 1800; f1=$FPS; m1=$MB; d1=$DB
  [ "$GOOD" = 1 ] || { note "${who} 编码：新的画面对不上，保持原来的"; return 0; }
  if [ "$c" = hevc ]; then enc "$k-ten" "$W/new.$k" $e x420 1500; [ "$GOOD" = 1 ] || { note "${who} 编码：10 位画面不对，保持原来的"; return 0; }; fi
  better "$d0" "$d1" "$f0" "$f1" "$m0" "$m1" || { note "${who} 编码：没有变好，保持原来的（码率 ${m0} → ${m1} 兆，清晰度 ${d0} → ${d1} 分贝，每秒 ${f0} → ${f1} 帧）"; return 0; }
  arm; begin "$k" && swap "$k" final || { back "$k"; fine; note "${who} 编码：没能换上，保持原来的"; return 0; }
  enc "$k-check" - - "$c" nv12 1500; if [ "$GOOD" = 1 ] && more "$MB" "$(awk -v a="$m1" 'BEGIN {print a * 0.5}')"; then fine; else back "$k" || die "没有换回，把窗口截图发回来"; fine; note "${who} 编码：装上以后检查没通过，已换回原来的"; return 0; fi
  tell "${who} 编码：以前不管软件选多高的码率，都用同一档画质，现在按选的来。同一段 4K 画面 ${m0} → ${m1} 兆，清晰度 ${d0} → ${d1} 分贝（越大越清楚），每秒 ${f1} 帧"
}
video() {
  local k p0 list=""; [ "$VIDEO" = 1 ] || return 0; for k in cv $OWN $ENC; do ! old "$k" || list="$list $k"; done; [ -n "$list" ] || return 0
  step "视频：解码和编码，新旧对比，约$(old cv && echo " 1 分半" || echo "半分钟")"
  if old cv; then
    programs before; p0=$PLAYS; arm; begin cv && swap cv final || { back cv; fine; note "视频：没能换上，保持原来的"; return 1; }
    programs after; if [ "$PLAYS" = 0 ]; then back cv || die "没有换回，把窗口截图发回来"; fine; look; note "视频：这张卡的视频电路现在用不了，这部分保持原来的"; return 1; fi
    if [ "$PLAYS" -ge "$p0" ]; then fine; tell "视频：换好了，常用的 5 种解码、编码都测过，对 ${PLAYS} 种（原来 ${p0} 种）"
    else back cv || die "没有换回，把窗口截图发回来"; fine; note "视频：新的在这台电脑上不对，已换回原来的"; fi
  fi
  decoders; for k in $ENC; do encoder "$k"; done; look
}

# ==================== 苹果原生游戏 ====================
conf() { sudo tee "$GC.nvall-new" >/dev/null && sudo chown root:wheel "$GC.nvall-new" && sudo chmod 644 "$GC.nvall-new" && sudo mv -f "$GC.nvall-new" "$GC"; }
gset() { { echo "# 正在测试"; echo "[list]"; echo "+gametest"; echo "[gametest]"; [ $# = 0 ] || printf '%s\n' "$@"; } | conf; }
gval() { sed -n "s/^RESULT .* $2 \([0-9.]*\).*/\1/p" "$W/$1.txt" 2>/dev/null | head -n 1; }
gtry() {   # 名字 设置……：功能一样不少、画面一个点不差、着色器都编得过
  local n="$1"; shift; gset "$@"; scene check 1 "$n.chk"; [ "$(oks "$n.chk")" -ge "$(oks ref.chk)" ] && scene world 3 "$n" && same ref "$n" && scene build 1 "$n.build" && [ "$(gval "$n.build" errors)" = 0 ]
}
gamed() { [ "$(sha "$LB")" = "$LS" ] && grep -q '^\[game\]' "$GC" 2>/dev/null; }
games() {
  local set less pick="" t=4 g0 g1 y0 y1; ! gamed || return 0
  case "$(st pl)" in final|ws|ro|old[2345]) ;; *) return 0;; esac   # 图形部分没有换上，游戏的设置就没有地方接
  step "苹果原生游戏，约半分钟"; arm; [ -e "$LB" ] || added "$LB"; [ -e "$GC" ] || added "$GC"
  sudo install -o root -g wheel -m 644 "$W/libnvgame.dylib" "$LB.nvall-new" && sudo mv -f "$LB.nvall-new" "$LB" && [ "$(sha "$LB")" = "$LS" ] || { sudo rm -f "$LB.nvall-new"; note "游戏：文件没能放上去"; return 1; }
  if grep -q '^\[game\]' "$GC" 2>/dev/null; then tell "苹果原生游戏：设置原来就有，保持不变"; return 0; fi
  [ "$(sysctl -n hw.physicalcpu 2>/dev/null || echo 4)" -ge 6 ] || t=2
  less="NVMTL_BATCH_PRESENT_COPY=1 NVMTL_PRETRANSLATE=1 NVMTL_PRETRANSLATE_THREADS=$t NVMTL_NVGAME_ASYNC=1"; [ "$(window)" -lt 1024 ] || less="$less NVK_LOCAL_MAP_SYSMEM=0"   # 驱动把显存窗口开大了，内部的表才放得进显存
  set="$less NVMTL_COLOR_COMPRESSION=1"; gset; scene check 1 ref.chk; scene world 3 ref; scene build 1 ref.build
  if [ ! -s "$W/ref.bgra" ]; then rec "the little game does not run"
  elif gtry full $set; then
    g0=$(gval ref gpu_ms); g1=$(gval full gpu_ms); gset; scene world 3 ref2; gset $set; scene world 3 full2; y0=$(gval ref2 gpu_ms); y1=$(gval full2 gpu_ms); rec "card: $g0 $y0 -> $g1 $y1 ms"
    if awk -v a="${g0:-0}" -v b="${y0:-0}" -v c="${g1:-0}" -v d="${y1:-0}" 'BEGIN {x = a < b ? a : b; y = c < d ? c : d; exit !(y <= x * 1.03)}'; then pick=$set; else pick=$less; gtry less $less || pick=""; fi
  elif gtry less $less; then pick=$less; fi
  if [ -z "$pick" ]; then sudo rm -f "$GC" "$LB"; note "游戏：加速的设置在这台电脑上画面不对，没有启用"; return 1; fi
  { echo "# 苹果原生游戏用的显卡驱动设置，只在游戏里生效（$(date '+%Y-%m-%d %H:%M') 在这台电脑上测出来的）"; echo "# [list] 里写 +程序名 就当作游戏，写 -程序名 就不当作游戏；也可以加一段 [程序名] 单独设置"
    echo "[list]"; echo "-gametest"; echo "-gametest4k"; echo "-enctest"; echo "-vidtest"; echo; echo "[game]"; printf '%s\n' $pick; } | conf && gamed || { sudo rm -f "$GC" "$LB"; note "游戏：设置没能写进去"; return 1; }
  tell "苹果原生游戏：加速已经打开，以后打开游戏自动用上，不用设置"
}
