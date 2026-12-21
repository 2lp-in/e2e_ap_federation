#!/usr/bin/env bash
# tests/contrato.sh — teste automatizado do instrumento:
# roda a suíte de contrato (drivers/contrato/suite.sh,
# ticket #4) com o driver falso nos dois lados — o
# auto-teste falso × falso da SPEC-001. Sai com o código da
# suíte: 0 só com ela verde.
#
# A "rede" do driver falso é um diretório temporário por
# execução: estado de teste não vaza entre execuções nem
# pro repo.

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
REDE=$(mktemp -d)
trap 'rm -rf "$REDE"' EXIT

E2E_FALSO_REDE=$REDE "$RAIZ/drivers/contrato/suite.sh" \
  "$RAIZ/drivers/falso/driver.sh" "$RAIZ/drivers/falso/driver.sh"
