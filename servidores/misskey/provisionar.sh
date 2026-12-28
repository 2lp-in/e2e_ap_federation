#!/usr/bin/env bash
# provisionar.sh — provisionamento determinístico do
# Misskey como tested server (SUT) da bancada
# (tickets #9/#112): confere os pinos (versão +
# digests, literais no compose e no .env), gera os
# segredos da instância no host ANTES do boot (a
# senha do Postgres e o setupPassword), gera a
# config do produto do molde versionado, sobe o
# Caddy de tested.local, extrai a CA interna, monta
# o bundle conjunto, acerta o dono do volume de
# arquivos pelo one-off prepara (o volume nomeado
# nasce root:root do daemon e o processo do web é
# não-root — a classe do ticket #122), sobe a
# composição inteira (o
# processo Node único, o Postgres e o Redis — as
# migrações são do boot da imagem, sem one-off),
# cria a conta raiz pelo admin/accounts/create com
# o setupPassword (o bypass oficial do wizard: sem
# UI, e o token NATIVO vem na resposta), LIGA a
# federação e a LÊ DE VOLTA (a afirmação do R1:
# instância nova nasce com a federação desligada),
# cria a conta da bia pela mesma porta, AFIRMA a
# bia aberta pelo /api/i, verifica as superfícies
# públicas (WebFinger, ator, outbox) e — no
# contexto conjunto, com a CA do par presente —
# ENTREGA a própria raiz à loja de confiança do par
# (a colheita conjunta do ticket #106) e AFIRMA a
# federação de saída pela resolução da alice (o
# users/show com host, o caminho de resolução do
# driver: o Misskey não tem diagnóstico de
# federação do produto, o risco R2 do mapa) — tudo
# com esperas nomeadas, sem passo manual. O desenho
# é docs/misskey.md; o mapa da superfície real está
# no ticket #9 (comentário 27127).
#
# Pré-condição da rodada conjunta: o harness do
# GoToSocial já subiu — é ele o dono da rede selada
# (bancada-gotosocial_bancada), da subnet dela e da
# CA de probe.local. Sem a rede, este provisionamento
# morre nomeado no preflight (ERR_PROVISIONAMENTO_REDE):
# SUT sozinho não federa com ninguém, e rede criada
# por fora esconderia a ausência do outro lado.
#
# A barreira da rede selada se dissolve pela
# renumeração da bancada (a decisão do ticket #84):
# a guarda do produto julga o IP resolvido, e a
# faixa da bancada é global — e o produto ainda tem
# a knob allowedPrivateNetworks, inerte sob a
# renumeração. Nenhum bypass é embutido aqui.
#
# As senhas das contas (raiz e bia) NÃO são
# persistidas: são geradas no host na corrida da
# criação, servem à chamada do admin/accounts/create
# e são descartadas — as contas governam pelos
# tokens nativos, que pousam no .env. E NÃO há
# superfície oficial de recuperação de token: a raiz
# não lê o token de outra conta, e criar sobre conta
# existente é erro. Token do .env morto com a conta
# já existente é ERR_PROVISIONAMENTO_TOKEN nomeado,
# nunca um improviso por fora da API (tinker, SQL):
# a saída é derrubar os volumes e provisionar do
# zero, como em qualquer rodada nova (a fragilidade
# nomeada de docs/misskey.md).
#
# Configuração (do .env DESTE diretório — ver
# env.example; nunca valor em arquivo versionado):
#   E2E_MISSKEY_VERSAO   a linha pinada (2026.12.0).
#   E2E_MISSKEY_DIGEST   o digest da imagem do
#                          produto naquela versão.
#   E2E_MISSKEY_DIGEST_POSTGRES
#                          o digest da imagem
#                          postgres:18-alpine.
#   E2E_MISSKEY_DIGEST_REDIS
#                          o digest da imagem
#                          redis:7-alpine.
#   E2E_MISSKEY_TOKEN    o token nativo da bia; nasce
#                          vazio e o provisionamento o
#                          preenche da resposta da
#                          criação.
#   E2E_MISSKEY_TOKEN_RAIZ o token nativo da raiz;
#                          nasce vazio, como o da bia.
#   E2E_MISSKEY_DIRETORIO o diretório deste harness
#                          (padrão: o do script).
#   E2E_BANCADA_CA_EXTRA  arquivo de CA a anexar ao
#                          bundle (a raiz do GoToSocial,
#                          na rodada conjunta — quem
#                          passa é o runner). É a
#                          presença dela que liga a
#                          afirmação da federação de
#                          saída: sem par, não há
#                          federação pra afirmar. E o
#                          arquivo É a loja de
#                          confiança do daemon do par,
#                          na posição canônica
#                          (<harness do par>/.bancada/
#                          ca-raiz.crt): é dessa
#                          posição que a colheita
#                          conjunta (#106) deriva o
#                          par — o compose do restart
#                          e o wrapper da sonda dele —
#                          pra entregar a raiz DESTE
#                          harness à loja dele antes
#                          da afirmação. Fora da
#                          posição, a fiação não é
#                          derivável e a morte é
#                          ERR_PROVISIONAMENTO_CONFIANCA.
#   E2E_MISSKEY_DRIVER   caminho do driver do
#                          Misskey no checkout: a
#                          âncora da árvore quando
#                          este harness é COPIADO pra
#                          fora dela (o runner copia
#                          os harnesses pra área da
#                          rodada; sem a âncora, a
#                          raiz derivada do caminho
#                          não é a do repo e a lib
#                          some — a lição do ticket
#                          #41 no harness do Trama).
#
# A janela do boot é a dos SUTs pesados (minutos,
# não os 120s dos leves): E2E_TIMEOUT_BOOT tem
# padrão 600 aqui — o processo Node migrando o
# banco demora o que demora, e a espera nomeada é
# quem diz.

set -u

DIR=${E2E_MISSKEY_DIRETORIO:-$(cd "$(dirname "$0")" && pwd)}
ENV_ARQ=$DIR/.env
RUN_ID=${E2E_RUN_ID:-sem-run-id}
E2E_TIMEOUT_BOOT=${E2E_TIMEOUT_BOOT:-600}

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

grava_env() {
  # grava_env <chave> <valor>: grava a chave no .env
  # (substitui a linha se ela existe, anexa se não).
  if grep -q "^$1=" "$ENV_ARQ" 2>/dev/null; then
    sed -i "s|^$1=.*|$1=$2|" "$ENV_ARQ"
  else
    printf '%s=%s\n' "$1" "$2" >>"$ENV_ARQ"
  fi
}

# A âncora da árvore: a raiz do repo vem primeiro do
# caminho DESTE script (servidores/misskey tem dois
# níveis dentro da árvore). Quando o script é a cópia
# que o runner faz pra área da rodada, o caminho dele
# não é a árvore — aí quem ancora é a env do driver,
# como no harness do Trama; sem árvore de nenhum dos
# dois jeitos, a morte é nomeada ANTES de qualquer
# chamada — espera silenciosamente quebrada foi o
# defeito derivado do ticket #41.
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
if [ ! -f "$RAIZ/lib/esperar.sh" ] \
  && [ -n "${E2E_MISSKEY_DRIVER:-}" ]; then
  RAIZ=$(cd "$(dirname "$E2E_MISSKEY_DRIVER")/../.." && pwd)
fi
if [ ! -f "$RAIZ/lib/esperar.sh" ]; then
  erro ERR_PROVISIONAMENTO_ARVORE "lib/esperar.sh não encontrada a partir de $DIR (harness copiado sem E2E_MISSKEY_DRIVER?)"
fi
# shellcheck source=../../lib/esperar.sh
. "$RAIZ/lib/esperar.sh"

# o ambiente do processo vence o .env (é como o
# runner injeta a rodada); o .env é o valor de repouso
VERSAO=${E2E_MISSKEY_VERSAO:-$(le_env E2E_MISSKEY_VERSAO)}
DIGEST=${E2E_MISSKEY_DIGEST:-$(le_env E2E_MISSKEY_DIGEST)}
DIGEST_POSTGRES=${E2E_MISSKEY_DIGEST_POSTGRES:-$(le_env E2E_MISSKEY_DIGEST_POSTGRES)}
DIGEST_REDIS=${E2E_MISSKEY_DIGEST_REDIS:-$(le_env E2E_MISSKEY_DIGEST_REDIS)}
TOKEN=$(le_env E2E_MISSKEY_TOKEN)
TOKEN_RAIZ=$(le_env E2E_MISSKEY_TOKEN_RAIZ)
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
# Preflight: os pinos, a rede e o molde — tudo
# nomeado, tudo antes de gerar segredo ou subir
# qualquer coisa (a árvore incompleta e o pino vazio
# morrem aqui, não no meio da rodada: tickets #20/#37).
# A validação do compose NÃO mora aqui: ela depende
# do .config/docker.env que a geração da config
# produz, e roda como passo 2b, logo depois dela
# (ticket #116).
# ----------------------------------------------------------------

if [ -z "$VERSAO" ] \
  || ! printf '%s' "$VERSAO" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  erro ERR_PROVISIONAMENTO_PINO "E2E_MISSKEY_VERSAO malformada no .env: '$VERSAO' (esperado X.Y.Z — ver env.example)"
fi
for par in "$DIGEST:E2E_MISSKEY_DIGEST" \
  "$DIGEST_POSTGRES:E2E_MISSKEY_DIGEST_POSTGRES" \
  "$DIGEST_REDIS:E2E_MISSKEY_DIGEST_REDIS"; do
  valor=${par%%:*}
  nome=${par#*:}
  case $valor in
    *[!0-9a-f]* | "")
      erro ERR_PROVISIONAMENTO_PINO "$nome malformado no .env: '$valor' (esperado 64 hex minúsculos)"
      ;;
  esac
  if [ "${#valor}" -ne 64 ]; then
    erro ERR_PROVISIONAMENTO_PINO "$nome com ${#valor} caracteres (esperado 64)"
  fi
done
# os pinos têm que ESTAR no compose, literais: é a
# guarda do #39 na forma deste harness (o pino é
# dado conferido no .env E no compose — divergência
# entre os dois é fork ou drift, e morre aqui)
if ! grep -qF "misskey/misskey:$VERSAO@sha256:$DIGEST" \
  "$DIR/compose.yaml" \
  || ! grep -qF "postgres:18-alpine@sha256:$DIGEST_POSTGRES" \
    "$DIR/compose.yaml" \
  || ! grep -qF "redis:7-alpine@sha256:$DIGEST_REDIS" \
    "$DIR/compose.yaml"; then
  erro ERR_PROVISIONAMENTO_PINO "o compose não carrega os pinos do .env (versão/digests fora das imagens): pino é dado conferido, não texto solto"
fi

# a rede declarada neste compose é a canônica, a do
# dono — e ela existe (o GoToSocial já subiu). Rede
# com outro nome nunca existiu ao vivo (ticket #37);
# rede ausente é o outro lado que não subiu. As duas
# coisas morrem aqui, nomeadas (a régua do ticket #33,
# agora nos cinco SUTs).
NOME_REDE=$(sed -n 's/.*name: \(.*_bancada\)/\1/p' \
  "$DIR/compose.yaml" | head -n 1)
if [ "$NOME_REDE" != "bancada-gotosocial_bancada" ]; then
  erro ERR_PROVISIONAMENTO_REDE "o compose declara a rede '$NOME_REDE'; a canônica da bancada é bancada-gotosocial_bancada (a do dono, o harness do GoToSocial)"
fi
if ! docker network inspect bancada-gotosocial_bancada \
  >/dev/null 2>&1; then
  erro ERR_PROVISIONAMENTO_REDE "a rede bancada-gotosocial_bancada não existe: o harness do GoToSocial (o dono) ainda não subiu"
fi
if [ ! -f "$DIR/default.yml.molde" ]; then
  erro ERR_PROVISIONAMENTO_CONFIG "o molde da config (default.yml.molde) não está em $DIR: harness incompleto"
fi

# ----------------------------------------------------------------
# Os diretórios que a sonda monta, criados pelo
# script com o modo da régua (nunca pelo daemon como
# root:root, ticket #24)
# ----------------------------------------------------------------

mkdir -p "$DIR/.bancada"
garante_modo "$DIR/.bancada" 755
ESTADO=${TMPDIR:-/tmp}/e2e-misskey-$RUN_ID
mkdir -p "$ESTADO"
garante_modo "$ESTADO" 777
TMP_EF=$(mktemp -d)
garante_modo "$TMP_EF" 777
trap 'rm -rf "$TMP_EF"' EXIT

# ----------------------------------------------------------------
# Os segredos da instância, gerados no host, ANTES
# do boot: a senha do Postgres (o banco nasce com
# ela, e a config gerada a carrega) e o setupPassword
# (é ele que a criação da conta raiz valida). Eles
# pousam no .env (modo 600). Quem já existe é
# reaproveitado: segredo regenerado invalidaria a
# instância viva (o banco não troca a própria senha
# por uma config nova).
# ----------------------------------------------------------------

segredo_falta() {
  # segredo_falta <chave>: 0 se a chave não tem valor
  # utilizável no .env.
  local v
  v=$(le_env "E2E_MISSKEY_$1")
  [ -z "$v" ]
}

if segredo_falta DB_SENHA \
  || segredo_falta SETUP_PASSWORD; then
  touch "$ENV_ARQ"
  chmod 600 "$ENV_ARQ" \
    || erro ERR_PROVISIONAMENTO_PERMISSAO "sem permissão pra ajustar o modo de $ENV_ARQ pra 600"
  if segredo_falta DB_SENHA; then
    grava_env E2E_MISSKEY_DB_SENHA \
      "$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  fi
  if segredo_falta SETUP_PASSWORD; then
    grava_env E2E_MISSKEY_SETUP_PASSWORD \
      "$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  fi
  for chave in DB_SENHA SETUP_PASSWORD; do
    if segredo_falta "$chave"; then
      erro ERR_PROVISIONAMENTO "a geração do segredo $chave falhou"
    fi
  done
  printf 'segredos da instância gerados no host e gravados no .env\n'
fi
DB_SENHA=$(le_env E2E_MISSKEY_DB_SENHA)
SETUP_PASSWORD=$(le_env E2E_MISSKEY_SETUP_PASSWORD)

# ----------------------------------------------------------------
# A config gerada: .config/default.yml nasce do
# molde com os segredos substituídos, e
# .config/docker.env carrega as credenciais do
# Postgres na forma do compose oficial — os dois
# fora de versionamento. Os modos divergem por
# desenho (ticket #120): o default.yml é MONTADO
# :ro no web e lido pelo processo não-root do
# contêiner, de outro dono — nasce 644, legível por
# outro dono (não carrega segredo que o próprio
# contêiner não receba), e o diretório .config, que
# é a própria montagem, fica pinado em 755; o
# docker.env, que o compose lê no host via env_file
# (não é montagem), segue 600. Molde com marcador
# por substituir é morte nomeada: config pela
# metade não sobe em silêncio.
# ----------------------------------------------------------------

mkdir -p "$DIR/.config"
garante_modo "$DIR/.config" 755
sed -e "s/__SETUP_PASSWORD__/$SETUP_PASSWORD/g" \
  -e "s/__DB_SENHA__/$DB_SENHA/g" \
  "$DIR/default.yml.molde" >"$DIR/.config/default.yml"
if grep -q '__' "$DIR/.config/default.yml"; then
  erro ERR_PROVISIONAMENTO_CONFIG "a config gerada ainda carrega marcador por substituir (o molde divergiu dos segredos): config pela metade não sobe"
fi
garante_modo "$DIR/.config/default.yml" 644
{
  printf 'POSTGRES_USER=misskey\n'
  printf 'POSTGRES_PASSWORD=%s\n' "$DB_SENHA"
  printf 'POSTGRES_DB=misskey\n'
} >"$DIR/.config/docker.env"
garante_modo "$DIR/.config/docker.env" 600
printf 'config gerada do molde (.config/default.yml modo 644 — montado no web; .config/docker.env modo 600 — env_file no host)\n'

# ----------------------------------------------------------------
# Passo 2b: a validação do compose, com o
# .config/docker.env já gerado. É o único preflight
# cuja superfície (o compose real) lê um artefato que
# o próprio provisionamento gera: o compose declara
# env_file: .config/docker.env e o compose config
# resolve o env_file na validação — rodar antes da
# geração aborta "env file not found" com o compose
# válido (medido ao vivo na tentativa 1 da rodada
# viva, ticket #116). Preflight que depende de
# artefato gerado roda DEPOIS da geração desse
# artefato; a morte segue nomeada
# ERR_PROVISIONAMENTO e segue antes de qualquer
# contêiner.
# ----------------------------------------------------------------

compose config -q >/dev/null 2>&1 \
  || erro ERR_PROVISIONAMENTO "compose inválido em $DIR/compose.yaml"

# ----------------------------------------------------------------
# Caddy e a CA deste harness (a raiz nasce assíncrona
# ao up: a extração é sob a espera nomeada
# MISSKEY_CA, a lição do ticket #41)
# ----------------------------------------------------------------

compose up -d caddy >/dev/null \
  || erro ERR_PROVISIONAMENTO "o Caddy de tested.local não subiu"

extrai_ca() {
  compose cp \
    caddy:/data/caddy/pki/authorities/local/root.crt \
    "$DIR/.bancada/ca-raiz.crt" >/dev/null 2>&1
}
esperar MISSKEY_CA extrai_ca "$ESPERA_TIMEOUT_BOOT" \
  >/dev/null \
  || erro ERR_PROVISIONAMENTO_CA "a raiz da CA interna do Caddy não apareceu em ${ESPERA_TIMEOUT_BOOT}s"
garante_modo "$DIR/.bancada" 755
garante_modo "$DIR/.bancada/ca-raiz.crt" 644
garante_modo "$ESTADO" 777
garante_modo "$TMP_EF" 777

# o bundle da fiação conjunta: a raiz deste harness
# e, quando o runner a passa, a raiz extra (a do
# GoToSocial) — é ele que o processo Node valida
# (via NODE_EXTRA_CA_CERTS, o canal de confiança do
# Node) e que a sonda usa como --cacert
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
# dos outros harnesses: --profile sonda, -T,
# --no-deps, as quatro montagens e o bundle como CA
# — divergência entre os wrappers é defeito (a
# lição do ticket #37).
# ----------------------------------------------------------------

CURL_BANCADA=$DIR/.bancada/curl-bancada.sh
{
  printf '%s\n' '#!/usr/bin/env bash'
  printf '%s\n' '# Gerado por servidores/misskey/provisionar.sh — não editar.'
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

API_COD=""
API_CORPO=""

api() {
  # api <endpoint> <corpo-json>: POST JSON na API do
  # produto pela sonda (o token vai no corpo, campo
  # `i` — a forma uniforme desta API). Preenche
  # API_COD e API_CORPO; quem chama julga o código.
  local endpoint=$1 corpo=$2 resp
  resp=$(sonda -sS -X POST \
    -H 'Content-Type: application/json' \
    --data "$corpo" -w '|HTTP:%{http_code}' \
    "https://tested.local/api/$endpoint" 2>/dev/null) \
    || {
      API_COD="000"
      API_CORPO=""
      return 1
    }
  API_COD=${resp##*|HTTP:}
  API_CORPO=${resp%|HTTP:*}
  return 0
}

trecho() {
  # trecho <corpo>: o corpo numa linha só,
  # cortado — o bastante pra causa ser legível
  # no log sem despejar o documento inteiro.
  printf '%s' "$1" | tr '\n' ' ' | head -c 200
}

# ----------------------------------------------------------------
# O preparo do volume de arquivos (a classe do
# ticket #122 — a irmã de gravação da régua de
# leitura do #120): o volume nomeado arquivos nasce
# do daemon como root:root, e o processo do web é o
# não-root da imagem pinada (uid 991, o USER
# misskey do Dockerfile da tag), sem passo de
# entrypoint como root que acerte o volume — a
# primeira escrita em /misskey/files (o upload de
# mídia, no InternalStorageService.saveFromPath)
# morreu EACCES com HTTP 500 na tentativa 5 da
# rodada viva, no passo 9. O one-off prepara (o
# molde do archelon, ticket #49) acerta o DONO do
# volume pro uid do processo, pelo compose run,
# ANTES de a composição subir; a falha dele é morte
# nomeada do provisionamento. Só o dono se acerta:
# o modo e os demais caminhos ficam intocados.
# ----------------------------------------------------------------

compose --profile prepara run --rm --no-deps prepara \
  >/dev/null \
  || erro ERR_PROVISIONAMENTO "o preparo do volume de arquivos falhou (o dono de /misskey/files pro uid 991, o processo do web)"
printf 'volume de arquivos preparado: o dono de /misskey/files acertado pro uid do processo (991)\n'

# ----------------------------------------------------------------
# A composição inteira e a espera do boot (a janela
# dos SUTs pesados: MISSKEY_BOOT sobre o orçamento
# de E2E_TIMEOUT_BOOT, padrão 600 aqui) — o boot é
# confirmado pela página que o processo serve
# quando está de pé (GET /, a mesma superfície do
# healthcheck da imagem): as migrações são do boot
# (o CMD com --migrate), então servir É ter migrado
# — afirmar é a sonda passar, não presumir.
# ----------------------------------------------------------------

compose up -d >/dev/null \
  || erro ERR_PROVISIONAMENTO "a composição do Misskey não subiu"

sonda_boot() {
  [ "$(sonda_http https://tested.local/)" = "200" ]
}
esperar MISSKEY_BOOT sonda_boot "$ESPERA_TIMEOUT_BOOT" \
  >/dev/null \
  || erro ERR_PROVISIONAMENTO "o Misskey não respondeu GET / em ${ESPERA_TIMEOUT_BOOT}s"

# ----------------------------------------------------------------
# As contas, pela API de administração — o bypass
# oficial do wizard (a forma conferida na fonte da
# tag, docs/misskey.md): sem usuária raiz e sem
# token, o admin/accounts/create valida o
# setupPassword da config e devolve o MeDetailed
# MAIS o token nativo; com a raiz existente, o
# token nativo DELA cria as demais. Token válido no
# .env dispensa a criação (a segunda corrida é
# idempotente); token morto com a conta existente
# não tem recuperação pela superfície oficial — a
# morte nomeada da fragilidade, nunca improviso.
# ----------------------------------------------------------------

token_valido() {
  # token_valido <token>: 0 se ele autentica (o
  # /api/i responde 200 com ele no corpo).
  local tok=$1
  [ -n "$tok" ] || return 1
  api i "$(jq -cn --arg i "$tok" '{i: $i}')" || return 1
  [ "$API_COD" = "200" ]
}

cria_conta() {
  # cria_conta <username> <corpo-json> <rotulo>: a
  # criação pela porta de administração; imprime o
  # token nativo da resposta. A morte é nomeada com
  # o código do produto — e DUPLICATED_USERNAME com
  # token ausente é a fragilidade do token perdido.
  local username=$1 corpo=$2 rotulo=$3
  api admin/accounts/create "$corpo" \
    || erro ERR_PROVISIONAMENTO "a criação da conta $rotulo falhou (transporte)"
  local novo codigo
  novo=$(printf '%s' "$API_CORPO" | jq -r '.token // ""')
  codigo=$(printf '%s' "$API_CORPO" \
    | jq -r '.error.code // ""')
  if [ "$API_COD" = "200" ] && [ -n "$novo" ] \
    && [ "$novo" != "null" ]; then
    printf '%s\n' "$novo"
    return 0
  fi
  if [ "$codigo" = "DUPLICATED_USERNAME" ]; then
    erro ERR_PROVISIONAMENTO_TOKEN "a conta $username já existe e o token dela não está no .env: o Misskey não lê o token de outra conta nem redefine a senha pela API — sem superfície oficial de recuperação; derrube os volumes e provisione do zero"
  fi
  erro ERR_PROVISIONAMENTO "a criação da conta $rotulo devolveu HTTP $API_COD (código do produto: ${codigo:-nenhum}): $(trecho "$API_CORPO")"
}

if token_valido "$TOKEN_RAIZ"; then
  printf 'token da raiz reaproveitado (ainda autentica)\n'
else
  if [ -n "$TOKEN_RAIZ" ]; then
    erro ERR_PROVISIONAMENTO_TOKEN "o token da raiz no .env não autentica e a conta já existe: sem superfície oficial de recuperação (docs/misskey.md); derrube os volumes e provisione do zero"
  fi
  SENHA_RAIZ=$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')
  TOKEN_RAIZ=$(cria_conta raiz "$(jq -cn \
    --arg u raiz --arg p "$SENHA_RAIZ" \
    --arg s "$SETUP_PASSWORD" \
    '{username: $u, password: $p, setupPassword: $s}')" \
    "raiz (setupPassword)")
  grava_env E2E_MISSKEY_TOKEN_RAIZ "$TOKEN_RAIZ"
  printf 'conta raiz criada pelo admin/accounts/create: o token nativo pousou no .env (a senha serviu à chamada e foi descartada)\n'
fi

# ----------------------------------------------------------------
# A afirmação do R1 — a federação LIGADA e LIDA DE
# VOLTA: instância nova nasce com a federação
# DESLIGADA (o `federation` da tabela `meta` tem
# padrão 'none' na fonte da tag — medido no mapa; a
# correção ao conhecimento de setembro é que NÃO
# há registry_item de federação nesta versão: o
# registry_item é configuração por usuária, e quem
# manda na instância é a meta). O provisionamento
# liga pelo admin/update-meta com o token da raiz
# e LÊ O MODO DE VOLTA pelo admin/meta: fora de
# 'all', a morte é ERR_PROVISIONAMENTO_FEDERACAO
# nomeada. Ligar sem ler de volta é presumir — a
# classe de defeito que esta bancada mais paga.
# ----------------------------------------------------------------

api admin/update-meta "$(jq -cn --arg i "$TOKEN_RAIZ" \
  '{i: $i, federation: "all"}')" \
  || erro ERR_PROVISIONAMENTO_FEDERACAO "o admin/update-meta falhou (transporte): a federação não foi ligada"
if [ "$API_COD" != "204" ] && [ "$API_COD" != "200" ]; then
  erro ERR_PROVISIONAMENTO_FEDERACAO "o admin/update-meta devolveu HTTP $API_COD: $(trecho "$API_CORPO")"
fi
api admin/meta "$(jq -cn --arg i "$TOKEN_RAIZ" '{i: $i}')" \
  || erro ERR_PROVISIONAMENTO_FEDERACAO "o admin/meta falhou (transporte): a leitura de volta do modo não aconteceu"
MODO_FEDERACAO=$(printf '%s' "$API_CORPO" \
  | jq -r '.federation // ""')
if [ "$MODO_FEDERACAO" != "all" ]; then
  erro ERR_PROVISIONAMENTO_FEDERACAO "a federação não leu de volta 'all' (o admin/meta diz '${MODO_FEDERACAO:-ausente}'): ligar sem ler de volta é presumir — a guarda do R1 do mapa do #9"
fi
printf 'federação ligada e lida de volta: federation=all (a guarda do R1)\n'

# a bia, pela mesma porta, com o token da raiz
if token_valido "$TOKEN"; then
  printf 'token da bia reaproveitado (ainda autentica)\n'
else
  if [ -n "$TOKEN" ]; then
    erro ERR_PROVISIONAMENTO_TOKEN "o token da bia no .env não autentica e a conta já existe: sem superfície oficial de recuperação (docs/misskey.md); derrube os volumes e provisione do zero"
  fi
  SENHA_BIA=$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')
  TOKEN=$(cria_conta bia "$(jq -cn \
    --arg i "$TOKEN_RAIZ" --arg u bia \
    --arg p "$SENHA_BIA" \
    '{i: $i, username: $u, password: $p}')" \
    "bia (token da raiz)")
  grava_env E2E_MISSKEY_TOKEN "$TOKEN"
  printf 'conta criada pelo admin/accounts/create: bia (o token nativo pousou no .env; a senha serviu à chamada e foi descartada)\n'
fi

# a bia AFIRMADA aberta pelo /api/i com o token
# dela: o isLocked lido SEM o // do jq (que trata
# false como vazio — a armadilha do ticket #62:
# campo ausente não é false). Conta trancada é
# ERR_PROVISIONAMENTO_TRANCADA nomeado — afirmar,
# nunca presumir (a lição do GtS: seguir ela
# exigiria aprovação que a coreografia não dá).
api i "$(jq -cn --arg i "$TOKEN" '{i: $i}')" \
  || erro ERR_PROVISIONAMENTO "o /api/i da bia falhou (transporte)"
if [ "$API_COD" != "200" ]; then
  erro ERR_PROVISIONAMENTO "o /api/i da bia devolveu HTTP $API_COD: $(trecho "$API_CORPO")"
fi
TRANCADA=$(printf '%s' "$API_CORPO" | jq -r '.isLocked')
if [ "$TRANCADA" != "false" ]; then
  erro ERR_PROVISIONAMENTO_TRANCADA "a bia não nasceu aberta (o /api/i diz isLocked=$TRANCADA): seguir ela exigiria aprovação que a coreografia não dá"
fi
printf 'bia aberta confirmada pelo /api/i (isLocked=false)\n'

# ----------------------------------------------------------------
# As verificações nomeadas da superfície pública
# ----------------------------------------------------------------

# As sondas deste bloco IMPRIMEM o observado —
# código HTTP e trecho do corpo, a cada sondagem,
# e a evidência no sucesso (ticket #77): espera que
# expira nomeia a última resposta real da sonda,
# nunca vazio.
WF_URL="https://tested.local/.well-known/webfinger?resource=acct:bia@tested.local"

webfinger_ok() {
  local resp corpo cod
  resp=$(sonda -w '|HTTP:%{http_code}' \
    "$WF_URL" 2>/dev/null) || {
    printf 'webfinger: a sonda falhou no transporte\n'
    return 1
  }
  cod=${resp##*|HTTP:}
  corpo=${resp%|HTTP:*}
  if [ "$cod" = "200" ] \
    && printf '%s' "$corpo" \
    | grep -q 'acct:bia@tested.local'; then
    printf 'webfinger servido (HTTP 200): %s\n' \
      "$(printf '%s' "$corpo" \
        | jq -r '.subject // ""' 2>/dev/null)"
    return 0
  fi
  printf 'webfinger ainda não: HTTP %s, corpo: %s\n' \
    "$cod" "$(trecho "$corpo")"
  return 1
}
esperar MISSKEY_WEBFINGER webfinger_ok \
  "$ESPERA_TIMEOUT_PROPAGACAO" >/dev/null \
  || erro ERR_PROVISIONAMENTO "o WebFinger da bia não confirmou em ${ESPERA_TIMEOUT_PROPAGACAO}s"

ATOR_URL=$(sonda "$WF_URL" 2>/dev/null \
  | jq -r '.links[] | select(.rel == "self") | .href // ""' \
    2>/dev/null || true)
if [ -z "$ATOR_URL" ]; then
  erro ERR_PROVISIONAMENTO "o WebFinger da bia não traz o link self do ator"
fi

ator_ok() {
  local resp corpo cod
  resp=$(sonda -H 'Accept: application/activity+json' \
    -w '|HTTP:%{http_code}' "$ATOR_URL" \
    2>/dev/null) || {
    printf 'ator: a sonda falhou no transporte\n'
    return 1
  }
  cod=${resp##*|HTTP:}
  corpo=${resp%|HTTP:*}
  if [ "$cod" = "200" ] \
    && printf '%s' "$corpo" | grep -q 'publicKey'; then
    printf 'ator servido com publicKey (HTTP 200): %s\n' \
      "$(printf '%s' "$corpo" \
        | jq -r '.publicKey.id // .id // ""' \
          2>/dev/null)"
    return 0
  fi
  printf 'ator ainda não: HTTP %s, corpo: %s\n' \
    "$cod" "$(trecho "$corpo")"
  return 1
}
esperar MISSKEY_ATOR ator_ok \
  "$ESPERA_TIMEOUT_PROPAGACAO" >/dev/null \
  || erro ERR_PROVISIONAMENTO "o ator da bia ($ATOR_URL) não confirmou com publicKey em ${ESPERA_TIMEOUT_PROPAGACAO}s"

OUTBOX_URL=$(sonda -H 'Accept: application/activity+json' \
  "$ATOR_URL" 2>/dev/null \
  | jq -r '.outbox // ""' 2>/dev/null || true)
if [ -z "$OUTBOX_URL" ]; then
  erro ERR_PROVISIONAMENTO "o ator da bia não declara outbox"
fi

outbox_ok() {
  local resp corpo cod
  resp=$(sonda -H 'Accept: application/activity+json' \
    -w '|HTTP:%{http_code}' "$OUTBOX_URL" \
    2>/dev/null) || {
    printf 'outbox: a sonda falhou no transporte\n'
    return 1
  }
  cod=${resp##*|HTTP:}
  corpo=${resp%|HTTP:*}
  if [ "$cod" = "200" ]; then
    printf 'outbox servida (HTTP 200): %s\n' \
      "$(printf '%s' "$corpo" \
        | jq -r '.id // ""' 2>/dev/null)"
    return 0
  fi
  printf 'outbox ainda não: HTTP %s, corpo: %s\n' \
    "$cod" "$(trecho "$corpo")"
  return 1
}
esperar MISSKEY_OUTBOX outbox_ok \
  "$ESPERA_TIMEOUT_PROPAGACAO" >/dev/null \
  || erro ERR_PROVISIONAMENTO "a outbox da bia ($OUTBOX_URL) não respondeu 200 em ${ESPERA_TIMEOUT_PROPAGACAO}s"

# ----------------------------------------------------------------
# A colheita conjunta, no ponto do consumo (ticket
# #106) — só no contexto conjunto, e ANTES da
# afirmação abaixo: é ela que a afirmação consome.
# A confiança do GtS no certificado de um SUT
# existe nesta bancada pela colheita do runner
# (anexar a raiz do SUT à loja do daemon, reiniciar
# e esperar o boot conjunto) — mas ela roda DEPOIS
# que este provisionamento volta, e a afirmação de
# federação roda DENTRO dele: pra verificar a
# assinatura daqui, o GtS desreferencia a chave em
# tested.local e a verificação TLS morre contra a
# candidata de mesmo nome e outra chave (a raiz do
# próprio harness dele) enquanto a loja do daemon
# não tem a raiz DESTE harness. Os SUTs anteriores
# só pagaram este elo quando o provisionamento
# passou a afirmar a federação contra o par (o
# Pixelfed, no #106). A correção é a colheita
# ANÁLOGA, na mesma forma medida do runner, feita
# por quem consome: a CA extra É o arquivo de
# confiança do par na posição canônica — dela se
# derivam o compose e o wrapper do par; a raiz
# deste harness é anexada se ainda não consta (a
# guarda de presença do runner, pela 2ª linha do
# PEM — presente, nada se faz, e a colheita do
# runner vira no-op pra este SUT); com append, o
# daemon reinicia pelo compose dele e o boot
# conjunto é esperado pela sonda dele
# (GTS_REINICIO_CONJUNTO, a espera do runner —
# quem reinicia paga a espera, a lição do #45).
# Forma inderivável, append, restart ou boot
# falhando: ERR_PROVISIONAMENTO_CONFIANCA nomeado,
# ANTES de a afirmação rodar — afirmar contra um
# par cuja confiança não foi entregue é repetir a
# tentativa 9 do Pixelfed. Nenhuma verificação é
# relaxada em lado nenhum: a confiança se
# estabelece nomeando a CA certa, como no #101.
# ----------------------------------------------------------------

GTS_PAR_DIR=""
GTS_PAR_WRAPPER=""

sonda_boot_par() {
  # sonda_boot_par: o boot do daemon do par depois
  # do restart conjunto — GET /api/v1/instance pelo
  # wrapper da sonda do harness dele, a sonda do
  # runner (sonda_boot_conjunto) na mesma forma.
  [ "$("$GTS_PAR_WRAPPER" -s -o /dev/null \
    -w '%{http_code}' --max-time 10 \
    https://probe.local/api/v1/instance)" = "200" ]
}

entrega_confianca_ao_par() {
  # entrega_confianca_ao_par: a colheita análoga
  # (o cabeçalho desta seção): deriva o par da
  # posição canônica da CA extra, anexa a raiz
  # deste harness à loja dele se ela ainda não
  # consta, reinicia o daemon e espera o boot
  # conjunto. Cada passo que falha é a morte
  # nomeada da entrega — a afirmação abaixo não
  # roda sobre confiança não entregue.
  local loja=$CA_EXTRA
  GTS_PAR_DIR=$(dirname "$(dirname "$loja")")
  GTS_PAR_WRAPPER=$GTS_PAR_DIR/.bancada/curl-bancada.sh
  if [ "$(basename "$loja")" != "ca-raiz.crt" ] \
    || [ "$(basename "$(dirname "$loja")")" != ".bancada" ] \
    || [ ! -f "$loja" ] \
    || [ ! -f "$GTS_PAR_DIR/compose.yaml" ] \
    || [ ! -x "$GTS_PAR_WRAPPER" ]; then
    erro ERR_PROVISIONAMENTO_CONFIANCA "a CA extra ($loja) não está na posição canônica da fiação conjunta (<harness do par>/.bancada/ca-raiz.crt, com o compose e o wrapper da sonda do par ao lado): sem a posição, nem o restart nem a espera do boot do par são deriváveis, e a confiança deste harness não tem como ser entregue antes da afirmação (o runner passa a CA do par nessa posição — ticket #106)"
  fi
  # a presença, na guarda do runner: a raiz já
  # consta pela 2ª linha do PEM dela — quem já
  # entregou (a colheita do runner, uma corrida
  # anterior) não é refeito: sem append, sem
  # restart, sem espera
  if grep -qF "$(sed -n '2p' "$DIR/.bancada/ca-raiz.crt")" \
    "$loja" 2>/dev/null; then
    printf 'a raiz deste harness já consta da loja de confiança do par: a colheita conjunta já a entregou, nada a fazer\n'
    return 0
  fi
  cat "$DIR/.bancada/ca-raiz.crt" >>"$loja" \
    || erro ERR_PROVISIONAMENTO_CONFIANCA "não anexei a raiz deste harness à loja de confiança do par ($loja)"
  docker compose -f "$GTS_PAR_DIR/compose.yaml" \
    restart gotosocial >/dev/null \
    || erro ERR_PROVISIONAMENTO_CONFIANCA "o restart do daemon do par (gotosocial, pelo compose em $GTS_PAR_DIR) falhou depois do append da raiz deste harness"
  esperar GTS_REINICIO_CONJUNTO sonda_boot_par \
    "$ESPERA_TIMEOUT_BOOT" >/dev/null \
    || erro ERR_PROVISIONAMENTO_CONFIANCA "o par não voltou do restart conjunto em ${ESPERA_TIMEOUT_BOOT}s: a raiz foi anexada à loja dele, mas o daemon não respondeu pra relê-la (a afirmação não roda sobre um par que não voltou)"
  printf 'confiança conjunta entregue: a raiz deste harness anexada à loja do par e o daemon reiniciado (boot GTS_REINICIO_CONJUNTO confirmado)\n'
}

# ----------------------------------------------------------------
# A federação de saída, AFIRMADA — só no contexto
# conjunto: é quando o runner passa a CA do par
# (E2E_BANCADA_CA_EXTRA) que existe par pra
# federar; SUT sozinho não federa com ninguém, e a
# afirmação não roda. O Misskey NÃO tem diagnóstico
# de federação do produto (o risco R2 do mapa: não
# há equivalente ao app:federation do Pixelfed) —
# a afirmação se faz pela superfície comum: a
# RESOLUÇÃO da alice pelo caminho do driver (o
# users/show com `host: probe.local`, com o token
# da bia), que exercita a federação de saída de
# ponta a ponta (DNS, TLS com a CA da bancada,
# WebFinger, ator). Falha — inclusive o erro
# nomeado do produto, FAILED_TO_RESOLVE_REMOTE_USER
# — imprime o diagnóstico e morre
# ERR_PROVISIONAMENTO_FEDERACAO: afirmar é
# exercitar e julgar o resultado nomeado, nunca
# presumir do boot.
# ----------------------------------------------------------------

afirma_federacao() {
  # afirma_federacao: resolve a alice pelo
  # users/show com host e julga a resposta — 200 é
  # a federação de saída exercitada; fora dele, o
  # observado é impresso ANTES da morte (é ele que
  # o pacote da rodada carrega).
  api users/show "$(jq -cn --arg i "$TOKEN" \
    '{i: $i, username: "alice", host: "probe.local"}')" \
    || true
  if [ "$API_COD" != "200" ]; then
    printf 'users/show de alice@probe.local: HTTP %s, corpo: %s\n' \
      "$API_COD" "$(trecho "$API_CORPO")" >&2
    erro ERR_PROVISIONAMENTO_FEDERACAO "a federação de saída não se afirmou: a resolução da alice (users/show com host: probe.local, o caminho do driver) devolveu HTTP $API_COD — a saída impressa acima é o diagnóstico (o erro nomeado do produto mora nela)"
  fi
  printf 'federação de saída afirmada pela resolução da alice (users/show com host: probe.local)\n'
}

if [ -n "$CA_EXTRA" ]; then
  # a colheita primeiro (#106): a afirmação exercita
  # a desreferência do par pra cá, e é a entrega da
  # confiança que a torna possível — afirmar antes
  # dela é a tentativa 9 do Pixelfed
  entrega_confianca_ao_par
  afirma_federacao
fi

printf 'PROVISIONAMENTO MISSKEY: VERDE (bia@tested.local, Misskey %s)\n' \
  "$VERSAO"
