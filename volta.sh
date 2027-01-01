#!/bin/bash
# Volta o launcher de todo mundo para uma publicacao anterior, sem apagar historico.
# uso: ./volta.sh <commit do main em que publicado/ estava bom>
# So serve para a MESMA versao do jogo (o launcher nao rebaixa o jogo). O codigo-fonte fica como esta; so publicado/ volta.
set -euo pipefail
cd "$(dirname "$0")"; [ -z "$(git status --porcelain)" ] || { echo "ha mudancas sem commit"; exit 1; }
git checkout -q main; git pull -q --ff-only origin main
v() { git show "$1:publicado/manifesto.json" | python3 -c "import json,sys;print(json.load(sys.stdin)['versao'])"; }
[ "$(v "$1")" = "$(v HEAD)" ] || { echo "versoes do jogo diferentes: $(v "$1") e $(v HEAD)"; exit 1; }
git cat-file -e "$1:publicado/manifesto.assinado.json" 2>/dev/null || { echo "essa publicacao e de antes da assinatura: os launchers de hoje nao a aceitam"; exit 1; }
git checkout "$1" -- publicado; git commit -qm "Volta o launcher publicado para $1"; git push -q origin main; echo "voltou. Ate 5 minutos para aparecer para todos."
