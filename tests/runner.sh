#!/usr/bin/env bash
# tests/runner.sh — testes do executor da coreografia
# (runner/rodada.sh, ticket #6) SEM contêiner e sem
# rede: a coreografia INTEIRA roda contra os stubs dos
# dois lados, nas duas configurações que importam:
#
#   1. falso × falso — o mundo onde tudo é suportado:
#      os 11 passos passam, incluindo a confirmação
#      negativa do passo 9 e a derrubada do passo 10.
#      É a prova de que a máquina do runner está certa.
#   2. gotosocial × trama — o pareamento real da rodada
#      inaugural: passo 0 e 1 passam, o passo 2 é
#      "não suportado" (o Trama não segue, lumen/trama#101)
#      e a cascata de dependências é nomeada passo a
#      passo; o passo 10 derruba. É o veredito honesto
#      que a rodada viva vai confirmar ou refutar.
#
# Nas duas: o pacote de auditoria é conferido peça por
# peça (rodada.json, passos.jsonl com 11 linhas e os
# vereditos esperados, transcrição, logs, corpus
# renderizado) e a tabela de interoperabilidade ganha
# exatamente uma linha — numa cópia temporária, nunca
# na tabela de verdade.

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB_DOCKER=$RAIZ/tests/stubs/docker.sh
STUB_GTS=$RAIZ/tests/stubs/gotosocial-curl.sh
STUB_TRAMA=$RAIZ/tests/stubs/trama-curl.sh
DRV_FALSO=$RAIZ/drivers/falso/driver.sh
DRV_GTS=$RAIZ/drivers/gotosocial/driver.sh
DRV_TRAMA=$RAIZ/drivers/trama/driver.sh
RODADA=$RAIZ/runner/rodada.sh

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
confere() {
  if [ "$2" = "$3" ]; then ok "$1"; else falha "$1 (esperado: $3; veio: $2)"; fi
}

# veredito <pacote> <passo>: o veredito do passo no
# passos.jsonl do pacote.
veredito() {
  jq -r --argjson p "$2" \
    'select(.passo == $p) | .veredito' "$1/passos.jsonl"
}

# mundo <dir>: a base comum (stub do docker no PATH,
# harness copiados, tabela temporária, egress negado).
mundo() {
  local tmp=$1
  mkdir -p "$tmp/bin" "$tmp/rede" "$tmp/saida" \
    "$tmp/h-gts" "$tmp/h-trama"
  cp "$STUB_DOCKER" "$tmp/bin/docker"
  chmod +x "$tmp/bin/docker"
  cp "$RAIZ/servidores/gotosocial/"* "$tmp/h-gts/" 2>/dev/null || true
  cp "$RAIZ/servidores/trama/"* "$tmp/h-trama/" 2>/dev/null || true
  rm -f "$tmp/h-gts/.env" "$tmp/h-trama/.env"
  cp "$RAIZ/docs/INTEROPERABILIDADE.md" "$tmp/tabela.md"
  # a sonda de egress: alcançar fora da rede FALHA
  cat >"$tmp/bin/egress" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
  chmod +x "$tmp/bin/egress"
}

roda_runner() {
  # roda_runner <tmp> <run_id>: roda o executor com o
  # ambiente que o chamador preparou (DRV_A/DRV_B...).
  local tmp=$1 run=$2
  PATH="$tmp/bin:$PATH" \
    E2E_RUN_ID="$run" \
    E2E_PULAR_PROVISIONAMENTO=1 \
    E2E_SAIDA_DIR="$tmp/saida" \
    E2E_TABELA="$tmp/tabela.md" \
    E2E_SONDA_EGRESS="$tmp/bin/egress" \
    E2E_GTS_DIRETORIO="$tmp/h-gts" \
    E2E_TRAMA_DIRETORIO="$tmp/h-trama" \
    E2E_MEM_LIVRE_MB=999999 \
    E2E_ESPERA_INTERVALO=0.2 \
    E2E_TIMEOUT_PROPAGACAO=15 E2E_TIMEOUT_CONTAGEM=10 \
    E2E_TIMEOUT_NEGATIVO=3 E2E_TIMEOUT_BOOT=10 \
    bash "$RODADA" 2>"$tmp/runner.err"
}

# ================================================================
# Configuração 1: falso × falso — tudo passa
# ================================================================

T1=$(mktemp -d)
mundo "$T1"
mkdir -p "$T1/rede"
cat >"$T1/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T1/rede
exec $DRV_FALSO "\$@"
EOF
cat >"$T1/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T1/rede
exec $DRV_FALSO "\$@"
EOF
chmod +x "$T1/bin/drv-a" "$T1/bin/drv-b"

OUT=$(E2E_DRV_A="$T1/bin/drv-a" E2E_DRV_B="$T1/bin/drv-b" \
  E2E_TEST_SERVER_NOME="Falso" E2E_SUT_NOME="Falso" \
  roda_runner "$T1" rodada-falso-1) && RC=0 || RC=$?
PACOTE=$T1/saida/rodada-rodada-falso-1

confere "falso×falso: o runner sai 0" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "falso×falso: o pacote existe com passos.jsonl"
  confere "falso×falso: 11 passos registrados" \
    "$(wc -l <"$PACOTE/passos.jsonl" | tr -d ' ')" "11"
  for p in 0 1 2 3 4 5 6 7 8 9 10; do
    confere "falso×falso: passo $p passa" \
      "$(veredito "$PACOTE" "$p")" "passa"
  done
else
  falha "falso×falso: pacote não foi gerado: $OUT / $(cat "$T1/runner.err")"
fi
if [ -f "$PACOTE/rodada.json" ] \
  && [ "$(jq -r .run_id "$PACOTE/rodada.json")" = "rodada-falso-1" ] \
  && [ "$(jq -r .estagio "$PACOTE/rodada.json")" = "R" ]; then
  ok "falso×falso: rodada.json com run_id e estágio R"
else
  falha "falso×falso: rodada.json"
fi
if [ -f "$PACOTE/corpus/P1.txt" ] \
  && grep -q "rodada-falso-1" "$PACOTE/corpus/P1.txt"; then
  ok "falso×falso: o corpus do pacote vem renderizado com o run_id"
else
  falha "falso×falso: corpus renderizado"
fi
if [ -s "$PACOTE/transcricao/a.log" ] \
  && [ -d "$PACOTE/logs" ]; then
  ok "falso×falso: transcrição e logs no pacote"
else
  falha "falso×falso: transcrição/logs"
fi
confere "falso×falso: a tabela ganhou exatamente uma linha" \
  "$(grep -c '^| 20' "$T1/tabela.md")" "1"
rm -rf "$T1"

# ================================================================
# Configuração 2: gotosocial × trama — a rodada real
# ================================================================

T2=$(mktemp -d)
mundo "$T2"
mkdir -p "$T2/rede/contas" "$T2/rede/tokens" "$T2/estado-a" "$T2/estado-b"
# o mundo do stub do GoToSocial: a alice existe e tem token
printf 'alice\n' >"$T2/rede/contas/alice"
TOK_A=$(printf 'token-%s' alice)
TOK_B=$(printf 'token-%s' bia)
printf 'alice@probe.local\n' >"$T2/rede/tokens/$TOK_A"
printf 'bia@tested.local\n' >"$T2/rede/tokens/$TOK_B"
printf '1\n' >"$T2/rede/contador"
cat >"$T2/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_GTS_URL=https://probe.local
export E2E_GTS_TOKEN=$TOK_A
export E2E_GTS_ESTADO=$T2/estado-a
export E2E_GTS_CURL=$STUB_GTS
export E2E_GTS_STUB_REDE=$T2/rede
exec $DRV_GTS "\$@"
EOF
cat >"$T2/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_TRAMA_URL=https://tested.local
export E2E_TRAMA_TOKEN=$TOK_B
export E2E_TRAMA_ESTADO=$T2/estado-b
export E2E_TRAMA_CURL=$STUB_TRAMA
export E2E_TRAMA_STUB_REDE=$T2/rede
export E2E_GTS_STUB_REDE=$T2/rede
exec $DRV_TRAMA "\$@"
EOF
chmod +x "$T2/bin/drv-a" "$T2/bin/drv-b"

OUT=$(E2E_DRV_A="$T2/bin/drv-a" E2E_DRV_B="$T2/bin/drv-b" \
  E2E_TEST_SERVER_NOME="GoToSocial" E2E_SUT_NOME="Trama" \
  roda_runner "$T2" rodada-real-1) && RC=0 || RC=$?
PACOTE=$T2/saida/rodada-rodada-real-1

confere "gts×trama: o runner sai 0 (não suportado não é falha)" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "gts×trama: o pacote existe com passos.jsonl"
  confere "gts×trama: passo 0 passa (rede selada)" \
    "$(veredito "$PACOTE" 0)" "passa"
  confere "gts×trama: passo 1 passa (alice posta P1)" \
    "$(veredito "$PACOTE" 1)" "passa"
  confere "gts×trama: passo 2 é não suportado (seguir, trama#101)" \
    "$(veredito "$PACOTE" 2)" "não suportado"
  confere "gts×trama: passo 5 é não suportado por dependência" \
    "$(veredito "$PACOTE" 5)" "não suportado"
  confere "gts×trama: passo 9 é não suportado por dependência" \
    "$(veredito "$PACOTE" 9)" "não suportado"
  confere "gts×trama: passo 10 passa (derrubada)" \
    "$(veredito "$PACOTE" 10)" "passa"
  NOTA2=$(jq -r 'select(.passo == 2) | .evidencia' "$PACOTE/passos.jsonl")
  case $NOTA2 in
    *seguir*) ok "gts×trama: a nota do passo 2 nomeia a operação" ;;
    *) falha "gts×trama: nota do passo 2: $NOTA2" ;;
  esac
else
  falha "gts×trama: pacote não foi gerado: $OUT / $(cat "$T2/runner.err")"
fi
confere "gts×trama: a tabela ganhou exatamente uma linha" \
  "$(grep -c '^| 20' "$T2/tabela.md")" "1"
if grep '^| 20' "$T2/tabela.md" | grep -q 'não suportado'; then
  ok "gts×trama: a linha da tabela registra os não suportados"
else
  falha "gts×trama: linha da tabela: $(grep '^| 20' "$T2/tabela.md")"
fi
rm -rf "$T2"

printf '%s\n' '---'
printf 'verificações: %d, falhas: %d\n' "$TOTAL" "$FALHAS"
if [ "$FALHAS" -eq 0 ]; then
  printf 'TESTE RUNNER: VERDE\n'
  exit 0
fi
printf 'TESTE RUNNER: VERMELHO\n'
exit 1
