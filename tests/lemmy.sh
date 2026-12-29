#!/usr/bin/env bash
# Certificação de contrato do driver do Lemmy
# (ticket #130): roda a suíte ÚNICA de contrato
# (drivers/contrato/suite.sh, a do ticket #4) nas
# três combinações — servidor falso × lemmy,
# lemmy × falso, lemmy × lemmy — contra o stub da
# API do Lemmy (tests/stubs/lemmy-curl.sh), sem
# docker nenhum. É a mesma régua dos outros
# drivers, com a declaração PARCIAL que o mapa do
# #126 mediu: o driver declara 8 das 13 operações
# — seguir Person, repostar, seguidoras, seguindo
# e reposts ficam FORA, porque o produto não
# modela a usuária como nó social (modela a
# comunidade). A suíte sai verde com o padrão
# nomeado de não-suportados em cascata a partir do
# passo 2 (o primeiro que pede seguir/seguidoras),
# no molde do Pixelfed: `não suportado` não
# reprova, aparece nomeado. A prova contra o
# software de verdade é a rodada viva, pendência
# depois do filho B (#131).
#
# O mundo de cada combinação é fresco: a rede do
# stub (o formato da rede do driver falso) com os
# tokens dos dois lados, as contas da alice e da
# bia nascendo ABERTAS (locked=false) e a
# comunidade fixa bancada já existente no mundo do
# stub (é ela que o provisionamento cria; aqui ela
# é a configuração fixa do harness, semeada).
#
# Uso: tests/lemmy.sh (exit 0 = tudo certo).
set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB=$RAIZ/tests/stubs/lemmy-curl.sh
DRV_LEM=$RAIZ/drivers/lemmy/driver.sh
DRV_FALSO=$RAIZ/drivers/falso/driver.sh

export E2E_SUITE_TIMEOUT_PROPAGACAO=${E2E_SUITE_TIMEOUT_PROPAGACAO:-15}
export E2E_SUITE_TIMEOUT_CONTAGEM=${E2E_SUITE_TIMEOUT_CONTAGEM:-10}
export E2E_SUITE_TIMEOUT_NEGATIVO=${E2E_SUITE_TIMEOUT_NEGATIVO:-3}
export E2E_ESPERA_INTERVALO=${E2E_ESPERA_INTERVALO:-0.2}

FALHOU=0

# roda <rotulo> <driver-A> <driver-B>: monta um
# mundo novo (a rede do stub, que é o mesmo
# diretório que o driver falso lê) e roda a suíte.
roda() {
  local rotulo=$1 drv_a=$2 drv_b=$3
  local tmp
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/e2e-lemmy.XXXXXX")
  mkdir -p "$tmp/rede/tokens" "$tmp/rede/contas" \
    "$tmp/estado-a" "$tmp/estado-b" "$tmp/bin"
  printf 'alice@probe.local\n' >"$tmp/rede/tokens/token-alice"
  printf 'bia@tested.local\n' >"$tmp/rede/tokens/token-bia"
  printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
    >"$tmp/rede/contas/alice@probe.local"
  printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
    >"$tmp/rede/contas/bia@tested.local"
  # a comunidade fixa do harness, já criada no
  # mundo do stub (o arquivo comunidade é o estado
  # dela neste mundo), e o site já corrigido pelo
  # provisionamento (federação ligada, registro
  # aberto) — a suíte de contrato exercita o
  # driver, não o provisionamento
  {
    printf 'id=1\n'
    printf 'name=bancada\n'
    printf 'title=Bancada\n'
    printf 'posting_restricted_to_mods=false\n'
  } >"$tmp/rede/comunidade"
  {
    printf 'federation_enabled=true\n'
    printf 'registration_mode=Open\n'
    printf 'captcha_enabled=false\n'
    printf 'require_email_verification=false\n'
    printf 'federation_signed_fetch=true\n'
  } >"$tmp/rede/site"
  # a partida vigente desse mundo provisionado (a
  # terceira chave do R1, ticket #141): o fetch de
  # resolução sai assinado porque a partida o leu
  printf 'federation_signed_fetch=true\n' \
    >"$tmp/rede/site-boot"
  # wrappers: a configuração própria de cada lado
  # do driver do Lemmy (URL, token, estado, curl
  # stub), como executáveis que a suíte recebe como
  # driver — o molde das outras certificações
  cat >"$tmp/bin/lem-a" <<EOF
#!/usr/bin/env bash
export E2E_LEMMY_URL=https://probe.local
export E2E_LEMMY_TOKEN=token-alice
export E2E_LEMMY_ESTADO=$tmp/estado-a
export E2E_LEMMY_CURL=$STUB
export E2E_GTS_STUB_REDE=$tmp/rede
export E2E_TIMEOUT_PROPAGACAO=15
export E2E_INTERVALO_PROPAGACAO=0.2
exec $DRV_LEM "\$@"
EOF
  cat >"$tmp/bin/lem-b" <<EOF
#!/usr/bin/env bash
export E2E_LEMMY_URL=https://tested.local
export E2E_LEMMY_TOKEN=token-bia
export E2E_LEMMY_ESTADO=$tmp/estado-b
export E2E_LEMMY_CURL=$STUB
export E2E_GTS_STUB_REDE=$tmp/rede
export E2E_TIMEOUT_PROPAGACAO=15
export E2E_INTERVALO_PROPAGACAO=0.2
exec $DRV_LEM "\$@"
EOF
  chmod +x "$tmp/bin/lem-a" "$tmp/bin/lem-b"
  local a=$drv_a b=$drv_b
  [ "$a" = "LEM" ] && a=$tmp/bin/lem-a
  [ "$b" = "LEM" ] && b=$tmp/bin/lem-b
  printf '=== %s ===\n' "$rotulo"
  if E2E_FALSO_REDE=$tmp/rede E2E_RUN_ID="lem-$rotulo" \
    "$RAIZ/drivers/contrato/suite.sh" "$a" "$b"; then
    printf '=== %s: VERDE ===\n' "$rotulo"
  else
    printf '=== %s: VERMELHA ===\n' "$rotulo"
    FALHOU=1
  fi
  rm -rf "$tmp"
}

roda falso-x-lemmy "$DRV_FALSO" LEM
roda lemmy-x-falso LEM "$DRV_FALSO"
roda lemmy-x-lemmy LEM LEM

if [ "$FALHOU" -eq 0 ]; then
  printf 'TESTE LEMMY: VERDE (3 rodadas da suíte)\n'
  exit 0
fi
printf 'TESTE LEMMY: VERMELHO\n' >&2
exit 1
