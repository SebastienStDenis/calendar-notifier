
import pty,os,sys,select,time,signal,re,fcntl,termios,struct,pyte
# script of actions: key names, "=text" waits for text on screen, "!text" waits for it to go, "@state" sets the fake's list, "wNN" resizes
S=os.environ['S']; W=[96]
pid,fd=pty.fork()
if pid==0:
    signal.signal(signal.SIGINT,signal.SIG_DFL); time.sleep(.2); os.environ.update(TERM='xterm-256color'); os.execvp(sys.argv[2],sys.argv[2:])
size=lambda w: fcntl.ioctl(fd,termios.TIOCSWINSZ,struct.pack('HHHH',30,w,0,0))
size(96); before=termios.tcgetattr(fd)
class Scr(pyte.Screen):
    alt=False
    def set_mode(s,*m,**k):
        if 1049 in m: s.alt=True; s.erase_in_display(2); s.cursor_position()
        super().set_mode(*m,**k)
    def reset_mode(s,*m,**k):
        if 1049 in m: s.alt=False; s.erase_in_display(2); s.cursor_position()
        super().reset_mode(*m,**k)
scr=Scr(96,30); st=pyte.ByteStream(scr); show=lambda: '\n'.join(l.rstrip() for l in scr.display).strip('\n')
st.feed(b'one\r\ntwo\r\nPROMPT ./ci-local\r\n')
K={'right':b'\x1b[C','left':b'\x1b[D','r':b'r','y':b'y','n':b'n','down':b'\x1b[B','up':b'\x1b[A','enter':b'\r','esc':b'\x1b','int':b'\x03','space':b' ','burst':b'\x1b[B\x1b[B\x1b[B\x1b[A'}
todo=[k for k in sys.argv[1].split(',') if k]; t=time.time(); due=0; dead=False; raw=b''
while time.time()-t<58:
    r,_,_=select.select([fd],[],[],.05)
    if r:
        try: d=os.read(fd,65536)
        except OSError: dead=True
        else:
            raw+=d; st.feed(d); dead=not d
    if dead: break
    if todo and time.time()>due:
        k=todo[0]
        if k[0]=='=':
            if k[1:].replace(';',',') not in show(): continue
        elif k[0]=='!':
            if k[1:] in show(): continue
        elif k[0]=='@': open(S+'/pulls','w').write(k[1:])
        elif k[0]=='w' and k[1:].isdigit(): scr.resize(30,int(k[1:])); size(int(k[1:]))
        elif k=='show': print('['); print(show()); print(']')
        elif k=='sleep': due0=1
        else: os.write(fd,K[k])
        todo.pop(0); due=time.time()+(1 if k=='sleep' else .35)
print('prompt kept:','PROMPT' in show(),'left over:',todo,'alt:',scr.alt,'cursor back:',raw.rfind(b'[?25h')>=raw.rfind(b'[?25l'))

if not dead:
    print('TIMED OUT with todo',todo); print(show()); import subprocess
    print(subprocess.run('ps -axo pid,ppid,pgid,stat,command | grep -E "ci-local|stty|dd bs|sleep" | grep -v grep | cut -c1-140',shell=True,capture_output=True,text=True).stdout)
    print('raw tail',raw[-600:]); print('files',subprocess.run('cd $TMPDIR; ls -laR . | head -60; cat */jobs/*/log | tail -30',shell=True,capture_output=True,text=True).stdout)
    sys.stdout.flush(); os.kill(pid,signal.SIGTERM); e=time.time()+8
    while time.time()<e:
        if select.select([fd],[],[],.2)[0]:
            try:
                if not os.read(fd,65536): break
            except OSError: break
    try: os.kill(pid,signal.SIGKILL)
    except OSError: pass
rc=os.waitstatus_to_exitcode(os.waitpid(pid,0)[1]); print(show()[-700:]); sys.exit(rc if not todo else 99)
