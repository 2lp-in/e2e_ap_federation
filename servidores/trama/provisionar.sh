#!/usr/bin/env bash
# provisionar.sh — provisionamento do Trama como
# servidor sob teste (ticket #6), no molde do
# provisionamento do GoToSocial (ticket #5): determinístico,
# idempotente e com cada passo nomeado, pra que uma
# falha diga onde quebrou. O desenho está em
# docs/trama.md.
#
# O que ele faz, em ordem:
#   0. preflight: o checkout irmão existe, o HEAD dele
#      é o commit pinado no .env (ERR_PROVISIONAMENTO_PINO)
#      e a rede selada da bancada existe — ela é do
#      harness do GoToSocial, que sobe primeiro
#      (ERR_PROVISIONAMENTO_REDE);
#   1. sobe os contêineres (compose up -d) SEM publicar
#      porta nenhuma;
#   2. extrai a raiz da CA interna do Caddy DESTE
#      harness e garante a classe de permissões dela
#      (a régua do ticket #24), monta o bundle que o
#      contêiner do Trama usa pra validar o par
#      (SSL_CERT_FILE) e reinicia o SUT sobre o bundle
#      pronto;
#   3. espera o boot por sonda DENTRO da rede selada
#      (contêiner sonda efêmero — o host não alcança a
#      rede internal, ticket #22): /healthz respondendo;
#   4. a identidade: se o WebFinger ainda não responde,
#      roda o trama-identity setup pela CLI (a senha vai
#      por -e, nunca por argumento) e espera o ator
#      público com a chave;
#   5. o token da bia: reaproveita o do .env se ele
#      ainda autentica; senão cria um novo via
#      trama-identity token-create e grava no .env
#      (o token só é mostrado uma vez);
#   6. verificações nomeadas da superfície do SUT:
#      TRAMA_WEBFINGER, TRAMA_ATOR, TRAMA_OUTBOX.
#
# Configuração: o .env DESTE diretório (env.example):
# E2E_TRAMA_REPO, E2E_TRAMA_COMMIT, E2E_TRAMA_SENHA_BIA
# e E2E_TRAMA_TOKEN (preenchido pelo provisionamento).
# Variáveis de ambiente homônimas vencem o arquivo.
# E2E_BANCADA_CA_EXTRA, quando aponta pra raiz de outra
# CA da bancada (a do GoToSocial), entra no bundle — é
# o runner quem monta os dois lados (docs/trama.md).
#
# Saída: 0 com "PROVISIONAMENTO TRAMA: VERDE"; 2 com
# ERR_PROVISIONAMENTO_* nomeado na primeira linha do
# stderr; 1 em falha sem nome próprio (a saída do
# comando que falhou acompanha).

set -u

DIR=${E2E_TRAMA_DIRETORIO:-$(cd "$(dirname "$0")" && pwd)}
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
RAIZ=$(cd "$SCRIPT_DIR/../.." && pwd)
ENV_ARQ=$DIR/.env
BANCADA_DIR=$DIR/.bancada
CA=$BANCADA_DIR/ca-raiz.crt
BUNDLE=$BANCADA_DIR/ca-bundle.crt
WRAPPER=$BANCADA_DIR/curl-bancada.sh

TIMEOUT_BOOT=${E2E_TIMEOUT_BOOT:-120}
TIMEOUT_PROPAGACAO=${E2E_TIMEOUT_PROPAGACAO:-60}
export E2E_ESPERA_INTERVALO=${E2E_ESPERA_INTERVALO:-2}

# shellcheck source=../../lib/esperar.sh
. "$RAIZ/lib/esperar.sh"

erro() {
  printf '%s: %s\n' "$1" "$2" >&2
  exit 2
}

passo() { printf '== %s ==\n' "$1"; }

# le_config <nome>: o valor da variável — ambiente
# primeiro, .env depois.
le_config() {
  local nome=$1 valor
  valor=$(printenv "$nome" || true)
  if [ -z "$valor" ] && [ -f "$ENV_ARQ" ]; then
    valor=$(sed -n "s/^$nome=//p" "$ENV_ARQ" | tail -n 1)
  fi
  printf '%s' "$valor"
}

# grava_env <nome> <valor>: atualiza (ou acrescenta) a
# variável no .env do harness.
grava_env() {
  local nome=$1 valor=$2 tmp
  tmp=$(mktemp)
  if [ -f "$ENV_ARQ" ] && grep -q "^$nome=" "$ENV_ARQ"; then
    sed "s|^$nome=.*|$nome=$valor|" "$ENV_ARQ" >"$tmp"
  else
    cat "$ENV_ARQ" >"$tmp" 2>/dev/null || true
    printf '%s=%s\n' "$nome" "$valor" >>"$tmp"
  fi
  mv "$tmp" "$ENV_ARQ"
}

REPO=$(le_config E2E_TRAMA_REPO)
PINO=$(le_config E2E_TRAMA_COMMIT)
SENHA=$(le_config E2E_TRAMA_SENHA_BIA)
TOKEN_ATUAL=$(le_config E2E_TRAMA_TOKEN)
CA_EXTRA=$(le_config E2E_BANCADA_CA_EXTRA)

[ -n "$REPO" ] \
  || erro ERR_PROVISIONAMENTO_CONFIG \
    "E2E_TRAMA_REPO não definido (o checkout irmão do Trama; veja env.example)"
[ -n "$PINO" ] \
  || erro ERR_PROVISIONAMENTO_CONFIG \
    "E2E_TRAMA_COMMIT não definido (o pino da rodada; veja env.example)"
[ -n "$SENHA" ] \
  || erro ERR_PROVISIONAMENTO_CONFIG \
    "E2E_TRAMA_SENHA_BIA não definido (veja env.example)"

COMPOSE=(docker compose --env-file "$ENV_ARQ" -f "$DIR/compose.yaml")

# garante_modo <arquivo> <modo>: a régua do ticket #24
# — arquivo que outro uid precisa ler nasce com o modo
# conferido por stat, e divergência é erro nomeado.
garante_modo() {
  local arq=$1 modo=$2 atual
  [ -f "$arq" ] || return 0
  atual=$(stat -c %a "$arq")
  if [ "$atual" != "$modo" ]; then
    chmod "$modo" "$arq" 2>/dev/null || true
    atual=$(stat -c %a "$arq")
  fi
  [ "$atual" = "$modo" ] \
    || erro ERR_PROVISIONAMENTO_PERMISSAO \
      "$arq está com modo $atual e o contêiner que o lê não é root (esperado $modo)"
}

# ----------------------------------------------------------------
# 0. Preflight: pino e rede
# ----------------------------------------------------------------

passo "TRAMA_PREFLIGHT"
[ -d "$REPO/.git" ] \
  || erro ERR_PROVISIONAMENTO_CONFIG \
    "E2E_TRAMA_REPO não é um checkout git: $REPO"
HEAD_ATUAL=$(git -C "$REPO" rev-parse HEAD 2>/dev/null || true)
[ "$HEAD_ATUAL" = "$PINO" ] \
  || erro ERR_PROVISIONAMENTO_PINO \
    "o checkout do Trama está em ${HEAD_ATUAL:-?} e a rodada pinou $PINO — confira o checkout ou atualize o pino de propósito"
docker network inspect e2e-gotosocial_bancada >/dev/null 2>&1 \
  || erro ERR_PROVISIONAMENTO_REDE \
    "a rede selada e2e-gotosocial_bancada não existe: o harness do GoToSocial sobe primeiro (ele é o dono da rede)"
"${COMPOSE[@]}" config -q \
  || erro ERR_PROVISIONAMENTO_CONFIG \
    "o compose do harness não valida (docker compose config -q)"

# ----------------------------------------------------------------
# 1. Sobe (sem porta publicada)
# ----------------------------------------------------------------

mkdir -p "$BANCADA_DIR"
: >"$BUNDLE"
passo "TRAMA_SOBE"
"${COMPOSE[@]}" up -d --build \
  || erro ERR_PROVISIONAMENTO_SUBIDA \
    "docker compose up -d --build falhou no harness do Trama"

# ----------------------------------------------------------------
# 2. A CA deste harness e o bundle do SUT
# ----------------------------------------------------------------

passo "TRAMA_CA"
"${COMPOSE[@]}" cp \
  caddy:/data/caddy/pki/authorities/local/root.crt \
  "$CA" \
  || erro ERR_PROVISIONAMENTO_CA \
    "não consegui extrair a raiz da CA do Caddy do harness"
garante_modo "$CA" 644

# o bundle que o contêiner do Trama valida: a raiz
# deste harness e, quando o runner monta os dois
# lados, a raiz do outro harness (E2E_BANCADA_CA_EXTRA)
cat "$CA" >"$BUNDLE"
if [ -n "$CA_EXTRA" ] && [ -f "$CA_EXTRA" ]; then
  cat "$CA_EXTRA" >>"$BUNDLE"
fi
garante_modo "$BUNDLE" 644
# o SUT relê o bundle: reinicia sobre o arquivo pronto
"${COMPOSE[@]}" restart trama >/dev/null \
  || erro ERR_PROVISIONAMENTO_SUBIDA \
    "docker compose restart trama falhou após montar o bundle"

# o wrapper HTTP da bancada: sonda efêmera dentro da
# rede selada, validando pela raiz DESTE harness
cat >"$WRAPPER" <<EOF
#!/usr/bin/env bash
# Gerado por servidores/trama/provisionar.sh — não edite.
exec docker compose --env-file "$ENV_ARQ" -f "$DIR/compose.yaml" \\
  run --rm sonda --cacert /ca/ca-raiz.crt "\$@"
EOF
chmod +x "$WRAPPER"
export E2E_TRAMA_CURL=$WRAPPER

# ----------------------------------------------------------------
# 3–4. Boot e identidade, por sonda
# ----------------------------------------------------------------

sonda() { "$WRAPPER" -sS -o /dev/null -w '%{http_code}' "$1" 2>/dev/null; }

passo "TRAMA_BOOT"
esperar TRAMA_BOOT \
  '[ "$(sonda https://tested.local/healthz)" = "200" ]' \
  "$TIMEOUT_BOOT"

ator_pronto() {
  [ "$(sonda https://tested.local/ap/actor)" = "200" ]
}

if ! ator_pronto; then
  passo "TRAMA_SETUP"
  "${COMPOSE[@]}" exec -T -e "TRAMA_PASSWORD=$SENHA" \
    trama /app/trama-identity setup \
    || erro ERR_PROVISIONAMENTO_IDENTIDADE \
      "trama-identity setup falhou no contêiner do SUT"
fi

passo "TRAMA_WEBFINGER"
esperar TRAMA_WEBFINGER \
  '[ "$(sonda https://tested.local/.well-known/webfinger?resource=acct:bia@tested.local)" = "200" ]' \
  "$TIMEOUT_PROPAGACAO"

passo "TRAMA_ATOR"
esperar TRAMA_ATOR ator_pronto "$TIMEOUT_PROPAGACAO"
ATOR=$("$WRAPPER" -sS https://tested.local/ap/actor)
printf '%s' "$ATOR" | grep -q 'publicKey' \
  || erro ERR_PROVISIONAMENTO_ATOR \
    "o ator público não traz publicKey: $ATOR"

# ----------------------------------------------------------------
# 5. O token da bia
# ----------------------------------------------------------------

passo "TRAMA_TOKEN"
token_valido() {
  [ -n "$1" ] || return 1
  local codigo
  codigo=$("$WRAPPER" -sS -o /dev/null -w '%{http_code}' \
    -H "Authorization: Bearer $1" \
    "https://tested.local/micropub?q=config" 2>/dev/null)
  [ "$codigo" = "200" ]
}

if token_valido "$TOKEN_ATUAL"; then
  printf 'token do .env reaproveitado (a API responde 200 com ele)\n'
else
  SAIDA_TOKEN=$("${COMPOSE[@]}" exec -T trama \
    /app/trama-identity token-create bancada-e2e \
    "post:write,media:upload,reactions:read") \
    || erro ERR_PROVISIONAMENTO_TOKEN \
      "trama-identity token-create falhou no contêiner do SUT"
  NOVO_TOKEN=$(printf '%s\n' "$SAIDA_TOKEN" \
    | sed -n 's/.*token[^:]*: //p' | tail -n 1)
  [ -n "$NOVO_TOKEN" ] \
    || erro ERR_PROVISIONAMENTO_TOKEN \
      "o token-create não mostrou o token (saída: $SAIDA_TOKEN)"
  grava_env E2E_TRAMA_TOKEN "$NOVO_TOKEN"
  TOKEN_ATUAL=$NOVO_TOKEN
  printf 'token novo criado via trama-identity e gravado no .env\n'
fi
export E2E_TRAMA_TOKEN=$TOKEN_ATUAL

# ----------------------------------------------------------------
# 6. Verificações nomeadas
# ----------------------------------------------------------------

passo "TRAMA_OUTBOX"
esperar TRAMA_OUTBOX \
  '[ "$(sonda https://tested.local/ap/outbox)" = "200" ]' \
  "$TIMEOUT_PROPAGACAO"

printf 'PROVISIONAMENTO TRAMA: VERDE\n'
printf 'SUT em https://tested.local (rede selada, sem porta no host)\n'
printf 'driver: E2E_TRAMA_URL=https://tested.local E2E_TRAMA_CURL=%s\n' \
  "$WRAPPER"
