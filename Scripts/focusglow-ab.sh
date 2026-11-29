#!/bin/zsh
# FocusGlow A/B 资源测量：运行 → 暂停（SIGSTOP）→ 恢复，每段 N 秒（默认 20）。
# 输出各进程在三段中的 CPU 秒数和上下文切换次数，用来对比优化前后的开销。
# 暂停期间 Dock 高亮不会更新；脚本退出时（包括出错或 Ctrl-C）一定会发 SIGCONT 恢复。
#
# 用法：Scripts/focusglow-ab.sh [每段秒数]
set -euo pipefail
SECS=${1:-20}
if (( $# > 1 )) || [[ "$SECS" != <1-> ]]; then
  echo "用法：$0 [每段秒数，正整数]" >&2
  exit 2
fi
F=$(pgrep -x -u "$(id -u)" FocusGlow) || { echo "FocusGlow 没有在运行"; exit 1; }
if [[ "$F" == *$'\n'* || "$(ps -p "$F" -o state=)" == *T* ]]; then
  echo "请保留一个正在运行的 FocusGlow 实例再测量。" >&2
  exit 1
fi
DIR=$(mktemp -d /tmp/focusglow-ab.XXXXXX)
paused=0
cleanup() {
  if (( paused )); then
    kill -CONT "$F" 2>/dev/null || true
    paused=0
  fi
  rm -rf "$DIR"
}
trap cleanup EXIT
trap 'cleanup; exit 130' INT
trap 'cleanup; exit 143' TERM
trap 'cleanup; exit 129' HUP
zmodload zsh/datetime

snap_cpu() { ps -A -o pid=,time=,comm= > "$1"; }
snap_csw() { top -l 1 -stats pid,csw 2>/dev/null | awk '$1 ~ /^[0-9]+$/ {gsub(/\+/,"",$2); print $1, $2}' > "$1"; }
phase() {
  snap_cpu "$DIR/$1.cpu0" || return 1
  print -r -- "$EPOCHREALTIME" > "$DIR/$1.start" || return 1
  snap_csw "$DIR/$1.csw0" || return 1
  sleep "$SECS" || return 1
  snap_cpu "$DIR/$1.cpu1" || return 1
  print -r -- "$EPOCHREALTIME" > "$DIR/$1.end" || return 1
  snap_csw "$DIR/$1.csw1"
}

echo "每段约 ${SECS} 秒：运行 → 暂停 → 恢复"
phase A || exit 1
paused=1
kill -STOP "$F"
phase B || { cleanup; exit 1; }
kill -CONT "$F"
paused=0
phase C || exit 1
lsappinfo list 2>/dev/null | awk -F'pid = ' '/type="Foreground"/{f=1} f && /pid = /{split($2,a," "); print a[1]; f=0}' > "$DIR/foreground.pids"

/usr/bin/python3 -I - "$DIR" "$F" <<'EOF'
import sys, os
d = sys.argv[1]
def secs_of(t):
    days, sep, clock = t.partition("-")
    p = [float(x) for x in (clock if sep else days).split(":")]
    v = 0.0
    for x in p: v = v * 60 + x
    return v + (int(days) * 86400 if sep else 0)
def cpu(path):
    out = {}
    for line in open(path, errors="replace"):
        a = line.split(None, 2)
        if len(a) == 3: out[a[0]] = (secs_of(a[1]), os.path.basename(a[2].strip()))
    return out
def csw(path):
    out = {}
    for line in open(path):
        a = line.split()
        if len(a) == 2 and a[1].isdigit(): out[a[0]] = int(a[1])
    return out
fg = set(open(os.path.join(d, "foreground.pids")).read().split())
res, names, elapsed = {}, {}, {}
for ph in "ABC":
    elapsed[ph] = float(open(f"{d}/{ph}.end").read()) - float(open(f"{d}/{ph}.start").read())
    c0, c1 = cpu(f"{d}/{ph}.cpu0"), cpu(f"{d}/{ph}.cpu1")
    w0, w1 = csw(f"{d}/{ph}.csw0"), csw(f"{d}/{ph}.csw1")
    res[ph] = ({p: c1[p][0] - c0[p][0] for p in c1 if p in c0},
               {p: w1[p] - w0[p] for p in w1 if p in w0})
    for p in c1: names[p] = c1[p][1][:26]
keep = [p for p in names if names[p] in ("FocusGlow", "Dock", "WindowServer") or p in fg]
if any(sys.argv[2] not in sample for ph in "ABC" for sample in res[ph]):
    sys.exit("FocusGlow 进程或计数器在测量中途失效，请重测。")
print("实际采样时长（秒） " + " / ".join(f"{elapsed[ph]:.2f}" for ph in "ABC"))
print(f"\n{'进程':28s} {'CPU秒 运行':>9s} {'暂停':>6s} {'恢复':>6s} | {'切换/秒 运行':>10s} {'暂停':>6s} {'恢复':>6s}")
for p in sorted(keep, key=lambda p: -(res['A'][1].get(p, 0) - res['B'][1].get(p, 0))):
    c = [f"{res[ph][0][p]:.2f}" if p in res[ph][0] else "—" for ph in "ABC"]
    w = [f"{res[ph][1][p] / elapsed[ph]:.0f}" if p in res[ph][1] else "—" for ph in "ABC"]
    print(f"{names[p] + ' ' + p:28s} {c[0]:>9s} {c[1]:>6s} {c[2]:>6s} | {w[0]:>10s} {w[1]:>6s} {w[2]:>6s}")
print("\n说明：CPU秒是该段内消耗的 CPU 时间；“暂停”一列即 FocusGlow 不工作时的基线。")
print("用户在测量期间的操作会混入结果，对比时以“运行/恢复”与“暂停”的差为准，最好重复两次。")
EOF
