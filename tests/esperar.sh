#!/usr/bin/env bash
# tests/esperar.sh — teste direto do wait trigger
# (lib/esperar.sh, SPEC-001, seção «Wait trigger com
# confirmação»): quem libera o passo é a sonda passar,
# nunca o relógio; sonda que erra aborta a espera na hora;
# timeout é falha nomeada ERR_ESPERA_<NOME>.
#
# Sai 0 só com tudo verde.

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../lib/esperar.sh
. "$RAIZ/lib/esperar.sh"

export E2E_ESPERA_INTERVALO=1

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

sonda_imediata() {
  printf 'evidência\n'
  return 0
}

CONTADOR=$TMP/contador
sonda_persiste() {
  local n=0
  if [ -f "$CONTADOR" ]; then
    n=$(cat "$CONTADOR")
  fi
  n=$((n + 1))
  printf '%s\n' "$n" >"$CONTADOR"
  [ "$n" -ge 3 ]
}

sonda_nunca() {
  return 1
}

sonda_erro() {
  printf 'ERR_DRIVER_TESTE: detalhe do erro\n' >&2
  return 2
}

# 1. Sonda que já passa: sucesso imediato, com a saída da
# sonda (a evidência) no stdout.
SAIDA=$(esperar IMEDIATA sonda_imediata 5 2>"$TMP/err") && RC=0 || RC=$?
if [ "$RC" -eq 0 ] && [ "$SAIDA" = "evidência" ]; then
  ok "sonda imediata confirma e devolve a evidência"
else
  falha "sonda imediata (rc=$RC, saída: $SAIDA)"
fi

# 2. Sonda que só passa na terceira sondagem: o polling
# espera o fato, não um tempo fixo.
SAIDA=$(esperar PERSISTENTE sonda_persiste 10 2>"$TMP/err") && RC=0 || RC=$?
if [ "$RC" -eq 0 ]; then
  ok "sonda que passa na 3ª sondagem confirma por polling"
else
  falha "sonda persistente (rc=$RC)"
fi

# 3. Sonda que nunca passa: timeout vira a falha nomeada
# ERR_ESPERA_<NOME>, saída 1.
esperar SONDA_LENTA sonda_nunca 2 >"$TMP/out" 2>"$TMP/err" && RC=0 || RC=$?
if [ "$RC" -eq 1 ] && grep -q 'ERR_ESPERA_SONDA_LENTA' "$TMP/err"; then
  ok "timeout é ERR_ESPERA_<NOME> com saída 1"
else
  falha "timeout nomeado (rc=$RC, stderr: $(head -n 1 "$TMP/err"))"
fi

# 4. Sonda que erra (saída 2, erro nomeado): a espera
# aborta na hora propagando o erro — não espera o timeout
# nem disfarça de "ainda não".
INICIO=$SECONDS
esperar SONDA_ERRO sonda_erro 30 >"$TMP/out" 2>"$TMP/err" && RC=0 || RC=$?
DECORRIDO=$((SECONDS - INICIO))
if [ "$RC" -eq 2 ] && [ "$DECORRIDO" -lt 10 ] \
  && grep -q 'ERR_DRIVER_TESTE' "$TMP/err"; then
  ok "erro da sonda propaga na hora (rc=2, sem esperar timeout)"
else
  falha "propagação de erro da sonda (rc=$RC, ${DECORRIDO}s)"
fi

printf '%s\n' '---'
printf 'verificações: %d, falhas: %d\n' "$TOTAL" "$FALHAS"
if [ "$FALHAS" -eq 0 ]; then
  printf 'ESPERAR: VERDE\n'
  exit 0
fi
printf 'ESPERAR: VERMELHA\n'
exit 1
