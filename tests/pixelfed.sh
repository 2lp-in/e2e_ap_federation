#!/usr/bin/env bash
# Certificação de contrato do driver do Pixelfed
# (ticket #82): roda a suíte ÚNICA de contrato
# (drivers/contrato/suite.sh, a do ticket #4) nas
# três combinações — servidor falso × pixelfed,
# pixelfed × falso, pixelfed × pixelfed — contra o
# stub da API do Pixelfed (tests/stubs/
# pixelfed-curl.sh), sem docker nenhum. É a mesma
# régua dos outros drivers, com a declaração que a
# divergência nº 1 do mapa do #8 impõe: o driver
# declara 12 das 13 operações — `postar` fica FORA
# (o produto recusa post de topo sem mídia com
# 403), e a suíte sai verde com o padrão nomeado de
# não-suportados a partir do postar de cada lado
# pixelfed, no molde do Trama (9 de 13). A prova
# contra o software de verdade é a rodada viva,
# que espera a decisão do #84 (docs/pixelfed.md).
#
# O mundo de cada combinação é fresco: a rede do
# stub (o formato da rede do driver falso) com os
# tokens dos dois lados e as contas da alice e da
# bia nascendo ABERTAS (locked=false — a conta do
# Pixelfed nasce confirmada e sem aprovação manual
# por padrão, o anti-caso do GtS do ticket #59).
#
# Uso: tests/pixelfed.sh (exit 0 = tudo certo).
set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB=$RAIZ/tests/stubs/pixelfed-curl.sh
DRV_PIX=$RAIZ/drivers/pixelfed/driver.sh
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
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/e2e-pixelfed.XXXXXX")
  mkdir -p "$tmp/rede/tokens" "$tmp/rede/contas" \
    "$tmp/estado-a" "$tmp/estado-b" "$tmp/bin"
  printf 'alice@probe.local\n' >"$tmp/rede/tokens/token-alice"
  printf 'bia@tested.local\n' >"$tmp/rede/tokens/token-bia"
  printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
    >"$tmp/rede/contas/alice@probe.local"
  printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
    >"$tmp/rede/contas/bia@tested.local"
  # wrappers: a configuração própria de cada lado do
  # driver do Pixelfed (URL, token, estado, curl
  # stub), como executáveis que a suíte recebe como
  # driver — o molde das outras certificações
  cat >"$tmp/bin/pix-a" <<EOF
#!/usr/bin/env bash
export E2E_PIXELFED_URL=https://probe.local
export E2E_PIXELFED_TOKEN=token-alice
export E2E_PIXELFED_ESTADO=$tmp/estado-a
export E2E_PIXELFED_CURL=$STUB
export E2E_PIXELFED_STUB_REDE=$tmp/rede
export E2E_TIMEOUT_PROPAGACAO=15
export E2E_INTERVALO_PROPAGACAO=0.2
exec $DRV_PIX "\$@"
EOF
  cat >"$tmp/bin/pix-b" <<EOF
#!/usr/bin/env bash
export E2E_PIXELFED_URL=https://tested.local
export E2E_PIXELFED_TOKEN=token-bia
export E2E_PIXELFED_ESTADO=$tmp/estado-b
export E2E_PIXELFED_CURL=$STUB
export E2E_PIXELFED_STUB_REDE=$tmp/rede
export E2E_TIMEOUT_PROPAGACAO=15
export E2E_INTERVALO_PROPAGACAO=0.2
exec $DRV_PIX "\$@"
EOF
  chmod +x "$tmp/bin/pix-a" "$tmp/bin/pix-b"
  local a=$drv_a b=$drv_b
  [ "$a" = "PIX" ] && a=$tmp/bin/pix-a
  [ "$b" = "PIX" ] && b=$tmp/bin/pix-b
  printf '=== %s ===\n' "$rotulo"
  if E2E_FALSO_REDE=$tmp/rede E2E_RUN_ID="pix-$rotulo" \
    "$RAIZ/drivers/contrato/suite.sh" "$a" "$b"; then
    printf '=== %s: VERDE ===\n' "$rotulo"
  else
    printf '=== %s: VERMELHA ===\n' "$rotulo"
    FALHOU=1
  fi
  rm -rf "$tmp"
}

roda falso-x-pixelfed "$DRV_FALSO" PIX
roda pixelfed-x-falso PIX "$DRV_FALSO"
roda pixelfed-x-pixelfed PIX PIX

if [ "$FALHOU" -eq 0 ]; then
  printf 'TESTE PIXELFED: VERDE (3 rodadas da suíte)\n'
  exit 0
fi
printf 'TESTE PIXELFED: VERMELHO\n' >&2
exit 1
