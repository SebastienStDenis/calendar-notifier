#!/bin/bash
[[ "$ACTIONS_RUNNER_INPUT_JITCONFIG" == CFGci-local-* && -z "${GH_TOKEN:-}" ]] || exit 9
export JIT="${ACTIONS_RUNNER_INPUT_JITCONFIG#CFG}"
dirname "$ACTIONS_RUNNER_HOOK_JOB_STARTED" >>$S/dir
touch $S/online
upd() { python3 - "$1" "$2" <<'P'
import json,os,sys,fcntl
S=os.environ['S'];l=open(S+'/lock','w');fcntl.flock(l,2);s=json.load(open(S+'/state.json'))
for r in s['runs']:
    if r.get('label')==os.environ['JIT']: r.update(status=sys.argv[1],conclusion=sys.argv[2] or None)
json.dump(s,open(S+'/state.json','w'))
P
}
run() { python3 -c "import json,os;print([r['$1'] for r in json.load(open(os.environ['S']+'/state.json'))['runs'] if r.get('label')==os.environ['JIT']][0])"; }
trap 'echo INT >>$S/calls; upd completed cancelled; exit 0' INT
while ! python3 -c "import json,os;s=json.load(open(os.environ['S']+'/state.json'));exit(not any(r.get('label')==os.environ['JIT'] for r in s['runs']))" 2>/dev/null; do sleep 0.3; done
[[ "$MODE" != nopick ]] || while :; do sleep 1; done
[[ "$MODE" != die ]] || exit 1
upd in_progress ""
export GITHUB_REPOSITORY=SebastienStDenis/calendar-notifier GITHUB_EVENT_NAME=$EV GITHUB_RUN_ID=$(run id) GITHUB_REF=${REF:-refs/pull/$(run pr)/merge}
if ! bash "$ACTIONS_RUNNER_HOOK_JOB_STARTED"; then echo STEP-RAN >>$S/calls; upd completed failure; exit; fi
if [[ "${PUSH:-}" == during ]]; then
  sleep 3; python3 - <<'P'
import json,os,fcntl
S=os.environ['S'];l=open(S+'/lock','w');fcntl.flock(l,2);s=json.load(open(S+'/state.json'))
s['runs'][0].update(status='completed',conclusion='cancelled'); s['pull']['head']['sha']='C2'
s['runs'].insert(0,dict(id=13,sha='C2',status='queued',conclusion=None,event='pull_request',label=None))
json.dump(s,open(S+'/state.json','w'))
P
  exit 0
fi
python3 "$H/steps.py" "${RES:-success}" "${SPEED:-1}"
echo "Job test completed with result: Succeeded"
