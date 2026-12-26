#!/usr/bin/env bash
# Certificação de contrato do driver do Misskey
# (ticket #112): roda a suíte ÚNICA de contrato
# (drivers/contrato/suite.sh, a do ticket #4) nas
# três combinações — servidor falso × misskey,
# misskey × falso, misskey × misskey — contra o
# stub da API do Misskey (tests/stubs/
# misskey-curl.sh), sem docker nenhum. É a mesma
# régua dos outros drivers, com a declaração cheia
# do mapa do #9: o driver declara as 13 operações
# (o mapa mediu superfície real pra todas, como no
# archelon e no Mastodon), então a coreografia
# inteira é observável dos dois lados e as três
# combinações saem com o placar cheio — a prova
# contra o software de verdade é a rodada viva,
# pendência depois do filho B (#113).
#
# O mundo de cada combinação é fresco: a rede do
# stub (o formato da rede do driver falso) com os
# tokens dos dois lados e as contas da alice e da
# bia nascendo ABERTAS (locked=false — a conta do
# Misskey nasce sem aprovação manual, o anti-caso
# do GtS do ticket #59).
#
# Uso: tests/misskey.sh (exit 0 = tudo certo).
set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB=$RAIZ/tests/stubs/misskey-curl.sh
DRV_MIS=$RAIZ/drivers/misskey/driver.sh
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
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/e2e-misskey.XXXXXX")
  mkdir -p "$tmp/rede/tokens" "$tmp/rede/contas" \
    "$tmp/estado-a" "$tmp/estado-b" "$tmp/bin"
  printf 'alice@probe.local\n' >"$tmp/rede/tokens/token-alice"
  printf 'bia@tested.local\n' >"$tmp/rede/tokens/token-bia"
  printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
    >"$tmp/rede/contas/alice@probe.local"
  printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
    >"$tmp/rede/contas/bia@tested.local"
  # wrappers: a configuração própria de cada lado do
  # driver do Misskey (URL, token, estado, curl
  # stub), como executáveis que a suíte recebe como
  # driver — o molde das outras certificações
  cat >"$tmp/bin/mis-a" <<EOF
#!/usr/bin/env bash
export E2E_MISSKEY_URL=https://probe.local
export E2E_MISSKEY_TOKEN=token-alice
export E2E_MISSKEY_ESTADO=$tmp/estado-a
export E2E_MISSKEY_CURL=$STUB
export E2E_GTS_STUB_REDE=$tmp/rede
export E2E_TIMEOUT_PROPAGACAO=15
export E2E_INTERVALO_PROPAGACAO=0.2
exec $DRV_MIS "\$@"
EOF
  cat >"$tmp/bin/mis-b" <<EOF
#!/usr/bin/env bash
export E2E_MISSKEY_URL=https://tested.local
export E2E_MISSKEY_TOKEN=token-bia
export E2E_MISSKEY_ESTADO=$tmp/estado-b
export E2E_MISSKEY_CURL=$STUB
export E2E_GTS_STUB_REDE=$tmp/rede
export E2E_TIMEOUT_PROPAGACAO=15
export E2E_INTERVALO_PROPAGACAO=0.2
exec $DRV_MIS "\$@"
EOF
  chmod +x "$tmp/bin/mis-a" "$tmp/bin/mis-b"
  local a=$drv_a b=$drv_b
  [ "$a" = "MIS" ] && a=$tmp/bin/mis-a
  [ "$b" = "MIS" ] && b=$tmp/bin/mis-b
  printf '=== %s ===\n' "$rotulo"
  if E2E_FALSO_REDE=$tmp/rede E2E_RUN_ID="mis-$rotulo" \
    "$RAIZ/drivers/contrato/suite.sh" "$a" "$b"; then
    printf '=== %s: VERDE ===\n' "$rotulo"
  else
    printf '=== %s: VERMELHA ===\n' "$rotulo"
    FALHOU=1
  fi
  rm -rf "$tmp"
}

roda falso-x-misskey "$DRV_FALSO" MIS
roda misskey-x-falso MIS "$DRV_FALSO"
roda misskey-x-misskey MIS MIS

if [ "$FALHOU" -eq 0 ]; then
  printf 'TESTE MISSKEY: VERDE (3 rodadas da suíte)\n'
  exit 0
fi
printf 'TESTE MISSKEY: VERMELHO\n' >&2
exit 1
