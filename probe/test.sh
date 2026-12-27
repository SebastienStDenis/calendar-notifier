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
t() { name="$1"; want="$2"; shift 2; "$@" >$S/out 2>&1; rc=$?; left="$(ls -d "$(cat $S/dir 2>/dev/null)" 2>/dev/null)"; r=$(python3 -c "import json,os;s=json.load(open(os.environ['S']+'/state.json'));print(s['runners'],[(r['id'],r['status'],r['conclusion']) for r in s['runs']])")
 echo "--- $name: exit $rc (want $want) left='$left' $r"; cat $S/out $S/calls | sed 's/^/    /'; [[ $rc == $want && -z "$left" && "$r" == "[]"* ]] || { echo "    BAD"; bad=1; }; }
export MODE= EV=pull_request REF=refs/pull/48/merge LEN=3 RES=success GH_TOKEN=x
intr() { python3 "$H/intr.py" "$script" "$@"; }
c() { n=$1; shift; ( eval "$*"; exit $bad ) >$O/$n 2>&1 & pids="$pids $!"; }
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
c 20 'setup pull_request; t list-run 0 keys "=waiting,show,enter,=Press a key,show,space,=Updates by,=passed,show,esc" "$script"'
c 21 'setup pull_request; t list-move 0 keys "=waiting,down,down,down,down,show,up,up,up,up,down,show,enter,=Press a key,esc" "$script"'
c 22 'setup pull_request; echo none >$S/pulls; t list-empty-new 0 keys "=Waiting for,show,@one,=#48,show,@new,=#54,show,@offline,=reach,show,@one,!#54,show,esc" "$script"'
c 23 'setup pull_request; t list-int 130 keys "=waiting,int" "$script"'
c 24 'export PULLS=done; setup pull_request; t list-done 0 keys "=passed,down,enter,=already,show,up,w44,show,w96,show,esc" "$script"'
c 25 'export PULLS=none; setup pull_request; t list-plain-none 0 "$script"'
c 26 'LEN=60; setup pull_request; t list-run-int 130 keys "=waiting,enter,=Running on,int,=Press a key,show,int" "$script"'
c 27 'export LEFT=560; setup pull_request; t list-low-limit 0 keys "=waiting,show,sleep,sleep,sleep,sleep,sleep,sleep,sleep,esc" "$script"; echo "checks: $(wc -l <$S/checks)"'
c 28 'setup pull_request; t list-idle 0 keys "=waiting,sleep,sleep,sleep,sleep,sleep,sleep,sleep,esc" "$script"; echo "checks: $(wc -l <$S/checks)"'
c 29 'setup pull_request; t list-fast-keys 0 keys "=waiting,burst,show,esc" "$script"'
for p in $pids; do wait $p || bad=1; done; cat $O/*; echo "bash $BASH_VERSION bad=$bad"; exit $bad
