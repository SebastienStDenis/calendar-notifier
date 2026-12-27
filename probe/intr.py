import subprocess,signal,os,sys,time
S=os.environ['S']
def pre(): signal.signal(signal.SIGINT,signal.SIG_DFL)   # as in a terminal
p=subprocess.Popen(sys.argv[1:],preexec_fn=pre,start_new_session=True)
for _ in range(80):
    time.sleep(.5)
    if os.path.exists(S+'/dir') and os.path.exists(open(S+'/dir').read().split()[-1]+'/started'): break
else: print('never started')
time.sleep(1); os.killpg(p.pid,signal.SIGINT); t=time.time(); rc=p.wait(); print('stopped after %.0fs'%(time.time()-t)); sys.exit(rc)
