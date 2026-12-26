#!/usr/bin/env python3
"""Monta previa/atualizador.ps1 igual ao monta.py, sem precisar de mrpack nem do zip do servidor.
uso: python previa.py
NUNCA abra previa/atualizador.ps1 sem -Retrato!"""
import base64
import os
import re

A = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(A, 'previa')

EMBUTIDOS = {
    'FUNDO': 'fotos/casa-dos-gachas-frente.jpg',
    'LETRAS': 'logo.png',
    'BOLA': 'bola.png',
    'ICONE': 'icone.png',
    'LETRA': 'ChakraPetch-SemiBold.ttf',
    'MONOCRAFT': 'Monocraft.ttf',
    'MONOCRAFT_BOLD': 'Monocraft-SemiBold.ttf',
}


def ler(nome):
    with open(os.path.join(A, nome), encoding='utf-8') as f:
        return f.read()


def b64(nome):
    with open(os.path.join(A, nome), 'rb') as f:
        return base64.b64encode(f.read()).decode()


def main():
    os.makedirs(OUT, exist_ok=True)
    p = ler('nucleo.ps1') + '\n' + ler('janela.ps1').replace('@@XAML@@', ler('janela.xaml').strip())
    for chave, arq in EMBUTIDOS.items():
        p = p.replace(f'@@{chave}@@', b64(arq))
    sobrando = sorted(set(re.findall(r'@@[A-Z0-9_]+@@', p)))
    if sobrando:
        raise SystemExit(f'Marcadores nao substituidos: {sobrando}')
    dados = b'\xef\xbb\xbf' + p.replace('\r\n', '\n').replace('\n', '\r\n').encode('utf-8')
    dest = os.path.join(OUT, 'atualizador.ps1')
    with open(dest, 'wb') as f:
        f.write(dados)
    print(f'Gerado {dest} ({len(dados)} bytes)')


if __name__ == '__main__':
    main()
