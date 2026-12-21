#!/usr/bin/env bash
# tests/gotosocial.sh — certificação offline do driver do
# GoToSocial (drivers/gotosocial/driver.sh, ticket #5) pela
# suíte de contrato do #4, sem contêiner e sem rede: a
# camada HTTP do driver é apontada (E2E_GTS_CURL) pro stub
# da API (tests/stubs/gotosocial-curl.sh), que simula duas
# instâncias do GtS sobre a rede compartilhada do driver
# falso — por isso os pares mistos funcionam: os dois lados
# enxergam o mesmo mundo.
#
# A suíte roda três vezes, cada uma num mundo novo:
#   falso × gotosocial   (o driver novo como SUT)
#   gotosocial × falso   (o driver novo como test server)
#   gotosocial × gotosocial
# Sai 0 só com as três verdes.

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB=$RAIZ/tests/stubs/gotosocial-curl.sh
DRV_GTS=$RAIZ/drivers/gotosocial/driver.sh
DRV_FALSO=$RAIZ/drivers/falso/driver.sh

export E2E_SUITE_TIMEOUT_PROPAGACAO=${E2E_SUITE_TIMEOUT_PROPAGACAO:-15}
export E2E_SUITE_TIMEOUT_CONTAGEM=${E2E_SUITE_TIMEOUT_CONTAGEM:-10}
export E2E_SUITE_TIMEOUT_NEGATIVO=${E2E_SUITE_TIMEOUT_NEGATIVO:-3}
export E2E_ESPERA_INTERVALO=${E2E_ESPERA_INTERVALO:-0.2}

FALHOU=0

# roda <rotulo> <driver-A> <driver-B>: monta um mundo novo
# (rede do stub + rede do falso apontando pro MESMO
# diretório, estados de driver separados) e roda a suíte.
roda() {
  local rotulo=$1 drv_a=$2 drv_b=$3
  local tmp
  tmp=$(mktemp -d)
  mkdir -p "$tmp/rede" "$tmp/estado-a" "$tmp/estado-b" "$tmp/bin"
  # tokens do mundo: o stub resolve token → handle pelo
  # arquivo tokens/<token> da rede
  mkdir -p "$tmp/rede/tokens"
  printf 'alice@probe.local\n' >"$tmp/rede/tokens/token-alice"
  printf 'bia@tested.local\n' >"$tmp/rede/tokens/token-bia"
  # as usuárias padrão já existem nas duas instâncias —
  # é a premissa da bancada (o provisionamento as cria);
  # sem o registro, o lado que não fala com o stub (o
  # driver falso) seria uma conta inexistente pro outro
  mkdir -p "$tmp/rede/contas"
  printf 'username=alice\ndomain=probe.local\n' \
    >"$tmp/rede/contas/alice@probe.local"
  printf 'username=bia\ndomain=tested.local\n' \
    >"$tmp/rede/contas/bia@tested.local"
  # wrappers: a configuração própria de cada lado do driver
  # gotosocial (URL, token, estado, curl stub), como a suíte
  # pede — via executável que ela recebe como driver
  cat >"$tmp/bin/gts-a" <<EOF
#!/usr/bin/env bash
export E2E_GTS_URL=https://probe.local
export E2E_GTS_TOKEN=token-alice
export E2E_GTS_ESTADO=$tmp/estado-a
export E2E_GTS_CURL=$STUB
export E2E_GTS_STUB_REDE=$tmp/rede
exec $DRV_GTS "\$@"
EOF
  cat >"$tmp/bin/gts-b" <<EOF
#!/usr/bin/env bash
export E2E_GTS_URL=https://tested.local
export E2E_GTS_TOKEN=token-bia
export E2E_GTS_ESTADO=$tmp/estado-b
export E2E_GTS_CURL=$STUB
export E2E_GTS_STUB_REDE=$tmp/rede
exec $DRV_GTS "\$@"
EOF
  chmod +x "$tmp/bin/gts-a" "$tmp/bin/gts-b"
  local a=$drv_a b=$drv_b
  [ "$a" = "GTS" ] && a=$tmp/bin/gts-a
  [ "$b" = "GTS" ] && b=$tmp/bin/gts-b
  printf '=== %s ===\n' "$rotulo"
  if E2E_FALSO_REDE=$tmp/rede E2E_RUN_ID="gts-$rotulo" \
    "$RAIZ/drivers/contrato/suite.sh" "$a" "$b"; then
    printf '=== %s: VERDE ===\n' "$rotulo"
  else
    printf '=== %s: VERMELHA ===\n' "$rotulo"
    FALHOU=1
  fi
  rm -rf "$tmp"
}

roda falso-x-gotosocial "$DRV_FALSO" GTS
roda gotosocial-x-falso GTS "$DRV_FALSO"
roda gotosocial-x-gotosocial GTS GTS

if [ "$FALHOU" -eq 0 ]; then
  printf 'TESTE GOTOSOCIAL: VERDE (3 rodadas da suíte)\n'
  exit 0
fi
printf 'TESTE GOTOSOCIAL: VERMELHO\n'
exit 1
