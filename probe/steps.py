
import json,os,sys,time,fcntl
from datetime import datetime,timezone
S=os.environ['S']; res,sp=sys.argv[1],float(sys.argv[2])
L=int(os.environ.get('LEN','3'))
names=[('Set up job',1),('Set up runner',.3),('Run actions/checkout@v7',2),('Run swift test',L),('Run scripts/build.sh --arch arm64 --arch x86_64',L),('Post Run actions/checkout@v7',.5),('Complete job',.3)]
steps=[dict(name=n,status='queued',conclusion=None,started_at=None,completed_at=None) for n,_ in names]
now=lambda: datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
def upd(st=None,c=None):
    l=open(S+'/lock','w');fcntl.flock(l,2);s=json.load(open(S+'/state.json'))
    for r in s['runs']:
        if r.get('label')==os.environ['JIT']:
            r['steps']=steps
            if st: r.update(status=st,conclusion=c)
    json.dump(s,open(S+'/state.json','w'))
bad=False
for x,(n,d) in zip(steps,names):
    if bad and 'build' in n: x.update(status='completed',conclusion='skipped',started_at=now(),completed_at=now()); upd(); continue
    x.update(status='in_progress',started_at=now()); upd(); time.sleep(d*sp)
    f=res=='failure' and 'swift test' in n; bad|=f
    x.update(status='completed',conclusion='failure' if f else 'success',completed_at=now()); upd()
upd('completed',res)
