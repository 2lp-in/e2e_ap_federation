#!/usr/bin/env bash
# tests/provisionar-gotosocial.sh — fumaça offline do
# provisionamento do test server GoToSocial
# (servidores/gotosocial/provisionar.sh, ticket #5), sem
# contêiner e sem rede: o `docker` do PATH é o stub
# (tests/stubs/docker.sh) e toda a HTTP — a do
# provisionamento e a do driver que ele chama — é o stub da
# API (tests/stubs/gotosocial-curl.sh).
#
# O que se prova aqui: a sequência inteira roda sem passo
# manual e é repetível — boot, criação da alice pela CLI,
# dança OAuth até o token gravado no .env, perfil fixo, P1
# publicado pelo driver e as verificações do passo 1. Rodar
# o provisionamento DUAS vezes tem que dar verde nas duas
# (a segunda não duplica conta nem P1).
#
# A prova contra o GtS de verdade é a prova viva na área do
# obizero (docs/gotosocial.md, pendência nomeada do #5).

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB_CURL=$RAIZ/tests/stubs/gotosocial-curl.sh

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/rede" "$TMP/harness" "$TMP/estado"
cp "$RAIZ/tests/stubs/docker.sh" "$TMP/bin/docker"
chmod +x "$TMP/bin/docker"
cp "$RAIZ/servidores/gotosocial/provisionar.sh" \
  "$RAIZ/servidores/gotosocial/compose.yaml" \
  "$RAIZ/servidores/gotosocial/env.example" \
  "$TMP/harness/"
# o .env da rodada de teste: só a senha da alice, por ora —
# o token o provisionamento acrescenta
printf 'E2E_GTS_SENHA_ALICE=senha-de-teste-da-bancada\n' \
  >"$TMP/harness/.env"

export PATH="$TMP/bin:$PATH"
export E2E_GTS_STUB_REDE=$TMP/rede
export E2E_CURL=$STUB_CURL
export E2E_GTS_CURL=$STUB_CURL
export E2E_GTS_DIRETORIO=$TMP/harness
export E2E_GTS_DRIVER=$RAIZ/drivers/gotosocial/driver.sh
export E2E_GTS_URL=https://probe.local
export E2E_RUN_ID=provisionamento-teste
export E2E_ESPERA_INTERVALO=0.2
export E2E_TIMEOUT_BOOT=15
export E2E_TIMEOUT_PROPAGACAO=15

FALHOU=0
confere() {
  # confere <nome> <comando...>
  local nome=$1
  shift
  if "$@" >/dev/null 2>&1; then
    printf 'ok - %s\n' "$nome"
  else
    printf 'FALHA - %s\n' "$nome"
    FALHOU=1
  fi
}

roda() {
  # roda <n>: uma execução do provisionamento, com a saída
  # guardada pro diagnóstico
  "$TMP/harness/provisionar.sh" >"$TMP/prov-$1.log" 2>&1
}

if roda 1; then
  printf 'ok - provisionamento (1ª vez) sai 0\n'
else
  printf 'FALHA - provisionamento (1ª vez):\n'
  cat "$TMP/prov-1.log"
  FALHOU=1
fi

confere ".env ganhou o E2E_GTS_TOKEN" \
  grep -q '^E2E_GTS_TOKEN=token-' "$TMP/harness/.env"

# a alice enxerga o próprio P1 pelo driver (o passo 1,
# confirmado pela superfície do instrumento)
TOKEN=$(sed -n 's/^E2E_GTS_TOKEN=//p' "$TMP/harness/.env")
confere "driver confirma o P1 da alice (curtidas P1 = 0)" \
  env E2E_USUARIA=alice@probe.local E2E_PAR=bia@tested.local \
  E2E_CORPUS_DIR="$RAIZ/corpus" E2E_GTS_TOKEN="$TOKEN" \
  E2E_GTS_ESTADO="$TMP/estado" \
  "$RAIZ/drivers/gotosocial/driver.sh" curtidas P1

if roda 2; then
  printf 'ok - provisionamento (2ª vez, repetição) sai 0\n'
else
  printf 'FALHA - provisionamento (2ª vez):\n'
  cat "$TMP/prov-2.log"
  FALHOU=1
fi

# a repetição não duplicou o P1: continua um post só da alice
# com o conteúdo do corpus (a rede do stub guarda os posts)
N_P1=$(grep -l '^corpus=P1$' "$TMP"/rede/posts/*.meta 2>/dev/null | wc -l)
if [ "$N_P1" -eq 1 ]; then
  printf 'ok - repetição não duplicou o P1 (1 post)\n'
else
  printf 'FALHA - posts P1 na rede: %s (esperado 1)\n' "$N_P1"
  FALHOU=1
fi

if [ "$FALHOU" -eq 0 ]; then
  printf 'TESTE PROVISIONAMENTO GOTOSOCIAL: VERDE\n'
  exit 0
fi
printf 'TESTE PROVISIONAMENTO GOTOSOCIAL: VERMELHO\n'
exit 1
