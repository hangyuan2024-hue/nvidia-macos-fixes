#!/bin/bash
# 本地大模型，用显卡来算（RTX 30、40、50 系；别的卡用处理器算）。由 nvidia-all.command ai 运行
#   断了就再运行一次，会接着下。装好以后双击桌面上的“本地大模型”就能聊天
#   运行程序：Hackintosh-cuda v0.2.9（作者 GeekAudio；含 llama.cpp），许可 PolyForm Noncommercial 1.0.0：https://polyformproject.org/licenses/noncommercial/1.0.0
#     Required Notice: Copyright (c) 2026 NullMoth Systems (https://nullmothsystems.com)
#     原版只能在 macOS 26 上启动，缺的是一个用不到的系统函数；这里把它改成“可以没有”，再带上 v0.2.11 对 RTX 30 系列启动失败的修复
#   模型：Qwen3-4B Q4_K_M（通义千问官方，2.5 GB，6 GB 显存放得下）
# 下载来源会自动测速选最快的，文件都按写死的 SHA-256 核对。不改驱动、不用重启。
export LC_ALL=en_US.UTF-8
PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH
VER=v0.2.9; ZIP="Hackintosh-cuda-$VER.zip"; ZSUM=75a24e59f3864a894971133dbcd879db5d853df99789fb3bcb8b174c67493074
GGUF=Qwen3-4B-Q4_K_M.gguf; GSUM=7485fe6f11af29433bc51cab58009521f205840f5b4ae3a32fa7f92e8534fdf5
GH="https://github.com/GeekAudio/Hackintosh-cuda/releases/download/$VER/$ZIP"
CACHE="$HOME/Downloads/ai-cache"; MODELS="$HOME/Models/Qwen3-4B"
ROOT="$HOME/Library/Application Support/GeekAudio/Hackintosh-cuda-Inference"; R="$ROOT/$VER"; READY="$R/ready"
SMI=/Library/GPUBundles/nvmtl/bin/nvmtl-smi; OWN=/Library/GPUBundles/nvmtl/libvulkan_nouveau.dylib; MEM="$HOME/Library/Application Support/nvgame/cardmem"
case "$X_GEN" in ga) SM=sm_86;; ad) SM=sm_89;; gb) SM=sm_120;; *) SM="";; esac; [ "${X_VRAM:-0}" = 0 ] || [ "$X_VRAM" -ge 3500 ] || SM=""   # 这一代显卡用哪一份；空的就用处理器算
TH=$(sysctl -n hw.physicalcpu 2>/dev/null); case "$TH" in ''|*[!0-9]*) TH=4;; esac; [ "$TH" -le 8 ] || TH=8
PARTS=8; T=$(date +%H%M%S); LOG="${Y9REP:-$HOME/Desktop}/ai2-$T.txt"
SEND="把桌面上的 ai2-$T.txt 发回来"; [ -z "$Y9REP" ] || SEND="记录会和别的一起打包"; NOWF="$CACHE/testing"   # 显卡正在试算的记号
rec()  { printf '%s\n' "$*" >> "$LOG" 2>/dev/null; }
step() { printf '\n%s\n' "$*"; rec "$*"; }
say()  { printf '  %s\n' "$*"; rec "$*"; }
ok()   { printf '\033[32m  [好] %s\033[0m\n' "$*"; rec "[ok] $*"; }
note() { printf '\033[33m  [注意] %s\033[0m\n' "$*"; rec "[note] $*"; }
die()  { printf '\n\033[31m停止：%s\033[0m\n' "$*" >&2; rec "[stop] $*"; rm -f "$NOWF"; exit 1; }
sum()  { shasum -a 256 "$1" 2>/dev/null | awk '{print $1}'; }
size() { if [ -f "$1" ]; then wc -c < "$1" | tr -d ' '; else echo 0; fi; }
limit() { perl -e 'alarm shift; exec {$ARGV[0]} @ARGV; exit 127' "$@"; }
stopall() { local p; for p in $(jobs -p); do kill $(pgrep -P "$p") "$p" 2>/dev/null; done; }
trap 'stopall; rm -f "$NOWF"; echo; echo "已暂停，再运行一次会接着下载"; exit 130' INT TERM HUP

[ "$(uname)" = Darwin ] || die "请在 macOS 里运行"
[ "$(id -u)" != 0 ] || die "不要加 sudo 运行"
mkdir -p "$CACHE" "$MODELS" "$ROOT" || die "建不了文件夹"
: > "$LOG"; ( caffeinate -dims -w $$ >/dev/null 2>&1 & )   # 运行期间不让电脑睡眠

# ---------- 线路：直连、系统代理、Clash 常用端口 ----------
ROUTES="direct"
add() { case " $ROUTES " in *" $1 "*) ;; *) ROUTES="$ROUTES $1";; esac; }
SP=$(scutil --proxy 2>/dev/null); g() { printf '%s\n' "$SP" | awk -v k="$1" '$1 == k {print $3; exit}'; }
[ "$(g HTTPSEnable)" = 1 ] && add "http://$(g HTTPSProxy):$(g HTTPSPort)"
[ "$(g SOCKSEnable)" = 1 ] && add "socks5h://$(g SOCKSProxy):$(g SOCKSPort)"
for p in 7897 7890 7899; do nc -z -w 1 127.0.0.1 $p >/dev/null 2>&1 && add "http://127.0.0.1:$p"; done
net() { local r="$1"; shift; if [ "$r" = direct ]; then curl --noproxy '*' "$@"; else curl -x "$r" "$@"; fi; }
BU=""; BR=""; BAD=" "; REAL=""   # REAL：试过的线路真正下载时有多快（KB/s）
real() { printf '%s\n' "$REAL" | awk -v k="$1" '$1 == k {v = $2} END {print v}'; }
same() {   # 线路 地址 校验值：先问网站这个文件的校验值，明确不一样就不用它（问不到就先下再核对）
  local t
  case "$2" in
    https://modelscope.cn/*) t=$(net "$1" -fsSL -m 12 "https://modelscope.cn/api/v1/models/$P/repo/files?Revision=master&Recursive=true" 2>/dev/null | tr ',{}' '\n\n\n' | grep -i sha256);;
    *) t=$(net "$1" -sI -m 12 "$2" 2>/dev/null | grep -i '^x-linked-etag');;
  esac
  [ -z "$t" ] || printf '%s\n' "$t" | grep -qi "$3"
}
pick() {   # 校验值 地址...：每个地址、每条线路各测几秒，选最快的；下载时实际很慢的线路按实际速度算
  local u r s k h want="$1"; shift; BU=""; BR=""; TOP=0
  for u; do for r in $ROUTES; do
    h=${u#https://}; h=${h%%/*}; case "$BAD" in *" $h "*) continue;; esac
    case "$u" in https://github.com/*|https://huggingface.co*) ;; *) [ "$r" = direct ] || continue;; esac   # 国内镜像只测直连
    k=$(real "$h|$r")
    if [ -n "$k" ]; then s=$k; say "$(printf '%-22s %-24s 刚才实际 %s KB/s' "$h" "$r" "$s")"
    else
      s=$(net "$r" -fsSL --connect-timeout 5 -m 6 -r 0-8388607 -o /dev/null -w '%{speed_download}' "$u" 2>/dev/null); s=${s%%[.,]*}; s=$((${s:-0} / 1024))
      if [ "$s" -gt 0 ] && ! same "$r" "$u" "$want"; then say "$(printf '%-22s 文件和官方的不一样，不用它' "$h")"; BAD="$BAD$h "; continue; fi
      say "$(printf '%-22s %-24s %s KB/s' "$h" "$r" "$s")"
    fi
    [ "$s" -gt "$TOP" ] && { TOP=$s; BU=$u; BR=$r; }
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
count() { local i; now=0; for i in $(seq 1 $PARTS); do now=$((now + $(size "$1.p$i"))); done; }
get() {   # 目标文件 校验值 地址...
  local o="$1" want="$2" p tot i a b len pids done0 begin now sp avg n h good again=2; shift 2; SEEN=""; p="$CACHE/$(basename "$o")"
  if [ -f "$o" ] && [ "$(sum "$o")" = "$want" ]; then ok "$(basename "$o") 已经下载好"; return 0; fi
  while :; do
    say "测速选线路"; pick "$want" "$@" || { say "所有线路都连不上"; return 1; }
    tot=$(net "$BR" -fsSL --connect-timeout 15 -m 30 -r 0-0 -D - -o /dev/null "$BU" 2>/dev/null | tr -d '\r' | awk 'tolower($1) == "content-range:" {split($3, x, "/"); t = x[2]} END {print t}')
    case "$tot" in ''|*[!0-9]*) say "服务器没有返回文件大小"; return 1;; esac
    if [ -f "$p.total" ] && [ "$(cat "$p.total")" != "$tot" ]; then for i in $(seq 1 $PARTS); do : > "$p.p$i"; done; fi; echo "$tot" > "$p.total"
    h=${BU#https://}; h=${h%%/*}; say "用 ${h}（${BR}），共 $((tot / 1048576)) MB"
    len=$(( (tot + PARTS - 1) / PARTS )); pids=""; good=1; n=0
    for i in $(seq 1 $PARTS); do a=$(( (i - 1) * len )); b=$(( i * len - 1 )); [ $b -ge "$tot" ] && b=$((tot - 1)); part "$BR" "$BU" $a $b "$p.p$i" & pids="$pids $!"; done
    count "$p"; done0=$now; begin=$now
    while :; do
      i=$(jobs -pr); count "$p"   # 先看还有没有在下的，再数大小，最后一行才是准的
      sp=$(( (now - done0) / 1024 / 2 )); done0=$now; printf '\r  %3d%%  %d / %d MB  %d KB/s      ' $((now * 100 / tot)) $((now / 1048576)) $((tot / 1048576)) $sp
      [ -n "$i" ] || break
      sleep 2; n=$((n + 1))
      if [ $((n % 25)) = 0 ] && [ "$again" -gt 0 ]; then   # 每 50 秒看一次：比测速时慢得多、而且还要下很久，就换线路
        count "$p"; avg=$(( (now - begin) / 1024 / 50 )); begin=$now; rec "$(date +%T) average $avg KB/s, measured before $TOP KB/s"
        if [ $((avg * 3)) -lt "$TOP" ] && [ $(( (tot - now) / 1024 )) -gt $((avg * 240)) ]; then
          again=$((again - 1)); REAL="$REAL
$h|$BR $avg"; echo; say "实际只有 $avg KB/s，换一条线路再试（已经下好的不用重下）"; good=2; break
        fi
      fi
    done
    if [ "$good" = 2 ]; then { stopall; for i in $pids; do wait "$i"; done; } 2>/dev/null; continue; fi
    echo; for i in $pids; do wait "$i" || good=0; done
    break
  done
  rec "$(date +%T) done"; [ $good = 1 ] || { say "没下完，进度已保留"; return 1; }
  : > "$p.all"; for i in $(seq 1 $PARTS); do cat "$p.p$i" >> "$p.all" || { say "磁盘写不下"; return 1; }; : > "$p.p$i"; done
  SEEN=$(sum "$p.all"); rec "sha $SEEN"
  if [ "$SEEN" = "$want" ]; then mv -f "$p.all" "$o" && rm -f "$p.total" "$p".p[1-8] && ok "下载完成，核对一致"; return 0; fi
  BAD="$BAD$h "; say "核对不一致，不再用 $h"; rm -f "$p.all"; return 1
}
free() { df -k "$HOME" | awk 'NR == 2 {print int($4 / 1048576)}'; }

# ==================== 1 ====================
step "1/4 检查"
if [ -s "$NOWF" ]; then cat "$NOWF" >> "$CACHE/died"; rm -f "$NOWF"; fi   # 上次显卡试算时电脑死机了：不再让显卡算，用处理器
[ -d /Library/GPUBundles/nvmtl ] || die "没找到显卡驱动"
if [ ! -f "$MODELS/$GGUF" ] && [ "$(free)" -lt 7 ]; then die "磁盘剩余空间不够，至少留 7 GB"; fi
find "$CACHE" -maxdepth 1 -type d -name 'x.??????' -exec rm -rf {} + 2>/dev/null   # 上次没解压完留下的
ok "可以装，硬盘还剩 $(free) GB"

# ==================== 2 ====================
step "2/4 安装运行程序"
if [ -f "$READY" ] && [ "$(cat "$READY")" = "007b029df3a4dc3d2404b76bfe4d2794a53c78d7a94aba43e9bae2f2bbd0e780" ] && [ -x "$R/bin/llama-completion" ] && { [ -z "$SM" ] || [ -d "$R/targets/$SM" ]; }; then ok "已经装好"
else
  n=0; until get "$CACHE/$ZIP" "$ZSUM" "https://ghfast.top/$GH" "https://gh-proxy.com/$GH" "$GH"; do n=$((n + 1)); [ $n -lt 3 ] || die "下载失败。换一个 Clash 节点后再运行一次，会接着下"; done
  W=$(mktemp -d "$CACHE/x.XXXXXX") || die "建不了临时文件夹"; S="$W/Hackintosh-cuda-$VER"
  unzip -q "$CACHE/$ZIP" -d "$W" 2>> "$LOG" || die "解压失败，可能是硬盘满了"

  L="$S/bin/libllama-common.1.1.0.dylib"
  [ "$(sum "$L")" = 6f33463fc8371868a281d8be82ed4abd393443c886dbe535e1ef682f9d6847ad ] || die "运行程序的版本不对"
  perl -e '
    my ($f, @e) = @ARGV; open(my $h, "+<:raw", $f) or die "open\n";
    while (my ($o, $x, $y) = splice @e, 0, 3) {
      $x = pack("H*", $x); $y = pack("H*", $y); my $b; seek($h, $o, 0); read($h, $b, length $x); $b eq $x or die "mismatch at $o\n"; seek($h, $o, 0); print $h $y;
    }
    close $h or die "write\n";' "$L" 3741877 d8 d9 6036094 f325e347bb40dc4373ae68642ffb9855dd60f446dca328cb66419669d3cacedb c09abb4837b9c0d48e6961bc87212feb9f781c8a2f43986c834a961e691def71 2>> "$LOG" && [ "$(sum "$L")" = 007b029df3a4dc3d2404b76bfe4d2794a53c78d7a94aba43e9bae2f2bbd0e780 ] || die "补丁没有打上"
  rm -rf "${S:?}/bin/speculative"; for k in sm_86 sm_89 sm_120; do [ "$k" = "$SM" ] || rm -rf "${S:?}/targets/$k"; done; if [ -z "$SM" ] || [ -d "$S/targets/$SM/renderer" ]; then rm -rf "${S:?}/renderer"; fi   # 别的显卡用的，不装
  if [ "$SM" = sm_86 ]; then tar -xzf "$X_DIR/overlay.tgz" -C "$S" 2>> "$LOG" || die "解压失败，可能是硬盘满了"; fi   # v0.2.11 对 RTX 30 系启动失败的修复
  codesign --verify --strict "$L" >> "$LOG" 2>&1 || { rec "signing again"; codesign -f -s - "$L" >> "$LOG" 2>&1; }
  rm -rf "${R:?}"; mv "$S" "$R" && ln -sfn "$VER" "$ROOT/current" && echo "007b029df3a4dc3d2404b76bfe4d2794a53c78d7a94aba43e9bae2f2bbd0e780" > "$READY" || die "装不进去"
  rm -rf "${CACHE:?}/${W##*/}"; ok "装好了"
fi

# ==================== 3 ====================
step "3/4 让显卡试算一次"
REN="$R/targets/$SM/renderer/libvulkan_nouveau.dylib"; [ -f "$REN" ] || REN="$R/renderer/libvulkan_nouveau.dylib"
MODE=""   # 空：显卡算不了；bundled：用它自带的渲染库；own：用驱动自己的
try() {   # 名字 渲染库
  rec "--- $1"; printf '%s\n' "$1" > "$NOWF"; sync
  ( [ "$1" = bundled ] || export CUDA_VK_ICD_LIBRARY="$2"; limit 120 "$R/llama-infer" --list-devices ) > "$CACHE/dev.txt" 2>&1; cat "$CACHE/dev.txt" >> "$LOG"
  grep -q 'CUDA0' "$CACHE/dev.txt" && ( export CUDA_VK_ICD_LIBRARY="$2"; limit 120 "$R/targets/$SM/bin/vector_add" "$R/targets/$SM/cuda/kernels/vector_add.$SM.cubin" ) >> "$LOG" 2>&1; local r=$?
  rec "$1: exit $r"; rm -f "$NOWF" "$CACHE/dev.txt"; [ "$r" = 0 ] && MODE=$1
}
if [ -s "$CACHE/died" ]; then rec "the computer died in: $(cat "$CACHE/died")"; note "上次显卡试算时电脑死机了，不再让显卡算，用处理器来算（慢一些）"
elif [ -z "$SM" ]; then rec "no target for $X_GEN with $X_VRAM MB"; say "这张卡算不了大模型（要 RTX 30 系以后、4 GB 以上的显存），用处理器来算"
else try bundled "$REN" || try own "$OWN"; fi
if [ -n "$MODE" ]; then ok "显卡能算"; elif [ -n "$SM" ] && [ ! -s "$CACHE/died" ]; then { [ -x "$SMI" ] && limit 10 "$SMI"; } >> "$LOG" 2>&1; note "显卡试算没通过，先用处理器来算（慢一些）"; fi

# ==================== 4 ====================
step "4/4 下载模型（约 2.5 GB）并测速"
P=Qwen/Qwen3-4B-GGUF; n=0; SEEN=""; LAST=none
until get "$MODELS/$GGUF" "$GSUM" "https://modelscope.cn/models/$P/resolve/master/$GGUF" "https://hf-mirror.com/$P/resolve/main/$GGUF" "https://huggingface.co/$P/resolve/main/$GGUF"; do
  n=$((n + 1)); [ "$SEEN" != "$LAST" ] || die "两次下载到的文件都和记录的校验值不一样，$SEND"
  [ -z "$SEEN" ] || LAST=$SEEN; [ $n -lt 4 ] || die "下载失败，再运行一次会接着下"
done
llama() {   # 参数...：按现在的方式（MODE）运行
  case "$MODE" in
    bundled) "$R/llama-infer" -m "$MODELS/$GGUF" -ngl 99 "$@";;
    own) CUDA_VK_ICD_LIBRARY="$OWN" "$R/llama-infer" -m "$MODELS/$GGUF" -ngl 99 "$@";;
    *) DYLD_LIBRARY_PATH="$R/bin" "$R/bin/llama-completion" -m "$MODELS/$GGUF" --device none -ngl 0 -t "$TH" "$@";;
  esac
}
ask() {   # 名字 字数 提问 参数...：结果在 out.txt，速度在 V
  local n=$1 c=$2 q=$3 r; shift 3; rec "--- $n ($MODE) $*"; [ ! -x "$MEM" ] || "$MEM" >> "$LOG" 2>&1
  ( sleep 12; [ -x "$SMI" ] && "$SMI" > "$CACHE/smi.txt" ) 2>/dev/null & local s=$!
  llama -c 2048 --temp 0 --no-conversation --perf -n "$c" -p "$q" "$@" > "$CACHE/out.txt" 2> "$CACHE/err.txt" < /dev/null & local m=$!; ( sleep 240; kill $(pgrep -P "$m") "$m" ) 2>/dev/null & local d=$!
  { wait "$m"; r=$?; kill $(pgrep -P "$d") "$d" $(pgrep -P "$s") "$s"; wait "$d" "$s"; } 2>/dev/null
  rec "exit $r"; grep -aE 'offloaded|CUDA0 (model|KV|compute)|eval time|tokens per second|rror|ailed|assert' "$CACHE/err.txt" | tail -25 >> "$LOG"; [ "$r" = 0 ] || tail -c 2500 "$CACHE/err.txt" >> "$LOG"; head -c 1500 "$CACHE/out.txt" >> "$LOG"; rec ""
  [ ! -s "$CACHE/smi.txt" ] || { grep -E 'clock_mhz_(graphics|memory)|power_w|util_gpu' "$CACHE/smi.txt" >> "$LOG"; rm -f "$CACHE/smi.txt"; }
  V=$(grep -a 'eval time' "$CACHE/err.txt" | grep -v prompt | sed -n 's/.*[ ,]\([0-9.]*\) tokens per second.*/\1/p' | tail -1); V=${V:-0}; return "$r"
}
sane() { local q="法国的首都是巴黎，日本的首都是东京，中国的首都是"; ask "$1" 12 "$q" $2 && grep -q '北京' "$CACHE/out.txt"; }   # 答得对才算数
quick() { ask "$1" 200 "请用大约二百字介绍一下长城的历史。" $2 && [ "$(size "$CACHE/out.txt")" -gt 200 ]; }
run() {   # 名字 参数：先看答得对不对，再测速
  [ -z "$MODE" ] || { printf '%s\n' "$1" > "$NOWF"; sync; }
  sane "$1" "$2" && quick "$1" "$2"; local r=$?; rm -f "$NOWF"; return "$r"
}
A=""; S=0; G=$MODE   # A：选中的参数，S：速度
if [ -n "$MODE" ]; then
  say "测试模型，大约两分钟"; F=""
  if run "$MODE-plain" ""; then F=1; S=$V
    if run "$MODE-flash" "-fa on -ctk f16 -ctv f16" && awk -v a="$S" -v b="$V" 'BEGIN {exit !(b > a * 1.05)}'; then A="-fa on -ctk f16 -ctv f16"; S=$V; fi
  elif run "$MODE-one" "-b 1 -ub 1"; then F=1; A="-b 1 -ub 1"; S=$V
  elif [ "$MODE" = bundled ] && try own "$OWN" && run own-one "-b 1 -ub 1"; then F=1; A="-b 1 -ub 1"; S=$V; fi
  if [ -z "$F" ]; then MODE=""; note "显卡算这个模型出错，先用处理器来算（慢一些）"; fi
fi
if [ -z "$MODE" ]; then run cpu "" || die "模型没有跑起来。$SEND"; S=$V; fi
WHO=显卡; [ -n "$MODE" ] || WHO=处理器
rec "chosen: mode ${MODE:-cpu} options $A speed $S"
if [ "$S" = 0 ]; then ok "能用（没有量到速度）"; else ok "${WHO}每秒能写约 ${S} 个词元（约等于每秒这么多个汉字）"; fi

C="$HOME/Desktop/本地大模型.command"
{ cat <<EOF
#!/bin/bash
# 双击就能和电脑里的大模型聊天，不联网也能用。用的是${WHO}
R="$R"; M="$MODELS/$GGUF"; MEM="$MEM"; ERR="$CACHE/chat.txt"; MODE="$MODE"; A="$A"; TH="$TH"
EOF
cat <<'EOF'
clear; N=4096; [ -n "$MODE" ] || N=8192
if [ -n "$MODE" ] && [ -x "$MEM" ]; then   # 看还剩多少显存，决定能记住多长的对话
  F=$("$MEM" 2>/dev/null | sed -n 's/^CARD total [0-9]* MB, free \([0-9]*\) MB.*/\1/p')
  case "$F" in ''|*[!0-9]*) ;; *) if [ "$F" -lt 3300 ]; then echo "显卡内存只剩 ${F} MB，不够用。先退出剪映、游戏或浏览器，再双击一次"; exit 1; elif [ "$F" -lt 4300 ]; then N=2048; elif [ "$F" -ge 4900 ]; then N=8192; fi;; esac
fi
echo "正在载入模型。看到 > 就可以打字提问，按回车发送；退出按 Ctrl+C"; echo
set -- -m "$M" -c "$N" $A -cnv --context-shift --temp 0.7 --top-p 0.8 --top-k 20 --min-p 0 --presence-penalty 1.5 -sys "你是一个乐于助人的助手，用中文简洁地回答。/no_think"
case "$MODE" in
  bundled) "$R/llama-infer" -ngl 99 "$@" 2> "$ERR";;
  own) CUDA_VK_ICD_LIBRARY=/Library/GPUBundles/nvmtl/libvulkan_nouveau.dylib "$R/llama-infer" -ngl 99 "$@" 2> "$ERR";;
  *) DYLD_LIBRARY_PATH="$R/bin" "$R/bin/llama-completion" --device none -ngl 0 -t "$TH" "$@" 2> "$ERR";;
esac
r=$?; [ "$r" = 0 ] || [ "$r" = 130 ] || { echo; echo "没有跑起来。把这个窗口截图发回来"; }
EOF
} > "$C"
chmod 755 "$C"; rm -f "$CACHE/out.txt" "$CACHE/err.txt" "$CACHE/smi.txt"
step "完成。双击桌面上的“本地大模型”开始聊天"
say "不想要了：删掉 ${MODELS}、${CACHE} 和 ${ROOT} 这三个文件夹"
