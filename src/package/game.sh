#!/bin/bash
# “在 macOS 里玩 Windows 游戏”的环境，由 nvidia-all.command game 运行
#   显卡驱动里本来就带着游戏组件（DirectX 11、DirectX 12、DLSS，直接走显卡，不经过苹果的 Metal），缺的只是 Wine，这里补上。
#   装好后用一个小测试把 DirectX 11 和 12 各跑一遍：检查画面对不对，再从几种驱动设置里挑最快的给游戏用。
#   不改驱动、不用重启、不用密码。不想要了就删掉“资源库/Application Support/WinGames”和桌面上的“玩Windows游戏”。
#   Wine 来自 github.com/yaagl/anime-game-wine（驱动作者验证过的版本），下载后按写死的 SHA-256 核对。
export LC_ALL=en_US.UTF-8
PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH
ZIP=wine-crossover-11.0-1-osx64-signed.tar.xz; ZSUM=89fa7e90fb626523a90d5867a03c6be785d017176739c6320a3b86c7838c3a35
GH="https://github.com/yaagl/anime-game-wine/releases/download/wine-crossover-11.0-1-signed/$ZIP"
ROOT="$HOME/Library/Application Support/WinGames"; PFX="$ROOT/prefix"; WINE="$ROOT/wine/bin/wine"; NV=/Library/GPUBundles/nvmtl/wine
CACHE="$HOME/Downloads/game-cache"; SMI=/Library/GPUBundles/nvmtl/bin/nvmtl-smi; CMD="$HOME/Desktop/玩Windows游戏.command"
PARTS=8; T=$(date +%H%M%S); N="game-$T"; W=""; O=""; LOG=/dev/null; ARM=0; SAMP=""; X=""
SEND="把桌面上的 $N.zip 发回来"; [ -z "$Y9REP" ] || SEND="记录会和别的一起打包"
rec()  { printf '%s\n' "$*" >> "$LOG" 2>/dev/null; }
step() { printf '\n%s\n' "$*"; rec "$*"; }
say()  { printf '  %s\n' "$*"; rec "$*"; }
ok()   { printf '\033[32m  [好] %s\033[0m\n' "$*"; rec "[ok] $*"; }
note() { printf '\033[33m  [注意] %s\033[0m\n' "$*"; rec "[note] $*"; }
die()  { printf '\n\033[31m停止：%s\033[0m\n' "$*" >&2; rec "[stop] $*"; exit 1; }
sum()  { shasum -a 256 "$1" 2>/dev/null | awk '{print $1}'; }
size() { if [ -f "$1" ]; then wc -c < "$1" | tr -d ' '; else echo 0; fi; }
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
more() { awk -v a="$1" -v b="$2" 'BEGIN {exit !(a + 0 >= b + 0)}'; }
free() { df -k "$HOME" | awk 'NR == 2 {print int($4 / 1048576)}'; }

[ "$(uname)" = Darwin ] || die "请在 macOS 里运行"
[ "$(id -u)" != 0 ] || die "不要加 sudo 运行"
W=$(mktemp -d /tmp/game.XXXXXX) || exit 1
O="$W/$N"; mkdir -p "$O" "$ROOT/logs" "$CACHE" || exit 1; LOG="$O/run.txt"; : > "$LOG"
finish() {   # 任何情况下结束：停掉后台，把记录打包到桌面
  local r=$? p; [ "$ARM" = 1 ] || exit "$r"
  trap - EXIT INT TERM HUP; for p in $(jobs -p); do kill $(pgrep -P "$p") "$p" 2>/dev/null; done   # 连同它们开的 curl
  [ -z "$X" ] || [ ! -d "$X" ] || rm -rf "${X:?}"   # 解压到一半的
  [ ! -x "$ROOT/wine/bin/wineserver" ] || limit 15 env WINEPREFIX="$PFX" WINEMSYNC=1 "$ROOT/wine/bin/wineserver" -k 2>/dev/null
  { sw_vers; sysctl hw.memsize machdep.cpu.brand_string vm.swapusage; nvram boot-args; df -h; mount; diskutil list; grep -v '^#' /Library/GPUBundles/nvmtl/nvrm610.conf | grep .; [ -x "$SMI" ] && limit 5 "$SMI"; ls -la "$ROOT" "$PFX"; cat "$ROOT/settings"; echo "== found"; cat "$ROOT/found"; } > "$O/info.txt" 2>&1
  limit 100 log show --start "$S" --style compact --predicate 'process == "kernel" AND (sender BEGINSWITH "NVRM" OR sender == "NVAccel")' 2>/dev/null | grep -vE 'cursor apply|os_mem_|getPixelInformation' | head -n 4000 > "$O/driver-kernel.txt"
  NMU=$(id -un); export NMU; find "$O" -type f -exec perl -pi -e 's/\Q$ENV{NMU}\E/USER/g' {} +
  rm -f "$ROOT/testing"
  if [ -n "$Y9REP" ]; then cp -R "$O" "$Y9REP/" || step "记录没能存下来，把窗口截图发回来"; elif ( cd "$W" && zip -qr "$HOME/Desktop/$N.zip" "$N" ); then step "记录在桌面上：${N}.zip，发回来就行"; else step "记录没能打包，把窗口截图发回来"; fi
  exit "$r"
}
( caffeinate -dims -w $$ >/dev/null 2>&1 & )   # 运行期间不让电脑睡眠
S=$(date '+%Y-%m-%d %H:%M:%S'); ARM=1; trap finish EXIT; trap 'echo; echo "已停止。下载过的部分还在，再运行一次会接着来"; exit 130' INT TERM HUP

# ---------- 下载：直连、系统代理、Clash 常用端口，几个来源里挑最快的 ----------
ROUTES="direct"; BAD=" "; BU=""; BR=""
add() { case " $ROUTES " in *" $1 "*) ;; *) ROUTES="$ROUTES $1";; esac; }
SP=$(scutil --proxy 2>/dev/null); g() { printf '%s\n' "$SP" | awk -v k="$1" '$1 == k {print $3; exit}'; }
[ "$(g HTTPSEnable)" = 1 ] && add "http://$(g HTTPSProxy):$(g HTTPSPort)"
[ "$(g SOCKSEnable)" = 1 ] && add "socks5h://$(g SOCKSProxy):$(g SOCKSPort)"
for p in 7897 7890 7899; do nc -z -w 1 127.0.0.1 $p >/dev/null 2>&1 && add "http://127.0.0.1:$p"; done
net() { local r="$1"; shift; if [ "$r" = direct ]; then curl --noproxy '*' "$@"; else curl -x "$r" "$@"; fi; }
pick() {
  local u r s top=0 h; BU=""; BR=""
  for u; do for r in $ROUTES; do
    h=${u#https://}; h=${h%%/*}; case "$BAD" in *" $h "*) continue;; esac
    case "$u" in https://github.com/*) ;; *) [ "$r" = direct ] || continue;; esac   # 国内镜像只测直连
    s=$(net "$r" -fsSL --connect-timeout 5 -m 6 -r 0-8388607 -o /dev/null -w '%{speed_download}' "$u" 2>/dev/null); s=${s%%[.,]*}; s=${s:-0}
    say "$(printf '%-16s %-24s %s KB/s' "$h" "$r" "$((s / 1024))")"
    [ "$s" -gt "$top" ] && { top=$s; BU=$u; BR=$r; }
  done; done
  [ -n "$BU" ]
}
part() {   # 线路 地址 起点 终点 文件
  local r="$1" u="$2" a="$3" b="$4" o="$5" have n=0 want=$(( $4 - $3 + 1 ))
  while [ $n -lt 40 ]; do
    have=$(size "$o"); [ "$have" -eq "$want" ] && return 0
    [ "$have" -gt "$want" ] && : > "$o" && have=0
    net "$r" -fsSL --connect-timeout 15 --speed-limit 8192 --speed-time 20 -r "$((a + have))-${b}" "$u" >> "$o" 2>/dev/null
    n=$((n + 1)); [ "$(size "$o")" -eq "$want" ] || sleep 1
  done
  return 1
}
get() {   # 目标文件 校验值 地址...
  local o="$1" want="$2" p tot i a b len pids done0 now sp h good=1; shift 2; p="$CACHE/$(basename "$o")"
  if [ -f "$o" ] && [ "$(sum "$o")" = "$want" ]; then ok "已经下载好"; return 0; fi
  say "测速选线路"; pick "$@" || { say "所有线路都连不上"; return 1; }
  tot=$(net "$BR" -fsSL --connect-timeout 15 -m 30 -r 0-0 -D - -o /dev/null "$BU" 2>/dev/null | tr -d '\r' | awk 'tolower($1) == "content-range:" {split($3, x, "/"); t = x[2]} END {print t}')
  case "$tot" in ''|*[!0-9]*) say "服务器没有返回文件大小"; return 1;; esac
  if [ -f "$p.total" ] && [ "$(cat "$p.total")" != "$tot" ]; then for i in $(seq 1 $PARTS); do : > "$p.p$i"; done; fi; echo "$tot" > "$p.total"
  h=${BU#https://}; h=${h%%/*}; say "用 ${h}（${BR}），共 $((tot / 1048576)) MB"
  len=$(( (tot + PARTS - 1) / PARTS )); pids=""; ARM=0
  for i in $(seq 1 $PARTS); do a=$(( (i - 1) * len )); b=$(( i * len - 1 )); [ $b -ge "$tot" ] && b=$((tot - 1)); part "$BR" "$BU" $a $b "$p.p$i" & pids="$pids $!"; done; ARM=1
  done0=-1
  while :; do
    i=$(jobs -pr); set --; [ -z "$i" ] || set -- $i
    now=0; for i in $(seq 1 $PARTS); do now=$((now + $(size "$p.p$i"))); done; [ $done0 -lt 0 ] && done0=$now
    sp=$(( (now - done0) / 1024 / 2 )); done0=$now; printf '\r  %3d%%  %d / %d MB  %d KB/s      ' $((now * 100 / tot)) $((now / 1048576)) $((tot / 1048576)) $sp
    [ $# -gt 0 ] || break
    sleep 2
  done; echo
  for i in $pids; do wait $i || good=0; done
  [ $good = 1 ] || { say "没下完，进度已保留"; return 1; }
  : > "$p.all"; for i in $(seq 1 $PARTS); do cat "$p.p$i" >> "$p.all" || { say "磁盘写不下"; return 1; }; : > "$p.p$i"; done
  if [ "$(sum "$p.all")" = "$want" ]; then mv -f "$p.all" "$o" && rm -f "${p:?}.total" "${p:?}".p[1-8] && ok "下载完成，核对一致"; return 0; fi
  BAD="$BAD$h "; say "核对不一致，不再用 $h"; rm -f "${p:?}.all"; return 1
}

# ==================== 1 ====================
step "1/5 检查"
if [ -s "$ROOT/testing" ]; then note "上次测到一半电脑死机了，这次跳过那一项"; cat "$ROOT/testing" >> "$ROOT/skip"; rm -f "$ROOT/testing"; fi   # 测试时记着正在测哪一项
[ ! -s "$ROOT/skip" ] || [ "$(grep -c . "$ROOT/skip")" -lt 2 ] || die "测试时电脑死机过两次，不再测。$SEND"
[ -x "$NV/bin/nvk-runtime" ] || die "驱动里没有游戏组件。$SEND"
limit 60 "$NV/bin/nvk-runtime" check "$NV" > "$O/runtime.txt" 2>&1; grep -q '"PASS"' "$O/runtime.txt" || die "驱动自带的游戏组件不完整。$SEND"
[ -x "$WINE" ] || [ "$(free)" -ge 6 ] || die "磁盘剩余空间不够，至少留 6 GB"
ok "驱动自带的游戏组件完好，硬盘还剩 $(free) GB"

# ==================== 2 ====================
step "2/5 下载 Wine，约 435 MB"
if [ "$(cat "$ROOT/wine/.sum" 2>/dev/null)" = "$ZSUM" ] && [ -x "$WINE" ]; then ok "已经装好"
else
  n=0; until get "$CACHE/$ZIP" "$ZSUM" "https://ghfast.top/$GH" "https://gh-proxy.com/$GH" "$GH"; do n=$((n + 1)); [ $n -lt 4 ] || die "下载失败。换一个 Clash 节点后再运行一次，会接着下"; done
  say "正在解压，要一两分钟"
  X=$(mktemp -d "$ROOT/new.XXXXXX") || die "建不了文件夹"
  tar -xJf "$CACHE/$ZIP" -C "$X" 2>> "$LOG" && [ -x "$X/wine/bin/wine" ] || { rm -rf "${X:?}"; die "解压失败，可能是硬盘满了"; }
  printf '%s' '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>com.apple.security.get-task-allow</key><true/></dict></plist>' > "$W/e.plist"
  for f in bin/wine lib/wine/x86_64-unix/wine; do codesign --force --sign - --timestamp=none --entitlements "$W/e.plist" "$X/wine/$f" >> "$LOG" 2>&1 || say "签名没有成功：$f"; done   # 和驱动作者的启动器做法一样
  [ ! -e "$ROOT/wine" ] || rm -rf "${ROOT:?}/wine"
  mv "$X/wine" "$ROOT/wine" && rmdir "$X" && echo "$ZSUM" > "$ROOT/wine/.sum" || die "装不进去"
  rm -f "${CACHE:?}/${ZIP:?}"; rmdir "$CACHE" 2>/dev/null; ok "装好了"
fi

# ==================== 3 ====================
step "3/5 建一个 Windows 环境，约 1 分钟"
wine() {   # 秒 记录文件 变量... -- 程序 参数...
  local s="$1" o="$2" v=(); shift 2; while [ "$1" != -- ]; do v+=("$1"); shift; done; shift
  limit "$s" env WINEPREFIX="$PFX" WINEMSYNC=1 LC_ALL=zh_CN.UTF-8 DYLD_LIBRARY_PATH="$NV/lib" WINEDEBUG=fixme-all "${v[@]}" "$WINE" "$@" > "$O/$o" 2>&1 < /dev/null
}
server() { limit 60 env WINEPREFIX="$PFX" WINEMSYNC=1 "$ROOT/wine/bin/wineserver" "$1" 2>/dev/null; }
if [ -f "$PFX/.ready" ]; then ok "已经建好"
else
  [ ! -e "$PFX" ] || rm -rf "${ROOT:?}/prefix"
  mkdir -p "$PFX"; wine 240 wineboot.txt WINEARCH=win64 WINEDLLOVERRIDES='mscoree,mshtml=' -- wineboot -u; rec "wineboot $?"
  [ -d "$PFX/drive_c/windows/system32" ] || die "Windows 环境没建起来。$SEND"
  wine 60 winecfg.txt WINEDLLOVERRIDES='mscoree,mshtml=' -- winecfg -v win10; rec "winecfg $?"
  F=""; [ -f "/System/Library/Fonts/Hiragino Sans GB.ttc" ] && F="Hiragino Sans GB"; [ -f "/System/Library/Fonts/STHeiti Medium.ttc" ] && F="Heiti SC"
  {  # Alt 键照 Windows 的用法，画面按 1920 的清晰度算（再由系统放大），中文字体换成系统里有的
    printf 'Windows Registry Editor Version 5.00\r\n\r\n[HKEY_CURRENT_USER\\Software\\Wine\\Mac Driver]\r\n"RetinaMode"="n"\r\n"LeftOptionIsAlt"="y"\r\n"RightOptionIsAlt"="y"\r\n"LeftCommandIsCtrl"="n"\r\n\r\n'
    if [ -n "$F" ]; then printf '[HKEY_CURRENT_USER\\Software\\Wine\\Fonts\\Replacements]\r\n'; for f in SimSun NSimSun SimHei KaiTi FangSong "Microsoft YaHei" "Microsoft YaHei UI" "Microsoft JhengHei" DengXian; do printf '"%s"="%s"\r\n' "$f" "$F"; done; printf '\r\n'; fi
  } > "$PFX/drive_c/set.reg"
  wine 60 reg.txt -- reg.exe import 'C:\set.reg'; rec "reg $?"; server -w
  R=""; K="install-dlss install-d3d12 install"; [ "$X_RTX" = 1 ] || K="install-d3d12 install"; for k in $K; do   # DirectX 11 + 12 + DLSS（GTX 没有 DLSS）；不行就少装一样
    if [ $k = install-dlss ]; then limit 240 env WINEMSYNC=1 "$NV/bin/nvk-runtime" $k "$NV" "$PFX" "$WINE" > "$O/$k.txt" 2>&1; else limit 120 env WINEMSYNC=1 "$NV/bin/nvk-runtime" $k "$NV" "$PFX" > "$O/$k.txt" 2>&1; fi
    if grep -q '"PASS"' "$O/$k.txt"; then R=$k; break; fi; rec "$k failed: $(tr '\n' ' ' < "$O/$k.txt" | tail -c 400)"
  done
  [ -n "$R" ] || die "显卡组件装不进 Windows 环境。$SEND"
  server -w; echo "$R" > "$PFX/.ready"; ok "建好了"
fi
[ "$(cat "$PFX/.ready")" = install-dlss ] || [ "$X_RTX" != 1 ] || note "DLSS 没装上，其他不影响"

# ==================== 4 ====================
step "4/5 测试，约 2 分钟。会出现全屏的测试画面，先别动鼠标键盘"
G="$PFX/drive_c/gtest.exe"
cp "$X_DIR/gtest.exe" "$G" || die "文件不完整，重新下载一次"
OF='d3d11,dxgi,d3d12,d3d12core,nvapi64,nvngx,_nvngx=n'; DF="DXVK_ENABLE_NVAPI=1 NVK_EXPERIMENTAL=dlss WINE_NVK_EXPERIMENTAL=dlss"; SAFE=0
[ "$(cat "$PFX/.ready")" = install-dlss ] || { OF='d3d11,dxgi,d3d12,d3d12core=n'; DF="DXVK_ENABLE_NVAPI=0"; SAFE=1; }
mkdir -p "$ROOT/logs/test"
card() { trap - EXIT INT TERM HUP; while :; do date +%T; limit 4 "$SMI" 2>/dev/null | grep -E '^(clock_mhz_graphics|pstate|power_w|temp|util_gpu|throttle)' | tr '\n' ' '; echo; sleep 1; done; }
run() {
  if grep -qxF "$1" "$ROOT/skip" 2>/dev/null; then rec "$1 skipped: the computer died in it last time"; : > "$O/$1.txt"; GOOD=0; return; fi
  printf '%s\n' "$1" > "$ROOT/testing"; sync; run1 "$@"; rm -f "$ROOT/testing"
}
run1() {   # 名字 d3d11|d3d12 每项秒数 哪几项 [变量...]：结果在 $O/名字.txt；GOOD=1 表示画面全对
  local n="$1" a="$2" s="$3" w="$4" r; shift 4; rec "--- $n $a $w $*"
  ARM=0; card > "$O/$n.card.txt" & SAMP=$!; ARM=1
  wine 90 "$n.txt" WINEDLLOVERRIDES="$OF" $DF DXVK_CONFIG='dxvk.enableDescriptorBuffer = False' DXVK_HUD=0 DXVK_LOG_LEVEL=info DXVK_LOG_PATH="$ROOT/logs/test" VKD3D_CONFIG=nodxr VKD3D_DEBUG=warn WINE_NVK_HUD=0 "$@" -- "$G" "$a" "$s" $w; r=$?
  { kill $SAMP; wait $SAMP; } 2>/dev/null; SAMP=""
  grep -aE '^(A|R|P|W|E|DONE)( |$)' "$O/$n.txt" | tr -d '\r' >> "$LOG"; rec "exit $r"
  GOOD=$(tr -d '\r' < "$O/$n.txt" | awk '/^R /{r++; if ($9 != "0") b = 1} /^E /{b = 1} /^DONE/{d = 1} END {print (d && r && !b) ? 1 : 0}'); [ $GOOD = 1 ] || server -k
}
val() { tr -d '\r' < "$O/$1.txt" | awk -v n="$2" -v c="$3" '$1 == "R" && $3 == n {v = $c} $1 == "P" && $3 == n {v = $c} END {print v + 0}'; }   # 名字 哪一项 第几列
ALL=math,fill,tex,rand,draws,geom,upload,mix,window; B=""; TUNE=""
run d11 d3d11 1 $ALL
if [ $GOOD = 0 ] && [ $SAFE = 0 ]; then   # 不带 DLSS 再试
  say "带 DLSS 的方式没跑通，换不带的"; OF='d3d11,dxgi,d3d12,d3d12core=n'; DF="DXVK_ENABLE_NVAPI=0"; SAFE=1; run d11-safe d3d11 1 $ALL; B=d11-safe
else B=d11; fi
G11=$GOOD; [ $G11 = 1 ] || grep -q '^R ' "$O/$B.txt" || { run d11-diag d3d11 0.5 draws NVK_DIAG=1 DYLD_PRINT_LIBRARIES=1 WINEDEBUG=err+all,+loaddll; cat /private/tmp/nvk-diag-*.log > "$O/diag.txt" 2>/dev/null; }
F11=$(val $B free 5); M11=$(val $B mix 6)
if [ $G11 = 1 ]; then   # 驱动的可选设置：一项一项加，更快而且画面全对才留下
  run low d3d11 1 draws,mix,window NVK_LOCAL_MAP_SYSMEM=0
  F1=$(val low free 5); M1=$(val low mix 6); rec "low: fps $F1 (was $F11), card $M1 ms (was $M11)"
  if [ $GOOD = 1 ] && { more "$F1" "$(awk -v a="$F11" 'BEGIN {print a * 1.03}')" || { more "$F1" "$(awk -v a="$F11" 'BEGIN {print a * 0.98}')" && more "$(awk -v a="$M11" 'BEGIN {print a * 0.95}')" "$M1"; }; }; then TUNE="NVK_LOCAL_MAP_SYSMEM=0"; fi
  run again d3d11 1 draws,mix,window; F2=$(val again free 5); more "$F2" "$F11" && F11=$F2   # 再测一遍原来的，免得是前后波动
  if [ -n "$TUNE" ] && ! more "$F1" "$F2"; then TUNE=""; fi
  BF=$F11; [ -z "$TUNE" ] || BF=$F1
  run first d3d11 1 draws,mix,window $TUNE NVRM_TSG_Q0_HIGH=1 NVRM_TSG_TIMESLICE_US=4000; F3=$(val first free 5); rec "first: fps $F3 (was $BF)"
  if [ $GOOD = 1 ] && more "$F3" "$(awk -v a="$BF" 'BEGIN {print a * 1.03}')"; then TUNE="$TUNE NVRM_TSG_Q0_HIGH=1 NVRM_TSG_TIMESLICE_US=4000"; BF=$F3; fi
fi
run d12 d3d12 1 math,rand,draws,window $TUNE; G12=$GOOD; server -w
if [ $G12 = 0 ]; then server -k; grep -q '^R ' "$O/d12.txt" || { run d12-diag d3d12 0.5 draws VKD3D_DEBUG=info WINEDEBUG=err+all,+loaddll DYLD_PRINT_LIBRARIES=1; }; fi
cp "$ROOT"/logs/test/*.log "$O/" 2>/dev/null; rm -f "${G:?}"
{ echo "# 每行一个，给游戏用的驱动设置"; [ $SAFE = 0 ] || echo SAFE=1; for v in $TUNE; do echo "$v"; done; } > "$ROOT/settings"
P=$(cat "$O"/*.card.txt | awk '{for (i = 1; i < NF; i++) {if ($i == "clock_mhz_graphics" && $(i + 1) > c) c = $(i + 1); if ($i == "power_w" && $(i + 1) > w) w = $(i + 1)}} END {printf "%d MHz、%d W", c, w}')
if [ $G11 = 1 ]; then ok "DirectX 11 画面全对，模拟的游戏画面每秒 ${BF%.*} 帧"; else note "DirectX 11 没通过，看记录才知道原因"; fi
if [ $G12 = 1 ]; then ok "DirectX 12 画面全对，模拟的游戏画面每秒 $(val d12 free 5 | cut -d. -f1) 帧"; else note "DirectX 12 没通过，看记录才知道原因"; fi
[ $G11 = 0 ] || ok "显卡算力每秒 $(val $B math 7) 万亿次，测试时最高 $P"
case "$TUNE" in *LOCAL*) ok "把驱动内部的表从内存挪进显存后更快，已经给游戏用上";; esac
[ $G11$G12 != 00 ] || die "两种都没通过，先别装游戏。$SEND"

# ==================== 5 ====================
step "5/5 找游戏，生成启动器"
[ -z "$(ls /Volumes 2>/dev/null | tail -n +2)" ] || say "如果弹出“要访问磁盘”的提示，点允许"
: > "$ROOT/found.new"   # Windows 盘里已经装好的游戏：每个文件夹里最大的那个 exe
for v in /Volumes/*; do
  [ -d "$v/" ] && [ ! -L "$v" ] || continue
  for d in "$v"/steamapps/common "$v"/*/steamapps/common "$v"/*/*/steamapps/common "$v/Program Files/Epic Games" "$v/Epic Games" "$v"/EpicGames "$v"/XboxGames "$v/GOG Games" "$v"/WeGameApps "$v"/Games "$v"/Game "$v"/游戏; do
    [ -d "$d" ] || continue
    for q in "$d"/*/; do
      e=$(limit 20 find "$q" -maxdepth 6 -type f -iname '*.exe' -size +400k 2>/dev/null | grep -viE 'unins|redist|setup|install|crash|helper|prereq|vc_|dotnet|dxweb|easyanticheat|battleye|launcher|updater|report' | head -40 | while IFS= read -r f; do printf '%s\t%s\n' "$(size "$f")" "$f"; done | sort -rn | head -1 | cut -f2-)
      [ -z "$e" ] || printf '%s\n' "$e" >> "$ROOT/found.new"
    done
  done
done
mv -f "$ROOT/found.new" "$ROOT/found"; n=$(grep -c . "$ROOT/found")
[ "$n" = 0 ] || ok "在 Windows 盘里找到 $n 个装好的游戏，启动器里能直接选"
cat > "$CMD" <<'LAUNCH'
#!/bin/bash
# 玩 Windows 游戏：双击打开，把游戏的 exe 拖进来按回车
#   设置在“资源库/Application Support/WinGames/settings”，一行一个。不想看帧数就加一行 WINE_NVK_HUD=0
export LC_ALL=zh_CN.UTF-8; cd /
ROOT="$HOME/Library/Application Support/WinGames"; PFX="$ROOT/prefix"; WINE="$ROOT/wine/bin/wine"; NV=/Library/GPUBundles/nvmtl/wine
SMI=/Library/GPUBundles/nvmtl/bin/nvmtl-smi; REC="$ROOT/recent"; touch "$REC"; Q=""
OVER='d3d11,dxgi,d3d12,d3d12core,nvapi64,nvngx,_nvngx=n'; SAFE=0
load() {
  TUNE=(); while IFS= read -r l; do case "$l" in SAFE=1) SAFE=1;; [A-Z]*=*) TUNE+=("$l");; esac; done < "$ROOT/settings"
  DL=(DXVK_ENABLE_NVAPI=1 NVK_EXPERIMENTAL=dlss WINE_NVK_EXPERIMENTAL=dlss)
  if [ "$SAFE" = 1 ]; then OVER='d3d11,dxgi,d3d12,d3d12core=n'; DL=(DXVK_ENABLE_NVAPI=0 NVK_EXPERIMENTAL= WINE_NVK_EXPERIMENTAL=); fi
}
load 2>/dev/null
go() {   # 程序 参数...
  local x="$1" n r t; shift; n=$(basename "$x"); n=${n%.*}; L="$ROOT/logs/$(date +%m%d-%H%M%S)-$n"; mkdir -p "$L"; cd "$(dirname "$x")" || return
  echo; echo "正在启动 ${n}。第一次开要多等一会儿。想强行关掉，就在这个窗口按 Ctrl+C"; t=$(date +%s)
  caffeinate -dim env WINEPREFIX="$PFX" WINEMSYNC=1 WINEDEBUG=fixme-all DYLD_LIBRARY_PATH="$NV/lib" WINEDLLOVERRIDES="$OVER" "${DL[@]}" \
    DXVK_CONFIG='dxvk.enableDescriptorBuffer = False' DXVK_HUD=0 DXVK_LOG_LEVEL=info DXVK_LOG_PATH="$L" VKD3D_CONFIG=nodxr VKD3D_DEBUG=warn VKD3D_LOG_FILE="Z:${L//\//\\}\\vkd3d.log" \
    WINE_NVK_HUD=fps,frametimes NVK_HUD=fps,frametimes "${TUNE[@]}" "$WINE" "$x" "$@" > "$L/run.txt" 2>&1; r=$?
  env WINEPREFIX="$PFX" WINEMSYNC=1 "$ROOT/wine/bin/wineserver" -w   # 有的游戏先开一个小程序再开自己，等它们都关掉
  t=$(( $(date +%s) - t )); echo "exit $r after $t s: $x $*" >> "$L/run.txt"; cd /
  if [ $t -lt 90 ] && [ -z "$Q" ]; then echo "只开了 $t 秒就关了。"; pack; fi
}
pack() {   # 把最近一次的记录打包到桌面
  local z="$HOME/Desktop/game-log-$(date +%H%M%S).zip" T; T=$(mktemp -d /tmp/wg.XXXXXX) || return; mkdir "$T/log"
  cp -R "$L/." "$T/log/"; cp "$ROOT/settings" "$T/log/settings.txt"; { sw_vers; df -h /; [ -x "$SMI" ] && "$SMI"; } > "$T/log/info.txt" 2>&1
  log show --last 6m --style compact --predicate 'process == "kernel" AND (sender BEGINSWITH "NVRM" OR sender == "NVAccel")' 2>/dev/null | tail -n 1500 > "$T/log/kernel.txt"
  NMU=$(id -un) find "$T/log" -type f -exec perl -pi -e 's/\Q$ENV{NMU}\E/USER/g' {} +
  ( cd "$T" && zip -qr "$z" log ) && echo "如果不是你自己关的，把桌面上的 $(basename "$z") 发回来"
}
guard() {   # 带反作弊的联网游戏：先提醒
  local d y i=0; d=$(dirname "$1")
  while [ $i -lt 5 ] && [ "$d" != / ] && [ "$d" != "$HOME" ] && [ "$(basename "$d")" != common ]; do
    if ls "$d" 2>/dev/null | grep -qiE 'easyanticheat|battleye|anticheatexpert|tenprotect|vanguard|eaanticheat|nprotect|gameguard|mhyprot|hoyokprotect'; then
      echo "这个游戏带反作弊，在苹果系统里多半开不了，联网玩还可能被封号，建议去 Windows 里玩。"; echo "还是要开就输入 y 再按回车，不开直接按回车"; read -r y; [ "$y" = y ]; return
    fi
    case "$d" in /Volumes/*/*) ;; /Volumes/*) break;; esac
    d=$(dirname "$d"); i=$((i + 1))
  done
  return 0
}
steam() {
  local s="$PFX/drive_c/Program Files (x86)/Steam/steam.exe" t="$ROOT/SteamSetup.exe" u p=""
  if [ ! -f "$s" ]; then
    echo "先下载 Steam 安装程序"; [ "$(scutil --proxy 2>/dev/null | awk '$1 == "HTTPSEnable" {print $3}')" = 1 ] && p=$(scutil --proxy | awk '$1 == "HTTPSProxy" {h = $3} $1 == "HTTPSPort" {q = $3} END {print "http://" h ":" q}')
    for u in https://media.st.dl.eccdnx.com https://cdn.fastly.steamstatic.com https://cdn.akamai.steamstatic.com https://cdn.cloudflare.steamstatic.com; do
      curl -fSL# --connect-timeout 8 ${p:+-x "$p"} -o "$t" "$u/client/installer/SteamSetup.exe" && [ "$(head -c 2 "$t")" = MZ ] && break; rm -f "${t:?}"
    done
    [ -f "$t" ] || { echo "下载失败，换一个 Clash 节点再试"; return; }
    Q=1; go "$t" /S; Q=""; [ -f "$s" ] || { echo "Steam 没装上"; pack; return; }
  fi
  go "$s" -cef-disable-gpu
}
trap 'env WINEPREFIX="$PFX" WINEMSYNC=1 "$ROOT/wine/bin/wineserver" -k 2>/dev/null' INT
while :; do
  echo; echo "========== 玩 Windows 游戏 =========="
  G=(); while IFS= read -r l; do [ -f "$l" ] && G+=("$l"); done < "$REC"
  while IFS= read -r l; do case "|$(cat "$REC")|" in *"$l"*) ;; *) [ -f "$l" ] && [ ${#G[@]} -lt 30 ] && G+=("$l");; esac; done < <(cat "$ROOT/found" 2>/dev/null)
  i=0; while [ $i -lt ${#G[@]} ]; do printf '  %2d  %s\n' $((i + 1)) "$(printf '%s' "${G[$i]}" | sed 's#.*/common/##; s#^/Volumes/##; s#^.*/drive_c/##; s#^/Users/[^/]*/##')"; i=$((i + 1)); done
  echo "   s  Steam（在苹果系统里不一定能开）"; echo "把游戏或安装程序的 exe 拖进来按回车，或者输入上面的编号："
  read -r x || exit 0
  case "$x" in '') continue;; s|S) steam; continue;; esac
  if [ -z "${x//[0-9]/}" ] && [ "$x" -ge 1 ] && [ "$x" -le ${#G[@]} ]; then x="${G[$((x - 1))]}"
  else x=$(printf '%s' "$x" | sed -e 's/[[:space:]]*$//' -e "s/^'\(.*\)'\$/\1/" -e 's/\\\(.\)/\1/g'); fi
  case "$x" in *.[eE][xX][eE]) ;; *) echo "这不是 exe"; continue;; esac
  [ -f "$x" ] || { echo "找不到这个文件"; continue; }
  guard "$x" || continue
  { printf '%s\n' "$x"; grep -vxF "$x" "$REC" | head -14; } > "$REC.new" && mv -f "$REC.new" "$REC"
  go "$x"
done
LAUNCH
chmod 755 "$CMD"; ok "双击桌面上的“玩Windows游戏”，把游戏的 exe 拖进去按回车"
say "苹果分区还剩 $(free) GB。大型游戏一般要 50～150 GB，放移动硬盘或者 Windows 盘里也能直接开"
exit 0
