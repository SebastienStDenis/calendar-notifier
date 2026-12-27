#!/bin/bash
# usage: test.sh <script>
H="$(cd "$(dirname "$0")" && pwd)"; script="$1"; bad=0
if [[ "$(uname)" != Darwin ]]; then
  mkdir -p $H/mac; printf '#!/bin/bash\n[ "$1" = -m ] && echo arm64 || echo Darwin\n' >$H/mac/uname; printf '#!/bin/bash\necho "Xcode 27.1"\n' >$H/mac/xcodebuild; printf '#!/bin/bash\n:\n' >$H/mac/caffeinate; printf '#!/bin/bash\nsha256sum "$3"\n' >$H/mac/shasum; printf '#!/bin/bash\ncat /proc/sys/kernel/random/uuid\n' >$H/mac/uuidgen; chmod +x $H/mac/*; export PATH="$H/mac:$PATH"
fi
chmod +x $H/bin/gh $H/run.sh; export PATH="$H/bin:$PATH"
setup() { export S="$(mktemp -d)" HOME="$(mktemp -d)" TMPDIR="$(mktemp -d)"; tar -czf $S/r.tar.gz -C $H run.sh; d=$(shasum -a 256 $S/r.tar.gz | cut -d' ' -f1)
 cat >$S/state.json <<J
{"digest":"$d","main":"M1","published":"M0","runners":[],"pull":{"user":{"login":"${AU:-me}"},"head":{"sha":"C1","repo":{"full_name":"${SRC:-SebastienStDenis/calendar-notifier}"}},"state":"open","mergeable":true},"runs":[{"id":11,"status":"${ST:-queued}","conclusion":null,"event":"$1"}]}
J
 touch $S/calls; }
t() { name="$1"; want="$2"; shift 2; "$@" >$S/out 2>&1; rc=$?; left="$(ls $TMPDIR)"; r=$(python3 -c "import json,os;s=json.load(open(os.environ['S']+'/state.json'));print(s['runners'],[(r['id'],r['status'],r['conclusion']) for r in s['runs']])")
 echo "--- $name: exit $rc (want $want) left='$left' $r"; cat $S/out $S/calls | sed 's/^/    /'; [[ $rc == $want && -z "$left" && "$r" == "[]"* ]] || { echo "    BAD"; bad=1; }; }
export MODE= EV=pull_request REF=refs/pull/48/merge LEN=3 RES=success GH_TOKEN=x
intr() { bash -c 'set -m; "$0" "$@" & p=$!; for i in $(seq 60); do sleep 0.5; [ -n "$(ls $TMPDIR/*/started 2>/dev/null)" ] && break; done; sleep 1; kill -INT -- -$p; wait $p' "$script" "$@"; }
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
EV=workflow_dispatch REF=refs/heads/main
c 10 'setup push; t release 0 "$script" release'
c 11 'ST=in_progress; setup push; t release-running 1 "$script" release'
c 12 'setup push; sed -i.b "s/\"M0\"/\"M1\"/" $S/state.json; t release-published 1 "$script" release'
c 13 'LEN=60; setup push; t release-interrupted 130 intr release'
for p in $pids; do wait $p || bad=1; done; cat $O/*; echo "bash $BASH_VERSION bad=$bad"; exit $bad
