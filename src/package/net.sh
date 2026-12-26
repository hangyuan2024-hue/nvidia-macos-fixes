# 下载：直连、系统代理、Clash 常用端口，几个来源里挑最快的；断了接着下；按写死的校验值核对。只在子程序里用
CACHE="$HOME/Downloads/nvall-cache"; PARTS=8; mkdir -p "$CACHE" || exit 1
sum()  { shasum -a 256 "$1" 2>/dev/null | awk '{print $1}'; }
size() { if [ -f "$1" ]; then wc -c < "$1" | tr -d ' '; else echo 0; fi; }
stopall() { local p; for p in $(jobs -p); do kill $(pgrep -P "$p") "$p" 2>/dev/null; done; }
trap 'stopall; echo; echo "已暂停，再运行一次会接着下载"; exit 130' INT TERM HUP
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
