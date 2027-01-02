#!/usr/bin/env python3
"""Monta os arquivos de uma versao do CobbleSpin para o atualizador.
uso: monta.py <CobbleSpin-X.mrpack> <CobbleSpin-Servidor-X.zip> <pasta de saida> [nota ...]
As notas aparecem na janela, uma por linha. FONTE muda o endereco (testes)."""
import sys,os,json,zipfile,hashlib,base64,io,urllib.parse,urllib.request
A=os.path.dirname(os.path.abspath(__file__)); mr,kz,out,*notas=sys.argv[1:]; os.makedirs(out,exist_ok=True)
sha=lambda b:hashlib.sha512(b).hexdigest()
Z=zipfile.ZipFile(mr); I=json.loads(Z.read('modrinth.index.json')); V=I['versionId']
F=os.environ.get('FONTE',f'https://raw.githubusercontent.com/vidaaal/cobblespin/v{V}')
def poe(nome,b):
    open(os.path.join(out,nome),'wb').write(b); return {'url':f'{F}/{urllib.parse.quote(nome)}','sha512':sha(b),'tamanho':len(b)}
arq=[{'caminho':f['path'],'sha512':f['hashes']['sha512'],'tamanho':f['fileSize'],'url':f['downloads'][0],'opcional':f['env']['server']=='unsupported','modo':'sempre'} for f in I['files']]
# a versao que o launcher oficial do Minecraft abre: Fabric por cima do Minecraft, como o instalador do Fabric escreve
mc,fl=I['dependencies']['minecraft'],I['dependencies']['fabric-loader']
pf=json.load(urllib.request.urlopen(f'https://meta.fabricmc.net/v2/versions/loader/{mc}/{fl}/profile/json')); pf['time']=pf['releaseTime']='2026-01-01T00:00:00+0000'
assert pf['inheritsFrom']==mc
# na lista de versoes ela aparece como CobbleSpin; 'antiga' e a mesma versao com o nome do Fabric, que o launcher punha ate a 2.4.0 e agora tira
antiga={'id':pf['id'],'sha512':sha(json.dumps(pf,indent=1).encode())}; pf['id']='CobbleSpin'
fabric={'id':pf['id'],'antiga':antiga,**poe('fabric.json',json.dumps(pf,indent=1).encode())}
# tudo que o nosso launcher precisa para abrir o jogo direto no Windows: arquivos da Mojang e do Fabric, com o SHA-1 de cada um
def pega(u): return urllib.request.urlopen(u).read()
pj=json.loads(pega(next(v['url'] for v in json.loads(pega('https://piston-meta.mojang.com/mc/game/version_manifest_v2.json'))['versions'] if v['id']==mc)))
def maven(nome): g,a,v,*c=nome.split(':'); return f"{g.replace('.','/')}/{a}/{v}/{a}-{v}{'-'+c[0] if c else ''}.jar"
def vale(l): return all(r['action']=='allow' and r.get('os',{}).get('name','windows')=='windows' for r in l.get('rules',[])) and not l['name'].endswith(('-arm64','-x86'))
libs=[{'caminho':'libraries/'+maven(l['name']),'url':l['url']+maven(l['name']),'sha1':l.get('sha1') or pega(l['url']+maven(l['name'])+'.sha1').decode().split()[0],'tamanho':l.get('size') or len(pega(l['url']+maven(l['name'])))} for l in pf['libraries']]
chave=lambda p:p.rsplit('/',2)[0]; jatem={chave(l['caminho']) for l in libs}
libs+=[{'caminho':'libraries/'+a['path'],'url':a['url'],'sha1':a['sha1'],'tamanho':a['size']} for l in pj['libraries'] if vale(l) for a in [l['downloads']['artifact']] if chave('libraries/'+a['path']) not in jatem]
jr=json.loads(pega('https://piston-meta.mojang.com/v1/products/java-runtime/2ec0cc96c44e5a76b9c8b7c39df7210883d12871/all.json'))['windows-x64'][pj['javaVersion']['component']][0]
c=pj['downloads']['client']
lanca={'versao':pf['id'],'principal':pf['mainClass'],'cliente':{'caminho':f'versions/{mc}/{mc}.jar','url':c['url'],'sha1':c['sha1'],'tamanho':c['size']},'libs':libs,
 'assets':{k:pj['assetIndex'][k] for k in ('id','url','sha1')},'java':{'versao':jr['version']['name'],'url':jr['manifest']['url'],'sha1':jr['manifest']['sha1']},
 'jvm':[a for a in pj['arguments']['jvm'] if isinstance(a,str)]+['-XX:HeapDumpPath=MojangTricksIntelDriversForPerformance_javaw.exe_minecraft.exe.heapdump']+pf['arguments']['jvm'],'jogo':[a for a in pj['arguments']['game'] if isinstance(a,str)]}
lanca=poe('lanca.json',json.dumps(lanca,indent=1).encode())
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
        d=K.read(n)
        if c=='arquivos/abrir.ps1' and b'memoria.txt' not in d:
            # o launcher grava a memoria escolhida em memoria.txt, ao lado do "2 - Abrir servidor"
            t="$mundo = Join-Path $srv 'world'".encode(); assert d.count(t)==1,'abrir.ps1 mudou: ponha a leitura do memoria.txt nele'
            d=d.replace(t,b"$fm = Join-Path $raiz 'memoria.txt'\r\nif ((Test-Path $fm) -and ([IO.File]::ReadAllText($fm).Trim() -match '^\\d{1,2}$') -and ([int]$Matches[0] -ge 2)) { $mem = [int]$Matches[0] }\r\n"+t)
        s.writestr(zipfile.ZipInfo(c,(2026,1,1,0,0,0)),d,zipfile.ZIP_DEFLATED)
assert achou,'zip do servidor sem o jar'
kit=poe('servidor-kit.zip',o.getvalue())
# tudo que versoes passadas ja puseram em mods/resourcepacks/shaderpacks, para limpar o que saiu
ant=set(json.load(open(f'{A}/antigos.json')))|{a['caminho'] for a in arq if a['modo']=='sempre'}
json.dump(sorted(ant),open(f'{A}/antigos.json','w'),indent=1,ensure_ascii=False)
b64=lambda f:base64.b64encode(open(f'{A}/{f}','rb').read()).decode()
L=lambda f:open(f'{A}/{f}',encoding='utf-8').read()
# chave publica que o launcher usa para conferir a lista de versoes; CHAVE troca por uma de teste
chave=open(os.environ.get('CHAVE',f'{A}/chave-publica.xml')).read().strip(); assert '<Modulus>' in chave and '<D>' not in chave,'chave-publica.xml tem que ter so a parte publica'
p=L('nucleo.ps1').replace('@@CHAVE@@',chave)+'\n'+L('janela.ps1').replace('@@XAML@@',L('janela.xaml').strip())
for k,v in {'FUNDO':'fotos/casa-dos-gachas-frente.jpg','LETRAS':'logo.png','BOLA':'bola.png','ICONE':'icone.png','LETRA':'ChakraPetch-SemiBold.ttf','MONOCRAFT':'Monocraft.ttf','MONOCRAFT_BOLD':'Monocraft-SemiBold.ttf'}.items(): p=p.replace(f'@@{k}@@',b64(v))
foto=lambda f:poe('foto-'+f,open(f'{A}/fotos/{f}','rb').read())
# visual: as tres noticias mais novas (noticias.json, a primeira em cima) e as fotos do fundo (fotos.json)
vis={'fotos':[{'lugar':x['lugar'],**foto(x['arquivo'])} for x in json.loads(L('fotos.json'))],
 'noticias':[{**x,'imagem':foto(x['imagem']) if x.get('imagem') else None} for x in json.loads(L('noticias.json'))[:3]]}
prog=poe('atualizador.ps1',b'\xef\xbb\xbf'+p.replace('\r\n','\n').replace('\n','\r\n').encode())
poe('Instalar CobbleSpin.bat'.replace(' ','-'),open(f'{A}/Instalar CobbleSpin.bat').read().replace('\n','\r\n').encode())
m={'formato':1,'versao':V,'notas':notas,'programa':prog,'visual':vis,
 'jogo':{'loader':I['dependencies']['fabric-loader']+'+'+I['dependencies']['minecraft'],'loader_antigo':'0.20.1+1.21.1','fabric':fabric,'lanca':lanca,'mrpack':poe('CobbleSpin.mrpack',open(mr,'rb').read()),'arquivos':arq},
 'servidor':{'kit':{'caminho':'servidor-kit.zip',**kit},'mod':jar},'antigos':sorted(ant)}
poe('manifesto.json',json.dumps(m,indent=1,ensure_ascii=False).encode()); print(V,os.listdir(out))
