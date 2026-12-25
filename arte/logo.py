from PIL import Image,ImageDraw,ImageFont,ImageFilter
import math,colorsys
S=374; f=ImageFont.truetype('j.ttf',S); P=S*0.535/10  # lado de um ponto da fonte
def grade(ch):
    m=Image.new('L',(int(P*14),int(P*16)),0);ImageDraw.Draw(m).text((0,int(P*13)),ch,font=f,fill=255,anchor='ls')
    b=m.getbbox();w=round((b[2]-b[0])/P);h=round((b[3]-b[1])/P)
    return [[m.getpixel((min(int(b[0]+(x+.5)*(b[2]-b[0])/w),m.width-1),int(b[1]+(y+.5)*(b[3]-b[1])/h)))>127 for x in range(w)] for y in range(h)]
G={c:grade(c) for c in 'CBLESPIN'}
E=6  # tamanho do ponto na arte
BD=17 # diametro da bola, em pontos
ROXO=(139,77,235);ROXOE=(74,38,140);NOITE=(27,18,44);CREME=(250,246,255);OURO=(245,196,81);OUROC=(255,225,140);OUROE=(176,112,30);LILASE=(150,132,190)
# monta em grade: C [bola] BBLE SPIN
ped=[];x=3;y=6
for c in 'COBBLESPIN':
    if c=='O': ped.append(('bola',x-0,y));x+=BD-1+1;continue
    g=G[c];ped.append((c,x,y));x+=len(g[0])+1
W=x+2;H=y+10+7;print(W,H,[(p[0],p[1]) for p in ped])
L=Image.new('RGBA',(W,H),(0,0,0,0));px=L.load()
cheio={}
n=0
for c,a,b in ped:
    n+=1
    if c=='bola':bx,by=a,b;continue
    ouro=n>6
    for j,r in enumerate(G[c]):
        for i,v in enumerate(r):
            if v:
                t=OUROC if j<4 else OURO
                cheio[(a+i,b+j)]=(t if ouro else (CREME if j<6 else (222,210,245)),OUROE if ouro else LILASE)
# contorno escuro (com a profundidade), depois lado, depois face
cont=set()
for (i,j) in cheio:
    for d in range(0,3):
        for u in(-1,0,1):
            for v in(-1,0,1):cont.add((i+u,j+d+v))
for q in cont:
    if 0<=q[0]<W and 0<=q[1]<H:px[q]=(*NOITE,255)
for (i,j),(a,s) in cheio.items():
    for d in(1,2):
        if d==1 or j+d>=y+10:px[i,j+d]=(*s,255)
for (i,j),(a,s) in cheio.items():px[i,j]=(*a,255)
L=L.resize((W*E,H*E),Image.NEAREST);L.save('letras.png')
# bola: o redemoinho do icone do servidor, desenhado liso em alta e lido na grade
def bola(n,ang=0,pontos=True):
    im=Image.new('RGBA',(n,n));p=im.load();R=n/2
    for j in range(n):
        for i in range(n):
            u=(i+.5-R)/R;v=(j+.5-R)/R;r=math.hypot(u,v)
            if r>1:continue
            if r>0.86:c=NOITE
            elif r<0.2:c=OURO
            elif r<0.33:c=NOITE
            else:
                a=math.atan2(v,u)+ang+(r-0.33)*1.9
                s=math.sin(a)
                if abs(s)*r<0.075:c=NOITE
                else:
                    c=ROXO if s>0 else CREME
                    if u*.5+v*.85>0.45:c=(108,54,196) if s>0 else (214,202,238)
                    if r>.55 and u*-.6+v*-.75>.62:c=(178,134,250) if s>0 else (255,255,255)
            p[i,j]=(*c,255)
    return im
bola(BD+2).resize(((BD+2)*E,)*2,Image.NEAREST).save('bola.png')
cx=(bx+ (BD-1)/2)*E;cy=(by+5.5)*E;print('centro da bola',cx,cy,'tam',(BD+2)*E,'logo',L.size)
T=Image.new('RGBA',(L.width+40,L.height+60),(60,90,110,255));T.alpha_composite(L,(20,30));B=Image.open('bola.png');T.alpha_composite(B,(int(20+cx-B.width/2),int(30+cy-B.height/2)));T.save('prova.png')
ic=bola(24).resize((240,240),Image.NEAREST);I=Image.new('RGBA',(256,256));I.alpha_composite(ic,(8,8));I.quantize(64,method=Image.FASTOCTREE).save('icone.png');I.save('i.png')
