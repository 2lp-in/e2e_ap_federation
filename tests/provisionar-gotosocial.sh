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
# E a correção do ticket #20: a rodada usa PORTA
# CUSTOMIZADA (E2E_GTS_PORTA, sem E2E_GTS_URL — a URL é
# derivada) e o stub da API registra os argumentos das
# chamadas: a prova confere que o wrapper do
# provisionamento passou --resolve probe.local:<porta>
# e --cacert da raiz extraída do Caddy (o stub do docker
# entrega uma raiz de mentira no `compose cp`). No fim, o
# harness copiado SOZINHO (sem E2E_GTS_DRIVER) tem que
# morrer com ERR_PROVISIONAMENTO_ARVORE.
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
export E2E_GTS_PORTA=18499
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

# o wrapper do #20 foi exercitado de verdade: as chamadas
# (do provisionamento e do driver) chegaram ao stub com o
# --resolve da porta customizada e o --cacert da raiz
confere "wrapper injetou --resolve probe.local:18499:127.0.0.1" \
  grep -q '^resolve probe.local:18499:127.0.0.1$' \
  "$TMP/rede/chamadas.log"
confere "wrapper injetou --cacert da raiz extraída" \
  grep -q '^cacert .*/ca-raiz\.crt$' \
  "$TMP/rede/chamadas.log"
confere "URL derivada carrega a porta customizada" \
  grep -q '^url https://probe\.local:18499/' \
  "$TMP/rede/chamadas.log"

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

# terceira vez, SEM E2E_GTS_PORTA em lugar nenhum: o
# padrão da bancada (18443) é quem tem que aparecer no
# --resolve — é a porta do smoke do #188, não a 443
if env -u E2E_GTS_PORTA "$TMP/harness/provisionar.sh" \
  >"$TMP/prov-3.log" 2>&1; then
  printf 'ok - provisionamento (3ª vez, sem porta) sai 0\n'
else
  printf 'FALHA - provisionamento (3ª vez, sem porta):\n'
  cat "$TMP/prov-3.log"
  FALHOU=1
fi
confere "sem porta configurada, --resolve usa o padrão 18443" \
  grep -q '^resolve probe.local:18443:127.0.0.1$' \
  "$TMP/rede/chamadas.log"

# o harness copiado sozinho (a árvore sem drivers/, lib/
# e corpus/, e sem E2E_GTS_DRIVER pra salvá-lo) morre com
# o erro nomeado da árvore, antes de subir contêiner
mkdir -p "$TMP/so-harness"
cp "$RAIZ/servidores/gotosocial/provisionar.sh" \
  "$RAIZ/servidores/gotosocial/compose.yaml" \
  "$RAIZ/servidores/gotosocial/env.example" \
  "$TMP/so-harness/"
printf 'E2E_GTS_SENHA_ALICE=senha-de-teste-da-bancada\n' \
  >"$TMP/so-harness/.env"
if env -u E2E_GTS_DRIVER \
  E2E_GTS_DIRETORIO="$TMP/so-harness" \
  "$TMP/so-harness/provisionar.sh" >"$TMP/so.log" 2>&1; then
  printf 'FALHA - harness sozinho NÃO podia provisionar\n'
  FALHOU=1
elif grep -q 'ERR_PROVISIONAMENTO_ARVORE' "$TMP/so.log"; then
  printf 'ok - harness sozinho morre com ERR_PROVISIONAMENTO_ARVORE\n'
else
  printf 'FALHA - harness sozinho morreu sem o erro da árvore:\n'
  cat "$TMP/so.log"
  FALHOU=1
fi

if [ "$FALHOU" -eq 0 ]; then
  printf 'TESTE PROVISIONAMENTO GOTOSOCIAL: VERDE\n'
  exit 0
fi
printf 'TESTE PROVISIONAMENTO GOTOSOCIAL: VERMELHO\n'
exit 1
