#!/usr/bin/env bash
# tests/gotosocial-driver.sh — testes diretos do driver do
# GoToSocial (drivers/gotosocial/driver.sh, ticket #5):
# o vocabulário de erros nomeados do contrato e as
# precisões booleanas das observações, contra o stub da
# API — o que a suíte de contrato (tests/gotosocial.sh)
# não isola: erro de interface, de corpus, de autenticação,
# de transporte, de alvo, e o "não achou" que NÃO é erro.
#
# Mundo: uma rede do stub nova, token da alice semeado.
# Sai 0 só com tudo verde.

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB=$RAIZ/tests/stubs/gotosocial-curl.sh
DRV=$RAIZ/drivers/gotosocial/driver.sh

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/rede/tokens" "$TMP/estado" "$TMP/rede/contas"
printf 'alice@probe.local\n' >"$TMP/rede/tokens/token-alice"
# a bia existe como conta (é a usuária padrão do outro
# lado), mas nunca postou nada neste mundo — é o que faz
# o "recebeu?" chegar à busca de conteúdo e decidir pelo
# não-achou, em vez de sair antes pelo lookup do par
printf 'username=bia\ndomain=tested.local\n' \
  >"$TMP/rede/contas/bia@tested.local"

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

OUT=""
ERR=""
RC=0
cap() {
  OUT=$("$@" 2>"$TMP/err") && RC=0 || RC=$?
  ERR=$(cat "$TMP/err")
}

drv() {
  E2E_RUN_ID=driver-direto E2E_USUARIA=alice@probe.local \
    E2E_PAR=bia@tested.local E2E_CORPUS_DIR="$RAIZ/corpus" \
    E2E_GTS_URL=https://probe.local \
    E2E_GTS_TOKEN=token-alice \
    E2E_GTS_ESTADO="$TMP/estado" \
    E2E_GTS_CURL="$STUB" \
    E2E_GTS_STUB_REDE="$TMP/rede" \
    "$DRV" "$@"
}

espera_erro() {
  # espera_erro <nome> <ERR> <comando...>
  local nome=$1 esperado=$2
  shift 2
  cap "$@"
  local primeira
  primeira=$(printf '%s\n' "$ERR" | head -n 1)
  if [ "$RC" -eq 2 ] && [ "${primeira%%:*}" = "$esperado" ]; then
    ok "$nome"
  else
    falha "$nome (esperado rc=2 $esperado; veio rc=$RC, stderr: $primeira)"
  fi
}

# --- forma e vocabulário de erros -------------------------

cap drv capacidades
if [ "$RC" -eq 0 ] \
  && [ "$(printf '%s\n' "$OUT" | wc -l)" -eq 13 ]; then
  ok "capacidades declara as 13 operações"
else
  falha "capacidades (rc=$RC, linhas: $(printf '%s\n' "$OUT" | wc -l))"
fi

espera_erro "operação desconhecida é ERR_DRIVER_INTERFACE" \
  ERR_DRIVER_INTERFACE drv operacao-que-nao-existe
espera_erro "argumento faltando é ERR_DRIVER_INTERFACE" \
  ERR_DRIVER_INTERFACE drv postar
espera_erro "corpus malformado é ERR_DRIVER_INTERFACE" \
  ERR_DRIVER_INTERFACE drv postar X9
espera_erro "corpus inexistente é ERR_DRIVER_CORPUS" \
  ERR_DRIVER_CORPUS drv postar P9
espera_erro "handle malformado é ERR_DRIVER_INTERFACE" \
  ERR_DRIVER_INTERFACE drv seguir alice
espera_erro "seguir handle sem conta é ERR_DRIVER_ALVO" \
  ERR_DRIVER_ALVO drv seguir ninguem@lugar.nenhum
espera_erro "contagem de referência desconhecida é ERR_DRIVER_ALVO" \
  ERR_DRIVER_ALVO drv curtidas "https://exemplo.invalid/post/inexistente"
espera_erro "sumiu? de corpus nunca visto é ERR_DRIVER_ALVO" \
  ERR_DRIVER_ALVO drv "sumiu?" P2

# sem token: erro de quem chamou, antes de qualquer HTTP
cap env E2E_RUN_ID=driver-direto E2E_USUARIA=alice@probe.local \
  E2E_PAR=bia@tested.local E2E_CORPUS_DIR="$RAIZ/corpus" \
  E2E_GTS_URL=https://probe.local E2E_GTS_TOKEN= \
  E2E_GTS_ESTADO="$TMP/estado" E2E_GTS_CURL="$STUB" \
  E2E_GTS_STUB_REDE="$TMP/rede" "$DRV" seguir bia@tested.local
primeira=$(printf '%s\n' "$ERR" | head -n 1)
if [ "$RC" -eq 2 ] && [ "${primeira%%:*}" = "ERR_DRIVER_INTERFACE" ]; then
  ok "sem token é ERR_DRIVER_INTERFACE"
else
  falha "sem token (rc=$RC, stderr: $primeira)"
fi

# token que a instância recusa: autenticação
cap env E2E_RUN_ID=driver-direto E2E_USUARIA=alice@probe.local \
  E2E_PAR=bia@tested.local E2E_CORPUS_DIR="$RAIZ/corpus" \
  E2E_GTS_URL=https://probe.local E2E_GTS_TOKEN=token-falso \
  E2E_GTS_ESTADO="$TMP/estado" E2E_GTS_CURL="$STUB" \
  E2E_GTS_STUB_REDE="$TMP/rede" "$DRV" seguidoras
primeira=$(printf '%s\n' "$ERR" | head -n 1)
if [ "$RC" -eq 2 ] && [ "${primeira%%:*}" = "ERR_DRIVER_AUTENTICACAO" ]; then
  ok "token recusado é ERR_DRIVER_AUTENTICACAO"
else
  falha "token recusado (rc=$RC, stderr: $primeira)"
fi

# transporte morto: sem resposta
espera_erro "curl morto é ERR_DRIVER_SEM_RESPOSTA" \
  ERR_DRIVER_SEM_RESPOSTA \
  env E2E_RUN_ID=driver-direto E2E_USUARIA=alice@probe.local \
  E2E_PAR=bia@tested.local E2E_CORPUS_DIR="$RAIZ/corpus" \
  E2E_GTS_URL=https://probe.local E2E_GTS_TOKEN=token-alice \
  E2E_GTS_ESTADO="$TMP/estado" E2E_GTS_CURL=/bin/false \
  "$DRV" seguidoras

# --- a precisão booleana: não achou não é erro -------------

cap drv "recebeu?" P1
if [ "$RC" -eq 1 ]; then
  ok "recebeu? de post que não chegou é 1, não erro"
else
  falha "recebeu? P1 em mundo vazio (rc=$RC, esperado 1)"
fi

# --- ciclo de vida: sumiu? antes e depois de deletar ------

cap drv postar P1
if [ "$RC" -eq 0 ] && [ -n "$OUT" ]; then
  ok "postar P1 devolve referência"
else
  falha "postar P1 (rc=$RC)"
fi

cap drv "sumiu?" P1
if [ "$RC" -eq 1 ]; then
  ok "sumiu? de post presente é 1"
else
  falha "sumiu? de post presente (rc=$RC, esperado 1)"
fi

cap drv deletar P1
if [ "$RC" -eq 0 ]; then
  ok "deletar P1 sai 0"
else
  falha "deletar P1 (rc=$RC)"
fi

cap drv "sumiu?" P1
if [ "$RC" -eq 0 ]; then
  ok "sumiu? de post deletado é 0"
else
  falha "sumiu? de post deletado (rc=$RC, esperado 0)"
fi

cap drv deletar P1
if [ "$RC" -eq 0 ]; then
  ok "deletar o já deletado é sucesso (idempotente)"
else
  falha "deletar o já deletado (rc=$RC, esperado 0)"
fi

printf '%s\n' '---'
printf 'verificações: %d, falhas: %d\n' "$TOTAL" "$FALHAS"
if [ "$FALHAS" -eq 0 ]; then
  printf 'TESTE DRIVER GOTOSOCIAL: VERDE\n'
  exit 0
fi
printf 'TESTE DRIVER GOTOSOCIAL: VERMELHO\n'
exit 1
