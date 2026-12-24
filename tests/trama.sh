#!/usr/bin/env bash
# tests/trama.sh — certificação offline do driver do
# Trama (drivers/trama/driver.sh, ticket #6) pela suíte
# de contrato do #4, sem contêiner e sem rede: a camada
# HTTP do driver é apontada (E2E_TRAMA_CURL) pro stub
# das superfícies do Trama (tests/stubs/trama-curl.sh),
# que simula o Trama sobre a rede compartilhada do
# driver falso — os pares mistos enxergam o mesmo
# mundo, como na certificação do GoToSocial (ticket #5).
#
# A suíte roda duas vezes, cada uma num mundo novo:
#   falso × trama   (o driver novo como SUT)
#   trama × falso   (o driver novo como test server)
#
# Veredito esperado, e é o honesto (docs/trama.md): a
# FORMA é verde e a suíte sai 0 — os passos da
# coreografia que dependem das operações que o Trama
# não tem (seguir, bloquear, seguidoras, seguindo)
# saem "não suportado" nomeados, e "não suportado" não
# reprova a suíte (regra da SPEC-001): as lacunas são
# lumen/trama#101 e lumen/trama#104. Se um dia o Trama
# ganhar essas superfícies, este teste passa a
# exercê-las sem mudar uma linha — é a suíte que
# certifica, não este script.

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB=$RAIZ/tests/stubs/trama-curl.sh
DRV_TRAMA=$RAIZ/drivers/trama/driver.sh
DRV_FALSO=$RAIZ/drivers/falso/driver.sh

export E2E_SUITE_TIMEOUT_PROPAGACAO=${E2E_SUITE_TIMEOUT_PROPAGACAO:-15}
export E2E_SUITE_TIMEOUT_CONTAGEM=${E2E_SUITE_TIMEOUT_CONTAGEM:-10}
export E2E_SUITE_TIMEOUT_NEGATIVO=${E2E_SUITE_TIMEOUT_NEGATIVO:-3}
export E2E_ESPERA_INTERVALO=${E2E_ESPERA_INTERVALO:-0.2}

FALHOU=0

roda() {
  local rotulo=$1 drv_a=$2 drv_b=$3
  local tmp
  tmp=$(mktemp -d)
  mkdir -p "$tmp/rede/tokens" "$tmp/estado" "$tmp/bin"
  TOK_TRAMA_A=$(printf 'token-%s' alice)
  TOK_TRAMA_B=$(printf 'token-%s' bia)
  printf 'alice@probe.local\n' >"$tmp/rede/tokens/$TOK_TRAMA_A"
  printf 'bia@tested.local\n' >"$tmp/rede/tokens/$TOK_TRAMA_B"
  cat >"$tmp/bin/trama-a" <<EOF
#!/usr/bin/env bash
export E2E_TRAMA_URL=https://tested.local
export E2E_TRAMA_TOKEN=$TOK_TRAMA_A
export E2E_TRAMA_ESTADO=$tmp/estado
export E2E_TRAMA_CURL=$STUB
export E2E_TRAMA_STUB_REDE=$tmp/rede
exec $DRV_TRAMA "\$@"
EOF
  cat >"$tmp/bin/trama-b" <<EOF
#!/usr/bin/env bash
export E2E_TRAMA_URL=https://tested.local
export E2E_TRAMA_TOKEN=$TOK_TRAMA_B
export E2E_TRAMA_ESTADO=$tmp/estado
export E2E_TRAMA_CURL=$STUB
export E2E_TRAMA_STUB_REDE=$tmp/rede
exec $DRV_TRAMA "\$@"
EOF
  chmod +x "$tmp/bin/trama-a" "$tmp/bin/trama-b"
  local a=$drv_a b=$drv_b
  [ "$a" = "TRAMA" ] && a=$tmp/bin/trama-a
  [ "$b" = "TRAMA" ] && b=$tmp/bin/trama-b
  printf '=== %s ===\n' "$rotulo"
  if E2E_FALSO_REDE=$tmp/rede E2E_RUN_ID="trama-$rotulo" \
    E2E_TRAMA_STUB_REDE=$tmp/rede \
    "$RAIZ/drivers/contrato/suite.sh" "$a" "$b"; then
    printf '=== %s: VERDE ===\n' "$rotulo"
  else
    printf '=== %s: VERMELHA ===\n' "$rotulo"
    FALHOU=1
  fi
  rm -rf "$tmp"
}

roda falso-x-trama "$DRV_FALSO" TRAMA
roda trama-x-falso TRAMA "$DRV_FALSO"

if [ "$FALHOU" -eq 0 ]; then
  printf 'TESTE TRAMA: VERDE (2 rodadas da suíte)\n'
  exit 0
fi
printf 'TESTE TRAMA: VERMELHO\n'
exit 1
