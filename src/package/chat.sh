#!/bin/bash
# 本地大模型聊完就把显存还给系统。由 nvidia-all.command ai 运行
#   以前窗口开着，模型就一直占着三个多 GB 显存；这个显卡驱动不会像 Windows 那样把闲着的显存让给别的程序，播放器就没地方放画面了。
#   新的聊天程序：答完几秒没有新问题，装着模型的那一半自己退出，显存全部还回去；你一打字它就开始载入，约两秒。
#   它写字的时候，也少占一点显卡的时间，让播放器先画。占多少合适，在这台电脑上放你自己的视频测出来。
# 不改驱动，不用重启。不行就保留原来的图标。
export LC_ALL=en_US.UTF-8
PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH
MODE="${1:-auto}"; KIT="$HOME/Library/Application Support/nvgame"; MEM="$KIT/cardmem"; CACHE="$HOME/Downloads/ai-cache"; ICON="$HOME/Desktop/本地大模型.command"; OLD="$KIT/chat-old.command"
R="$HOME/Library/Application Support/GeekAudio/Hackintosh-cuda-Inference/v0.2.9"; OWN=/Library/GPUBundles/nvmtl/libvulkan_nouveau.dylib
T=$(date +%H%M%S); N="chat4-$T"; W=""; O=""; LOG=/dev/null; BG=""; ARM=0; NEW=0
rec()  { printf '%s\n' "$*" >> "$LOG" 2>/dev/null; }
say()  { printf '%s\n' "$*"; rec "$*"; }
step() { printf '\n%s\n' "$*"; rec "$*"; }
ok()   { printf '\033[32m  [好] %s\033[0m\n' "$*"; rec "[ok] $*"; }
note() { printf '\033[33m  [注意] %s\033[0m\n' "$*"; rec "[note] $*"; }
die()  { printf '\n\033[31m停止：%s\033[0m\n' "$*" >&2; rec "[stop] $*"; exit 1; }
tell() { [ -z "$Y9REP" ] || printf '%s\n' "$*" >> "$Y9REP/say-chat4.txt"; }
sha()  { shasum -a 256 "$1" 2>/dev/null | awk '{print $1}'; }
limit() { perl -e 'alarm shift; exec {$ARGV[0]} @ARGV; exit 127' "$@"; }
quit() {   # 停掉后台的大模型，等它把显存还完
  [ -n "$BG" ] || return 0
  local k; for k in $(pgrep -P "$BG") "$BG"; do kill "$k"; done 2>/dev/null; { wait "$BG"; } 2>/dev/null; BG=""; pkill -9 -x nvchat 2>/dev/null; sleep 1.5
}

[ "$(uname)" = Darwin ] || die "请在 macOS 里运行"
[ "$(id -u)" != 0 ] || die "不要加 sudo 运行"
case "$MODE" in auto|undo) ;; *) die "只有两种用法：不加任何字，或者在后面加 undo";; esac
if [ "$MODE" = undo ]; then
  if [ -f "$OLD" ]; then cp "$OLD" "$ICON" && chmod 755 "$ICON" || { note "没有换回，把窗口截图发回来"; exit 1; }; fi
  rm -f "$R/bin/nvchat" "$R/nvchat-infer" "$OLD"; ok "“本地大模型”已换回原来的"; exit 0
fi
W=$(mktemp -d /tmp/chat4.XXXXXX) || exit 1; O="$W/$N"; mkdir -p "$O" "$KIT" "$CACHE" || exit 1; LOG="$O/run.txt"; : > "$LOG"; S=$(date '+%Y-%m-%d %H:%M:%S')
finish() {
  local r=$?; [ "$ARM" = 1 ] || exit "$r"
  trap - EXIT INT HUP; quit; [ "$r" = 0 ] || [ "$NEW" = 0 ] || rm -f "$R/bin/nvchat" "$R/nvchat-infer"
  cp /Library/Logs/nvroom.log "$O/room.txt" 2>/dev/null
  limit 60 sudo -n log show --start "$S" --style compact --predicate 'process == "kernel" AND (sender BEGINSWITH "NVRM" OR sender == "NVAccel")' 2>/dev/null | grep -iE 'fail|refus|error|timeout|memory|Xid|fault' | tail -n 400 > "$O/kernel.txt"
  NMU=$(id -un); export NMU; find "$O" -type f -exec perl -pi -e 's/\Q$ENV{NMU}\E/USER/g' {} +
  if [ -n "$Y9REP" ]; then cp -R "$O" "$Y9REP/"; else ( cd "$W" && zip -qr "$HOME/Desktop/$N.zip" "$N" ); fi || step "记录没能存下来，把窗口截图发回来"
  exit "$r"
}
ARM=1; trap finish EXIT; trap 'exit 130' INT HUP

# ==================== 1. 检查 ====================
step "1/3 检查"
C="$W/nvchat"; MT="$W/mactest"
cp "$X_DIR/nvchat" "$C" && CS=$(sha "$C") || die "文件不完整，重新下载一次"
cp "$X_DIR/mactest6" "$MT" || die "文件不完整，重新下载一次"
chmod 755 "$C" "$MT"
[ -f "$ICON" ] && [ -x "$R/llama-infer" ] || { say "  没有装“本地大模型”，不用做"; tell "没有装“本地大模型”，不用做"; exit 0; }
SRC="$ICON"; ! grep -q nvchat "$ICON" || SRC="$OLD"
M=$(sed -n 's/^R=.* M="\([^"]*\)".*/\1/p' "$SRC" 2>/dev/null | head -n 1); HOW=$(sed -n 's/^R=.* MODE="\([a-z]*\)".*/\1/p' "$SRC" 2>/dev/null | head -n 1); A=$(sed -n 's/^R=.* A="\([^"]*\)".*/\1/p' "$SRC" 2>/dev/null | head -n 1)
rec "model $M, mode $HOW, options $A"
[ -f "$M" ] || die "没找到模型文件，“本地大模型”保持原来的"
[ -n "$HOW" ] || { say "  现在的“本地大模型”是用处理器算的，不占显存，不用改"; tell "“本地大模型”不占显存，不用改"; exit 0; }
[ "$HOW" != own ] || { CUDA_VK_ICD_LIBRARY="$OWN"; export CUDA_VK_ICD_LIBRARY; }
case "$A" in *"-fa on"*) FA=on;; *) FA="";; esac
if [ "$(sha "$R/bin/nvchat")" = "$CS" ] && grep -q nvchat "$ICON"; then ok "已经装好了"; exit 0; fi
cp "$C" "$R/bin/nvchat" && chmod 755 "$R/bin/nvchat" && NEW=1 || die "写不进去，“本地大模型”保持原来的"
sed -e 's|^llama="\$root/bin/llama-completion"|llama="$root/bin/nvchat"|' -e 's|^exec "\$llama" --device CUDA0 "\$@"|exec "$llama" "$@"|' "$R/llama-infer" > "$R/nvchat-infer" && chmod 755 "$R/nvchat-infer"
grep -qxF 'llama="$root/bin/nvchat"' "$R/nvchat-infer" && grep -qxF 'exec "$llama" "$@"' "$R/nvchat-infer" || die "启动程序不是我认识的版本，“本地大模型”保持原来的"
free() { "$MEM" 2>/dev/null | sed -n 's/^CARD total [0-9]* MB, free \([0-9]*\) MB.*/\1/p' | head -n 1; }
model() { ( [ -z "$FA" ] || { LLAMA_ARG_FLASH_ATTN=on; export LLAMA_ARG_FLASH_ATTN; }; [ -z "$SLICE" ] || { NVRM_TSG_TIMESLICE_US=$SLICE; export NVRM_TSG_TIMESLICE_US; }; exec "$R/nvchat-infer" "$M" -c 4096 -mem "$MEM" "$@" ); }
SLICE=""; F0=$(free)
( model --ask "法国的首都是巴黎，日本的首都是东京。中国的首都是哪座城市？只回答城市的名字" > "$O/ask.txt" 2> "$O/ask.err" ) & P=$!; ( sleep 120; kill "$P" 2>/dev/null; pkill -9 -x nvchat ) & D=$!; { wait "$P"; r=$?; kill $(pgrep -P "$D") "$D"; wait "$D"; } 2>/dev/null
tail -c 3000 "$O/ask.txt" >> "$LOG"; LOAD=$(sed -n 's/^ANSWER .* load \([0-9.]*\) .*/\1/p' "$O/ask.txt" | tail -n 1 | awk '{printf "%.1f", $1}'); sleep 1; rec "free before $F0, after $(free); exit $r load $LOAD"
[ "$r" = 0 ] && grep -q '北京' "$O/ask.txt" || die "新的聊天程序在这台电脑上没有答对，“本地大模型”保持原来的"
ok "新的聊天程序能用，载入一次 ${LOAD} 秒"

# ==================== 2. 放着视频测 ====================
V="$HOME/Downloads/IMG_9896.MOV"
[ -f "$V" ] || V=$(find "$HOME/Downloads" "$HOME/Desktop" "$HOME/Movies" -maxdepth 2 -type f \( -iname '*.mov' -o -iname '*.mp4' \) -size +20000k 2>/dev/null | head -n 1)
tv() {   # 名字：放 8 秒视频，看少了几张画面。结果在 MISS（没有结果就是空的）
  limit 60 "$MT" play "$V" 8 > "$O/tv-$1.txt" 2> "$O/tv-$1.err"; echo "exit $?" >> "$O/tv-$1.txt"; { echo "== $1, free $(free) MB"; "$MEM"; cat "$O/tv-$1.txt"; } >> "$O/memory.txt" 2>&1
  MISS=$(awk '/^PLAY /{n = split($0, a, " "); for (i = 1; i < n; i++) v[a[i]] = a[i + 1]; if (v["metrics"] == "yes" && v["pictures"] + 0 > 30) { t = v["of"] + 0; m = v["missing"]; b = (t - v["movie"]) * v["pictures"] / t; if (b > m + 30) m = b; printf "%d", m } } /^STOP the movie does not open/{printf "99999"}' "$O/tv-$1.txt"); rec "$1: missing ${MISS:-?}, $(grep '^PLAY' "$O/tv-$1.txt")"
}
show() { case "$1" in '') echo "没测到";; 99999) echo "视频打不开";; *) echo "$1 张";; esac; }
until_text() { local i=0; while [ $i -lt 60 ]; do ! grep -aq "$2" "$1" 2>/dev/null || return 0; kill -0 "$BG" 2>/dev/null || return 1; sleep 0.5; i=$((i + 1)); done; return 1; }
speed() { sed -n 's/^ANSWER .* speed \([0-9.]*\) .*/\1/p' "$1" | tail -n 1; }
BEST=""; IDLE=""; HOLD=""; BUSY=""; BB=""
if [ -f "$V" ]; then
  step "2/3 放着视频测，约 1 分半。屏幕上会一次次弹出视频窗口，先别动电脑"
  tv nothing; IDLE=$MISS
  model --hold 60 > "$O/hold.txt" 2> "$O/hold.err" & BG=$!
  if until_text "$O/hold.txt" '^LOADED'; then tv loaded; HOLD=$MISS; fi; quit
  tv released; BACK=$MISS
  for s in none 1000 300; do   # 每次最多连着用显卡多久（微秒）；none 是驱动原来的
    SLICE=""; [ "$s" = none ] || SLICE=$s
    model --busy 60 > "$O/busy-$s.txt" 2> "$O/busy-$s.err" & BG=$!
    if until_text "$O/busy-$s.txt" '^ANSWER'; then tv "writing-$s"; q=$(speed "$O/busy-$s.txt"); rec "slice $s: missing ${MISS:-?}, words a second ${q:-?}"
      if [ "$s" = none ]; then BUSY=$MISS; BB=$MISS; Q0=$q
      elif [ -n "$MISS" ] && [ -n "$BB" ] && awk -v m="$MISS" -v b="$BB" -v q="$q" -v z="$Q0" 'BEGIN {exit !(m + 5 < b * 0.8 && q + 0 >= z * 0.6)}'; then BEST=$s; BB=$MISS; fi   # 画面少丢了，写字没有慢太多，才用
    fi; quit
  done
  SLICE=$BEST; rec "nothing $IDLE, loaded $HOLD, released $BACK, writing $BUSY, best ${BEST:-as it is} $BB"
  WR=$(show "$BUSY"); [ -z "$BEST" ] || WR="$WR → $(show "$BB")"
  if [ -n "$IDLE" ]; then say "  8 秒视频里没赶上的画面。什么都没开：$(show "$IDLE")；模型占着显存：$(show "$HOLD")；它把显存还了以后：$(show "$BACK")；它正在写字时：${WR}"
    tell "放 8 秒视频没赶上的画面。模型占着显存：$(show "$HOLD")；还了以后：$(show "$BACK")；什么都没开：$(show "$IDLE")；它正在写字时：${WR}"; fi
else step "2/3 没找到能测的视频，跳过"; fi

# ==================== 3. 换图标 ====================
step "3/3 换上"
grep -q nvchat "$ICON" || cp "$ICON" "$OLD" || die "备份没有成功，“本地大模型”保持原来的"
{ cat <<EOF
#!/bin/bash
# 双击就能和电脑里的大模型聊天，不联网也能用。答完几秒没有新问题，显存就全部还给系统
R="$R"; M="$M"; MEM="$MEM"; ERR="$CACHE/chat.txt"; MODE="$HOW"; A="$A"
EOF
[ -z "$FA" ] || echo 'export LLAMA_ARG_FLASH_ATTN=on'
[ "$HOW" != own ] || echo "export CUDA_VK_ICD_LIBRARY=$OWN"
[ -z "$BEST" ] || echo "export NVRM_TSG_TIMESLICE_US=$BEST"
cat <<'EOF'
clear; "$R/nvchat-infer" "$M" -c 4096 -idle 6 -mem "$MEM" 2> "$ERR"
r=$?; [ "$r" = 0 ] || { echo; echo "没有跑起来。把这个窗口截图发回来"; }
EOF
} > "$W/icon" && cp "$W/icon" "$ICON" && chmod 755 "$ICON" || die "图标没能写进去"
NEW=0; ok "装好了：以后双击“本地大模型”，答完 6 秒没有新问题就把显存还给系统，再打字自动载入（约 ${LOAD} 秒）"
exit 0
