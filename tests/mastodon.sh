#!/usr/bin/env bash
# Certificação de contrato do driver do Mastodon
# (ticket #68): roda a suíte ÚNICA de contrato
# (drivers/contrato/suite.sh, a do ticket #4) nas
# três combinações — servidor falso × mastodon,
# mastodon × falso, mastodon × mastodon — contra o
# stub da API do Mastodon (tests/stubs/
# mastodon-curl.sh), sem docker nenhum. É a mesma
# régua dos outros drivers: quem passa aqui declara
# as 13 operações do contrato; a prova contra o
# software de verdade é a rodada viva, pendência
# separada pós-merge (docs/mastodon.md).
#
# O mundo do stub é o formato da rede do driver
# falso: as contas da alice e da bia nascem ABERTAS
# (locked=false — no Mastodon aprovação manual é
# opt-in, o anti-caso do GtS do ticket #59), e os
# tokens dos dois lados são arquivos nesse mundo.
#
# Uso: tests/mastodon.sh (exit 0 = tudo certo).
set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB_CURL=$RAIZ/tests/stubs/mastodon-curl.sh
SUITE=$RAIZ/drivers/contrato/suite.sh

FALHAS=0

TMP=$(mktemp -d "${TMPDIR:-/tmp}/e2e-mastodon.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/rede/posts" "$TMP/rede/contas" \
  "$TMP/rede/tokens" "$TMP/rede/seguidos"
printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
  >"$TMP/rede/contas/alice@probe.local"
printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
  >"$TMP/rede/contas/bia@tested.local"
printf 'alice@probe.local\n' >"$TMP/rede/tokens/token-falso"
printf 'bia@tested.local\n' >"$TMP/rede/tokens/token-falso-b"
printf 'alice@probe.local\n' >"$TMP/rede/tokens/token-mastodon-a"
printf 'bia@tested.local\n' >"$TMP/rede/tokens/token-mastodon-b"

# drv_falso_a / drv_falso_b: o driver falso de cada
# ponta, sobre o mesmo mundo.
drv_falso_a() {
  E2E_FALSO_URL="https://probe.local" \
    E2E_FALSO_TOKEN="token-falso" \
    E2E_FALSO_CURL="$STUB_CURL" \
    E2E_FALSO_STUB_REDE="$TMP/rede" \
    E2E_FALSO_ESTADO="$TMP/estado-falso-a" \
    E2E_USUARIA="alice@probe.local" \
    bash "$RAIZ/drivers/falso/driver.sh" "$@"
}
drv_falso_b() {
  E2E_FALSO_URL="https://tested.local" \
    E2E_FALSO_TOKEN="token-falso-b" \
    E2E_FALSO_CURL="$STUB_CURL" \
    E2E_FALSO_STUB_REDE="$TMP/rede" \
    E2E_FALSO_ESTADO="$TMP/estado-falso-b" \
    E2E_USUARIA="bia@tested.local" \
    bash "$RAIZ/drivers/falso/driver.sh" "$@"
}

# drv_mastodon_a / drv_mastodon_b: o driver do
# Mastodon de cada ponta, sobre o mesmo mundo. Os
# timeouts de espera são curtos: a espera de mídia
# do postar resolve em duas leituras do stub.
drv_mastodon_a() {
  E2E_MASTODON_URL="https://probe.local" \
    E2E_MASTODON_TOKEN="token-mastodon-a" \
    E2E_MASTODON_CURL="$STUB_CURL" \
    E2E_MASTODON_STUB_REDE="$TMP/rede" \
    E2E_MASTODON_ESTADO="$TMP/estado-mastodon-a" \
    E2E_USUARIA="alice@probe.local" \
    E2E_TIMEOUT_PROPAGACAO=30 E2E_INTERVALO_PROPAGACAO=0.2 \
    E2E_TIMEOUT_HTTP=30 \
    bash "$RAIZ/drivers/mastodon/driver.sh" "$@"
}
drv_mastodon_b() {
  E2E_MASTODON_URL="https://tested.local" \
    E2E_MASTODON_TOKEN="token-mastodon-b" \
    E2E_MASTODON_CURL="$STUB_CURL" \
    E2E_MASTODON_STUB_REDE="$TMP/rede" \
    E2E_MASTODON_ESTADO="$TMP/estado-mastodon-b" \
    E2E_USUARIA="bia@tested.local" \
    E2E_TIMEOUT_PROPAGACAO=30 E2E_INTERVALO_PROPAGACAO=0.2 \
    E2E_TIMEOUT_HTTP=30 \
    bash "$RAIZ/drivers/mastodon/driver.sh" "$@"
}

combinacao() {
  # combinacao <nome> <função drv_a> <função drv_b>:
  # a suíte de contrato com o mundo limpo de novo.
  local nome=$1
  rm -rf "$TMP/rede/posts" "$TMP/rede/seguidos" \
    "$TMP/rede/bloqueios" "$TMP/rede/conhecidas" \
    "$TMP/rede/midias" "$TMP/rede/chamadas.log"
  mkdir -p "$TMP/rede/posts" "$TMP/rede/seguidos"
  rm -rf "$TMP/estado-falso-a" "$TMP/estado-falso-b" \
    "$TMP/estado-mastodon-a" "$TMP/estado-mastodon-b"
  printf '== combinação %s ==\n' "$nome"
  if bash "$SUITE" "$2" "$3"; then
    printf 'ok contrato %s\n' "$nome"
  else
    printf 'FALHA contrato %s\n' "$nome" >&2
    FALHAS=$((FALHAS + 1))
  fi
}

combinacao "falso x mastodon" drv_falso_a drv_mastodon_b
combinacao "mastodon x falso" drv_mastodon_a drv_falso_b
combinacao "mastodon x mastodon" drv_mastodon_a drv_mastodon_b

if [ "$FALHAS" -gt 0 ]; then
  printf 'mastodon: %d combinação(ões) falharam\n' \
    "$FALHAS" >&2
  exit 1
fi
printf 'mastodon: contrato verde nas 3 combinações\n'
