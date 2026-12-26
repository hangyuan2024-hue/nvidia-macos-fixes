#!/bin/bash
# N 卡黑苹果通用优化包：GTX 16 系、RTX 20 / 30 / 40 / 50 系都用这一个，macOS 15 和 26，显卡驱动 GeekAudio 3.4.1（第 13 版）
#   驱动是别的版本也能用一部分：视频编解码、处理器、硬盘；显示、图形、游戏那几样不动
#   只有一行命令：bash ~/Downloads/nvidia-all.command
#     自己看这台电脑是什么显卡、处理器、硬盘，驱动改到哪一步了，只装缺的、合适的；装一样测一样，不对的那一样自动换回
#     最多重启一次，登录以后自动接着验证
#   全部拿掉、驱动回到原版：bash ~/Downloads/nvidia-all.command undo
#   另外两样要下载东西，默认不装，想要就在后面加一个字：game 玩 Windows 游戏的环境（约 435 MB）    ai 本地大模型（约 2.5 GB）
# 改了什么（都改在驱动里，改之前都有备份；不碰 EFI 和 OpenCore 的配置）：
#   显示    HiDPI 桌面直接上屏，不再多复制一遍；不再出现两个鼠标；丢一次上屏回应能自己恢复
#   图形    系统画面程序不再每次复制只读的大图；8 位、10 位视频排队上传，不停下来等；剪映自带的 201 个画面程序补全
#   视频    解码给足时间，解坏的那一张自动重解，不花屏；编码按软件要的码率来，导出不糊
#   游戏    苹果原生游戏：一帧画完直接交给屏幕，着色器在后台编译
#   处理器  12 代以后有大小核的英特尔：速度的单位算对，干轻活不再越降越慢（小驱动 CoreSpeed）
#   硬盘    有的固态硬盘读完了不通知系统，最久干等一秒，卡一下就是它（小驱动 DiskWake，量出来有这个毛病才装）
# 驱动本体不在这个包里：没装驱动的话，它会先下载作者的安装包（约 137 MB，“下载”里已经有就直接用）装好，重启一次再接着做
# 来历和许可：在 NullMoth、HighDelay、GeekAudio 的显卡驱动上做的修改，不是他们发布的。免费使用，不能商用：PolyForm Noncommercial 1.0.0，https://polyformproject.org/licenses/noncommercial/1.0.0
# Required Notice: Copyright (c) 2026 NullMoth Systems (https://nullmothsystems.com)
export LC_ALL=en_US.UTF-8
PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH
MODE="${1:-auto}"; OUT=nvidia-all
KIT="$HOME/Library/Application Support/nvall"; REP="$KIT/report"; O="$REP"; J="$KIT/log"; DONE="$KIT/done"; FLAG=/Users/Shared/.nvall
ST=/Library/NullMoth/repair; S="$ST/all"; BK="$S/backup"; NAME=local.nvall.guard; DAEMON="/Library/LaunchDaemons/$NAME.plist"; AFTER=local.nvall.after; AGENT="$HOME/Library/LaunchAgents/$AFTER.plist"
GB=/Library/GPUBundles; PL="$GB/NVMTLDriver.bundle/Contents/MacOS/NVMTLDriver"; LB="$GB/nvmtl/libnvgame.dylib"; GC="$GB/nvmtl/nvgame.conf"; LS=@LS@
EXT=/Library/Extensions; FB="$EXT/NVRMFB.kext/Contents/MacOS/NVRMFB"; FBU=42A08FED-80B9-3EA8-A3EF-151B0FA5000; FBS=42A08FED-80B9-3EA8-A3EF-151B3EA90F80   # 显示驱动的编号：改过的，最后一位是第几版；原版的
KCD=/Library/KernelCollections; KC="$KCD/AuxiliaryKernelExtensions.kc"; KB=/System/Library/KernelCollections/BootKernelExtensions.kc; KS=/System/Library/KernelCollections/SystemKernelExtensions.kc; KRN=/System/Library/Kernels/kernel
CS=/Library/NullMoth/corespeed; CSI=local.y9000p.corespeed; CSD="/Library/LaunchDaemons/$CSI.plist"; DW=/Library/NullMoth/diskwake; DWI=local.y9000p.diskwake; DWD="/Library/LaunchDaemons/$DWI.plist"
BIG=/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/dyld_shared_cache_x86_64h
W=""; RP=""; LOG=/dev/null; KEEP=""; CAF=""; PEND=""; NEEDOK=""; NEWK=""; GONE=""; WANT=final; FILMS=""; ONE=""; TWO=""; DISKF=""
ARMED=0; BUSY=0; AGAIN=0; LOOKED=0; ROOT=0; SHOW=0; N=0; VIDEO=1; BOOK=0; RTX=1; PART=0   # PART 驱动是别的版本，只做和版本无关的几样；ARMED 正在改，守护放好了；BUSY 正在换驱动集合；AGAIN 要重启才生效；LOOKED 换过画面的驱动
rec()  { printf '%s\n' "$*" >> "$LOG" 2>/dev/null; }
say()  { printf '  %s\n' "$*"; rec "$*"; }
step() { printf '\n\033[1m%s\033[0m\n' "$*"; rec "== $*"; }
ok()   { printf '\033[32m  [好] %s\033[0m\n' "$*"; rec "[ok] $*"; }
note() { printf '\033[33m  [注意] %s\033[0m\n' "$*"; rec "[note] $*"; }
die()  { printf '\n\033[31m停止：%s\033[0m\n' "$*" >&2; rec "[stop] $*"; exit 1; }
tell() { ok "$*"; printf '%s\n' "$*" >> "$DONE"; }   # 做成的一样：最后的结果里再列一遍
sha()  { shasum -a 256 "$1" 2>/dev/null | awk '{print $1}'; }
limit() { perl -e 'alarm shift; exec {$ARGV[0]} @ARGV; exit 127' "$@"; }
halt() { [ -z "$1" ] || { kill "$1"; wait "$1"; } 2>/dev/null; }
mark() { printf '%s %s\n' "$*" "$(date +%s)" >> "$J"; sync; }
armed() { awk '$1 == "armed" {s = $2} $1 == "end" {s = ""} END {print s}' "$J" 2>/dev/null; }   # 装好了、还没做“重启以后”：装的那次开机的编号
seen() { awk '$1 == "armed" {n = 0} $1 == "after" {n++} END {print n + 0}' "$J" 2>/dev/null; }   # “重启以后”开始过几次
field() { awk -v n="$1" '$1 == "armed" {v = $n} END {print v}' "$J" 2>/dev/null; }   # 最近一次装的记录里的第几项
has()  { case " $1 " in *" $2 "*) return 0;; esac; return 1; }
pass() { [ "$ROOT" = 0 ] || return 0; say "需要开机密码（输入时不显示）"; sudo -v || exit 1; ROOT=1; ( while kill -0 $$ 2>/dev/null; do sudo -n true 2>/dev/null; sleep 20; done ) & KEEP=$!; }
plist() {   # 名字 程序……：开机或登录时由系统运行的一项
  local n="$1"; shift; printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0"><dict><key>Label</key><string>%s</string><key>ProgramArguments</key><array>' "$n"; printf '<string>%s</string>' "$@"; printf '</array><key>RunAtLoad</key><true/></dict></plist>\n'
}
delta() { perl "$W/delta.pl" "$W/deltas" "$@"; }
where() { awk -v k="$1" '$1 == "F" && $2 == k {print $4; exit}' "$W/deltas"; }
put() {   # 文件 目标 校验值：先放到旁边，核对后再换上；时间保持原来的
  sudo cp "$1" "$2.nvall-new" 2>> "$LOG" && sudo touch -r "$2" "$2.nvall-new" && sudo chown root:wheel "$2.nvall-new" && sudo chmod 755 "$2.nvall-new" && [ "$(sha "$2.nvall-new")" = "$3" ] && sudo mv -f "$2.nvall-new" "$2" 2>> "$LOG" && [ "$(sha "$2")" = "$3" ] && return 0
  sudo rm -f "$2.nvall-new"; return 1
}
save() {   # 哪个文件：换之前留一份
  local f h; f=$(where "$1"); h=$(sha "$f"); sudo test -e "$BK/$1" && return 0
  sudo cp -p "$f" "$BK/$1" && [ "$(sha "$BK/$1")" = "$h" ] && printf '%s %s %s\n' "$h" "$1" "$f" | sudo tee -a "$BK/sums" >/dev/null
}
swap() {   # 哪个文件 哪个版本 [从哪个文件做]：做出来、核对、换上
  local f; f=$(where "$1"); delta make "$1" "${3:-$f}" "$2" "$W/v.$1" 2>> "$LOG" || return 1
  put "$W/v.$1" "$f" "$(sha "$W/v.$1")"
}
back() {   # 哪几个文件：换回这次运行之前的样子
  local k f h r=0; for k; do
    h=$(awk -v k="$k" '$2 == k {print $1}' "$BK/sums" 2>/dev/null); [ -n "$h" ] || continue; f=$(awk -v k="$k" '$2 == k {print $3}' "$BK/sums")
    [ "$(sha "$f")" = "$h" ] || put "$BK/$k" "$f" "$h" || r=1
  done; return "$r"
}
begin() { local k; PEND="$1"; for k in $1; do save "$k" || return 1; done; }   # 开始换这几个：中途断了就换回
fine() { PEND=""; }
kcback() {   # 驱动集合和几个驱动一起换回这次运行之前的样子：两样要对得上，不然系统开机时会自己重做一份集合
  local n; sudo rm -f "$KCD/nvall-new.kc"; sudo test -e "$S/kc" || return 0
  if ! sudo cmp -s "$BK/aux.kc" "$KC"; then sudo cp -p "$BK/aux.kc" "$KCD/nvall-new.kc" 2>> "$LOG" && sudo cmp -s "$BK/aux.kc" "$KCD/nvall-new.kc" && sudo mv -f "$KCD/nvall-new.kc" "$KC" || return 1; fi
  for n in $(cat "$BK/kexts" 2>/dev/null); do
    sudo rm -rf "${EXT:?}/$n.kext"; if sudo test -d "$BK/ext/$n.kext"; then sudo cp -Rp "$BK/ext/$n.kext" "$EXT/" || return 1; continue; fi
    case "$n" in CoreSpeed) sudo launchctl bootout "system/$CSI" >/dev/null 2>&1; sudo rm -f "$CSD" "$CS/use";; DiskWake) sudo launchctl bootout "system/$DWI" >/dev/null 2>&1; sudo rm -f "$DWD" "$DW/use";; esac
  done; sudo rm -f "$S/kc"; return 0
}
disarm() { rm -f "$AGENT"; sudo rm -f "$DAEMON" "$S/armed" "$S/ready" "$S/tries"; sudo launchctl bootout "system/$NAME" >/dev/null 2>&1; }
seal() {   # 都放好了，等重启。从现在起由守护程序看着，登录以后自动接着做。kind：all 装，undo 拿掉
  local x; x=$(echo $NEWK | tr ' ' ,); later || return 1; echo "$1" | sudo tee "$S/kind" >/dev/null; sudo touch "$S/ready" && [ -e "$S/ready" ] || return 1
  mark "armed $SESSION $1 $LOOKED ${x:--}"; ARMED=0
}
later() {   # 登录以后自动接着做
  [ "$0" -ef "$KIT/$OUT.command" ] || cp "$0" "$KIT/$OUT.command" 2>> "$LOG"; [ "$(sha "$0")" = "$(sha "$KIT/$OUT.command")" ] || return 1   # 自动接着做的时候，运行的就是那一份
  printf '#!/bin/bash\nexec bash "$HOME/Library/Application Support/nvall/%s.command" after\n' "$OUT" > "$KIT/after.command"; chmod 755 "$KIT/after.command"; mkdir -p "$HOME/Library/LaunchAgents"
  plist "$AFTER" /usr/bin/open -a Terminal "$KIT/after.command" > "$AGENT"; plutil -lint "$AGENT" >> "$LOG" 2>&1 || rm -f "$AGENT"; return 0
}
restart() {
  step "最后重启一次"; say "先保存好你打开的东西，再按回车，电脑就重启"; say "登录以后会自动打开一个窗口接着做；弹出“后台项目已添加”不用管"
  [ "$1" = base ] || say "万一重启后黑屏或者进不去：等两分钟，还不行就长按电源键关掉再开，它会自己全部换回原来的"
  read -r _ || exit 0
  sync; sudo shutdown -r now >/dev/null 2>&1; sleep 60; say "没有自动重启，你自己重启一下就行"; exit 0
}

[ "$(uname)" = Darwin ] || die "请在 macOS 里运行"
[ "$(id -u)" != 0 ] || die "不要加 sudo 运行"
case "$MODE" in auto|after|undo|game|ai) ;; *) die "后面可以什么都不加，或者加一个字：undo 全部拿掉，game 装 Windows 游戏环境，ai 装本地大模型";; esac
SYS=$(sw_vers -productVersion); case "${SYS%%.*}" in 15|26) ;; *) die "只支持 macOS 15 和 26，这台是 ${SYS}";; esac
[ "$(uname -m)" = x86_64 ] || die "只支持英特尔和 AMD 处理器的电脑"
SESSION=$(sysctl -n kern.bootsessionuuid 2>/dev/null); [ -n "$SESSION" ] || die "读不到这次开机的编号，什么都没改"
mkdir -p "$REP" "$FLAG" && touch "$J" "$DONE" || die "建不了文件夹"
LOG="$REP/run.txt"; rec "---- $MODE $(date '+%F %T') $SYS"
W=$(mktemp -d /tmp/nvall.XXXXXX) || exit 1
finish() {   # 任何情况下结束：正在换的那几样没确认好，就换回去
  local r=$?; trap - EXIT INT HUP TERM
  if [ -n "$PEND" ]; then if back $PEND; then say "没有做完的那一样已经换回"; else note "有文件没有换回，把窗口截图发回来"; fi; fi
  if [ "$ARMED" = 1 ]; then
    if [ "$BUSY" = 1 ] || [ "$AGAIN" = 0 ] || [ "$MODE" = undo ]; then kcback || { AGAIN=x; note "驱动集合没有换回，先不要重启，把窗口截图发回来"; }; NEWK=""; fi
    case "$AGAIN$MODE" in x*) ;; 0*|1undo) disarm;; *) ! seal all || say "已经换好、测过的都留着。重启以后会自动接着做";; esac
  fi
  halt "$CAF"; case "$RP" in /private/var/tmp/nvall.*) sudo rm -rf "${RP:?}";; esac
  if [ "$SHOW" = 1 ] && [ "$r" != 0 ]; then pack && step "把桌面上的 ${OUT}.zip 发回来，我再改" || step "把窗口截图发回来"; fi
  rm -rf "${W:?}"; halt "$KEEP"; exit "$r"
}
trap finish EXIT; trap 'exit 130' INT HUP TERM
unpack() { perl -MMIME::Base64 -ne 'print decode_base64($_)' | gzip -dc > "$1" 2>> "$LOG"; [ "$(sha "$1")" = "$2" ] && chmod "$3" "$1" || die "文件不完整，重新下载一次"; }
@FILES@

# ==================== 几个量东西的小程序 ====================
MT="$W/mactest6"; G="$W/gametest"; VT="$W/vidtest"; DT="$W/disktest"; FT="$W/filmtest"
number() { awk -v l="$2" -v k="$3" '$1 == l {for (i = 2; i < NF; i++) if ($i == k) v = $(i + 1)} END {print int(v + 0)}' "$1" 2>/dev/null; }   # 文件 哪一行 哪一项
value() { awk -v l="$2" -v k="$3" '$1 == l {for (i = 2; i < NF; i++) if ($i == k) v = $(i + 1)} END {print v + 0}' "$1" 2>/dev/null; }   # 同上，带小数
more() { awk -v a="$1" -v b="$2" 'BEGIN {exit !(a + 0 >= b + 0)}'; }
secs() { awk -v v="$1" 'BEGIN {printf (v < 100 ? "%.2f" : "%.1f"), v / 1000}'; }   # 毫秒 → 秒
ghz() { awk -v v="$1" 'BEGIN {printf "%.1f", v / 1000}'; }
card() {   # 显卡：型号编号 ID（十六进制）、是哪一代 GEN、怎么称呼 FAMILY、名字 GPU
  local i n; ID=""; GEN=other; FAMILY="没见过的型号"
  for i in $(ioreg -r -c IOPCIDevice -d 1 -w 0 2>/dev/null | awk '/"vendor-id" = <de100000>/ {nv = 1} /"class-code" = </ {if (match($0, /<[0-9a-f]+>/)) c = substr($0, RSTART + 5, 2)} /"device-id" = </ {if (match($0, /<[0-9a-f]+>/)) d = substr($0, RSTART + 1, 4)} /^\+-o|^ *\}/ {if (nv && c == "03" && d != "") print toupper(substr(d, 3, 2) substr(d, 1, 2)); nv = 0; d = ""; c = ""}' | sort -u); do
    n=$((16#$i)); if [ "$n" -ge $((16#1E00)) ] || [ -z "$ID" ]; then ID=$i; fi
  done
  [ -n "$ID" ] || return 1; n=$((16#$ID)); RTX=1
  if [ "$n" -lt $((16#1E00)) ]; then GEN=old; FAMILY="GTX 10 系或更老"
  elif [ "$n" -le $((16#1F7F)) ]; then GEN=tu; FAMILY="RTX 20 系"
  elif [ "$n" -le $((16#1FFF)) ]; then GEN=tu; RTX=0; FAMILY="GTX 16 系"; case "$ID" in 1F97|1F98|1F9C) FAMILY="MX450"; VIDEO=0;; esac
  elif [ "$n" -ge $((16#2180)) ] && [ "$n" -le $((16#21FF)) ]; then GEN=tu; RTX=0; FAMILY="GTX 16 系"
  elif [ "$n" -ge $((16#2200)) ] && [ "$n" -le $((16#25FF)) ]; then GEN=ga; FAMILY="RTX 30 系"
  elif [ "$n" -ge $((16#2600)) ] && [ "$n" -le $((16#28FF)) ]; then GEN=ad; FAMILY="RTX 40 系"
  elif [ "$n" -ge $((16#2B00)) ] && [ "$n" -le $((16#2FFF)) ]; then GEN=gb; FAMILY="RTX 50 系"; fi
  OWN=""; ENC=""; case "$GEN" in tu) OWN="d4 d5"; ENC="t4 t5";; ga) OWN="d4 d5"; ENC="e4 e5";; ad) OWN="d4 d5";; gb) OWN="d6 d5"; ENC="b4 b5";; esac; [ "$VIDEO" = 1 ] || { OWN=""; ENC=""; }   # 这一代用哪几个解码、编码文件
  GPU=$(limit 25 system_profiler SPDisplaysDataType 2>/dev/null | awk -F': *' '/Chipset Model/ && /NVIDIA|GeForce|RTX|GTX|Quadro/ {print $2; exit}'); [ -n "$GPU" ] || GPU="NVIDIA $ID"; rec "card $ID $GEN $FAMILY $GPU"
}
window() { local b; b=$(sysctl -n debug.nvrmfb_vram_budget_bytes 2>/dev/null); case "$b" in ''|*[!0-9]*) echo 0;; *) echo $((b / 1048576));; esac; }   # 处理器能直接写进去的显存有多少 MB（驱动自己报的）
films() {   # 放哪两部片子来试：手机拍的一部、别的一部，都挑最近的
  local f='my @f = sort {-M $a <=> -M $b} @ARGV; print $f[0] if @f'; [ -n "$FILMS" ] && return 0; FILMS=1
  ONE=$(find "$HOME/Movies" "$HOME/Desktop" "$HOME/Downloads" -maxdepth 1 -type f \( -name 'IMG_*.MOV' -o -name 'IMG_*.mov' -o -name 'IMG_*.MP4' -o -name 'IMG_*.mp4' \) -size +8000k -print0 2>/dev/null | xargs -0 perl -e "$f")
  TWO=$(find "$HOME/Movies" "$HOME/Desktop" "$HOME/Downloads" -maxdepth 1 -type f \( -name '*.mov' -o -name '*.mp4' -o -name '*.MOV' -o -name '*.MP4' \) ! -name 'IMG_*' -size +8000k -print0 2>/dev/null | xargs -0 perl -e "$f")
  rec "films: ${ONE:+one} ${TWO:+two}"
}
reads() {   # 名字 秒：直接从硬盘读。结果：TIMES 读了几次，OVER 几次超过 5 毫秒，SLOW 几次超过 40 毫秒，LONG 最久几毫秒。读不了返回 1
  local f="$O/read-$1.txt"; if [ -z "$DISKF" ]; then films; for DISKF in "$BIG" "$ONE" "$TWO" ""; do [ ! -f "$DISKF" ] || break; done; fi; [ -n "$DISKF" ] || return 1
  limit $(($2 + 40)) "$DT" read "$DISKF" "$2" > "$f" 2>&1; { echo "-- read $1"; cat "$f"; } >> "$LOG"
  TIMES=$(number "$f" READ times); SLOW=$(number "$f" READ slow); LONG=$(number "$f" READ worst_ms); OVER=$(number "$f" READ over5); [ "$TIMES" -gt 0 ]
}
play() {   # 名字 片子：放 8 秒。结果：MISS 少了几张画面，BAD 卡了没有。放不出来返回 1
  local f="$O/play-$1.txt" r; limit 60 "$FT" play "$2" 8 > "$f" 2> "$O/play-$1.err"; r=$?; echo "exit $r" >> "$f"; { echo "-- $1"; grep -E '^(PLAY|HALVES|STALL|CLOCK|SPEED|STOP|exit)' "$f"; } >> "$LOG"
  MISS=$(number "$f" PLAY missing); BAD=0; [ $((MISS * 50)) -le "$(number "$f" PLAY pictures)" ] && [ "$(number "$f" PLAY worst_ms)" -lt 130 ] || BAD=1; sleep 0.7; [ "$r" = 0 ] && [ "$(number "$f" PLAY pictures)" -gt 100 ]
}
light() { limit 30 "$MT" light 2 > "$O/light-$1.txt" 2>&1; cat "$O/light-$1.txt" >> "$LOG"; FIRST=$(awk '/^LIGHT /{print int($4)}' "$O/light-$1.txt"); FIRST=${FIRST:-0}; }   # 名字：一点点活、每秒 60 次，处理器跑多快。结果 FIRST，单位 MHz
calm() {   # 最少等几秒 最多等几秒：等系统自己安静下来
  local n="$1" q=0 i
  sleep "$1"
  while [ "$n" -lt "$2" ] && [ "$q" -lt 2 ]; do
    i=$(top -l 2 -n 0 -s 2 2>/dev/null | awk '/^CPU usage/{v = $7} END {print int(v)}'); rec "idle $i"
    if [ "$i" -ge 85 ]; then q=$((q + 1)); else q=0; fi; n=$((n + 3))
  done
}
biggest() { perl -MFile::Find -e 'my ($m, $f) = (0, ""); find({no_chdir => 1, wanted => sub { if (-f $_) { my $s = -s $_; if ($s > $m) { $m = $s; $f = $_ } } }}, $ARGV[0]); print $f' "$REP"; }
pack() {   # 全部记录合成桌面上的一个压缩包：不带账户名和序列号
  local f n=0; say "正在打包记录"
  { sw_vers; sysctl hw.memsize hw.ncpu vm.swapusage kern.boottime machdep.cpu.brand_string; nvram boot-args; pmset -g batt; df -h /; echo "card $ID $GEN $GPU window $(window)"; echo "== steps"; cat "$J"; echo "== done"; cat "$DONE"; echo "== files"; delta state; shasum -a 256 "$LB" "$EXT"/CoreSpeed.kext/Contents/MacOS/* "$EXT"/DiskWake.kext/Contents/MacOS/*; cat "$GC"; grep -v '^#' "$GB/nvmtl/nvrm610.conf" | grep .; ls -la "$ST" "$S" "$BK" "$BK/ext" "$CS" "$DW" "$KCD" "$EXT"
    echo "== guard"; cat "$S/guard.log" "$S/restored" "$KIT/unfit"; echo "== small drivers"; cat "$CS/log" "$CS/use" "$CS/last" "$DW/log" "$DW/use" "$DW/last"; sysctl debug.corespeed.info debug.diskwake.info; sysctl debug | grep -E 'nvrm|nvaccel'; kmutil showloaded --list-only | grep -E 'nullmoth|y9000p|NVMe|X86Platform'; spctl kext-consent status; csrutil status; } > "$REP/all.txt" 2>&1
  if [ -f "$REP/began" ]; then
    limit 60 log show --last boot --info --style compact --predicate '(process == "kernel" AND (sender BEGINSWITH "NV" OR sender == "CoreSpeed" OR sender == "DiskWake" OR sender == "IONVMeFamily")) OR (process == "WindowServer" AND sender == "NVMTLDriver") OR ((process == "kernelmanagerd" OR process == "syspolicyd" OR process == "kmutil") AND (eventMessage CONTAINS[c] "auxiliary" OR eventMessage CONTAINS[c] "y9000p" OR eventMessage CONTAINS[c] "approv"))' 2>/dev/null | grep -vE 'cursor apply|getPixelInformation|os_mem_' | head -n 5000 > "$REP/system-log.txt"
    find /Library/Logs/DiagnosticReports "$HOME/Library/Logs/DiagnosticReports" -maxdepth 2 -type f \( -name 'WindowServer*' -o -name '*.panic' -o -name 'mactest6*' -o -name 'vidtest*' -o -name 'gametest*' -o -name 'filmtest*' \) -newer "$REP/began" -size -3000k 2>/dev/null | head -n 8 | while IFS= read -r f; do cat "$f" > "$REP/crash-$(basename "$f").txt" 2>/dev/null; done
  fi
  NMU=$(id -un); export NMU; find "$REP" -type f -exec perl -pi -e 's/\Q$ENV{NMU}\E/USER/g; s/(serial[^=:\n]{0,30}[=:]).*/$1 -/i' {} +
  while :; do
    rm -f "${KIT:?}/$OUT.zip"; ( cd "$KIT" && zip -qr "$OUT.zip" "${REP##*/}" ) || return 1
    [ "$(wc -c < "$KIT/$OUT.zip")" -gt 25000000 ] && [ $n -lt 40 ] || break   # 太大就传不上来：从最大的文件开始丢
    f=$(biggest); [ -n "$f" ] || break; echo "left out: ${f##*/}" >> "$REP/all.txt"; rm -f "$f"; n=$((n + 1))
  done
  mv -f "$KIT/$OUT.zip" "$HOME/Desktop/$OUT.zip"
}
