#!/usr/bin/env bash
# provisionar.sh — provisionamento determinístico do
# archelon como tested server (SUT) da bancada
# (tickets #19/#49): baixa a release oficial pinada e
# confere o sha256, sobe o Caddy de tested.local,
# extrai a CA interna, prepara o volume pro uid do
# serviço, inicializa a instância (a bia, usuária
# única) pelo `init` da CLI, sobe o serviço, cria o
# token da bia pelo `token create` e verifica as
# superfícies públicas (WebFinger, ator, outbox) —
# tudo com esperas nomeadas, sem passo manual e sem
# OAuth. O desenho é docs/archelon.md; o mapa da
# superfície real está no ticket #19.
#
# Pré-condição da rodada conjunta: o harness do
# GoToSocial já subiu — é ele o dono da rede selada
# (bancada-gotosocial_bancada) e da CA de probe.local.
# Sem a rede, este provisionamento morre nomeado no
# preflight (ERR_PROVISIONAMENTO_REDE): SUT sozinho
# não federa com ninguém, e rede criada por fora
# esconderia a ausência do outro lado.
#
# Configuração (do .env DESTE diretório — ver
# env.example; nunca valor em arquivo versionado):
#   E2E_ARCHELON_VERSAO  a release oficial pinada.
#   E2E_ARCHELON_SHA256  o sha256 do tarball oficial
#                        da release (o pino é os dois).
#   E2E_ARCHELON_TOKEN   o token da bia; nasce vazio
#                        e o provisionamento o preenche.
#   E2E_ARCHELON_DIRETORIO o diretório deste harness
#                        (padrão: o do script).
#   E2E_BANCADA_CA_EXTRA arquivo de CA a anexar ao
#                        bundle (a raiz do GoToSocial,
#                        na rodada conjunta — quem
#                        passa é o runner).
#   E2E_ARCHELON_DRIVER  caminho do driver do archelon
#                        no checkout: a âncora da árvore
#                        quando este harness é COPIADO
#                        pra fora dela (o runner copia
#                        os harnesses pra área da
#                        rodada; sem a âncora, a raiz
#                        derivada do caminho não é a do
#                        repo e a lib some — a lição do
#                        ticket #41 no harness do Trama).

set -u

DIR=${E2E_ARCHELON_DIRETORIO:-$(cd "$(dirname "$0")" && pwd)}
ENV_ARQ=$DIR/.env
RUN_ID=${E2E_RUN_ID:-sem-run-id}

erro() {
  printf '%s: %s\n' "$1" "$2" >&2
  exit 2
}

le_env() {
  # le_env <chave>: o valor da chave no .env do
  # harness ("" se ausente).
  if [ -f "$ENV_ARQ" ]; then
    sed -n "s/^$1=//p" "$ENV_ARQ" | tail -n 1
  fi
}

# A âncora da árvore: a raiz do repo vem primeiro do
# caminho DESTE script (servidores/archelon tem dois
# níveis dentro da árvore). Quando o script é a cópia
# que o runner faz pra área da rodada, o caminho dele
# não é a árvore — aí quem ancora é a env do driver,
# como no harness do Trama; sem árvore de nenhum dos
# dois jeitos, a morte é nomeada ANTES de qualquer
# chamada — espera silenciosamente quebrada foi o
# defeito derivado do ticket #41.
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
if [ ! -f "$RAIZ/lib/esperar.sh" ] \
  && [ -n "${E2E_ARCHELON_DRIVER:-}" ]; then
  RAIZ=$(cd "$(dirname "$E2E_ARCHELON_DRIVER")/../.." && pwd)
fi
if [ ! -f "$RAIZ/lib/esperar.sh" ]; then
  erro ERR_PROVISIONAMENTO_ARVORE "lib/esperar.sh não encontrada a partir de $DIR (harness copiado sem E2E_ARCHELON_DRIVER?)"
fi
# shellcheck source=../../lib/esperar.sh
. "$RAIZ/lib/esperar.sh"

# o ambiente do processo vence o .env (é como o
# runner injeta a rodada); o .env é o valor de repouso
VERSAO=${E2E_ARCHELON_VERSAO:-$(le_env E2E_ARCHELON_VERSAO)}
SHA_PINO=${E2E_ARCHELON_SHA256:-$(le_env E2E_ARCHELON_SHA256)}
TOKEN=$(le_env E2E_ARCHELON_TOKEN)
CA_EXTRA=${E2E_BANCADA_CA_EXTRA:-}

compose() {
  docker compose --project-directory "$DIR" \
    -f "$DIR/compose.yaml" "$@"
}

# garante_modo <caminho> <modo-octal>: a régua única
# de permissão da bancada (ticket #24) — a sonda roda
# como uid 100 (o usuário da imagem oficial do curl)
# e lê a CA e o estado por montagens; o que o script
# cria nasce com o modo EXATO daqui, e o que já existe
# com modo mais fechado é corrigido, nunca aceito em
# silêncio (a classe do GTS_BOOT da 3ª rodada do
# tulipa-infra#303: extração 600, sonda sem leitura,
# 120s de espera inútil).
garante_modo() {
  local caminho=$1 modo=$2 atual
  [ -e "$caminho" ] || return 0
  atual=$(stat -c %a "$caminho")
  if [ "$atual" != "$modo" ]; then
    chmod "$modo" "$caminho" \
      || erro ERR_PROVISIONAMENTO_PERMISSAO "sem permissão pra ajustar o modo de $caminho pra $modo (atual: $atual)"
  fi
}

# ----------------------------------------------------------------
# Preflight: os pinos, a rede e o compose — tudo
# nomeado, tudo antes de baixar ou subir qualquer
# coisa (a árvore incompleta e o pino vazio morrem
# aqui, não no meio da rodada: tickets #20/#37)
# ----------------------------------------------------------------

if [ -z "$VERSAO" ]; then
  erro ERR_PROVISIONAMENTO_PINO "E2E_ARCHELON_VERSAO vazio no .env (ver env.example)"
fi
case $SHA_PINO in
  *[!0-9a-f]* | "")
    erro ERR_PROVISIONAMENTO_PINO "E2E_ARCHELON_SHA256 malformado no .env: '$SHA_PINO' (esperado 64 hex minúsculos)"
    ;;
esac
if [ "${#SHA_PINO}" -ne 64 ]; then
  erro ERR_PROVISIONAMENTO_PINO "E2E_ARCHELON_SHA256 com ${#SHA_PINO} caracteres (esperado 64)"
fi
DIGEST_BASE=$(grep -oE '@sha256:[0-9a-f]+' "$DIR/Dockerfile" \
  | head -n 1)
case $DIGEST_BASE in
  "@sha256:"*)
    if [ "${#DIGEST_BASE}" -ne 72 ]; then
      erro ERR_PROVISIONAMENTO_PINO "digest da base no Dockerfile com formato inválido: '$DIGEST_BASE' (esperado sha256: + 64 hex)"
    fi
    ;;
  *)
    erro ERR_PROVISIONAMENTO_PINO "Dockerfile sem a base pinada por digest (@sha256:...)"
    ;;
esac

# a rede declarada neste compose é a canônica, a do
# dono — e ela existe (o GoToSocial já subiu). Rede
# com outro nome nunca existiu ao vivo (ticket #37);
# rede ausente é o outro lado que não subiu. As duas
# coisas morrem aqui, nomeadas (a régua do ticket #33,
# agora nos dois SUTs).
NOME_REDE=$(sed -n 's/.*name: \(.*_bancada\)/\1/p' \
  "$DIR/compose.yaml" | head -n 1)
if [ "$NOME_REDE" != "bancada-gotosocial_bancada" ]; then
  erro ERR_PROVISIONAMENTO_REDE "o compose declara a rede '$NOME_REDE'; a canônica da bancada é bancada-gotosocial_bancada (a do dono, o harness do GoToSocial)"
fi
if ! docker network inspect bancada-gotosocial_bancada \
  >/dev/null 2>&1; then
  erro ERR_PROVISIONAMENTO_REDE "a rede bancada-gotosocial_bancada não existe: o harness do GoToSocial (o dono) ainda não subiu"
fi
compose config -q >/dev/null 2>&1 \
  || erro ERR_PROVISIONAMENTO "compose inválido em $DIR/compose.yaml"

# ----------------------------------------------------------------
# A release pinada: download + conferência do sha256
# antes de qualquer contêiner. O binário extraído
# confere com o pino pela marca gravada ao lado dele
# (bin/.tarball-sha256): segunda execução não baixa
# de novo — e pino trocado baixa e confere de novo.
# O tarball oficial empacota tudo num subdiretório
# de topo archelon-<versão>-linux-amd64 (o layout
# real, medido na rodada viva do tulipa-infra#406):
# a extração desfaz esse nível com
# --strip-components=1 e o binário pousa em
# bin/archelon (ticket #53).
# ----------------------------------------------------------------

# a limpeza dos temporários deste provisionamento
# é estrutural (ticket #53): um trap de saída só,
# pros dois temporários — qualquer aborto depois
# da criação (sha divergente, extração, a checagem
# do binário) sai por ele, sem deixar órfão
TMP_DL=""
TMP_EF=""
limpa_temporarios() {
  [ -z "$TMP_DL" ] || rm -rf "$TMP_DL"
  [ -z "$TMP_EF" ] || rm -rf "$TMP_EF"
}
trap limpa_temporarios EXIT

BIN_DIR=$DIR/bin
MARCA=$BIN_DIR/.tarball-sha256
if [ -f "$BIN_DIR/archelon" ] && [ -f "$MARCA" ] \
  && [ "$(cat "$MARCA")" = "$SHA_PINO" ]; then
  printf 'release %s já baixada e conferida (sha256 do pino)\n' \
    "$VERSAO"
else
  URL_RELEASE="https://gitlab.com/alteronauta/archelon/-/releases/$VERSAO/downloads/archelon-$VERSAO-linux-amd64.tar.gz"
  TMP_DL=$(mktemp -d)
  printf 'baixando a release pinada %s de %s\n' \
    "$VERSAO" "$URL_RELEASE"
  curl -fsSL --max-time 300 -o "$TMP_DL/archelon.tar.gz" \
    "$URL_RELEASE" \
    || erro ERR_PROVISIONAMENTO_PINO "o download da release $VERSAO falhou ($URL_RELEASE)"
  SHA_REAL=$(sha256sum "$TMP_DL/archelon.tar.gz" | cut -d' ' -f1)
  if [ "$SHA_REAL" != "$SHA_PINO" ]; then
    erro ERR_PROVISIONAMENTO_PINO "sha256 do tarball baixado ($SHA_REAL) difere do pino ($SHA_PINO) — release trocada ou pino errado, nada sobe"
  fi
  mkdir -p "$BIN_DIR"
  tar --no-same-owner --strip-components=1 \
    -xzf "$TMP_DL/archelon.tar.gz" -C "$BIN_DIR" \
    || erro ERR_PROVISIONAMENTO_PINO "o tarball da release $VERSAO não extraiu"
  [ -f "$BIN_DIR/archelon" ] \
    || erro ERR_PROVISIONAMENTO_PINO "o tarball da release $VERSAO não traz o binário archelon (esperado sob o subdiretório de topo da release)"
  chmod +x "$BIN_DIR/archelon"
  printf '%s\n' "$SHA_PINO" >"$MARCA"
  printf 'release %s conferida (sha256 %s)\n' \
    "$VERSAO" "$SHA_PINO"
fi

# ----------------------------------------------------------------
# Os diretórios que a sonda monta, criados pelo
# script com o modo da régua (nunca pelo daemon como
# root:root, ticket #24) — antes de gerar o wrapper
# ----------------------------------------------------------------

mkdir -p "$DIR/.bancada"
garante_modo "$DIR/.bancada" 755
ESTADO=${TMPDIR:-/tmp}/e2e-archelon-$RUN_ID
mkdir -p "$ESTADO"
garante_modo "$ESTADO" 777
TMP_EF=$(mktemp -d)
garante_modo "$TMP_EF" 777
# (a limpeza do TMP_EF é do trap unificado
# limpa_temporarios, armado na seção da release)

# ----------------------------------------------------------------
# Caddy e a CA deste harness (a raiz nasce assíncrona
# ao up: a extração é sob a espera nomeada ARCHELON_CA,
# a lição do ticket #41)
# ----------------------------------------------------------------

compose up -d caddy >/dev/null \
  || erro ERR_PROVISIONAMENTO "o Caddy de tested.local não subiu"

extrai_ca() {
  compose cp \
    caddy:/data/caddy/pki/authorities/local/root.crt \
    "$DIR/.bancada/ca-raiz.crt" >/dev/null 2>&1
}
esperar ARCHELON_CA extrai_ca "$ESPERA_TIMEOUT_BOOT" \
  >/dev/null \
  || erro ERR_PROVISIONAMENTO_CA "a raiz da CA interna do Caddy não apareceu em ${ESPERA_TIMEOUT_BOOT}s"
garante_modo "$DIR/.bancada" 755
garante_modo "$DIR/.bancada/ca-raiz.crt" 644
garante_modo "$ESTADO" 777
garante_modo "$TMP_EF" 777

# o bundle da fiação conjunta: a raiz deste harness
# e, quando o runner a passa, a raiz extra (a do
# GoToSocial) — é ele que o serviço valida via
# SSL_CERT_FILE e que a sonda usa como --cacert
{
  cat "$DIR/.bancada/ca-raiz.crt"
  if [ -n "$CA_EXTRA" ] && [ -f "$CA_EXTRA" ]; then
    cat "$CA_EXTRA"
  fi
} >"$DIR/.bancada/ca-bundle.crt"
garante_modo "$DIR/.bancada/ca-bundle.crt" 644

# ----------------------------------------------------------------
# O wrapper da sonda (o transporte do ticket #22):
# contêiner efêmero DENTRO da rede selada, com as
# montagens em identidade de caminho que os stubs e
# os drivers leem. Paridade funcional com o wrapper
# dos harnesses do GoToSocial e do Trama: --profile
# sonda, -T, --no-deps, as quatro montagens e o
# bundle como CA — divergência entre os wrappers é
# defeito (a lição do ticket #37).
# ----------------------------------------------------------------

CURL_BANCADA=$DIR/.bancada/curl-bancada.sh
{
  printf '%s\n' '#!/usr/bin/env bash'
  printf '%s\n' '# Gerado por servidores/archelon/provisionar.sh — não editar.'
  printf '%s\n' 'set -u'
  # os caminhos são ASSADOS na geração (o wrapper tem
  # que valer depois que este processo morre, na mão
  # de quem chama: o runner e as verificações) — só o
  # "$@" da chamada é da execução, e vai escapado
  cat <<WRAP
exec docker compose --project-directory "$DIR" \\
  -f "$DIR/compose.yaml" --profile sonda \\
  run --rm -T --no-deps \\
  -v "$DIR/.bancada:/ca:ro" \\
  -v "$RAIZ:$RAIZ:ro" \\
  -v "$TMP_EF:$TMP_EF" \\
  -v "$ESTADO:$ESTADO" \\
  sonda -sS --cacert /ca/ca-bundle.crt "\$@"
WRAP
} >"$CURL_BANCADA"
chmod +x "$CURL_BANCADA"

sonda() {
  # sonda <args do curl>: uma chamada HTTP de dentro
  # da rede selada.
  "$CURL_BANCADA" "$@"
}

sonda_http() {
  # sonda_http <url> [accept]: o código HTTP da URL
  # pela sonda ("000" se a chamada nem completou).
  local codigo
  if [ -n "${2:-}" ]; then
    codigo=$(sonda -o /dev/null -w '%{http_code}' \
      -H "Accept: $2" "$1" 2>/dev/null) || codigo="000"
  else
    codigo=$(sonda -o /dev/null -w '%{http_code}' \
      "$1" 2>/dev/null) || codigo="000"
  fi
  printf '%s' "${codigo:-000}"
}

WF_URL="https://tested.local/.well-known/webfinger?resource=acct:bia@tested.local"

# ----------------------------------------------------------------
# A inicialização da instância: o WebFinger da bia
# respondendo dispensa o init (ele RECUSARIA o banco
# existente — a recusa é o sinal, não um erro). Sem
# ele: o preparo do volume e o init, one-offs, nesta
# ordem — o init escreve no volume como o nonroot da
# imagem, e o volume tem que nascer com o dono dele
# (régua do #24).
# ----------------------------------------------------------------

if [ "$(sonda_http "$WF_URL")" != "200" ]; then
  compose run --rm --no-deps prepara >/dev/null \
    || erro ERR_PROVISIONAMENTO "o preparo do volume de dados falhou"
  compose run --rm --no-deps archelon \
    init --domain tested.local --username bia \
    >/dev/null \
    || erro ERR_PROVISIONAMENTO "o init do archelon falhou (instância parcialmente inicializada?)"
  printf 'instância inicializada: bia@tested.local\n'
fi

# ----------------------------------------------------------------
# O serviço e a espera do boot
# ----------------------------------------------------------------

compose up -d archelon >/dev/null \
  || erro ERR_PROVISIONAMENTO "o archelon não subiu"

sonda_boot() {
  [ "$(sonda_http https://tested.local/api/v2/instance)" = "200" ]
}
esperar ARCHELON_BOOT sonda_boot "$ESPERA_TIMEOUT_BOOT" \
  >/dev/null \
  || erro ERR_PROVISIONAMENTO "o archelon não respondeu /api/v2/instance em ${ESPERA_TIMEOUT_BOOT}s"

# ----------------------------------------------------------------
# O token da bia: o da rodada vale enquanto autenticar
# (verify_credentials); sem ele ou recusado, um novo
# nasce pelo `archelon token create` no contêiner —
# o stdout limpo do comando É o token (a explicação
# dele vai pro stderr), gravado no .env. Sem OAuth,
# sem senha, sem passo manual.
# ----------------------------------------------------------------

token_valido() {
  # token_valido <token>: 0 se ele autentica a bia.
  local tok=$1 codigo
  [ -n "$tok" ] || return 1
  codigo=$(sonda -o /dev/null -w '%{http_code}' \
    -H "Authorization: Bearer $tok" \
    https://tested.local/api/v1/accounts/verify_credentials \
    2>/dev/null) || codigo="000"
  [ "${codigo:-000}" = "200" ]
}

if token_valido "$TOKEN"; then
  printf 'token da bia reaproveitado (ainda autentica)\n'
else
  NOVO_TOKEN=$(compose exec -T archelon \
    /usr/local/bin/archelon token create \
    --scopes read,write,follow 2>/dev/null) \
    || erro ERR_PROVISIONAMENTO "o archelon token create falhou"
  NOVO_TOKEN=$(printf '%s' "$NOVO_TOKEN" | tr -d '[:space:]')
  if [ -z "$NOVO_TOKEN" ]; then
    erro ERR_PROVISIONAMENTO "o archelon token create não devolveu token no stdout"
  fi
  if grep -q '^E2E_ARCHELON_TOKEN=' "$ENV_ARQ"; then
    sed -i "s|^E2E_ARCHELON_TOKEN=.*|E2E_ARCHELON_TOKEN=$NOVO_TOKEN|" \
      "$ENV_ARQ"
  else
    printf 'E2E_ARCHELON_TOKEN=%s\n' "$NOVO_TOKEN" >>"$ENV_ARQ"
  fi
  TOKEN=$NOVO_TOKEN
  token_valido "$TOKEN" \
    || erro ERR_PROVISIONAMENTO "o token recém-criado não autentica a bia"
  printf 'token da bia criado pela CLI e gravado no .env\n'
fi

# ----------------------------------------------------------------
# As verificações nomeadas da superfície pública
# ----------------------------------------------------------------

webfinger_ok() {
  local corpo
  corpo=$(sonda "$WF_URL" 2>/dev/null) || return 1
  printf '%s' "$corpo" | grep -q 'acct:bia@tested.local'
}
esperar ARCHELON_WEBFINGER webfinger_ok \
  "$ESPERA_TIMEOUT_PROPAGACAO" >/dev/null \
  || erro ERR_PROVISIONAMENTO "o WebFinger da bia não confirmou em ${ESPERA_TIMEOUT_PROPAGACAO}s"

ATOR_URL=$(sonda "$WF_URL" 2>/dev/null \
  | jq -r '.links[] | select(.rel == "self") | .href // ""' \
    2>/dev/null || true)
if [ -z "$ATOR_URL" ]; then
  erro ERR_PROVISIONAMENTO "o WebFinger da bia não traz o link self do ator"
fi

ator_ok() {
  local corpo
  corpo=$(sonda -H 'Accept: application/activity+json' \
    "$ATOR_URL" 2>/dev/null) || return 1
  printf '%s' "$corpo" | grep -q 'publicKey'
}
esperar ARCHELON_ATOR ator_ok \
  "$ESPERA_TIMEOUT_PROPAGACAO" >/dev/null \
  || erro ERR_PROVISIONAMENTO "o ator da bia ($ATOR_URL) não confirmou com publicKey em ${ESPERA_TIMEOUT_PROPAGACAO}s"

OUTBOX_URL=$(sonda -H 'Accept: application/activity+json' \
  "$ATOR_URL" 2>/dev/null \
  | jq -r '.outbox // ""' 2>/dev/null || true)
if [ -z "$OUTBOX_URL" ]; then
  erro ERR_PROVISIONAMENTO "o ator da bia não declara outbox"
fi

outbox_ok() {
  [ "$(sonda_http "$OUTBOX_URL" \
    'application/activity+json')" = "200" ]
}
esperar ARCHELON_OUTBOX outbox_ok \
  "$ESPERA_TIMEOUT_PROPAGACAO" >/dev/null \
  || erro ERR_PROVISIONAMENTO "a outbox da bia ($OUTBOX_URL) não respondeu 200 em ${ESPERA_TIMEOUT_PROPAGACAO}s"

printf 'PROVISIONAMENTO ARCHELON: VERDE (bia@tested.local, release %s)\n' \
  "$VERSAO"
