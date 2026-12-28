import re,sys
src=open(sys.argv[1]).read()
h6=src[src.index('void bcdec_bc6h_half(',src.index('bcdec__finish_unquantize(int')):src.rindex('BCDECDEF void bcdec_bc6h_float')]
h7=src[src.rindex('BCDECDEF void bcdec_bc7'):]
out=[]
def arr(t,n,v,dims=None,hexa=False):
    f=(lambda x:'0x%xu'%x) if hexa else str
    s='constant %s %s[%s] = {'%(t,n,len(v)); line=''
    rows=[]
    for x in v:
        line+=f(x)+','
        if len(line)>150: rows.append(line); line=''
    if line: rows.append(line)
    out.append(s+'\n'+'\n'.join(rows)+'};')
# ---- BISE digit packs
def dt(T):
    b=lambda i:T>>i&1
    if (T>>2&7)==7: C=(T>>5&7)<<2|T&3; t4=t3=2
    else:
        C=T&31
        if (T>>5&3)==3: t4=2;t3=b(7)
        else: t4=b(7);t3=T>>5&3
    c=lambda i:C>>i&1
    if (C&3)==3: t2=2;t1=c(4);t0=c(3)<<1|(c(2)&(1-c(3)))
    elif (C>>2&3)==3: t2=2;t1=2;t0=C&3
    else: t2=c(4);t1=C>>2&3;t0=c(1)<<1|(c(0)&(1-c(1)))
    return t0,t1,t2,t3,t4
def dq(Q):
    b=lambda i:Q>>i&1
    if (Q>>1&3)==3 and (Q>>5&3)==0: return 4,4,(b(0)<<2)|((b(4)&(1-b(0)))<<1)|(b(3)&(1-b(0)))
    if (Q>>1&3)==3: q2=4;C=((Q>>3&3)<<3)|((~(Q>>5)&3)<<1)|(Q&1)
    else: q2=Q>>5&3;C=Q&31
    if (C&7)==5: return C>>3&3,4,q2
    return C&7,C>>3&3,q2
te={};qe={}
for T in range(256): te.setdefault(dt(T),T)
for Q in range(128): qe.setdefault(dq(Q),Q)
assert all(max(k)<=2 for k in te) and len(te)==243
qe={k:v for k,v in qe.items() if max(k)<=4}; assert len(qe)==125,len(qe)
for k in (1,2,3,4):  # a short last group must fit its cut size
    nb=[0,2,4,5,7][k]
    for d,T in te.items():
        if all(x==0 for x in d[k:]): assert T<1<<nb
for k,nb in ((1,3),(2,5)):
    for d,Q in qe.items():
        if all(x==0 for x in d[k:]): assert Q<1<<nb
arr('uchar','k_trit',[te[(i%3,i//3%3,i//9%3,i//27%3,i//81)] for i in range(243)])
arr('uchar','k_quint',[qe[(i%5,i//5%5,i//25)] for i in range(125)])
# ---- colour quantisation: ranges 192 128 64 48 40 16
def unq(R,v):
    bits={192:6,48:4,40:3,128:7,64:6,16:4}[R]
    m=v&(1<<bits)-1; D=v>>bits
    if R in(128,64,16):
        r=0; 
        s=''.join(str(m>>i&1) for i in range(bits-1,-1,-1)); return int((s*8)[:8],2)
    a=m&1; A=0x1ff if a else 0
    f=lambda i:m>>i&1
    def B(p): return int(''.join('0' if c=='0' else str(f('abcdef'.index(c))) for c in p),2)
    bs,C={192:('fedcb000f',5),48:('dcb000dcb',22),40:('cb0000cbc',26)}[R]
    T=D*C+B(bs); T^=A; return (A&0x80)|(T>>2)
RS=[192,128,64,48,40,16]
enc=[];dec=[]
for R in RS:
    u=[unq(R,i) for i in range(R)]
    for x in range(256): enc.append(min(range(R),key=lambda i:(abs(u[i]-x),i)))
    dec+=u+[0]*(192-R)
arr('uchar','k_cqe',enc); arr('uchar','k_cqd',dec)
# ---- partitions
def nums(s): return [int(x) for x in re.findall(r'\d+',re.sub(r'/\*.*?\*/','',s))]
p7=nums(h7[h7.index('partition_sets[2][64][4][4]')+27:h7.index('};',h7.index('partition_sets[2][64][4][4]'))])
assert len(p7)==2048
P2=[p7[i*16:i*16+16] for i in range(64)]; P3=[p7[1024+i*16:1024+i*16+16] for i in range(64)]
p6=nums(h6[h6.index('partition_sets[32][4][4]')+24:h6.index('};',h6.index('partition_sets[32][4][4]'))]); assert len(p6)==512
assert all([x&127 for x in p6[i*16:i*16+16]]==[x&127 for x in P2[i]] for i in range(32)) and all(p6[i*16:i*16+16]==P2[i] for i in range(32))
arr('uint','k_p2',[sum((x&1)<<j for j,x in enumerate(p)) | sum(1<<16+j for j,x in enumerate(p) if x&128 and j) for p in P2],hexa=True)
arr('uint','k_p3',[sum((x&3)<<2*j for j,x in enumerate(p)) for p in P3],hexa=True)
arr('ushort','k_a3',[sum(1<<j for j,x in enumerate(p) if x&128) for p in P3])
def h52(p):
    M=0xffffffff
    p^=p>>15;p=(p-(p<<17))&M;p=(p+(p<<7))&M;p=(p+(p<<4))&M;p^=p>>5;p=(p+(p<<16))&M;p^=p>>7;p^=p>>3;p=(p^(p<<6))&M;p^=p>>17
    return p
def amask(seed):
    x0=seed; seed+=1024; r=h52(seed); s=[(r>>4*i)&15 for i in range(8)]; s=[a*a for a in s]
    if seed&1: sh1=4 if seed&2 else 5; sh2=5
    else: sh1=5; sh2=4 if seed&2 else 5
    s=[a>>(sh1 if i%2==0 else sh2) for i,a in enumerate(s)]
    m=0
    for y in range(4):
        for x in range(4):
            X,Y=2*x,2*y
            a=(s[0]*X+s[1]*Y+(r>>14))&63; b=(s[2]*X+s[3]*Y+(r>>10))&63
            if b>a: m|=1<<(y*4+x)
    return m
AM=[amask(i) for i in range(1024)]
def best(m):
    d=lambda s:min(bin(AM[s]^m).count('1'),16-bin(AM[s]^m).count('1'))
    return min((s for s in range(1024) if AM[s] not in(0,65535)),key=d)
def ent(m): s=best(m); return s|AM[s]<<16
s2=[ent(sum((x&1)<<j for j,x in enumerate(p))) for p in P2]
arr('uint','k_s2',s2,hexa=True)
arr('uint','k_s3',[ent(sum(((x&3)==k)<<j for j,x in enumerate(p))) for p in P3 for k in range(3)],hexa=True)
bad=[bin((s2[i]>>16)^sum((x&1)<<j for j,x in enumerate(P2[i]))).count('1') for i in range(64)]
print('partition pattern mismatch', [min(b,16-b) for b in bad],file=sys.stderr)
# ---- BC6H endpoint bit maps, 82 slots per mode: field*16+bit
maps=[];ms=[]
cases=re.split(r'case 0b([01]+):',h6)[1:]
for c,body in zip(cases[::2],cases[1::2]):
    body=body[:body.index('break;')]
    m=[]
    for q in re.finditer(r'([rgb])\[(\d)\] \|= bcdec__bitstream_read_bit(s?)(_r)?\(&bstream(?:, (\d+))?\)(?: << (\d+))?',body):
        n=int(q[5] or 1); sh=int(q[6] or 0); f=int(q[2])*3+'rgb'.index(q[1])
        bits=[sh+i for i in range(n)]
        if q[4]: bits.reverse()
        m+=[f*16+b for b in bits]
    mode=int(re.search(r'mode = (\d+);',body)[1]); ms.append((mode,int(c,2),m))
ms.sort(); assert [a for a,_,_ in ms]==list(range(14)),[a for a,_,_ in ms]
hdr=[2,2]+[5]*12
for a,c,m in ms: assert len(m)==(77-hdr[a] if a<10 else 65-hdr[a]),(a,len(m))
lut=[255]*32
for v in range(32):
    for a,c,m in ms:
        if (a<2 and v&3==c) or (a>=2 and v==c): lut[v]=a
arr('uchar','k_6m',lut); arr('uchar','k_6b',[x for _,_,m in ms for x in m+[255]*(75-len(m))])
ab=nums(h6[h6.index('actual_bits_count[4][14]')+24:h6.index('};',h6.index('actual_bits_count'))]); arr('uchar','k_6n',ab)
arr('int','k_eac',[-3,-6,-9,-15,2,5,8,14,-3,-7,-10,-13,2,6,9,12,-2,-5,-8,-13,1,4,7,12,-2,-4,-6,-13,1,3,5,12,-3,-6,-8,-12,2,5,7,11,-3,-7,-9,-11,2,6,8,10,-4,-7,-8,-11,3,6,7,10,-3,-5,-8,-11,2,4,7,10,-2,-6,-8,-10,1,5,7,9,-2,-5,-8,-10,1,4,7,9,-2,-4,-8,-10,1,3,7,9,-2,-5,-7,-10,1,4,6,9,-3,-4,-7,-10,2,3,6,9,-1,-2,-3,-10,0,1,2,9,-4,-6,-8,-9,3,5,7,8,-3,-5,-7,-9,2,4,6,8])
print('// Written by gen_tables.py from bcdec (MIT / public domain) and the ASTC and EAC formats. Do not edit.\n'+'\n'.join(out))
