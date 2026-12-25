#!/usr/bin/env bash
# Suíte do provisionamento do Mastodon (ticket #68):
# roda servidores/mastodon/provisionar.sh contra os
# stubs de docker e de curl (o mundo é o do stub da
# API do Mastodon), sem docker de verdade — como as
# suítes de provisionamento dos outros harnesses.
# Prova o que o mapa do #7 e a decisão do #70
# mandam:
#
#   - a ORDEM estrutural: segredos por one-off ANTES
#     do preparo do banco, o banco antes do up, a CA
#     extraída sob espera, o tootctl depois do boot e
#     a dança OAuth depois da conta — lida das linhas
#     `seq` do stub do docker e do log de chamadas do
#     stub da API.
#   - os PREFLIGHTS nomeados, todos antes de qualquer
#     contêiner: pino malformado (versão e digests),
#     rede divergente no compose, rede da bancada
#     ausente, subnet incoerente com o
#     ALLOWED_PRIVATE_ADDRESSES e harness copiado sem
#     a âncora da árvore.
#   - o PINO COMO DADO: a versão é parâmetro (o
#     compose interpola versão e digests; o
#     env.example documenta os pares das DUAS linhas
#     da stack final, 5.0.4 e 4.7.10, e os padrões do
#     compose batem com o par corrente do
#     env.example).
#   - os TETOS da decisão do #70 como dado afirmado:
#     a soma de memória/CPU dos cinco serviços do
#     Mastodon cabe no teto da rodada (~3 GiB/2 CPU)
#     e a pilha NÃO cabe no envelope antigo (é maior
#     que 1 GiB — o teto novo é o que vale).
#   - a CONTA que nasce aberta é AFIRMADA, não
#     presumida (a lição do #62): com a bia semeada
#     TRANCADA no mundo, o provisionamento morre
#     ERR_PROVISIONAMENTO_TRANCADA — e o caminho até
#     lá exercita a recuperação do token pelo
#     reset-password do tootctl.
#   - a SESSÃO NO COOKIE e os TOKENS POR FORMULÁRIO
#     (#75): a página de consentimento do stub carrega
#     DOIS formulários (aprovar/DELETE da negação)
#     com authenticity_tokens DISTINTOS e os sete
#     campos ocultos do formulário real; a aprovação
#     com o token da negação é 422; a aprovação com o
#     token certo mas o cookie PRÉ-página (a resposta
#     da página de consentimento descartada — a morte
#     medida da tentativa 2 da rodada viva) é 422; a
#     aprovação como a página a entregou (token do
#     formulário de aprovar + cookie da resposta
#     guardado) é 302 com código.
#   - a SENHA da bia não pousa em arquivo nenhum: o
#     .env ganha o token, nunca a senha.
#   - a IDEMPOTÊNCIA: a segunda corrida reaproveita
#     segredos e token, sem one-off de segredo novo
#     nem dança nova.
#   - o WRAPPER da sonda em paridade de forma com o
#     dos outros harnesses, e a função garante_modo
#     idêntica à do harness do archelon (a régua do
#     ticket #24 é uma só).
#
# Uso: tests/provisionar-mastodon.sh (exit 0 = ok).
set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
PROV=$RAIZ/servidores/mastodon/provisionar.sh
COMPOSE=$RAIZ/servidores/mastodon/compose.yaml
ENV_EX=$RAIZ/servidores/mastodon/env.example
STUB_DOCKER=$RAIZ/tests/stubs/docker.sh
STUB_CURL=$RAIZ/tests/stubs/mastodon-curl.sh

FALHAS=0
ok() { printf 'ok %s\n' "$1"; }
falha() {
  printf 'FALHA %s\n' "$1" >&2
  FALHAS=$((FALHAS + 1))
}

DIGEST_504=43636fa58e4a441c44ad99aa2366de73f970b01517c69f1a32f8664d9067b526
DIGEST_504S=575efd94b36bfd615a3542ee2b61bb3b1355b8e5ed65224410027a1fb4763d52
DIGEST_4710=c3b355a7e4cda570faa77ec3077ec43dcc993bc96910d813a035e11a610c4e1d
DIGEST_4710S=4e4281815eb42f3a70d6dc264cc0129c6722ef9fbdaf3a70f8a461eea6e09ffc

TMP=$(mktemp -d "${TMPDIR:-/tmp}/e2e-prov-mastodon.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/mk" "$TMP/rede"
ln -s "$STUB_DOCKER" "$TMP/bin/docker"
ln -s "$STUB_CURL" "$TMP/bin/curl"
# a CA extra da fiação conjunta (a raiz do outro
# lado, na rodada real): um PEM falso basta — o
# bundle é concatenação
{
  printf -- '-----BEGIN CERTIFICATE-----\n'
  printf 'CAEXTRA\n'
  printf -- '-----END CERTIFICATE-----\n'
} >"$TMP/ca-extra.crt"

# a rede selada existe porque o dono (o harness do
# GoToSocial) já subiu: a marca é o arquivo que o
# stub do docker lê no network inspect
touch "$TMP/rede/rede-bancada"

# a cópia do harness (o provisionamento escreve
# .env e .bancada nela, nunca na árvore)
mkdir -p "$TMP/harness"
cp -r "$RAIZ/servidores/mastodon/." "$TMP/harness/"
{
  printf 'E2E_MASTODON_VERSAO=5.0.4\n'
  printf 'E2E_MASTODON_DIGEST=%s\n' "$DIGEST_504"
  printf 'E2E_MASTODON_STREAMING_DIGEST=%s\n' "$DIGEST_504S"
  printf 'E2E_MASTODON_TOKEN=\n'
} >"$TMP/harness/.env"

roda_prov() {
  # roda_prov [env extra...]: o provisionamento
  # sobre a cópia, com os stubs no PATH
  env PATH="$TMP/bin:$PATH" \
    TMPDIR="$TMP/mk" \
    E2E_MASTODON_DIRETORIO="$TMP/harness" \
    E2E_MASTODON_STUB_DIR="$TMP/harness" \
    E2E_MASTODON_STUB_CURL="$STUB_CURL" \
    E2E_MASTODON_STUB_REDE="$TMP/rede" \
    E2E_MASTODON_DRIVER="$RAIZ/drivers/mastodon/driver.sh" \
    E2E_GTS_STUB_REDE="$TMP/rede" \
    E2E_BANCADA_CA_EXTRA="$TMP/ca-extra.crt" \
    E2E_RUN_ID=prov-mastodon \
    E2E_ESPERA_INTERVALO=0.2 \
    E2E_TIMEOUT_BOOT=30 E2E_TIMEOUT_PROPAGACAO=30 \
    "$@" bash "$PROV"
}

# ================================================================
# A corrida feliz e a ordem estrutural
# ================================================================

OUT=$(roda_prov 2>"$TMP/prov.err") && RC=0 || RC=$?
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT" | grep -q 'PROVISIONAMENTO MASTODON: VERDE'; then
  ok "provisionamento verde sobre os stubs"
else
  falha "provisionamento (rc=$RC): $OUT / $(cat "$TMP/prov.err")"
fi

linha() {
  # linha <padrão>: a primeira linha do docker.log
  # que casa o padrão (0 se nenhuma)
  grep -n "$1" "$TMP/rede/docker.log" 2>/dev/null \
    | head -n 1 | cut -d: -f1 | grep . || printf '0'
}
N_SECRET=$(linha '^seq run web rails secret$')
N_VAPID=$(linha '^seq run web rake vapid$')
N_ENC=$(linha '^seq run web rails db:encryption:init$')
N_PREPARE=$(linha '^seq run web rails db:prepare$')
N_UP=$(linha '^seq up$')
N_CP=$(linha '^cp destino=')
N_TOOT=$(linha '^seq run web tootctl accounts create$')
if [ "$N_SECRET" -gt 0 ] && [ "$N_VAPID" -gt 0 ] \
  && [ "$N_ENC" -gt 0 ] && [ "$N_PREPARE" -gt 0 ] \
  && [ "$N_UP" -gt 0 ] && [ "$N_CP" -gt 0 ] \
  && [ "$N_TOOT" -gt 0 ] \
  && [ "$N_SECRET" -lt "$N_PREPARE" ] \
  && [ "$N_VAPID" -lt "$N_PREPARE" ] \
  && [ "$N_ENC" -lt "$N_PREPARE" ] \
  && [ "$N_PREPARE" -lt "$N_UP" ] \
  && [ "$N_UP" -lt "$N_CP" ] \
  && [ "$N_CP" -lt "$N_TOOT" ]; then
  ok "ordem: segredos → db:prepare → up → CA → tootctl"
else
  falha "ordem estrutural: secret=$N_SECRET vapid=$N_VAPID enc=$N_ENC prepare=$N_PREPARE up=$N_UP cp=$N_CP tootctl=$N_TOOT"
fi

# a dança OAuth na ordem, no log de chamadas da API
clinha() {
  grep -n "$1" "$TMP/rede/chamadas.log" 2>/dev/null \
    | head -n 1 | cut -d: -f1 | grep . || printf '0'
}
C_APPS=$(clinha 'url https://tested.local/api/v1/apps')
C_AUTH=$(clinha 'url https://tested.local/oauth/authorize')
C_SIGN=$(clinha 'url https://tested.local/auth/sign_in')
C_TOK=$(clinha 'url https://tested.local/oauth/token')
if [ "$C_APPS" -gt 0 ] && [ "$C_AUTH" -gt 0 ] \
  && [ "$C_SIGN" -gt 0 ] && [ "$C_TOK" -gt 0 ] \
  && [ "$C_APPS" -lt "$C_AUTH" ] \
  && [ "$C_AUTH" -lt "$C_SIGN" ] \
  && [ "$C_SIGN" -lt "$C_TOK" ]; then
  ok "dança OAuth na ordem: apps → authorize → sign_in → token"
else
  falha "dança: apps=$C_APPS authorize=$C_AUTH sign_in=$C_SIGN token=$C_TOK"
fi

# o .env: modo 600, segredos todos, token gravado,
# senha NUNCA
MODO_ENV=$(stat -c %a "$TMP/harness/.env")
SEG_OK=1
for chave in E2E_MASTODON_SECRET_KEY_BASE \
  E2E_MASTODON_OTP_SECRET \
  E2E_MASTODON_VAPID_PRIVATE_KEY \
  E2E_MASTODON_VAPID_PUBLIC_KEY \
  E2E_MASTODON_ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY \
  E2E_MASTODON_ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY \
  E2E_MASTODON_ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT \
  E2E_MASTODON_DB_SENHA; do
  grep -q "^$chave=.\+" "$TMP/harness/.env" || SEG_OK=0
done
SENHA_BIA=$(cat "$TMP/rede/senhas/bia@tested.local" 2>/dev/null)
if [ "$MODO_ENV" = "600" ] && [ "$SEG_OK" -eq 1 ] \
  && grep -q '^E2E_MASTODON_TOKEN=token-mastodon-1$' \
    "$TMP/harness/.env" \
  && [ -n "$SENHA_BIA" ] \
  && ! grep -q "$SENHA_BIA" "$TMP/harness/.env"; then
  ok ".env 600 com os segredos e o token — e sem a senha da bia"
else
  falha ".env: modo=$MODO_ENV segredos_ok=$SEG_OK senha_presente=$(grep -c "$SENHA_BIA" "$TMP/harness/.env" 2>/dev/null)"
fi

# a CA e o bundle da fiação conjunta
N_CERT=$(grep -c 'BEGIN CERTIFICATE' \
  "$TMP/harness/.bancada/ca-bundle.crt" 2>/dev/null || true)
MODO_CA=$(stat -c %a "$TMP/harness/.bancada/ca-raiz.crt" 2>/dev/null)
MODO_BANCADA=$(stat -c %a "$TMP/harness/.bancada" 2>/dev/null)
if [ "$N_CERT" = "2" ] && [ "$MODO_CA" = "644" ] \
  && [ "$MODO_BANCADA" = "755" ]; then
  ok "bundle com as duas raízes (a deste harness + a extra), modos da régua"
else
  falha "bundle: certs=$N_CERT ca=$MODO_CA dir=$MODO_BANCADA"
fi

# o wrapper da sonda, na forma dos outros harnesses
WRAPPER_T=$TMP/harness/.bancada/curl-bancada.sh
if [ -x "$WRAPPER_T" ] \
  && grep -q -- '--profile sonda' "$WRAPPER_T" \
  && grep -q -- '--no-deps' "$WRAPPER_T" \
  && grep -q -- '-T' "$WRAPPER_T" \
  && grep -q -- '--cacert /ca/ca-bundle.crt' "$WRAPPER_T" \
  && grep -q "$TMP/harness/.bancada:/ca:ro" "$WRAPPER_T"; then
  ok "wrapper da sonda na forma canônica (--profile sonda, -T, --no-deps, bundle em /ca)"
else
  falha "wrapper: $(cat "$WRAPPER_T" 2>/dev/null)"
fi

# a régua de permissões é UMA: garante_modo idêntica
# à do harness do archelon
extrai_garante() {
  sed -n '/^garante_modo()/,/^}/p' "$1"
}
if diff <(extrai_garante "$PROV") \
  <(extrai_garante "$RAIZ/servidores/archelon/provisionar.sh") \
  >/dev/null; then
  ok "garante_modo em paridade com o harness do archelon"
else
  falha "garante_modo divergiu do molde do archelon"
fi

# ================================================================
# Idempotência: segredos e token reaproveitados
# ================================================================

N_SECRET_ANTES=$(grep -c '^seq run web rails secret$' \
  "$TMP/rede/docker.log")
N_DANCA_ANTES=$(grep -c 'url https://tested.local/oauth/token' \
  "$TMP/rede/chamadas.log")
OUT=$(roda_prov 2>"$TMP/prov2.err") && RC=0 || RC=$?
N_SECRET_DEPOIS=$(grep -c '^seq run web rails secret$' \
  "$TMP/rede/docker.log")
N_DANCA_DEPOIS=$(grep -c 'url https://tested.local/oauth/token' \
  "$TMP/rede/chamadas.log")
if [ "$RC" -eq 0 ] \
  && [ "$N_SECRET_ANTES" = "$N_SECRET_DEPOIS" ] \
  && [ "$N_DANCA_ANTES" = "$N_DANCA_DEPOIS" ] \
  && grep -q '^E2E_MASTODON_TOKEN=token-mastodon-1$' \
    "$TMP/harness/.env"; then
  ok "segunda corrida reaproveita segredos e token (sem one-off nem dança novos)"
else
  falha "idempotência (rc=$RC): segredos $N_SECRET_ANTES→$N_SECRET_DEPOIS, danças $N_DANCA_ANTES→$N_DANCA_DEPOIS"
fi

# ================================================================
# A conta trancada: afirmação, não presunção (#62) —
# e a recuperação do token pelo reset-password
# ================================================================

mkdir -p "$TMP/rede-trancada/contas" \
  "$TMP/rede-trancada/senhas" "$TMP/rede-trancada/tokens"
printf 'username=bia\ndomain=tested.local\nlocked=true\n' \
  >"$TMP/rede-trancada/contas/bia@tested.local"
printf 'senha-antiga\n' \
  >"$TMP/rede-trancada/senhas/bia@tested.local"
touch "$TMP/rede-trancada/rede-bancada"
mkdir -p "$TMP/harness-trancada"
cp -r "$RAIZ/servidores/mastodon/." "$TMP/harness-trancada/"
cp "$TMP/harness/.env" "$TMP/harness-trancada/.env"
# o token some da cópia: é a dança que vai acontecer
sed -i 's|^E2E_MASTODON_TOKEN=.*|E2E_MASTODON_TOKEN=|' \
  "$TMP/harness-trancada/.env"
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_MASTODON_DIRETORIO="$TMP/harness-trancada" \
  E2E_MASTODON_STUB_DIR="$TMP/harness-trancada" \
  E2E_MASTODON_STUB_CURL="$STUB_CURL" \
  E2E_MASTODON_STUB_REDE="$TMP/rede-trancada" \
  E2E_MASTODON_DRIVER="$RAIZ/drivers/mastodon/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede-trancada" \
  E2E_BANCADA_CA_EXTRA="$TMP/ca-extra.crt" \
  E2E_RUN_ID=prov-mastodon-trancada \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=30 E2E_TIMEOUT_PROPAGACAO=30 \
  bash "$PROV" 2>"$TMP/prov-trancada.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_TRANCADA' \
    "$TMP/prov-trancada.err" \
  && grep -q '^seq run web tootctl accounts modify$' \
    "$TMP/rede-trancada/docker.log"; then
  ok "bia trancada morre ERR_PROVISIONAMENTO_TRANCADA (via reset-password e dança)"
else
  falha "conta trancada (rc=$RC): $(cat "$TMP/prov-trancada.err")"
fi

# ================================================================
# Os preflights nomeados
# ================================================================

conta_seq() {
  local n
  n=$(grep -c '^seq ' "$1" 2>/dev/null || true)
  printf '%s' "${n:-0}"
}

# pino malformado: digest curto morre no preflight,
# sem nenhuma chamada ao docker
SEQ_ANTES=$(conta_seq "$TMP/rede/docker.log")
OUT=$(roda_prov E2E_MASTODON_DIGEST=abc123 \
  2>"$TMP/prov-pino.err") && RC=0 || RC=$?
SEQ_DEPOIS=$(conta_seq "$TMP/rede/docker.log")
if [ "$RC" -eq 2 ] && [ "$SEQ_ANTES" = "$SEQ_DEPOIS" ] \
  && grep -q 'ERR_PROVISIONAMENTO_PINO' "$TMP/prov-pino.err"; then
  ok "digest malformado é ERR_PROVISIONAMENTO_PINO antes de qualquer contêiner"
else
  falha "digest malformado (rc=$RC, seq $SEQ_ANTES→$SEQ_DEPOIS): $(cat "$TMP/prov-pino.err")"
fi

# versão malformada: idem
OUT=$(roda_prov E2E_MASTODON_VERSAO=5.0 \
  2>"$TMP/prov-versao.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_PINO' "$TMP/prov-versao.err"; then
  ok "versão malformada é ERR_PROVISIONAMENTO_PINO no preflight"
else
  falha "versão malformada (rc=$RC): $(cat "$TMP/prov-versao.err")"
fi

# rede divergente no compose DESTE harness
mkdir -p "$TMP/harness-div"
cp -r "$RAIZ/servidores/mastodon/." "$TMP/harness-div/"
cp "$TMP/harness/.env" "$TMP/harness-div/.env"
sed -i 's|name: .*_bancada|name: bancada-errada_bancada|' \
  "$TMP/harness-div/compose.yaml"
NUPS=$(grep -c '^seq up$' "$TMP/rede/docker.log" || true)
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_MASTODON_DIRETORIO="$TMP/harness-div" \
  E2E_MASTODON_STUB_DIR="$TMP/harness-div" \
  E2E_MASTODON_STUB_CURL="$STUB_CURL" \
  E2E_MASTODON_STUB_REDE="$TMP/rede" \
  E2E_MASTODON_DRIVER="$RAIZ/drivers/mastodon/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede" \
  E2E_RUN_ID=prov-mastodon-div \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  bash "$PROV" 2>"$TMP/prov-div.err") && RC=0 || RC=$?
NUPS2=$(grep -c '^seq up$' "$TMP/rede/docker.log" || true)
if [ "$RC" -eq 2 ] && [ "$NUPS2" = "$NUPS" ] \
  && grep -q 'ERR_PROVISIONAMENTO_REDE' "$TMP/prov-div.err"; then
  ok "rede divergente no compose é ERR_PROVISIONAMENTO_REDE antes do up"
else
  falha "rede divergente (rc=$RC, ups $NUPS→$NUPS2): $(cat "$TMP/prov-div.err")"
fi

# subnet incoerente com o ALLOWED_PRIVATE_ADDRESSES
mkdir -p "$TMP/harness-subrede"
cp -r "$RAIZ/servidores/mastodon/." "$TMP/harness-subrede/"
cp "$TMP/harness/.env" "$TMP/harness-subrede/.env"
sed -i 's|45.148.10.0/24|10.99.0.0/24|' \
  "$TMP/harness-subrede/compose.yaml"
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_MASTODON_DIRETORIO="$TMP/harness-subrede" \
  E2E_MASTODON_STUB_DIR="$TMP/harness-subrede" \
  E2E_MASTODON_STUB_CURL="$STUB_CURL" \
  E2E_MASTODON_STUB_REDE="$TMP/rede" \
  E2E_MASTODON_DRIVER="$RAIZ/drivers/mastodon/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede" \
  E2E_RUN_ID=prov-mastodon-subrede \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  bash "$PROV" 2>"$TMP/prov-subrede.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_REDE' "$TMP/prov-subrede.err"; then
  ok "allowlist fora da subnet da bancada é ERR_PROVISIONAMENTO_REDE no preflight"
else
  falha "subnet incoerente (rc=$RC): $(cat "$TMP/prov-subrede.err")"
fi

# a faixa canônica em si (tickets #84/#86): a
# coerência com a subnet do dono não basta — dono e
# allowlist podem derivar juntos pra outra faixa
# privada numa troca futura e a barreira do Pixelfed
# reabriria em silêncio. A allowlist deste harness
# diz a faixa global da decisão do #84,
# 45.148.10.0/24, nas DUAS linhas (web e sidekiq)
NLIST=$(grep -cF 'ALLOWED_PRIVATE_ADDRESSES: "45.148.10.0/24"' \
  "$RAIZ/servidores/mastodon/compose.yaml" || true)
if [ "$NLIST" = "2" ]; then
  ok "ALLOWED_PRIVATE_ADDRESSES é a faixa global canônica do #84 (45.148.10.0/24) nas duas linhas"
else
  falha "ALLOWED_PRIVATE_ADDRESSES fora da faixa canônica do #84 ($NLIST/2 linhas em 45.148.10.0/24)"
fi

# a knob da postura de federação fora de `none`
# (#77): sem ela, o documento do ator da 5.0.4 só
# sai pra busca assinada e a sonda da bancada —
# que não é servidor federado e não tem chave —
# nunca o lê; a coerência é preflight, no molde
# da subnet × allowlist, antes de qualquer
# contêiner
mkdir -p "$TMP/harness-postura"
cp -r "$RAIZ/servidores/mastodon/." "$TMP/harness-postura/"
cp "$TMP/harness/.env" "$TMP/harness-postura/.env"
sed -i 's|AUTHORIZED_FETCH: .*|AUTHORIZED_FETCH: "actors"|' \
  "$TMP/harness-postura/compose.yaml"
SEQ_ANTES=$(conta_seq "$TMP/rede/docker.log")
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_MASTODON_DIRETORIO="$TMP/harness-postura" \
  E2E_MASTODON_STUB_DIR="$TMP/harness-postura" \
  E2E_MASTODON_STUB_CURL="$STUB_CURL" \
  E2E_MASTODON_STUB_REDE="$TMP/rede" \
  E2E_MASTODON_DRIVER="$RAIZ/drivers/mastodon/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede" \
  E2E_BANCADA_CA_EXTRA="$TMP/ca-extra.crt" \
  E2E_RUN_ID=prov-mastodon-postura \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  bash "$PROV" 2>"$TMP/prov-postura.err") && RC=0 || RC=$?
SEQ_DEPOIS=$(conta_seq "$TMP/rede/docker.log")
if [ "$RC" -eq 2 ] && [ "$SEQ_ANTES" = "$SEQ_DEPOIS" ] \
  && grep -q 'ERR_PROVISIONAMENTO_REDE' \
    "$TMP/prov-postura.err" \
  && grep -q 'AUTHORIZED_FETCH' "$TMP/prov-postura.err"; then
  ok "AUTHORIZED_FETCH fora de none é ERR_PROVISIONAMENTO_REDE no preflight, antes de qualquer contêiner"
else
  falha "postura divergente (rc=$RC, seq $SEQ_ANTES→$SEQ_DEPOIS): $(cat "$TMP/prov-postura.err")"
fi

# rede ausente (o dono não subiu): morre nomeada
mkdir -p "$TMP/rede-semrede" "$TMP/harness-semrede"
cp -r "$RAIZ/servidores/mastodon/." "$TMP/harness-semrede/"
cp "$TMP/harness/.env" "$TMP/harness-semrede/.env"
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_MASTODON_DIRETORIO="$TMP/harness-semrede" \
  E2E_MASTODON_STUB_DIR="$TMP/harness-semrede" \
  E2E_MASTODON_STUB_CURL="$STUB_CURL" \
  E2E_MASTODON_STUB_REDE="$TMP/rede-semrede" \
  E2E_MASTODON_DRIVER="$RAIZ/drivers/mastodon/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede-semrede" \
  E2E_RUN_ID=prov-mastodon-semrede \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  bash "$PROV" 2>"$TMP/prov-semrede.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_REDE' "$TMP/prov-semrede.err"; then
  ok "rede da bancada ausente é ERR_PROVISIONAMENTO_REDE nomeado"
else
  falha "rede ausente (rc=$RC): $(cat "$TMP/prov-semrede.err")"
fi

# harness copiado pra fora da árvore, sem a âncora
mkdir -p "$TMP/fora"
cp "$PROV" "$TMP/fora/provisionar.sh"
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_MASTODON_DIRETORIO="$TMP/harness" \
  E2E_MASTODON_STUB_DIR="$TMP/harness" \
  E2E_MASTODON_STUB_CURL="$STUB_CURL" \
  E2E_MASTODON_STUB_REDE="$TMP/rede" \
  E2E_GTS_STUB_REDE="$TMP/rede" \
  E2E_RUN_ID=prov-mastodon-fora \
  bash "$TMP/fora/provisionar.sh" \
  2>"$TMP/prov-fora.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_ARVORE' "$TMP/prov-fora.err"; then
  ok "harness fora da árvore sem âncora é ERR_PROVISIONAMENTO_ARVORE"
else
  falha "árvore (rc=$RC): $(cat "$TMP/prov-fora.err")"
fi

# ================================================================
# O pino como dado e os tetos da decisão (#70)
# ================================================================

# o compose interpola versão e os dois digests (o
# parâmetro flui pras duas imagens do produto)
if grep -q 'mastodon:v${E2E_MASTODON_VERSAO:-5.0.4}@sha256:${E2E_MASTODON_DIGEST:-' \
  "$COMPOSE" \
  && grep -q 'mastodon-streaming:v${E2E_MASTODON_VERSAO:-5.0.4}@sha256:${E2E_MASTODON_STREAMING_DIGEST:-' \
    "$COMPOSE"; then
  ok "compose interpola versão + digests nas duas imagens"
else
  falha "compose sem a interpolação do pino"
fi

# os padrões do compose são o par corrente do
# env.example, e o env.example documenta o par da
# outra linha da stack final
PADRAO=$(grep -o 'E2E_MASTODON_DIGEST:-[0-9a-f]*' "$COMPOSE" \
  | head -n 1 | cut -d- -f2)
PADRAO_S=$(grep -o 'E2E_MASTODON_STREAMING_DIGEST:-[0-9a-f]*' \
  "$COMPOSE" | head -n 1 | cut -d- -f2)
if [ "$PADRAO" = "$DIGEST_504" ] \
  && [ "$PADRAO_S" = "$DIGEST_504S" ] \
  && grep -q "^E2E_MASTODON_DIGEST=$DIGEST_504\$" "$ENV_EX" \
  && grep -q "^E2E_MASTODON_STREAMING_DIGEST=$DIGEST_504S\$" "$ENV_EX" \
  && grep -q "$DIGEST_4710" "$ENV_EX" \
  && grep -q "$DIGEST_4710S" "$ENV_EX"; then
  ok "par corrente coerente (compose × env.example) e par 4.7.10 documentado"
else
  falha "pinos: compose=[$PADRAO/$PADRAO_S] env.example sem o par esperado"
fi

# os tetos: soma por grupo lida do compose versionado
awk '
  /^  [a-z][a-z-]*:$/ { svc = $1; sub(/:$/, "", svc) }
  /mem_limit:/ {
    v = $2; sub(/"$/, "", v); sub(/^"/, "", v)
    if (v ~ /g$/) { n = substr(v, 1, length(v) - 1) * 1024 }
    else if (v ~ /m$/) { n = substr(v, 1, length(v) - 1) }
    else { n = v }
    mem[svc] = n
  }
  /cpus:/ {
    v = $2; sub(/"$/, "", v); sub(/^"/, "", v)
    cpu[svc] = v
  }
  END {
    m5 = mem["web"] + mem["sidekiq"] + mem["streaming"] \
      + mem["db"] + mem["redis"]
    c5 = cpu["web"] + cpu["sidekiq"] + cpu["streaming"] \
      + cpu["db"] + cpu["redis"]
    mt = m5 + mem["caddy"] + mem["sonda"]
    printf "%d %.2f %d\n", m5, c5, mt
  }' "$COMPOSE" >"$TMP/tetos.txt"
read -r MEM5 CPU5 MEMT <"$TMP/tetos.txt"
if [ "$MEM5" -gt 1024 ] && [ "$MEM5" -le 3072 ] \
  && awk -v c="$CPU5" 'BEGIN { exit !(c <= 2.0) }' \
  && [ "$MEMT" -le 3200 ]; then
  ok "tetos da decisão: os cinco somam ${MEM5} MiB/${CPU5} CPU (≤3 GiB/2 CPU; total ${MEMT} MiB)"
else
  falha "tetos: cinco=${MEM5} MiB/${CPU5} CPU, total=${MEMT} MiB"
fi

# a rede interna própria existe e db/redis NÃO estão
# na selada (a composição medida no mapa)
if grep -q 'mastodon-interna' "$COMPOSE" \
  && grep -q 'internal: true' "$COMPOSE"; then
  ok "compose declara a rede interna própria (internal: true)"
else
  falha "compose sem a rede interna própria"
fi

# ================================================================
# Os pinos da dança, diretos no stub da API
# ================================================================

mkdir -p "$TMP/rede-danca/contas" "$TMP/rede-danca/senhas" \
  "$TMP/rede-danca/tokens"
printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
  >"$TMP/rede-danca/contas/bia@tested.local"
printf 'senha-certa\n' >"$TMP/rede-danca/senhas/bia@tested.local"
# POST no authorize sem sessão nenhuma: 400 nomeado
saida=$(E2E_MASTODON_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -X POST \
  --data-urlencode 'client_id=app-x' \
  --data-urlencode 'redirect_uri=urn:ietf:wg:oauth:2.0:oob' \
  --data-urlencode 'response_type=code' \
  -o "$TMP/danca.json" -w '%{http_code}' \
  https://tested.local/oauth/authorize)
erro_d=$(jq -r '.error' "$TMP/danca.json")
if [ "$saida" = "400" ] \
  && [ "$erro_d" = "ERR_OAUTH_SESSAO" ]; then
  ok "authorize sem sessão é 400 ERR_OAUTH_SESSAO"
else
  falha "authorize sem sessão: http=$saida erro=$erro_d"
fi
# sign_in com a senha errada: 422, sem dono na sessão
E2E_MASTODON_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -c "$TMP/cookies.txt" \
  'https://tested.local/oauth/authorize?client_id=app-x&redirect_uri=urn%3Aietf%3Awg%3Aoauth%3A2.0%3Aoob&response_type=code&scope=read+write+follow' \
  >/dev/null 2>&1
saida=$(E2E_MASTODON_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -X POST -b "$TMP/cookies.txt" \
  --data-urlencode 'user[email]=bia@tested.local' \
  --data-urlencode 'user[password]=senha-errada' \
  -o /dev/null -w '%{http_code}' \
  https://tested.local/auth/sign_in)
if [ "$saida" = "422" ]; then
  ok "sign_in com senha errada é 422"
else
  falha "sign_in senha errada: http=$saida"
fi
# a morte medida da tentativa 1 da rodada viva (#73):
# o sign_in com a senha CERTA mas SEM o
# authenticity_token da página de login morre em
# 422 — o Rails (protect_from_forgery with:
# :exception na fonte da 5.0.4) rejeita o POST antes
# de verificar a senha. A página de login carrega o
# token, e é ele que a dança colhe.
E2E_MASTODON_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -c "$TMP/cookies.txt" \
  'https://tested.local/oauth/authorize?client_id=app-x&redirect_uri=urn%3Aietf%3Awg%3Aoauth%3A2.0%3Aoob&response_type=code&scope=read+write+follow' \
  >/dev/null 2>&1
pagina_login=$(E2E_MASTODON_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -b "$TMP/cookies.txt" \
  https://tested.local/auth/sign_in)
if printf '%s' "$pagina_login" \
  | grep -q 'name="authenticity_token"'; then
  ok "a página de login carrega o authenticity_token"
else
  falha "página de login sem authenticity_token: $pagina_login"
fi
saida=$(E2E_MASTODON_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -X POST -b "$TMP/cookies.txt" \
  --data-urlencode 'user[email]=bia@tested.local' \
  --data-urlencode 'user[password]=senha-certa' \
  -o /dev/null -w '%{http_code}' \
  https://tested.local/auth/sign_in)
if [ "$saida" = "422" ]; then
  ok "sign_in com a senha certa e SEM authenticity_token é 422 (a morte do #73)"
else
  falha "sign_in sem authenticity_token: http=$saida (esperado 422)"
fi
# a mesma classe um passo depois: a aprovação do
# authorize sem o authenticity_token da página de
# consentimento também morre em 422 — a dança
# corrigida o colhe da página, como o do login
mkdir -p "$TMP/rede-danca/apps"
printf 'segredo-x\n' >"$TMP/rede-danca/apps/app-x"
E2E_MASTODON_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -c "$TMP/cookies2.txt" \
  'https://tested.local/oauth/authorize?client_id=app-x&redirect_uri=urn%3Aietf%3Awg%3Aoauth%3A2.0%3Aoob&response_type=code&scope=read+write+follow' \
  >/dev/null 2>&1
pagina_login=$(E2E_MASTODON_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -b "$TMP/cookies2.txt" \
  -c "$TMP/cookies2.txt" \
  https://tested.local/auth/sign_in)
tok_login=$(printf '%s' "$pagina_login" \
  | sed -n 's/.*name="authenticity_token" value="\([^"]*\)".*/\1/p' \
  | head -n 1)
E2E_MASTODON_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -X POST -b "$TMP/cookies2.txt" \
  -c "$TMP/cookies2.txt" \
  --data-urlencode "authenticity_token=$tok_login" \
  --data-urlencode 'user[email]=bia@tested.local' \
  --data-urlencode 'user[password]=senha-certa' \
  -o /dev/null -w '%{http_code}' \
  https://tested.local/auth/sign_in >/dev/null 2>&1
E2E_MASTODON_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -b "$TMP/cookies2.txt" \
  'https://tested.local/oauth/authorize?client_id=app-x&redirect_uri=urn%3Aietf%3Awg%3Aoauth%3A2.0%3Aoob&response_type=code&scope=read+write+follow' \
  >/dev/null 2>&1
saida=$(E2E_MASTODON_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -X POST -b "$TMP/cookies2.txt" \
  --data-urlencode 'client_id=app-x' \
  --data-urlencode 'redirect_uri=urn:ietf:wg:oauth:2.0:oob' \
  --data-urlencode 'response_type=code' \
  -o /dev/null -w '%{http_code}' \
  https://tested.local/oauth/authorize)
if [ "$saida" = "422" ]; then
  ok "aprovação do authorize SEM authenticity_token é 422 (a mesma classe, um passo depois)"
else
  falha "aprovação sem authenticity_token: http=$saida (esperado 422)"
fi

# ================================================================
# A sessão no cookie e os tokens por formulário (#75)
# ================================================================
#
# A superfície medida na fonte da 5.0.4 (investigação
# no ticket): a sessão é cookie_store (a sessão
# inteira viaja no _mastodon_session) e o Devise
# reseta o token CSRF bruto na autenticação — o
# token da página de consentimento mora na sessão
# que a RESPOSTA dela devolve por Set-Cookie. E a
# página tem dois formulários (aprovar POST, negar
# DELETE) com tokens por formulário
# (per_form_csrf_tokens) e sete campos ocultos cada.

mkdir -p "$TMP/rede-danca2/contas" \
  "$TMP/rede-danca2/senhas" "$TMP/rede-danca2/apps"
printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
  >"$TMP/rede-danca2/contas/bia@tested.local"
printf 'senha-certa\n' >"$TMP/rede-danca2/senhas/bia@tested.local"
printf 'segredo-x\n' >"$TMP/rede-danca2/apps/app-x"
REDE2=$TMP/rede-danca2
JAR3=$TMP/cookies3.txt
URL_AUTH='https://tested.local/oauth/authorize?client_id=app-x&redirect_uri=urn%3Aietf%3Awg%3Aoauth%3A2.0%3Aoob&response_type=code&scope=read+write+follow'
stub2() { E2E_MASTODON_STUB_REDE="$REDE2" bash "$STUB_CURL" "$@"; }
# os authenticity_tokens de uma página, na ordem do
# documento (grep -o, sem o .* guloso do sed de
# página inteira — que, numa página de uma linha
# só, devolve o token do ÚLTIMO formulário: foi
# assim que a extração antiga lia a página)
tokens_da_pagina() {
  printf '%s' "$1" \
    | grep -o 'name="authenticity_token" value="[^"]*"' \
    | sed 's/^name="authenticity_token" value="//; s/"$//'
}

# a dança até a página de consentimento: abertura,
# login (token da página, cookie guardado), sign_in
stub2 -sS -c "$JAR3" "$URL_AUTH" >/dev/null 2>&1
pagina_login=$(stub2 -sS -b "$JAR3" -c "$JAR3" \
  https://tested.local/auth/sign_in)
tok_login=$(printf '%s' "$pagina_login" \
  | sed -n 's/.*name="authenticity_token" value="\([^"]*\)".*/\1/p' \
  | head -n 1)
saida=$(stub2 -sS -X POST -b "$JAR3" -c "$JAR3" \
  --data-urlencode "authenticity_token=$tok_login" \
  --data-urlencode 'user[email]=bia@tested.local' \
  --data-urlencode 'user[password]=senha-certa' \
  -o /dev/null -w '%{http_code}' \
  https://tested.local/auth/sign_in)
if [ "$saida" = "302" ]; then
  ok "sign_in da dança do #75 passa (302)"
else
  falha "sign_in da dança do #75: http=$saida (esperado 302)"
fi
cp "$JAR3" "$TMP/cookies3-pre.txt"

# a página de consentimento SEM guardar o cookie da
# resposta (o jar fica o pré-página, como a dança
# antiga fazia): os dois tokens da página, um por
# formulário — o primeiro é o de aprovar, o segundo
# o da negação
pagina_a=$(stub2 -sS -b "$JAR3" "$URL_AUTH")
tok_aprova=$(tokens_da_pagina "$pagina_a" | head -n 1)
tok_nega=$(tokens_da_pagina "$pagina_a" | sed -n '2p')
CAMPOS_OK=1
for campo in authenticity_token client_id redirect_uri \
  code_challenge code_challenge_method state \
  response_type scope; do
  printf '%s' "$pagina_a" | grep -q "name=\"$campo\"" \
    || CAMPOS_OK=0
done
if [ -n "$tok_aprova" ] && [ -n "$tok_nega" ] \
  && [ "$tok_aprova" != "$tok_nega" ] \
  && [ "$CAMPOS_OK" -eq 1 ]; then
  ok "a página de consentimento carrega dois tokens distintos (aprovar ≠ negar) e os sete campos ocultos"
else
  falha "página de consentimento: aprova=[$tok_aprova] nega=[$tok_nega] campos_ok=$CAMPOS_OK"
fi

# a morte medida da tentativa 2: o token CERTO da
# página com o cookie PRÉ-página (a sessão que a
# resposta da página devolveu foi descartada) — o
# Rails não encontra o token na sessão apresentada
saida=$(stub2 -sS -X POST -b "$TMP/cookies3-pre.txt" \
  --data-urlencode "authenticity_token=$tok_aprova" \
  --data-urlencode 'client_id=app-x' \
  --data-urlencode 'redirect_uri=urn:ietf:wg:oauth:2.0:oob' \
  --data-urlencode 'response_type=code' \
  --data-urlencode 'scope=read write follow' \
  -o /dev/null -w '%{http_code}' \
  https://tested.local/oauth/authorize)
if [ "$saida" = "422" ]; then
  ok "aprovação com o token certo e o cookie pré-página é 422 (a morte da tentativa 2, #75)"
else
  falha "aprovação com cookie pré-página: http=$saida (esperado 422)"
fi

# a página de novo, agora guardando o cookie da
# resposta: o token da NEGAÇÃO no POST de aprovação
# é 422 (token é do formulário, não da página)
pagina_b=$(stub2 -sS -b "$JAR3" -c "$JAR3" "$URL_AUTH")
tok_aprova_b=$(tokens_da_pagina "$pagina_b" | head -n 1)
saida=$(stub2 -sS -X POST -b "$JAR3" \
  --data-urlencode "authenticity_token=$tok_nega" \
  --data-urlencode 'client_id=app-x' \
  --data-urlencode 'redirect_uri=urn:ietf:wg:oauth:2.0:oob' \
  --data-urlencode 'response_type=code' \
  --data-urlencode 'scope=read write follow' \
  -o /dev/null -w '%{http_code}' \
  https://tested.local/oauth/authorize)
if [ "$saida" = "422" ]; then
  ok "aprovação com o token do formulário da negação é 422 (per_form_csrf_tokens)"
else
  falha "aprovação com token da negação: http=$saida (esperado 422)"
fi

# e a aprovação como a página a entregou — o token
# do formulário de aprovar, os sete campos, o
# cookie da resposta guardado — é 302 com código
saida=$(stub2 -sS -X POST -b "$JAR3" \
  -D "$TMP/cabec3.txt" \
  --data-urlencode "authenticity_token=$tok_aprova_b" \
  --data-urlencode 'client_id=app-x' \
  --data-urlencode 'redirect_uri=urn:ietf:wg:oauth:2.0:oob' \
  --data-urlencode 'code_challenge=' \
  --data-urlencode 'code_challenge_method=' \
  --data-urlencode 'state=' \
  --data-urlencode 'response_type=code' \
  --data-urlencode 'scope=read write follow' \
  -o /dev/null -w '%{http_code}' \
  https://tested.local/oauth/authorize)
if [ "$saida" = "302" ] \
  && grep -q 'code=' "$TMP/cabec3.txt"; then
  ok "aprovação como a página a entregou é 302 com código no Location"
else
  falha "aprovação entregue: http=$saida cabec=$(cat "$TMP/cabec3.txt" 2>/dev/null)"
fi

# ================================================================
# A postura de federação medida (#77): o ator da
# 5.0.4 só sai pra busca assinada
# ================================================================
#
# A superfície que a tentativa 3 da rodada viva
# mediu (registro no #77): na 5.0 o padrão de
# AUTHORIZED_FETCH é `actors` (PR #40283) — o
# documento do ator é 401 pra busca sem assinatura,
# e a sonda da bancada não tem chave. A correção:
# a knob `none` declarada no harness, o stub
# reproduzindo a superfície (a postura sai do
# compose do harness, por construção) e a espera
# nomeando a última resposta real da sonda.

# a knob como dado: web e sidekiq declaram
# AUTHORIZED_FETCH "none" no compose versionado
N_KNOB=$(grep -c 'AUTHORIZED_FETCH: "none"' "$COMPOSE" \
  || true)
if [ "$N_KNOB" -eq 2 ]; then
  ok "compose declara AUTHORIZED_FETCH \"none\" no web e no sidekiq (a knob da postura, #77)"
else
  falha "AUTHORIZED_FETCH no compose: $N_KNOB declaração(ões) em none (esperado 2)"
fi

# os pinos diretos no stub da API: a postura actors
# (o padrão medido, inclusive sem knob nenhum no
# ambiente) barra o ator sem assinatura; a busca
# assinada e a postura none o servem
mkdir -p "$TMP/rede-postura-api/contas"
printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
  >"$TMP/rede-postura-api/contas/bia@tested.local"
REDE_POS=$TMP/rede-postura-api
saida=$(E2E_MASTODON_STUB_REDE="$REDE_POS" \
  E2E_MASTODON_STUB_AUTORIZADO=actors \
  bash "$STUB_CURL" -sS \
  -H 'Accept: application/activity+json' \
  -o "$TMP/ator-actors.json" -w '%{http_code}' \
  https://tested.local/users/bia)
if [ "$saida" = "401" ] \
  && ! grep -q 'publicKey' "$TMP/ator-actors.json"; then
  ok "stub com a postura actors: o ator sem assinatura é 401 sem publicKey (a superfície medida)"
else
  falha "ator sob actors: http=$saida corpo=$(cat "$TMP/ator-actors.json")"
fi
saida=$(E2E_MASTODON_STUB_REDE="$REDE_POS" \
  bash "$STUB_CURL" -sS \
  -H 'Accept: application/activity+json' \
  -o "$TMP/ator-padrao.json" -w '%{http_code}' \
  https://tested.local/users/bia)
if [ "$saida" = "401" ] \
  && ! grep -q 'publicKey' "$TMP/ator-padrao.json"; then
  ok "stub sem knob de postura: o padrão é o medido (actors — 401 sem assinatura)"
else
  falha "ator no padrão do stub: http=$saida corpo=$(cat "$TMP/ator-padrao.json")"
fi
saida=$(E2E_MASTODON_STUB_REDE="$REDE_POS" \
  E2E_MASTODON_STUB_AUTORIZADO=actors \
  bash "$STUB_CURL" -sS \
  -H 'Accept: application/activity+json' \
  -H 'Signature: keyId="https://probe.local/users/alice#main-key",signature="stub"' \
  -o "$TMP/ator-assinado.json" -w '%{http_code}' \
  https://tested.local/users/bia)
if [ "$saida" = "200" ] \
  && grep -q 'publicKey' "$TMP/ator-assinado.json"; then
  ok "stub com a postura actors: a busca ASSINADA recebe o ator com publicKey"
else
  falha "ator assinado sob actors: http=$saida corpo=$(cat "$TMP/ator-assinado.json")"
fi
saida=$(E2E_MASTODON_STUB_REDE="$REDE_POS" \
  E2E_MASTODON_STUB_AUTORIZADO=none \
  bash "$STUB_CURL" -sS \
  -H 'Accept: application/activity+json' \
  -o "$TMP/ator-none.json" -w '%{http_code}' \
  https://tested.local/users/bia)
if [ "$saida" = "200" ] \
  && grep -q 'publicKey' "$TMP/ator-none.json"; then
  ok "stub com a postura none (a knob do harness): o ator é servido sem assinatura, com publicKey"
else
  falha "ator sob none: http=$saida corpo=$(cat "$TMP/ator-none.json")"
fi

# a corrida inteira contra a postura em DRIFT: o
# compose declara none (o preflight passa), mas o
# servidor se comporta actors — o knob só-da-suíte
# E2E_MASTODON_STUB_AUTORIZADO vence a extração do
# compose no stub do docker, simulando a linha
# futura que não aceita o valor. A morte tem que
# ser na espera do ator, com a última resposta
# real nomeada (o 401), nunca a sonda vazia da
# tentativa 3
mkdir -p "$TMP/rede-drift"
touch "$TMP/rede-drift/rede-bancada"
mkdir -p "$TMP/harness-drift"
cp -r "$RAIZ/servidores/mastodon/." "$TMP/harness-drift/"
cp "$TMP/harness/.env" "$TMP/harness-drift/.env"
sed -i 's|^E2E_MASTODON_TOKEN=.*|E2E_MASTODON_TOKEN=|' \
  "$TMP/harness-drift/.env"
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_MASTODON_DIRETORIO="$TMP/harness-drift" \
  E2E_MASTODON_STUB_DIR="$TMP/harness-drift" \
  E2E_MASTODON_STUB_CURL="$STUB_CURL" \
  E2E_MASTODON_STUB_REDE="$TMP/rede-drift" \
  E2E_MASTODON_DRIVER="$RAIZ/drivers/mastodon/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede-drift" \
  E2E_BANCADA_CA_EXTRA="$TMP/ca-extra.crt" \
  E2E_RUN_ID=prov-mastodon-drift \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=30 E2E_TIMEOUT_PROPAGACAO=3 \
  E2E_MASTODON_STUB_AUTORIZADO=actors \
  bash "$PROV" 2>"$TMP/prov-drift.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_ESPERA_MASTODON_ATOR' \
    "$TMP/prov-drift.err" \
  && grep 'ERR_ESPERA_MASTODON_ATOR' \
    "$TMP/prov-drift.err" | grep -q '401' \
  && ! grep -q 'última saída da sonda: *$' \
    "$TMP/prov-drift.err"; then
  ok "drift de postura: a espera do ator morre nomeando a última resposta real (HTTP 401), nunca vazia"
else
  falha "drift de postura (rc=$RC): $(cat "$TMP/prov-drift.err")"
fi

if [ "$FALHAS" -gt 0 ]; then
  printf 'provisionar-mastodon: %d falha(s)\n' "$FALHAS" >&2
  exit 1
fi
printf 'provisionar-mastodon: tudo certo\n'
