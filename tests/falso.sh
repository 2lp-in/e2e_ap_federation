#!/usr/bin/env bash
# tests/falso.sh — teste direto do driver falso
# (drivers/falso/driver.sh): o que a suíte de contrato não
# enxerga pela interface — o conteúdo gravado na rede.
# Publicar é transformar o item do corpus: o marcador
# {{run_id}} substituído, o CW do P4 separado do corpo, o
# texto alternativo do P3 ao lado do post. Se a publicação
# degradar o conteúdo em silêncio, é aqui que aparece.
#
# Sai 0 só com tudo verde.

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
DRV=$RAIZ/drivers/falso/driver.sh

TOTAL=0
FALHAS=0
ok() {
  TOTAL=$((TOTAL + 1))
  printf 'ok %d - %s\n' "$TOTAL" "$1"
}
falha() {
  TOTAL=$((TOTAL + 1))
  FALHAS=$((FALHAS + 1))
  printf 'FALHA %d - %s\n' "$TOTAL" "$1"
}

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export E2E_FALSO_REDE=$TMP/rede
export E2E_RUN_ID=falso-1
export E2E_CORPUS_DIR=$RAIZ/corpus

como_alice() {
  E2E_USUARIA=alice@probe.local E2E_PAR=bia@tested.local "$DRV" "$@"
}
como_bia() {
  E2E_USUARIA=bia@tested.local E2E_PAR=alice@probe.local "$DRV" "$@"
}

id_da_ref() {
  printf '%s' "${1##*/}"
}

# 1. P1: o marcador {{run_id}} vira o id da rodada no
# conteúdo gravado, e nada mais muda.
REF=$(como_alice postar P1) || {
  falha "postar P1 saiu $?"
  printf 'FALSO: VERMELHA\n'
  exit 1
}
ID=$(id_da_ref "$REF")
ESPERADO=$(sed "s/{{run_id}}/falso-1/g" "$RAIZ/corpus/P1.txt")
if [ "$(cat "$E2E_FALSO_REDE/posts/$ID.txt")" = "$ESPERADO" ]; then
  ok "P1 gravado com {{run_id}} substituído, resto exato"
else
  falha "conteúdo gravado do P1 difere do corpus normalizado"
fi

# 2. P4: o CW sai do corpo e mora no meta; o corpo é o
# corpus sem a linha do aviso e a linha em branco.
REF=$(como_alice postar P4)
ID=$(id_da_ref "$REF")
CW=$(sed -n 's/^cw=//p' "$E2E_FALSO_REDE/posts/$ID.meta")
CORPO_ESPERADO=$(tail -n +3 "$RAIZ/corpus/P4.txt")
if [ "$CW" = "menção a agulha e exame de sangue" ] \
  && [ "$(cat "$E2E_FALSO_REDE/posts/$ID.txt")" = "$CORPO_ESPERADO" ]; then
  ok "P4 com CW separado no meta e corpo limpo"
else
  falha "P4 (cw: '$CW')"
fi

# 3. P3: a foto vira mídia do post e o texto alternativo
# viaja junto, igual ao do corpus.
REF=$(como_alice postar P3)
ID=$(id_da_ref "$REF")
MIDIA=$(sed -n 's/^midia=//p' "$E2E_FALSO_REDE/posts/$ID.meta")
if [ "$MIDIA" = "P3.png" ] \
  && cmp -s "$E2E_FALSO_REDE/posts/$ID.alt" "$RAIZ/corpus/P3.alt.txt"; then
  ok "P3 com mídia registrada e alt igual ao corpus"
else
  falha "P3 (mídia: '$MIDIA')"
fi

# 4. Entrega por follow, no nível do driver: a bia não
# recebe o P1 da alice antes de segui-la, e recebe depois.
REF=$(como_alice postar P1)
if como_bia "recebeu?" P1; then
  falha "recebeu? antes do follow devia sair 1"
else
  if [ "$?" -eq 1 ]; then
    ok "sem follow, recebeu? é 1"
  else
    falha "recebeu? antes do follow saiu $?"
  fi
fi
como_bia seguir alice@probe.local
if como_bia "recebeu?" P1 >/dev/null; then
  ok "com follow, recebeu? é 0"
else
  falha "com follow, recebeu? saiu $?"
fi

printf '%s\n' '---'
printf 'verificações: %d, falhas: %d\n' "$TOTAL" "$FALHAS"
if [ "$FALHAS" -eq 0 ]; then
  printf 'FALSO: VERDE\n'
  exit 0
fi
printf 'FALSO: VERMELHA\n'
exit 1
