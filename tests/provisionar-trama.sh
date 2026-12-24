#!/usr/bin/env bash
# tests/provisionar-trama.sh — testes do
# provisionamento do SUT Trama
# (servidores/trama/provisionar.sh, ticket #6) sobre
# os stubs do docker e da API: a ordem estrutural
# (up → setup → token), o pino do commit do Trama
# conferido antes de subir qualquer contêiner, a
# classe de permissões da CA extraída (a régua do
# ticket #24), a idempotência do token e as sondas
# nomeadas da superfície do SUT. Sem contêiner e sem
# rede: a prova viva é a rodada no obizero
# (docs/trama.md).

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB_DOCKER=$RAIZ/tests/stubs/docker.sh
STUB_CURL=$RAIZ/tests/stubs/trama-curl.sh
PROV=$RAIZ/servidores/trama/provisionar.sh

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/rede" "$TMP/harness" "$TMP/trama-fake"
# a rede da bancada já existe: o harness do GoToSocial
# subiu antes (é ele o dono da rede selada)
touch "$TMP/rede/rede-bancada"
cp "$RAIZ/servidores/trama/"* "$TMP/harness/" 2>/dev/null || true
cp "$STUB_DOCKER" "$TMP/bin/docker"
chmod +x "$TMP/bin/docker"

# o checkout irmão de mentira: um git de um commit só,
# cujo hash é o pino que o .env declara
git -C "$TMP/trama-fake" init -q
printf 'trama de mentira\n' >"$TMP/trama-fake/README.md"
git -C "$TMP/trama-fake" add README.md
git -C "$TMP/trama-fake" -c user.email=t@t -c user.name=t \
  commit -qm 'commit pinado'
PINO=$(git -C "$TMP/trama-fake" rev-parse HEAD)

{
  printf 'E2E_TRAMA_SENHA_BIA=senha-de-teste\n'
  printf 'E2E_TRAMA_COMMIT=%s\n' "$PINO"
  printf 'E2E_TRAMA_TOKEN=\n'
} >"$TMP/harness/.env"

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

roda_prov() {
  PATH="$TMP/bin:$PATH" \
    E2E_TRAMA_DIRETORIO="$TMP/harness" \
    E2E_TRAMA_REPO="$TMP/trama-fake" \
    E2E_TRAMA_STUB_REDE="$TMP/rede" \
    E2E_GTS_STUB_REDE="$TMP/rede" \
    E2E_CURL="$STUB_CURL" \
    E2E_RUN_ID=prov-trama \
    E2E_ESPERA_INTERVALO=0.2 \
    E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
    bash "$PROV" 2>"$TMP/prov.err"
}

OUT=$(roda_prov) && RC=0 || RC=$?
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT" | grep -q 'PROVISIONAMENTO TRAMA: VERDE'; then
  ok "provisionamento verde sobre os stubs"
else
  falha "provisionamento (rc=$RC): $OUT / $(cat "$TMP/prov.err")"
fi

if grep -q '^E2E_TRAMA_TOKEN=token-trama-1$' "$TMP/harness/.env"; then
  ok "o token da bia foi criado pela CLI e gravado no .env"
else
  falha "token no .env: $(grep TOKEN "$TMP/harness/.env" || true)"
fi

ORDEM=$(grep -n 'seq ' "$TMP/rede/docker.log" \
  | grep -E 'seq up$|trama-identity (setup|token-create)' \
  | sed 's/.*seq //' | tr '\n' ' ')
case $ORDEM in
  "up exec trama-identity setup exec trama-identity token-create "*)
    ok "ordem estrutural: up, setup, token-create"
    ;;
  *)
    falha "ordem estrutural: $ORDEM"
    ;;
esac

if [ "$(stat -c %a "$TMP/harness/.bancada/ca-raiz.crt")" = "644" ]; then
  ok "a raiz da CA extraída nasce legível (644, régua do #24)"
else
  falha "modo da CA: $(stat -c %a "$TMP/harness/.bancada/ca-raiz.crt")"
fi

# idempotência: rodar de novo não cria outro token
OUT=$(roda_prov) && RC=0 || RC=$?
NTOKENS=$(grep -c 'token-create' "$TMP/rede/docker.log" || true)
if [ "$RC" -eq 0 ] && [ "$NTOKENS" -eq 1 ] \
  && grep -q '^E2E_TRAMA_TOKEN=token-trama-1$' "$TMP/harness/.env"; then
  ok "segunda execução é idempotente (um token só)"
else
  falha "idempotência (rc=$RC, token-creates=$NTOKENS)"
fi

# pino divergente: morre nomeado, sem subir contêiner
NUPS=$(grep -c 'seq up$' "$TMP/rede/docker.log" || true)
OUT=$(E2E_TRAMA_COMMIT=0000000000000000000000000000000000000000 \
  roda_prov) && RC=0 || RC=$?
NUPS2=$(grep -c 'seq up$' "$TMP/rede/docker.log" || true)
if [ "$RC" -eq 2 ] && [ "$NUPS2" -eq "$NUPS" ] \
  && grep -q 'ERR_PROVISIONAMENTO_PINO' "$TMP/prov.err"; then
  ok "pino divergente é ERR_PROVISIONAMENTO_PINO antes do up"
else
  falha "pino divergente (rc=$RC, ups $NUPS→$NUPS2): $(cat "$TMP/prov.err")"
fi

printf '%s\n' '---'
printf 'verificações: %d, falhas: %d\n' "$TOTAL" "$FALHAS"
if [ "$FALHAS" -eq 0 ]; then
  printf 'TESTE PROVISIONAR TRAMA: VERDE\n'
  exit 0
fi
printf 'TESTE PROVISIONAR TRAMA: VERMELHO\n'
exit 1
