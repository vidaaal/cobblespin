#!/usr/bin/env python3
"""Monta os arquivos de uma versao do CobbleSpin para o atualizador.
uso: monta.py <CobbleSpin-X.mrpack> <CobbleSpin-Servidor-X.zip> <pasta de saida> [nota ...]
As notas aparecem na janela, uma por linha. FONTE muda o endereco (testes)."""
import sys,os,json,zipfile,hashlib,base64,io,urllib.parse
A=os.path.dirname(os.path.abspath(__file__)); mr,kz,out,*notas=sys.argv[1:]; os.makedirs(out,exist_ok=True)
sha=lambda b:hashlib.sha512(b).hexdigest()
Z=zipfile.ZipFile(mr); I=json.loads(Z.read('modrinth.index.json')); V=I['versionId']
F=os.environ.get('FONTE',f'https://raw.githubusercontent.com/vidaaal/cobblespin/v{V}')
def poe(nome,b):
    open(os.path.join(out,nome),'wb').write(b); return {'url':f'{F}/{urllib.parse.quote(nome)}','sha512':sha(b),'tamanho':len(b)}
arq=[{'caminho':f['path'],'sha512':f['hashes']['sha512'],'tamanho':f['fileSize'],'url':f['downloads'][0],'opcional':f['env']['server']=='unsupported','modo':'sempre'} for f in I['files']]
jar=None
for n in Z.namelist():
    if not n.startswith('overrides/') or n.endswith('/'): continue
    b=Z.read(n); c=n[10:]
    if c.startswith('mods/jojo-cobblemon-'): jar={'caminho':c,**poe(c[5:],b)}; jb=b; arq.append({**jar,'opcional':False,'modo':'sempre'})
    else: arq.append({'caminho':c,**poe('cfg-'+c.replace('/','-'),b),'opcional':False,'modo':'sempre' if c.startswith('mods/') else 'se_faltar'})
assert jar and V in jar['caminho'],'mod sem a versao certa no mrpack'
# kit do servidor sem o jar, que e o mesmo do jogo
K=zipfile.ZipFile(kz); o=io.BytesIO(); achou=False
with zipfile.ZipFile(o,'w',zipfile.ZIP_DEFLATED) as s:
    for n in sorted(K.namelist()):
        c=n.split('/',1)[1] if '/' in n else ''
        if not c or n.endswith('/'): continue
        if c.startswith('arquivos/mods/jojo-cobblemon-'):
            assert sha(K.read(n))==jar['sha512'],'o jar do servidor e o do jogo sao diferentes'; achou=True; continue
        s.writestr(zipfile.ZipInfo(c,(2026,1,1,0,0,0)),K.read(n),zipfile.ZIP_DEFLATED)
assert achou,'zip do servidor sem o jar'
kit=poe('servidor-kit.zip',o.getvalue())
# tudo que versoes passadas ja puseram em mods/resourcepacks/shaderpacks, para limpar o que saiu
ant=set(json.load(open(f'{A}/antigos.json')))|{a['caminho'] for a in arq if a['modo']=='sempre'}
json.dump(sorted(ant),open(f'{A}/antigos.json','w'),indent=1,ensure_ascii=False)
b64=lambda f:base64.b64encode(open(f'{A}/{f}','rb').read()).decode()
p=open(f'{A}/atualizador.ps1',encoding='utf-8-sig').read()
for k,v in {'FUNDO':'fundo.jpg','LETRAS':'letras.png','BOLA':'bola.png','ICONE':'icone.png','LETRA':'Jersey10.ttf'}.items(): p=p.replace(f'@@{k}@@',b64(v))
prog=poe('atualizador.ps1',b'\xef\xbb\xbf'+p.replace('\r\n','\n').replace('\n','\r\n').encode())
poe('Instalar CobbleSpin.bat'.replace(' ','-'),open(f'{A}/Instalar CobbleSpin.bat').read().replace('\n','\r\n').encode())
m={'formato':1,'versao':V,'notas':notas,'programa':prog,
 'jogo':{'loader':I['dependencies']['fabric-loader']+'+'+I['dependencies']['minecraft'],'loader_antigo':'0.20.1+1.21.1','mrpack':poe('CobbleSpin.mrpack',open(mr,'rb').read()),'arquivos':arq},
 'servidor':{'kit':{'caminho':'servidor-kit.zip',**kit},'mod':jar},'antigos':sorted(ant)}
poe('manifesto.json',json.dumps(m,indent=1,ensure_ascii=False).encode()); print(V,os.listdir(out))
