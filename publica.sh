#!/bin/bash
# Publica uma versao do CobbleSpin para o atualizador de todo mundo.
# uso: publica.sh <CobbleSpin-X.mrpack> <CobbleSpin-Servidor-X.zip> [nota ...]
# Todos que abrirem o atalho passam a receber esta versao. So rode com a versao ja testada.
set -euo pipefail
R=vidaaal/cobblespin; A=$(cd "$(dirname "$0")" && pwd); O=$(mktemp -d)
python3 "$A/monta.py" "$1" "$2" "$O" "${@:3}"
V=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['versao'])" "$O/manifesto.json")
N=$(printf '%s\n' "${@:3}")
ID=$(gh api "repos/$R/releases" -f tag_name="v$V" -f name="CobbleSpin $V" -f body="$N" -F draft=true --jq .id)
# rascunho primeiro: ninguem ve a versao pela metade
for f in "$O"/*; do n=$(basename "$f"); echo "enviando $n"
  s=$(gh api -X POST "https://uploads.github.com/repos/$R/releases/$ID/assets?name=$n" -H 'Content-Type: application/octet-stream' --input "$f" --jq .size)
  [ "$s" = "$(stat -c %s "$f")" ] || { echo "tamanho errado em $n; a versao ficou em rascunho"; exit 1; }
done
gh api -X PATCH "repos/$R/releases/$ID" -F draft=false -f make_latest=true --jq .html_url
sleep 5; L=$(curl -sL "https://github.com/$R/releases/latest/download/manifesto.json" | python3 -c "import json,sys;print(json.load(sys.stdin)['versao'])")
[ "$L" = "$V" ] && echo "no ar: $V" || { echo "ATENCAO: a mais nova no ar e $L"; exit 1; }
