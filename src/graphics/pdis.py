import struct,sys,bisect,re
from capstone import *
class Bin:
    def __init__(s,p):
        s.d=open(p,'rb').read(); d=s.d
        nc=struct.unpack_from('<I',d,16)[0]; o=32; s.sects=[]; s.sym={}
        for i in range(nc):
            c,sz=struct.unpack_from('<II',d,o)
            if c==0x19:
                ns=struct.unpack_from('<I',d,o+64)[0]; q=o+72
                for k in range(ns):
                    n=d[q:q+16].rstrip(b'\0').decode(); a,z,off=struct.unpack_from('<QQI',d,q+32); fl=struct.unpack_from('<I',d,q+64)[0]; r1,r2=struct.unpack_from('<II',d,q+68)
                    s.sects.append((n,a,z,off,fl,r1,r2)); q+=80
            elif c==2: s.st=struct.unpack_from('<IIII',d,o+8)
            elif c==0xb: s.dy=struct.unpack_from('<18I',d,o+8)
            elif c==0x80000034: s.fix=struct.unpack_from('<II',d,o+8)
            o+=sz
        so,n,sto,sts=s.st; s.names=[]; s.vals=[]; L=[]
        for i in range(n):
            x,t,sec,ds,v=struct.unpack_from('<IBBHQ',d,so+16*i); e=d.index(b'\0',sto+x); nm=d[sto+x:e].decode('latin1')
            s.names.append(nm)
            if (t&0xe)==0xe and not t&0xe0: L.append((v,nm))
        L.sort(); s.S=L; s.A=[x[0] for x in L]
        ind=s.dy[12]
        s.stub={}
        for n,a,z,off,fl,r1,r2 in s.sects:
            if n=='__stubs':
                for k in range(z//r2): s.stub[a+k*r2]=s.names[struct.unpack_from('<I',d,ind+4*(r1+k))[0]]
            if n=='__got':
                for k in range(z//8):
                    idx=struct.unpack_from('<I',d,ind+4*(r1+k))[0]; s.stub[a+8*k]='GOT:'+(s.names[idx] if idx<len(s.names) else hex(idx))
    def off(s,a):
        for n,b,z,o,fl,_,_ in s.sects:
            if b<=a<b+z and (fl&0xff)!=1 and (fl&0xff)!=0x12: return a-b+o
        return a if a<0x251000 else None
    def at(s,a):
        i=bisect.bisect_right(s.A,a)-1
        if i<0: return hex(a)
        v,n=s.S[i]; return n if v==a else f'{n}+{a-v:#x}'
    def cstr(s,a):
        o=s.off(a)
        if o is None: return None
        e=s.d.index(b'\0',o); return s.d[o:e].decode('utf8','replace')
    def ptr(s,a):
        o=s.off(a); v=struct.unpack_from('<Q',s.d,o)[0]
        return v
    def reb(s,v): return v&0x7ffffffff   # DYLD_CHAINED_PTR_64 rebase target (36 bit)
    def note(s,a):
        if a in s.stub: return s.stub[a]
        for n,b,z,o,fl,_,_ in s.sects:
            if b<=a<b+z:
                if n=='__objc_selrefs': return '@selector('+(s.cstr(s.reb(s.ptr(a))) or '?')+')'
                if n in('__cstring','__oslogstring','__objc_methname'): return repr(s.cstr(a))[:110]
                if n=='__cfstring':
                    p=struct.unpack_from('<Q',s.d,o+a-b+16)[0]; return '@'+repr(s.cstr(s.reb(p)))[:110]
                if n=='__objc_ivar': return s.at(a)+'='+hex(struct.unpack_from('<I',s.d,o+a-b)[0])
                return n+':'+s.at(a)
        return s.at(a)
    def dis(s,a,end=None,n=4000):
        i=bisect.bisect_right(s.A,a)-1
        if end is None: end=next(x for x in s.A[i+1:] if x>a)
        md=Cs(CS_ARCH_X86,CS_MODE_64); md.detail=False; o=s.off(a)
        for ins in md.disasm(s.d[o:o+end-a],a):
            c=''
            m=re.search(r'\[rip ([+-]) (0x[0-9a-f]+|\d+)\]',ins.op_str)
            if m:
                t=ins.address+ins.size+(1 if m[1]=='+' else -1)*int(m[2],0); c='; '+s.note(t)
            elif ins.mnemonic in('call','jmp') or ins.mnemonic.startswith('j'):
                try: t=int(ins.op_str,16); c='; '+(s.stub.get(t) or s.at(t))
                except ValueError: pass
            yield ins,c
if __name__=='__main__':
    b=Bin(sys.argv[1]); k=sys.argv[2]
    a=int(k,16) if k.startswith('0x') else next(v for v,n in b.S if n==k)
    e=int(sys.argv[3],16) if len(sys.argv)>3 else None
    print(b.at(a),hex(a))
    for ins,c in b.dis(a,e): print(f'{ins.address:8x}  {ins.bytes.hex():<22} {ins.mnemonic:<8}{ins.op_str:<46}{c}')
