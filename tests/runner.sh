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
#
# E duas configurações do pacote sem segredo (ticket
# #37), a correção pós-preparação da rodada inaugural:
#   3. provisionamento real sobre os stubs, com senhas
#      canário — a rodada fecha verde e nenhum arquivo
#      do pacote contém canário nem token gerado (os
#      wrappers resolvem o token na invocação, do .env
#      do harness, fora do pacote);
#   4. o vazamento plantado — um driver que ecoa o
#      token na transcrição: a varredura do fechamento
#      morre ERR_PACOTE_SEGREDO antes da linha da
#      tabela, sem escrever o valor no erro.
#   5. a falha plantada no provisionamento do segundo
#      lado (ticket #39) — a rodada morre nomeada com a
#      saída original, e a derrubada dos dois projetos
#      acontece pelo trap de saída, sem passo 10: a
#      limpeza é estrutural, não um passo da
#      coreografia. E a ordem da derrubada (ticket
#      #41): o down do Trama antes do do GoToSocial,
#      afirmada aqui e na configuração 3 — quem usa a
#      rede externa sai antes de quem a possui.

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

# ordem_down <docker.log>: a sequência de projetos
# dos downs que o stub registrou (`seq down
# projeto=`), na ordem em que aconteceram — é ela
# que a guarda do ticket #41 confere (Trama antes
# de GtS, não só a contagem).
ordem_down() {
  grep 'seq down projeto=' "$1" 2>/dev/null \
    | sed 's/.*projeto=//' | tr '\n' ' '
}

# mundo <dir>: a base comum (stub do docker no PATH,
# harness copiados, tabela temporária, egress negado).
mundo() {
  local tmp=$1
  mkdir -p "$tmp/bin" "$tmp/rede" "$tmp/saida" \
    "$tmp/h-gts" "$tmp/h-trama"
  cp "$STUB_DOCKER" "$tmp/bin/docker"
  chmod +x "$tmp/bin/docker"
  cp -r "$RAIZ/servidores/gotosocial/." "$tmp/h-gts/"
  cp -r "$RAIZ/servidores/trama/." "$tmp/h-trama/"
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

roda_runner_real() {
  # roda_runner_real <tmp> <run_id>: o executor SEM
  # pular o provisionamento (ticket #37) — os dois
  # provisionamentos rodam sobre o stub do docker, os
  # wrappers gerados falam com os stubs de API de cada
  # lado (o despacho é pelo compose, no stub do docker)
  # e os drivers reais executam a coreografia.
  local tmp=$1 run=$2
  PATH="$tmp/bin:$PATH" \
    TMPDIR="$tmp/host-tmp" \
    E2E_RUN_ID="$run" \
    E2E_SAIDA_DIR="$tmp/saida" \
    E2E_TABELA="$tmp/tabela.md" \
    E2E_SONDA_EGRESS="$tmp/bin/egress" \
    E2E_GTS_DIRETORIO="$tmp/h-gts" \
    E2E_TRAMA_DIRETORIO="$tmp/h-trama" \
    E2E_GTS_DRIVER="$DRV_GTS" \
    E2E_TRAMA_DRIVER="$DRV_TRAMA" \
    E2E_GTS_STUB_REDE="$tmp/rede" \
    E2E_TRAMA_STUB_REDE="$tmp/rede" \
    E2E_GTS_STUB_CURL="$STUB_GTS" \
    E2E_TRAMA_STUB_CURL="$STUB_TRAMA" \
    E2E_TRAMA_STUB_DIR="$tmp/h-trama" \
    E2E_MEM_LIVRE_MB=999999 \
    E2E_ESPERA_INTERVALO=0.2 \
    E2E_TIMEOUT_PROPAGACAO=15 E2E_TIMEOUT_CONTAGEM=10 \
    E2E_TIMEOUT_NEGATIVO=3 E2E_TIMEOUT_BOOT=15 \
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
  # no modo sem provisionamento o runner não subiu
  # nada: a derrubada estrutural é no-op (a marca
  # SUBIU guarda a função derruba) e nenhum down é
  # invocado — quem não subiu não derruba
  confere "falso×falso: sem subida, nenhum down é invocado" \
    "$(ordem_down "$T1/rede/docker.log")" ""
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
  confere "gts×trama: sem subida, nenhum down é invocado" \
    "$(ordem_down "$T2/rede/docker.log")" ""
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

# ================================================================
# Configuração 3: provisionamento REAL sobre os stubs —
# o pacote sem segredo do ticket #37 (por construção)
# ================================================================
# A rodada inaugural de verdade provisiona os dois
# lados antes de rodar — e a primeira versão do
# monta_drivers gravava os tokens dos dois drivers EM
# TEXTO PLANO nos wrappers do pacote, que é o artefato
# que se anexa a ticket. Aqui os dois provisionamentos
# rodam sobre os stubs (docker + APIs), com senhas
# CANÁRIO nos .env: a rodada tem que fechar verde e
# NENHUM arquivo do pacote pode conter canário nem os
# tokens que os provisionamentos gerarem — os wrappers
# do pacote resolvem o token na invocação, lendo o .env
# do harness, que mora fora do pacote.

T3=$(mktemp -d)
mundo "$T3"
mkdir -p "$T3/host-tmp" "$T3/trama-fake"
# a rede da bancada existe quando o harness do
# GoToSocial sobe (o compose a cria no up real; o stub
# do docker não cria redes — a marca é a simulação)
touch "$T3/rede/rede-bancada"
git -C "$T3/trama-fake" init -q
printf 'trama de mentira\n' >"$T3/trama-fake/README.md"
git -C "$T3/trama-fake" add README.md
git -C "$T3/trama-fake" -c user.email=t@t -c user.name=t \
  commit -qm 'commit pinado'
PINO3=$(git -C "$T3/trama-fake" rev-parse HEAD)
CAN_A='canario-37-senha-alice'
CAN_B='canario-37-senha-bia'
printf 'E2E_GTS_SENHA_ALICE=%s\nE2E_GTS_TOKEN=\n' "$CAN_A" \
  >"$T3/h-gts/.env"
{
  printf 'E2E_TRAMA_REPO=%s\n' "$T3/trama-fake"
  printf 'E2E_TRAMA_COMMIT=%s\n' "$PINO3"
  printf 'E2E_TRAMA_SENHA_BIA=%s\n' "$CAN_B"
  printf 'E2E_TRAMA_TOKEN=\n'
} >"$T3/h-trama/.env"

OUT=$(roda_runner_real "$T3" rodada-canario-1) && RC=0 || RC=$?
PACOTE=$T3/saida/rodada-rodada-canario-1

confere "canário: a rodada com provisionamento real sai 0" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "canário: o pacote existe com passos.jsonl"
  confere "canário: passo 1 passa (provisionamento + P1)" \
    "$(veredito "$PACOTE" 1)" "passa"
  confere "canário: passo 10 passa (derrubada)" \
    "$(veredito "$PACOTE" 10)" "passa"
  # e a derrubada rodou UMA vez só (reforço da ph7 do
  # ticket #39): o passo 10 derruba pela função
  # estrutural e o trap de saída, armado desde a
  # subida, é no-op depois dela — sem a marca, a
  # rodada feliz registraria down -v em dobro
  NDOWNS3=$(grep -c 'seq down$' "$T3/rede/docker.log" || true)
  confere "canário: a derrubada rodou uma vez só (down -v ×2)" \
    "$NDOWNS3" "2"
  # e na ordem do ticket #41: o Trama desce antes do
  # GoToSocial — quem usa a rede externa sai antes
  # de quem a possui, senão a rede fica órfã (a
  # rodada inaugural na main 909c472 deixou uma)
  confere "canário: a ordem da derrubada é Trama antes de GtS" \
    "$(ordem_down "$T3/rede/docker.log")" "h-trama h-gts "
else
  falha "canário: pacote não foi gerado: $OUT / $(cat "$T3/runner.err")"
fi
TOK_A3=$(sed -n 's/^E2E_GTS_TOKEN=//p' "$T3/h-gts/.env" | tail -n 1)
TOK_B3=$(sed -n 's/^E2E_TRAMA_TOKEN=//p' "$T3/h-trama/.env" | tail -n 1)
if [ -n "$TOK_A3" ] && [ -n "$TOK_B3" ]; then
  ok "canário: os provisionamentos geraram os dois tokens"
else
  falha "canário: tokens nos .env (gts='$TOK_A3', trama='$TOK_B3')"
fi
for SEGREDO in "$CAN_A" "$CAN_B" "$TOK_A3" "$TOK_B3"; do
  [ -n "$SEGREDO" ] || continue
  if grep -rqF "$SEGREDO" "$PACOTE" 2>/dev/null; then
    falha "canário: o pacote contém um segredo da rodada ($SEGREDO)"
  else
    ok "canário: o pacote não contém um dos segredos da rodada"
  fi
done
if [ -x "$PACOTE/bin/drv-a" ] && [ -x "$PACOTE/bin/drv-b" ]; then
  ok "canário: os wrappers do pacote existem e são executáveis"
else
  falha "canário: wrappers do pacote"
fi
# e a forma da construção fica fixada (reforço da ph7):
# o wrapper do pacote RESOLVE o token do .env do harness
# na invocação — se um refactor voltar a embutir valor,
# esta asserção cai antes mesmo da varredura
if grep -q "sed -n 's/^E2E_GTS_TOKEN=" "$PACOTE/bin/drv-a" \
  && grep -q "sed -n 's/^E2E_TRAMA_TOKEN=" "$PACOTE/bin/drv-b"; then
  ok "canário: os wrappers resolvem o token do .env na invocação"
else
  falha "canário: os wrappers não resolvem o token na invocação"
fi
confere "canário: a tabela ganhou exatamente uma linha" \
  "$(grep -c '^| 20' "$T3/tabela.md")" "1"
rm -rf "$T3"

# ================================================================
# Configuração 4: o vazamento plantado — ERR_PACOTE_SEGREDO
# (a varredura do ticket #37, nos dois modos do runner)
# ================================================================
# Mesmo com wrappers limpos por construção, um driver
# pode VAZAR um segredo na transcrição (um eco, um log
# verboso). A varredura do fechamento é a segunda
# tranca: ela lê os .env dos dois harnesses — inclusive
# no modo E2E_PULAR_PROVISIONAMENTO, em que o runner
# não monta wrapper nenhum — e morre nomeada ANTES da
# linha da tabela, sem escrever o valor no erro.

T4=$(mktemp -d)
mundo "$T4"
mkdir -p "$T4/rede"
CAN_TOK='canario-37-token-gts'
printf 'E2E_GTS_SENHA_ALICE=canario-37-senha-alice\nE2E_GTS_TOKEN=%s\n' \
  "$CAN_TOK" >"$T4/h-gts/.env"
printf 'E2E_TRAMA_SENHA_BIA=canario-37-senha-bia\nE2E_TRAMA_TOKEN=canario-37-token-trama\n' \
  >"$T4/h-trama/.env"
# o driver A vaza: despeja o token do .env no stderr, e
# o stderr de driver é evidência — vai pra transcrição
# do pacote, como iria um vazamento de verdade
cat >"$T4/bin/drv-a" <<EOF
#!/usr/bin/env bash
sed -n 's/^E2E_GTS_TOKEN=/eco do vazamento: /p' "$T4/h-gts/.env" >&2
export E2E_FALSO_REDE=$T4/rede
exec $DRV_FALSO "\$@"
EOF
cat >"$T4/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T4/rede
exec $DRV_FALSO "\$@"
EOF
chmod +x "$T4/bin/drv-a" "$T4/bin/drv-b"

OUT=$(E2E_DRV_A="$T4/bin/drv-a" E2E_DRV_B="$T4/bin/drv-b" \
  E2E_TEST_SERVER_NOME="Falso" E2E_SUT_NOME="Falso" \
  roda_runner "$T4" rodada-vazamento-1) && RC=0 || RC=$?

confere "vazamento: a rodada morre com saída 2" "$RC" "2"
if grep -q 'ERR_PACOTE_SEGREDO' "$T4/runner.err"; then
  ok "vazamento: a morte é nomeada ERR_PACOTE_SEGREDO"
else
  falha "vazamento: stderr sem o erro nomeado: $(cat "$T4/runner.err")"
fi
if grep -qF "$CAN_TOK" "$T4/runner.err"; then
  falha "vazamento: o erro nomeado escreveu o valor do segredo"
else
  ok "vazamento: o erro nomeado não carrega o valor do segredo"
fi
confere "vazamento: a tabela NÃO ganhou linha de pacote sujo" \
  "$(grep -c '^| 20' "$T4/tabela.md")" "0"
rm -rf "$T4"

# ================================================================
# Configuração 5: a falha plantada no provisionamento
# do segundo lado — a derrubada estrutural do ticket
# #39 (o trap, não o passo 10)
# ================================================================
# No desenho original, quem derrubava era o passo 10 —
# que só executa se a rodada CHEGAR a ele. Com o
# provisionamento do Trama falhando, o runner saía
# ERR_BANCADA_PROVISIONAMENTO antes do passo 10 e o
# GoToSocial, já de pé, ficava na área: foi o resíduo
# da rodada inaugural redespachada (tulipa-infra#378).
# Aqui a falha é plantada (o pino do Trama divergente,
# com o outro lado provisionando verde sobre os
# stubs): a rodada tem que morrer nomeada, com a saída
# 2 da falha original — e o registro do stub tem que
# mostrar o down -v dos DOIS projetos, executado pelo
# trap, sem veredito de passo 10 no passos.jsonl.

T5=$(mktemp -d)
mundo "$T5"
mkdir -p "$T5/host-tmp" "$T5/trama-fake"
touch "$T5/rede/rede-bancada"
git -C "$T5/trama-fake" init -q
printf 'trama de mentira\n' >"$T5/trama-fake/README.md"
git -C "$T5/trama-fake" add README.md
git -C "$T5/trama-fake" -c user.email=t@t -c user.name=t \
  commit -qm 'commit pinado'
printf 'E2E_GTS_SENHA_ALICE=canario-39-senha-alice\nE2E_GTS_TOKEN=\n' \
  >"$T5/h-gts/.env"
{
  printf 'E2E_TRAMA_REPO=%s\n' "$T5/trama-fake"
  # a falha plantada: o pino não é o HEAD do checkout
  printf 'E2E_TRAMA_COMMIT=0000000000000000000000000000000000000000\n'
  printf 'E2E_TRAMA_SENHA_BIA=canario-39-senha-bia\n'
  printf 'E2E_TRAMA_TOKEN=\n'
} >"$T5/h-trama/.env"

OUT=$(roda_runner_real "$T5" rodada-falha-prov-1) && RC=0 || RC=$?
PACOTE=$T5/saida/rodada-rodada-falha-prov-1

confere "falha de provisionamento: a rodada morre com a saída 2 original" \
  "$RC" "2"
if grep -q 'ERR_BANCADA_PROVISIONAMENTO' "$T5/runner.err"; then
  ok "falha de provisionamento: a morte é nomeada ERR_BANCADA_PROVISIONAMENTO"
else
  falha "falha de provisionamento: stderr sem o erro nomeado: $(cat "$T5/runner.err")"
fi
NUPS5=$(grep -c 'seq up$' "$T5/rede/docker.log" || true)
if [ "$NUPS5" -ge 1 ]; then
  ok "falha de provisionamento: o primeiro lado chegou a subir ($NUPS5 ups no stub)"
else
  falha "falha de provisionamento: nada subiu — o cenário não exercita o resíduo"
fi
NDOWNS5=$(grep -c 'seq down$' "$T5/rede/docker.log" || true)
confere "falha de provisionamento: o trap derrubou os dois projetos (down -v ×2)" \
  "$NDOWNS5" "2"
# e na ordem do ticket #41: mesmo pelo trap, o Trama
# desce antes do GoToSocial — a rede externa é do
# GtS, e quem a usa sai antes de quem a possui
confere "falha de provisionamento: a ordem da derrubada é Trama antes de GtS" \
  "$(ordem_down "$T5/rede/docker.log")" "h-trama h-gts "
if [ -f "$PACOTE/passos.jsonl" ] \
  && [ -z "$(veredito "$PACOTE" 10)" ]; then
  ok "falha de provisionamento: não há veredito de passo 10 (a derrubada foi do trap)"
else
  falha "falha de provisionamento: passos.jsonl inesperado: $(cat "$PACOTE/passos.jsonl" 2>/dev/null)"
fi
confere "falha de provisionamento: a tabela NÃO ganhou linha de rodada morta" \
  "$(grep -c '^| 20' "$T5/tabela.md")" "0"
rm -rf "$T5"

printf '%s\n' '---'
printf 'verificações: %d, falhas: %d\n' "$TOTAL" "$FALHAS"
if [ "$FALHAS" -eq 0 ]; then
  printf 'TESTE RUNNER: VERDE\n'
  exit 0
fi
printf 'TESTE RUNNER: VERMELHO\n'
exit 1
