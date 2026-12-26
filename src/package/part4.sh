
# ==================== 全部拿掉：驱动回到作者的原版 ====================
undo() {
  local k x=0 all=""; step "全部拿掉，驱动换回作者的原版"; pass; [ ! -e "$S/armed" ] || x=1; unfinished; : > "$FLAG/done"; rm -f "$AGENT"; look; SHOW=1; WANT=stock; NEWK=""; GONE=""
  for k in pl vk cv d4 d5 d6 e4 e5 t4 t5 b4 b5; do case "$(st "$k")" in ''|stock|missing|unknown) ;; *) all="$all $k";; esac; done
  case "$(st fb)" in ''|stock|missing|unknown) ;; *) NEWK=NVRMFB;; esac; for k in CoreSpeed DiskWake; do [ ! -d "$EXT/$k.kext" ] || GONE="$GONE $k"; done
  if [ -n "$NEWK$GONE" ]; then say "做一份原来的驱动集合，约 1 分钟，别关窗口"; kernel || die "驱动集合没有做好，什么都没拿掉"; fi
  if [ -n "$all" ]; then arm; begin "$all" || die "备份没有成功，什么都没拿掉"; for k in $all; do swap "$k" stock || die "有文件没能换回原版"; done; fine; AGAIN=1; fi
  rm -f "$KIT/unfit" "$DONE" "${FLAG:?}"/*; SHOW=0
  if [ "$AGAIN" = 0 ]; then sudo rm -f "$CSD" "$DWD" "$LB" "$GC"; sudo rm -rf "${CS:?}" "${DW:?}"; mark "end undo"; if [ "$x" = 1 ]; then ok "已经换回原版。重启一次以后全部生效"; else ok "已经是原版，没有要拿掉的了"; fi; exit 0; fi
  seal undo || die "放不下守护程序"; ok "都换回原版了，重启以后生效"; say "游戏环境和本地大模型是单独的软件，没有动它们"; restart
}

# ==================== 没装驱动：先装驱动本体 ====================
DRV=nvidia-macos-driver-3.4.1-nvk.tar.gz; DSUM=02b3ae4048d15a7f53fed190fce948b575a77bedc6f304475a0a571bb246b030; PSUM=1f8ea09057c81dc8aa0557d8e9be3cdd131b2ed66c685646ae27be8a72f55e54
DURL="https://github.com/GeekAudio/nvidia-macos-driver/releases/download/v3.4.1-geekaudio.13-stable/$DRV"
base() {
  local f p x a; step "先装显卡驱动本体：GeekAudio 3.4.1 第 13 版"; missing
  [ "$(df -k "$HOME" | awk 'NR == 2 {print $4}')" -ge 4194304 ] || die "磁盘剩余空间不到 4 GB，什么都没改"
  f=""; for x in "$HOME/Downloads"/*3.4.1*.tar.gz; do if [ -f "$x" ] && [ "$(sha "$x")" = "$DSUM" ]; then f=$x; break; fi; done
  if [ -n "$f" ]; then say "用“下载”里的 ${f##*/}"
  else
    say "“下载”里没有驱动的安装包，现在下载，约 137 MB，自动挑最快的线路"
    ( . "$W/net.sh"; get "$HOME/Downloads/$DRV" "$DSUM" "https://ghfast.top/$DURL" "https://gh-proxy.com/$DURL" "$DURL" || get "$HOME/Downloads/$DRV" "$DSUM" "https://ghfast.top/$DURL" "https://gh-proxy.com/$DURL" "$DURL" ) || die "下载失败。再运行一次会接着下；或者自己下载 ${DRV} 放进“下载”"
    f="$HOME/Downloads/$DRV"
  fi
  mkdir "$W/base" && tar -xzf "$f" -C "$W/base" 2>> "$LOG" || die "解压失败，可能是硬盘满了"
  p="$W/base/pkgroot"; [ "$(sha "$p/SHA256SUMS")" = "$PSUM" ] || die "安装包不是第 13 版，什么都没改"
  a=(--lang=zh --dlss=no --local-ai=no --audio=no --webkit-fixup=skip); [ "$BOOK" = 1 ] || a+=(--intel-panel=no --amd-panel=no)   # 笔记本的内屏接在哪块显卡上，由作者的安装程序来问
  pass; sudo /bin/bash "$p/install.sh" --payload "$p" "${a[@]}" 2>&1 | tee -a "$LOG"; [ "${PIPESTATUS[0]}" = 0 ] || die "驱动没有装上，原因在上面几行"
  later && mark "armed $SESSION base 0 -" || die "驱动装好了，但是没能记下来。重启以后再运行一次这一行"
  ok "驱动本体装好了"; restart base
}

# ==================== 另外两样，要下载东西 ====================
extra() {   # game：玩 Windows 游戏的环境    ai：本地大模型
  local r; card || die "没有找到 NVIDIA 显卡"; [ "$GEN" != old ] || die "${GPU} 太老了，这个驱动不支持"; running || die "先不加字运行一次，把显卡驱动装好"
  kit_mem; mkdir -p "$HOME/Library/Application Support/nvgame" && cp "$W/cardmem" "$HOME/Library/Application Support/nvgame/cardmem"; X_GEN=$GEN; X_VRAM=$("$W/cardmem" 2>/dev/null | sed -n 's/^CARD total \([0-9]*\) MB.*/\1/p' | head -n 1); X_VRAM=${X_VRAM:-0}; X_RTX=$RTX; X_DIR=$W; export X_GEN X_VRAM X_RTX X_DIR
  if [ "$MODE" = game ]; then kit_game; bash "$W/game.sh"; r=$?; else kit_ai; bash "$W/ai.sh"; r=$?; [ "$r" != 0 ] || { bash "$W/chat.sh"; r=$?; }; fi; exit "$r"
}

# ==================== 自动 ====================
line() { say "$1：$2"; case "$2" in 要*|还没*) TODO=1;; esac; }
idle() { kext "$1" && [ ! -s "$2/use" ] && [ ! -e "$2/off" ] && ! unfit "$1"; }   # 装进去了，但是还没启用：上次系统没让它运行
auto() {
  local k n=0 m x late="" gpu; TODO=0; rm -rf "${REP:?}"; mkdir -p "$REP"; rec "---- $MODE $(date '+%F %T') $SYS"; touch "$REP/began"; : > "$DONE"
  step "看一下这台电脑"; card || die "没有找到 NVIDIA 显卡"; machine; say "显卡：${GPU}（${FAMILY}）"; say "处理器：${CPU}"
  [ "$GEN" != old ] || die "${FAMILY}的显卡，这个驱动不支持。能用的是 GTX 16 系、RTX 20 / 30 / 40 / 50 系"
  look; case "$(st pl)" in
  missing) base;;
  unknown) x=$(head -n 1 /Library/NullMoth/driver-version 2>/dev/null); say "现在装的显卡驱动不是 GeekAudio 3.4.1 第 13 版${x:+（记录里写的是 ${x}）}：显示、图形、游戏这几样不动它，视频编解码、处理器、硬盘照样能做"; say "只做能做的：直接按回车；先换成第 13 版、再全部都做：输入 1 再按回车"; read -r x; [ "$x" != 1 ] || base; PART=1;;
  esac
  running || { note "显卡驱动装着，但是没有运行起来"; missing; die "先让驱动运行起来，再运行一次这一行"; }
  if fbok; then x="已经装好"; elif fbwant; then x="要换"; else x="别的版本，不动它"; fi; line "显示" "$x"; m=$TODO; TODO=0
  if [ "$PART" = 1 ]; then x="别的版本，不动它"; elif old pl || old vk; then x="要换"; elif had pl; then x="已经装好"; else x="别的版本，不动它"; fi; line "图形、剪映的画面程序" "$x"
  if [ "$VIDEO" = 0 ]; then x="这张卡没有视频电路，用不到"; else for k in cv $OWN $ENC; do ! old "$k" || n=$((n + 1)); done; if [ "$n" = 0 ]; then x="已经装好"; else x="要换 ${n} 个文件"; fi; fi; line "视频解码、编码" "$x"
  if gamed; then x="已经装好"; elif [ "$PART" = 1 ]; then x="别的版本，不动它"; else x="要装"; fi; line "苹果原生游戏" "$x"
  gpu=$TODO; [ "$m" = 0 ] || TODO=1
  if [ "$HY" = 0 ]; then x="用不到，12 代以后分大小核的英特尔才需要"; elif cswant; then x="要装"; elif idle CoreSpeed "$CS"; then x="还没启用，这次再试"; late="$late CoreSpeed"; elif kext CoreSpeed && [ -s "$CS/use" ]; then x="已经装好"; else x="试过，这台用不到"; fi; line "处理器速度" "$x"
  if [ "$NVME" = 0 ]; then x="用不到，不是 NVMe 固态硬盘"; elif dwwant; then x="要先量一下"; elif idle DiskWake "$DW"; then x="还没启用，这次再试"; late="$late DiskWake"; elif kext DiskWake && [ -s "$DW/use" ]; then x="已经装好"; else x="量过，这台用不到"; fi; line "硬盘" "$x"
  if [ "$TODO" = 0 ]; then ok "全部都装好了，没有新的要做"; hints; exit 0; fi
  [ "$(df -k /Library | awk 'NR == 2 {print $4}')" -ge 2097152 ] || die "磁盘剩余空间不到 2 GB，什么都没改"
  if pmset -g batt 2>/dev/null | grep -q "'Battery Power'"; then say "现在用的是电池，会降速。插上电源，再按回车"; read -r _; fi
  n=0; while [ $n -lt 3 ] && pgrep -f '(VideoFusion-macOS|CapCut|QuickTime Player|IINA)\.app/|bin/(llama-completion|nvchat)|WinGames/wine' >/dev/null; do n=$((n + 1)); say "先退出剪映、播放器、游戏和“本地大模型”，再按回车"; read -r _ || exit 1; done
  pass; unfinished; rm -f "${FLAG:?}"/*; SHOW=1; caffeinate -dims -w $$ >/dev/null 2>&1 & CAF=$!   # 运行期间不让电脑睡眠
  say "中间会弹出几次测试画面，先别碰键盘鼠标"
  if [ "$gpu" = 1 ] && ours; then graphics; video; games; fi; drivers
  if has "$late" DiskWake; then step "硬盘的小驱动：启用"; disk; fi; if has "$late" CoreSpeed; then step "处理器的小驱动：启用"; films; speed; fi; [ -z "$late" ] || sudo rm -f "$CS/trying" "$DW/trying"
  halt "$CAF"; CAF=""
  if [ "$AGAIN" = 1 ]; then seal all || die "放不下守护程序"; SHOW=0; restart; fi
  [ "$ARMED" = 0 ] || { disarm; ARMED=0; }
  step "========== 结果 =========="; if [ -s "$DONE" ]; then ok "换上的都测过了，马上生效，不用重启"; else note "这次没有换上新的，原来的都没有动"; fi; hints
  [ -z "$NEEDOK" ] || note "还差一步：打开“系统设置 → 隐私与安全性”，往下翻，找到 ${NEEDOK}，点“允许”，重启以后再运行一次同样的那一行"
  SHOW=0; pack && step "都做完了。记录在桌面上的 ${OUT}.zip，哪里不对就把它发回来" || step "没能打包，把窗口截图发回来"; mark "end auto"; exit 0
}

case "$MODE" in undo) undo;; game|ai) extra;; esac
A=$(armed)
if [ -z "$A" ] && [ "$MODE" = after ]; then rm -f "$AGENT"; ok "已经做完了，没有新的要做"; exit 0; fi
if [ -n "$A" ]; then
  if [ "$A" = "$SESSION" ]; then pass; if [ "$(field 3)" = base ]; then restart base; else restart; fi; fi   # 装好了，还没重启
  [ "$(field 3)" = base ] || after
  mark "end base"; rm -f "$AGENT"
fi
auto
exit
