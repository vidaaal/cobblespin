#!/usr/bin/env python3
"""Junta a lista de versoes e a assinatura num arquivo so, conferindo com a chave publica.
uso: assina.py <manifesto.json> <assinatura em base64> <saida manifesto.assinado.json> [chave-publica.xml]"""
import sys,os,re,json,base64,hashlib
b=open(sys.argv[1],'rb').read(); sig=base64.b64decode(sys.argv[2],validate=True)
x=open(sys.argv[4] if len(sys.argv)>4 else os.path.join(os.path.dirname(os.path.abspath(__file__)),'chave-publica.xml')).read()
n,e=(int.from_bytes(base64.b64decode(re.search(f'<{t}>(.*?)</{t}>',x)[1]),'big') for t in ('Modulus','Exponent')); t=(n.bit_length()+7)//8
d=bytes.fromhex('3031300d060960864801650304020105000420')+hashlib.sha256(b).digest()
if len(sig)!=t or pow(int.from_bytes(sig,'big'),e,n).to_bytes(t,'big')!=b'\x00\x01'+b'\xff'*(t-len(d)-3)+b'\x00'+d: sys.exit('assinatura errada')
json.dump({'manifesto':base64.b64encode(b).decode(),'assinatura':sys.argv[2]},open(sys.argv[3],'w')); print('assinatura certa')
