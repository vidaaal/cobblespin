#!/bin/bash
# Publica uma versao do CobbleSpin para o atualizador de todo mundo.
# uso, dentro de um clone do repositorio: ./publica.sh <CobbleSpin-X.mrpack> <CobbleSpin-Servidor-X.zip> [nota ...]
# Todos que abrirem o atalho passam a receber esta versao. So rode com a versao ja testada.
# Os arquivos vao para o ramo vX, e so depois o manifesto do main aponta para ele.
set -euo pipefail
R=vidaaal/cobblespin; A=$(cd "$(dirname "$0")" && pwd); O=$(mktemp -d); W=$(mktemp -d); cd "$A"
[ -z "$(git status --porcelain)" ] || { echo "ha mudancas sem commit no repositorio"; exit 1; }
git pull -q --ff-only origin main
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
mkdir -p publicado; cp "$O/manifesto.json" "$O/atualizador.ps1" publicado/; cp "$O/Instalar-CobbleSpin.bat" "publicado/Instalar CobbleSpin.bat"
git add -A; git commit -qm "Publica a $V"; git push -q origin HEAD:main; rm -rf "$O" "$W"
echo "publicada a $V (ramo $B). Pode levar ate 5 minutos para aparecer para todos."
