#!/bin/bash
# Publica uma versao do CobbleSpin para o atualizador de todo mundo.
# uso, dentro de um clone do repositorio: ./publica.sh <CobbleSpin-X.mrpack> <CobbleSpin-Servidor-X.zip> [nota ...]
# Todos que abrirem o atalho passam a receber esta versao. So rode com a versao ja testada.
# Os arquivos vao para o ramo vX. Ai o PC do Rafael assina a lista (chave.ps1 -Assina, o comando sai pronto na tela), e so depois
#   ./publica.sh --assina <ramo> <assinatura em base64>
# confere a assinatura e aponta o main para o ramo. Sem a assinatura certa nenhum launcher aceita a versao.
set -euo pipefail
R=vidaaal/cobblespin; A=$(cd "$(dirname "$0")" && pwd); O=$(mktemp -d); W=$(mktemp -d); cd "$A"
[ -z "$(git status --porcelain)" ] || { echo "ha mudancas sem commit no repositorio"; exit 1; }
git pull -q --ff-only origin main
if [ "$1" = --assina ]; then
  B=$2; mkdir -p publicado
  for f in manifesto.json atualizador.ps1 Instalar-CobbleSpin.bat; do curl -fsS "https://raw.githubusercontent.com/$R/$B/$f" -o "$O/$f"; done
  python3 assina.py "$O/manifesto.json" "$3" "$O/manifesto.assinado.json"
  python3 -c "import json,sys,hashlib;sys.exit(hashlib.sha512(open(sys.argv[2],'rb').read()).hexdigest()!=json.load(open(sys.argv[1]))['programa']['sha512'])" "$O/manifesto.json" "$O/atualizador.ps1"
  cp "$O/manifesto.json" "$O/manifesto.assinado.json" "$O/atualizador.ps1" publicado/; cp "$O/Instalar-CobbleSpin.bat" "publicado/Instalar CobbleSpin.bat"
  git add -A; git commit -qm "Publica a ${B#v}"; git push -q origin HEAD:main; rm -rf "$O" "$W"
  echo "publicada a ${B#v}. Pode levar ate 5 minutos para aparecer para todos."; exit 0
fi
python3 monta.py "$1" "$2" "$O" "${@:3}"
V=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['versao'])" "$O/manifesto.json"); B="v$V"
# sufixo quando a mesma versao e publicada de novo: ramo publicado nunca muda
n=2; while git ls-remote --exit-code --heads origin "$B" >/dev/null; do B="v$V-$n"; n=$((n+1)); done
[ "$B" = "v$V" ] || FONTE="https://raw.githubusercontent.com/$R/$B" python3 monta.py "$1" "$2" "$O" "${@:3}" >/dev/null
git init -q -b "$B" "$W"; cp "$O"/* "$W"/; printf '* -text\n' > "$W/.gitattributes"
git -C "$W" config user.name "$(git log -1 --format=%an)"; git -C "$W" config user.email "$(git log -1 --format=%ae)"
git -C "$W" add -A; git -C "$W" commit -qm "CobbleSpin $B"; git -C "$W" push -q "$(git remote get-url origin)" "$B"
# confere no ar, byte por byte, antes de anunciar
python3 - "$O/manifesto.json" <<'PY'
import json,sys,hashlib,urllib.request as U
m=json.load(open(sys.argv[1]));L=[m['programa'],m['jogo']['mrpack'],m['jogo']['fabric'],m['jogo']['lanca'],m['servidor']['kit'],*m['jogo']['arquivos']]
for a in L:
    if 'raw.githubusercontent' in a['url'] and hashlib.sha512(U.urlopen(a['url']).read()).hexdigest()!=a['sha512']: sys.exit('diferente no ar: '+a['url'])
print('arquivos conferidos no ar')
PY
[ -z "$(git status --porcelain)" ] || { git add -A; git commit -qm "Prepara a $B"; git push -q origin HEAD:main; }
echo "ramo $B pronto, AINDA NAO PUBLICADO. Assine no PC do Rafael (PowerShell):"
echo "  & \"\$env:LOCALAPPDATA\\CobbleSpin-chave\\chave.ps1\" -Assina https://raw.githubusercontent.com/$R/$B/manifesto.json -Sha256 $(sha256sum "$O/manifesto.json" | cut -d' ' -f1)"
echo "depois: ./publica.sh --assina $B <assinatura>"; rm -rf "$O" "$W"
