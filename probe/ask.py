
import pty,os,sys,select,time,signal
pid,fd=pty.fork()
if pid==0:
    signal.signal(signal.SIGINT,signal.SIG_DFL); os.environ.update(TERM='xterm',LINES='40',COLUMNS='100'); os.execvp(sys.argv[2],sys.argv[2:])
ans=sys.argv[1]; buf=b''; sent=False; t=time.time(); cut=None
while time.time()-t<60:
    r,_,_=select.select([fd],[],[],.2)
    if r:
        try: d=os.read(fd,65536)
        except OSError: break
        if not d: break
        buf+=d
    if b'[y/N]' in buf and not sent: sent=True; os.write(fd,b'y\n' if ans=='int' else ans.encode()+b'\n'); cut=time.time()
    if ans=='int' and cut and time.time()-cut>2: os.write(fd,b'\x03'); cut=None
import re
rc=os.waitstatus_to_exitcode(os.waitpid(pid,0)[1])
print(re.sub(r'\x1b\[[0-9;?]*[a-zA-Z]','',buf.decode()).replace('\r','').strip()[-1200:]); print('files',os.listdir(os.environ['HOME']+'/Library/Caches/calendar-notifier-runner')); sys.exit(rc)
