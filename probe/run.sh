#!/bin/bash
[[ "$ACTIONS_RUNNER_INPUT_JITCONFIG" == CFG && -z "${GH_TOKEN:-}" ]] || exit 9
dirname "$ACTIONS_RUNNER_HOOK_JOB_STARTED" >$S/dir
touch $S/online
upd() { python3 - "$1" "$2" <<'P'
import json,os,sys,fcntl
S=os.environ['S'];l=open(S+'/lock','w');fcntl.flock(l,2);s=json.load(open(S+'/state.json'))
for r in s['runs']:
    if r.get('label')==s['jit']: r.update(status=sys.argv[1],conclusion=sys.argv[2] or None)
json.dump(s,open(S+'/state.json','w'))
P
}
trap 'echo INT >>$S/calls; upd completed cancelled; exit 0' INT
while ! python3 -c "import json,os;s=json.load(open(os.environ['S']+'/state.json'));exit(not any(r.get('label')==s['jit'] for r in s['runs']))" 2>/dev/null; do sleep 0.3; done
[[ "$MODE" != nopick ]] || while :; do sleep 1; done
[[ "$MODE" != die ]] || exit 1
upd in_progress ""
export GITHUB_REPOSITORY=SebastienStDenis/calendar-notifier GITHUB_EVENT_NAME=$EV GITHUB_REF=$REF
if ! bash "$ACTIONS_RUNNER_HOOK_JOB_STARTED"; then echo STEP-RAN >>$S/calls; upd completed failure; exit; fi
python3 "$H/steps.py" "${RES:-success}" "${SPEED:-1}"
