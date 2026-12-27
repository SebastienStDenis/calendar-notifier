#!/bin/bash
# usage: test.sh <script>
export H="$(cd "$(dirname "$0")" && pwd)"; script="$1"; bad=0
if [[ "$(uname)" != Darwin ]]; then
  mkdir -p $H/mac; printf '#!/bin/bash\n[ "$1" = -m ] && echo arm64 || echo Darwin\n' >$H/mac/uname; printf '#!/bin/bash\necho "Xcode 27.1"\n' >$H/mac/xcodebuild; printf '#!/bin/bash\n:\n' >$H/mac/caffeinate; printf '#!/bin/bash\nsha256sum "$3"\n' >$H/mac/shasum; printf '#!/bin/bash\ncat /proc/sys/kernel/random/uuid\n' >$H/mac/uuidgen; chmod +x $H/mac/*; export PATH="$H/mac:$PATH"
fi
chmod +x $H/bin/gh $H/run.sh; true $H/run.sh; export PATH="$H/bin:$PATH"
mkdir -p $H/slow; printf '#!/bin/bash\n[ -z "$SLOW" ] || { echo x >"$3"; exec sleep 30; }\nexec /usr/bin/curl "$@"\n' >$H/slow/curl; chmod +x $H/slow/curl; export PATH="$H/slow:$PATH"
setup() { export S="$(mktemp -d)" HOME="$(mktemp -d)" TMPDIR="$(mktemp -d)"; tar -czf $S/r.tar.gz -C $H run.sh; d=$(shasum -a 256 $S/r.tar.gz | cut -d' ' -f1)
 cat >$S/state.json <<J
{"digest":"$d","main":"M1","published":"M0","runners":[],"pull":{"user":{"login":"${AU:-me}"},"head":{"sha":"C1","repo":{"full_name":"${SRC:-SebastienStDenis/calendar-notifier}"}},"state":"open","mergeable":true},"runs":[{"id":11,"status":"${ST:-queued}","conclusion":null,"event":"$1"}]}
J
 touch $S/calls; mkdir -p "$HOME/Library/Caches/calendar-notifier-runner"; [[ -n "${NORUNNER:-}" ]] || cp $S/r.tar.gz "$HOME/Library/Caches/calendar-notifier-runner/actions-runner-osx-$(uname -m | sed s/x86_64/x64/)-${OLD:-2.1.0}.tar.gz"; }
t() { name="$1"; want="$2"; shift 2; "$@" >$S/out 2>&1; rc=$?; left="$(for d in $(cat $S/dir 2>/dev/null); do ls -d $d 2>/dev/null; done)"; r=$(python3 -c "import json,os;s=json.load(open(os.environ['S']+'/state.json'));print(s['runners'],[(r['id'],r['status'],r['conclusion']) for r in s['runs']])")
 echo "--- $name: exit $rc (want $want) left='$left' $r"; cat $S/out $S/calls | sed 's/^/    /'; [[ $rc == $want && -z "$left" && "$r" == "[]"* ]] || { echo "    BAD"; bad=1; }; }
export MODE= EV=pull_request REF= LEN=3 RES=success GH_TOKEN=x
intr() { python3 "$H/intr.py" "$script" "$@"; }
c() { n=$1; shift; [[ -z "${ONLY:-}" || " $ONLY " == *" $n "* ]] || return 0; ( eval "$*"; exit $bad ) >$O/$n 2>&1 & pids="$pids $!"; }
O=$(mktemp -d); pids=
c 01 'setup pull_request; t list 0 "$script"'
c 02 'setup pull_request; t bad-arg 1 "$script" 4x'
c 03 'setup pull_request; t pr-pass 0 "$script" 48'
c 04 'RES=failure; setup pull_request; t pr-fail 1 "$script" 48'
c 05 'AU=other; setup pull_request; t other-author 1 "$script" 48'
c 06 'SRC=evil/x; setup pull_request; t fork 1 "$script" 48'
c 07 'ST=in_progress; setup pull_request; t already-running 1 "$script" 48'
c 08 'REF=refs/pull/99/merge; setup pull_request; t wrong-job 1 "$script" 48'
c 09 'LEN=60; setup pull_request; t interrupted 130 intr 48'
c 10 'setup push; t release-refused 1 "$script" release'
asks() { a="$1"; shift; python3 $H/ask.py "$a" "$script" "$@"; }
c 11 'NORUNNER=1; setup push; t no-terminal 1 "$script" 48 </dev/null'
c 12 'NORUNNER=1; setup push; t download-no 1 asks n 48'
c 13 'OLD=2.0.9; setup pull_request; t download-yes 0 asks y 48'
c 17 'setup push; echo x >>"$HOME/Library/Caches/calendar-notifier-runner/"*.gz; t damaged-no 1 asks "" 48'
c 18 'NORUNNER=1; setup push; echo x >>$S/r.tar.gz; t bad-download 1 asks y 48'
c 19 'NORUNNER=1; export SLOW=1; setup push; t download-interrupted 130 asks int 48'
c 14 'export NOAUTH=1; setup push; t signed-out 1 "$script" 48'
c 15 'export ADMIN=0; setup push; t not-owner 1 "$script" 48'
c 16 'export MODE=die; setup pull_request; t runner-dies 1 "$script" 48'
keys() { python3 $H/keys.py "$@"; }
c 20 'setup pull_request; t list-run 0 keys "=queued,show,enter,=Running,show,=Passed,show,left,=Pull requests,=passed,=→ to view,show,right,=Passed in,left,=Enter to run again,esc" "$script"' 
c 21 'setup pull_request; t list-move 0 keys "=queued,down,down,down,down,down,down,show,enter,show,up,up,up,up,up,up,show,esc" "$script"' 
c 22 'setup pull_request; echo none >$S/pulls; t list-empty-new 0 keys "=No open,show,@one,=#48,show,@new,=#54,show,@offline,=Offline,show,@one,!#54,show,esc" "$script"'
c 23 'setup pull_request; t list-int 130 keys "=queued,int" "$script"'
c 24 'export PULLS=done ST=in_progress; setup pull_request; echo one >$S/pulls; t list-question 0 keys "=queued,enter,=Stop it and,show,left,=needs input,=→ to answer,show,enter,sleep,=→ to answer,right,=Stop it and,n,=locally? no,show,left,w44,show,w96,show,esc" "$script"' 
c 25 'export PULLS=none; setup pull_request; t list-plain-none 0 "$script"; grep -q "No open pull requests" $S/out || bad=1'
c 26 'LEN=60; setup pull_request; t list-run-int 0 keys "=queued,enter,=Running,int,=Queued on,show,left,=queued,show,esc" "$script"' 
c 27 'export LEFT=560; setup pull_request; t list-low-limit 0 keys "=queued,show,sleep,sleep,sleep,sleep,sleep,sleep,sleep,esc" "$script"; echo "checks: $(wc -l <$S/checks)"'
c 28 'setup pull_request; t list-idle 0 keys "=queued,sleep,sleep,sleep,sleep,sleep,sleep,sleep,esc" "$script"; echo "checks: $(wc -l <$S/checks)"'
c 29 'setup pull_request; t list-fast-keys 0 keys "=queued,burst,show,esc" "$script"'
c 30 'export PUSH=before; setup pull_request; t push-before-label 0 "$script" 48'
c 31 'export PUSH=during; setup pull_request; t push-during-run 1 "$script" 48'
c 32 'ST=in_progress; setup pull_request; t started-keep 1 asks n 48'
c 33 'ST=in_progress; setup pull_request; t started-take-over 0 asks y 48'
c 34 'export HANDOVER=1; setup pull_request; t handover-keep 1 asks n 48'
c 35 'export HANDOVER=1; setup pull_request; t handover-take-over 0 asks y 48'
c 36 'export PICKED=1; setup pull_request; t picked-up-at-last 0 "$script" 48'
c 37 'export SILENT=1 LEN=30; setup pull_request; t silent-steps 0 "$script" 48'
c 38 'export LOST=1 LEN=1; setup pull_request; t never-confirmed 1 "$script" 48'
c 39 'setup pull_request; sed -i.b "s/\"queued\",\"conclusion\":null/\"completed\",\"conclusion\":\"success\"/" $S/state.json; LEN=60; t passed-interrupted 130 intr 48'
c 40 'LEN=12; setup pull_request; t list-two-at-once 0 keys "=queued,enter,=Running,left,=running locally,=→ to view,!Enter to,enter,sleep,=Pull requests,up,enter,=pull/52,=Running,show,left,=running locally,show,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,!running locally,!finishing,sleep,show,esc" "$script"'
c 41 'LEN=60; setup pull_request; t list-leave-running 0 keys "=queued,enter,=Running,left,=running locally,esc,=Press again,show,esc" "$script"'
c 42 'RES=failure; setup pull_request; t list-fail-again 0 keys "=queued,enter,=Tests failed,show,up,up,show,left,r,right,=Return to list,=Tests failed,left,=select,=Enter to run again,=→ to view,show,enter,=Running,=Tests failed,=Enter to run again,enter,=Running,=Tests failed,left,esc" "$script"'
c 43 'LEN=8; setup pull_request; t list-merged-during-run 0 keys "=queued,enter,=Running,left,=running locally,@merged,sleep,sleep,sleep,show,=merged just now,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,sleep,=passed; merged,show,esc" "$script"'
c 44 'setup pull_request; t list-hints 0 keys "=queued,=Enter to run,down,down,=Enter to run locally,show,down,=Enter to run again,down,!Enter to,show,esc" "$script"'
c 45 'export OLDWF=1; setup pull_request; t old-workflow 1 "$script" 48; ! grep -q labels $S/calls || bad=1'
c 46 'export IGNORE=1; setup pull_request; t github-keeps-it 1 "$script" 48; ! grep -qE "cancel|rerun" $S/calls || bad=1'
c 47 'LEN=60; setup pull_request; t list-leave-two-int 130 keys "=queued,enter,=Running,left,=running locally,up,enter,=Running,left,int,=Press again,int" "$script"'
( sleep 95; kill $pids ) 2>/dev/null & 
for p in $pids; do wait $p || bad=1; done; cat $O/*; echo "bash $BASH_VERSION bad=$bad"; exit $bad
