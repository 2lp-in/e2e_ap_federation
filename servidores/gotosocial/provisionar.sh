#!/usr/bin/env bash
# provisionar.sh — provisionamento determinístico do test
# server GoToSocial (ticket #5; desenho em
# docs/gotosocial.md): sobe o harness, cria a usuária
# padrão, obtém o token da API pelo fluxo OAuth, fixa o
# perfil, publica o P1 pelo driver e verifica o passo 1 da
# coreografia. Sem passo manual, sem sleep de
# sincronização (toda espera é o `esperar` da lib, com
# sonda e timeout nomeados), e rodar de novo não duplica
# nada: conta, token e P1 são conferidos antes de criados.
#
# Configuração (ambiente; o .env fica no diretório do
# harness):
#   E2E_GTS_DIRETORIO  onde estão compose.yaml e o .env
#                      (padrão: o diretório deste script —
#                      o runner copia o harness pra área
#                      da rodada e aponta pra lá).
#   E2E_GTS_DRIVER     o driver do GtS (padrão: o deste
#                      repo, derivado do diretório do
#                      harness).
#   E2E_GTS_URL        base da instância (padrão
#                      https://probe.local).
#   E2E_CURL           o comando HTTP (padrão curl; os
#                      testes offline injetam o stub).
#   E2E_RUN_ID         id usado no marcador do P1 (padrão
#                      "provisionamento").
# Do .env do harness: E2E_GTS_SENHA_ALICE (obrigatória) e
# E2E_GTS_TOKEN (este script preenche).

set -u

DIR=${E2E_GTS_DIRETORIO:-$(cd "$(dirname "$0")" && pwd)}
ENV_ARQ=$DIR/.env
URL=${E2E_GTS_URL:-https://probe.local}
URL=${URL%/}
CURL=${E2E_CURL:-curl}
export E2E_GTS_CURL=${E2E_GTS_CURL:-$CURL}
RUN_ID=${E2E_RUN_ID:-provisionamento}
EMAIL=alice@probe.local
HANDLE=alice@probe.local
BIO="Usuária padrão do test server da bancada e2e de federação."

morrer() {
  printf 'ERR_PROVISIONAMENTO_%s: %s\n' "$1" "$2" >&2
  exit 2
}

[ -f "$ENV_ARQ" ] \
  || morrer AMBIENTE ".env não encontrado em $DIR (copie do env.example)"
SENHA=$(sed -n 's/^E2E_GTS_SENHA_ALICE=//p' "$ENV_ARQ" | head -n 1)
[ -n "$SENHA" ] \
  || morrer AMBIENTE "E2E_GTS_SENHA_ALICE vazia no .env de $DIR"

DRIVER=${E2E_GTS_DRIVER:-$DIR/../../drivers/gotosocial/driver.sh}
[ -x "$DRIVER" ] || morrer AMBIENTE "driver não executável: $DRIVER"
RAIZ_DRV=$(cd "$(dirname "$DRIVER")/../.." && pwd)
CORPUS_DIR=$RAIZ_DRV/corpus
# shellcheck source=../../lib/esperar.sh
. "$RAIZ_DRV/lib/esperar.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
CORPO=$TMP/corpo
JAR=$TMP/cookies

cod_http() {
  # cod_http <metodo> <url> [args do curl...]: imprime o
  # código HTTP; o corpo vai pra $CORPO.
  local metodo=$1 url=$2
  shift 2
  "$CURL" -sS --max-time 30 -X "$metodo" "$url" \
    -o "$CORPO" -w '%{http_code}' "$@"
}

# ----------------------------------------------------------------
# Sondas do wait trigger
# ----------------------------------------------------------------

sonda_boot() {
  [ "$(cod_http GET "$URL/api/v1/instance")" = "200" ]
}

sonda_webfinger() {
  [ "$(cod_http GET "$URL/.well-known/webfinger?resource=acct:$EMAIL")" \
    = "200" ]
}

sonda_ator() {
  cod_http GET "$URL/users/alice" \
    -H 'Accept: application/activity+json' >/dev/null
  grep -q 'publicKey' "$CORPO"
}

normaliza() {
  sed -e 's/<[^>]*>//g' \
    -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&quot;/"/g' \
    -e "s/&#39;/'/g" -e "s/&apos;/'/g" -e 's/&amp;/\&/g' \
    | sed -E 's/@([A-Za-z0-9_]+)@[A-Za-z0-9.-]+/@\1/g' \
    | tr '\n\t' '  ' \
    | sed -e 's/  */ /g' -e 's/^ //' -e 's/ $//'
}

TOKEN=""
p1_no_ar() {
  # p1_no_ar: o P1 da rodada consta nas postagens da alice,
  # com o conteúdo do corpus (normalizado dos dois lados).
  local id esperado
  cod_http GET "$URL/api/v1/accounts/verify_credentials" \
    -H "Authorization: Bearer $TOKEN" >/dev/null
  id=$(jq -r '.id // ""' "$CORPO")
  [ -n "$id" ] || return 1
  cod_http GET "$URL/api/v1/accounts/$id/statuses?limit=40" \
    -H "Authorization: Bearer $TOKEN" >/dev/null
  esperado=$(sed "s/{{run_id}}/$RUN_ID/g" "$CORPUS_DIR/P1.txt" \
    | normaliza)
  local linha norm
  while IFS= read -r linha; do
    [ -n "$linha" ] || continue
    norm=$(printf '%s' "$linha" | jq -r '.content // ""' | normaliza)
    [ "$norm" = "$esperado" ] && return 0
  done <<EOF
$(jq -c '.[]' "$CORPO" 2>/dev/null)
EOF
  return 1
}

sonda_p1() {
  p1_no_ar
}

# ----------------------------------------------------------------
# 1. Boot
# ----------------------------------------------------------------

(cd "$DIR" && docker compose up -d) \
  || morrer BOOT "docker compose up falhou em $DIR"
esperar GTS_BOOT sonda_boot "$ESPERA_TIMEOUT_BOOT" >/dev/null \
  || morrer BOOT "a instância não respondeu em ${ESPERA_TIMEOUT_BOOT}s"
printf 'ok - instância no ar\n'

# ----------------------------------------------------------------
# 2. Usuária (CLI do próprio GtS; criada já confirmada)
# ----------------------------------------------------------------

if sonda_webfinger; then
  printf 'ok - alice já existe, criação pulada\n'
else
  (cd "$DIR" && docker compose exec -T gotosocial \
    /gotosocial/gotosocial admin account create \
    --username alice --email "$EMAIL" --password "$SENHA") \
    || morrer USUARIA "admin account create falhou"
  esperar GTS_USUARIA sonda_webfinger "$ESPERA_TIMEOUT_PROPAGACAO" \
    >/dev/null \
    || morrer USUARIA "alice não apareceu no WebFinger"
  printf 'ok - alice criada pela CLI\n'
fi

# ----------------------------------------------------------------
# 3. Token da API (fluxo OAuth documentado, scriptado)
# ----------------------------------------------------------------

cod=$(cod_http POST "$URL/api/v1/apps" \
  -H 'Content-Type: application/json' \
  --data '{"client_name":"bancada-e2e","redirect_uris":"urn:ietf:wg:oauth:2.0:oob","scopes":"read write"}')
[ "$cod" = "200" ] || morrer OAUTH "POST /api/v1/apps devolveu $cod"
CID=$(jq -r '.client_id // ""' "$CORPO")
CSEG=$(jq -r '.client_secret // ""' "$CORPO")
[ -n "$CID" ] && [ -n "$CSEG" ] \
  || morrer OAUTH "aplicação sem client_id/client_secret"

cod=$(cod_http GET "$URL/auth/sign_in" -c "$JAR")
[ "$cod" = "200" ] || morrer OAUTH "GET /auth/sign_in devolveu $cod"
cod=$(cod_http POST "$URL/auth/sign_in" -b "$JAR" -c "$JAR" \
  --data-urlencode "username=$EMAIL" \
  --data-urlencode "password=$SENHA")
[ "$cod" = "200" ] \
  || morrer OAUTH "login recusado (HTTP $cod) — a senha do .env é a da conta?"

cod=$(cod_http GET "$URL/oauth/authorize?client_id=$CID&redirect_uri=urn:ietf:wg:oauth:2.0:oob&response_type=code&scope=read+write" \
  -b "$JAR")
[ "$cod" = "200" ] \
  || morrer OAUTH "GET /oauth/authorize devolveu $cod"
# o consentimento devolve os campos do formulário (os
# ocultos e o botão de aprovação): o POST os reenvia como
# vieram, sem inventar campo
CAMPOS=$(grep -o 'name="[^"]*" value="[^"]*"' "$CORPO" \
  | sed -e 's/^name="//' -e 's/" value="/=/' -e 's/"$//' \
  | paste -sd'&' -)
[ -n "$CAMPOS" ] \
  || morrer OAUTH "página de consentimento sem formulário reconhecível"
cod=$(cod_http POST "$URL/oauth/authorize" -b "$JAR" --data "$CAMPOS")
[ "$cod" = "200" ] \
  || morrer OAUTH "POST /oauth/authorize devolveu $cod"
CODIGO=$(sed -n 's/.*<code>\([^<]*\)<\/code>.*/\1/p' "$CORPO" | head -n 1)
[ -n "$CODIGO" ] \
  || morrer OAUTH "código out-of-band não encontrado na página de retorno"

cod=$(cod_http POST "$URL/oauth/token" \
  --data "grant_type=authorization_code&code=$CODIGO&client_id=$CID&client_secret=$CSEG&redirect_uri=urn:ietf:wg:oauth:2.0:oob")
[ "$cod" = "200" ] || morrer OAUTH "POST /oauth/token devolveu $cod"
TOKEN=$(jq -r '.access_token // ""' "$CORPO")
[ -n "$TOKEN" ] || morrer OAUTH "troca do código não devolveu access_token"

if grep -q '^E2E_GTS_TOKEN=' "$ENV_ARQ"; then
  sed -i "s|^E2E_GTS_TOKEN=.*|E2E_GTS_TOKEN=$TOKEN|" "$ENV_ARQ"
else
  printf 'E2E_GTS_TOKEN=%s\n' "$TOKEN" >>"$ENV_ARQ"
fi
printf 'ok - token obtido pelo fluxo OAuth e gravado no .env\n'

# ----------------------------------------------------------------
# 4. Perfil fixo (bio da SPEC, avatar = a foto do corpus)
# ----------------------------------------------------------------

cod=$("$CURL" -sS --max-time 30 -X PATCH \
  "$URL/api/v1/accounts/update_credentials" \
  -H "Authorization: Bearer $TOKEN" \
  -F "note=$BIO" \
  -F "avatar=@$CORPUS_DIR/P3.png" \
  -o "$CORPO" -w '%{http_code}')
[ "$cod" = "200" ] \
  || morrer PERFIL "update_credentials devolveu $cod"
printf 'ok - perfil fixo aplicado\n'

# ----------------------------------------------------------------
# 5. P1 publicado — pelo driver, o caminho da coreografia
# ----------------------------------------------------------------

if p1_no_ar; then
  printf 'ok - P1 já estava publicado, publicação pulada\n'
else
  E2E_RUN_ID=$RUN_ID E2E_USUARIA=$HANDLE \
    E2E_PAR=${E2E_PAR:-bia@tested.local} \
    E2E_CORPUS_DIR=$CORPUS_DIR E2E_GTS_URL=$URL \
    E2E_GTS_TOKEN=$TOKEN \
    "$DRIVER" postar P1 >/dev/null \
    || morrer P1 "o driver não publicou o P1"
  printf 'ok - P1 publicado pelo driver\n'
fi

# ----------------------------------------------------------------
# 6. Verificação do passo 1 da coreografia
# ----------------------------------------------------------------

esperar GTS_WEBFINGER sonda_webfinger "$ESPERA_TIMEOUT_PROPAGACAO" \
  >/dev/null || morrer VERIFICACAO "WebFinger da alice não responde"
esperar GTS_ATOR sonda_ator "$ESPERA_TIMEOUT_PROPAGACAO" \
  >/dev/null || morrer VERIFICACAO "ator da alice sem publicKey"
esperar GTS_P1 sonda_p1 "$ESPERA_TIMEOUT_PROPAGACAO" \
  >/dev/null || morrer VERIFICACAO "P1 não observável nas postagens da alice"
printf 'ok - passo 1 verificado: WebFinger, ator com publicKey, P1 no ar\n'
printf 'PROVISIONAMENTO GOTOSOCIAL: VERDE\n'
