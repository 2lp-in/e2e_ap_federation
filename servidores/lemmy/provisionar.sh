#!/usr/bin/env bash
# provisionar.sh — provisionamento determinístico do
# Lemmy como tested server (SUT) da bancada
# (tickets #126/#130): confere os pinos (versão +
# digests, literais no compose e no .env), gera os
# segredos da instância no host ANTES do boot (a
# senha do Postgres, a senha do admin do bloco setup
# e a chave do pictrs), gera a config do produto do
# molde versionado, sobe o Caddy de tested.local,
# extrai a CA interna, monta o bundle conjunto,
# acerta o dono do volume do pictrs pelo one-off
# prepara (o volume nomeado nasce root:root do
# daemon e o processo do pictrs é não-root — a
# classe do ticket #122), sobe a composição inteira
# (o backend, o Postgres e o pictrs), afirma o boot
# pelo GET /api/v3/site, entra com o admin pelo
# LOGIN (a conta nasce do bloco setup da config na
# primeira subida), CORRIGE as chaves do R1 e as
# LÊ DE VOLTA pelo /api/v3/site (a federação e o
# registro são ESTADO DO SITE nesta versão — a
# correção que a fonte da tag impôs ao mapa: não há
# chave de federação na config, e o bloco setup não
# tem open_registration): as duas primeiras pelo
# EditSite; a TERCEIRA (o federation_signed_fetch,
# o fetch de resolução assinado — ticket #141) pelo
# estado persistido no banco da própria composição
# + o restart do backend, porque ela não é campo
# do EditSite nem chave de config nesta versão.
# Cria a comunidade fixa da rodada e a lê de volta,
# cria a conta da bia pelo register público (o JWT
# vem na resposta), verifica as superfícies
# públicas dos DOIS atores (a bia Person e a
# comunidade Group) e
# — no contexto conjunto, com a CA do par presente —
# ENTREGA a própria raiz à loja de confiança do par
# (a colheita conjunta do ticket #106) e AFIRMA a
# federação de saída pela resolução da alice (o
# resolve_object, o caminho do driver) — tudo com
# esperas nomeadas, sem passo manual. O desenho é
# docs/lemmy.md; o mapa da superfície real está no
# ticket #126 (comentário 30361), conferido na fonte
# da tag 0.19.22.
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
# a guarda de federação do produto julga o NOME (o
# hostname da config), não o IP — ela casa esquema e
# domínio de toda ID com o hostname/tls_enabled
# configurados, e os dois nascem casados com o
# domínio servido, por construção.
#
# A senha da BIA não é persistida: é gerada no host
# na corrida do register, serve à chamada e é
# descartada — a conta governa pelo JWT, que pousa
# no .env. A senha do ADMIN mora no .env como
# segredo da instância: é ela que o login de cada
# corrida usa (o produto não tem token de admin
# separável da conta, e o JWT do admin é por
# corrida, não persistido). E NÃO há superfície
# oficial de recuperação: JWT da bia morto com a
# conta já existente é ERR_PROVISIONAMENTO_TOKEN
# nomeado, nunca um improviso por fora da API
# (tinker, SQL): a saída é derrubar os volumes e
# provisionar do zero, como em qualquer rodada nova
# (a fragilidade nomeada de docs/lemmy.md).
# A vedação é sobre RECUPERAÇÃO (inventar estado
# que o produto não modela pra contorná-lo); ela
# não alcança a terceira chave do R1 (ticket
# #141), cuja gravação no banco aciona o
# interruptor que o produto modela, documenta e
# consome — a distinção está no passo dela, mais
# abaixo, e no desenho.
#
# Configuração (do .env DESTE diretório — ver
# env.example; nunca valor em arquivo versionado):
#   E2E_LEMMY_VERSAO   a linha pinada (0.19.22).
#   E2E_LEMMY_DIGEST   o digest da imagem do backend
#                        naquela versão.
#   E2E_LEMMY_DIGEST_POSTGRES
#                        o digest da imagem
#                        pgautoupgrade/pgautoupgrade:19-alpine.
#   E2E_LEMMY_DIGEST_PICTRS
#                        o digest da imagem
#                        asonix/pictrs:0.5.25.
#   E2E_LEMMY_TOKEN    o JWT da bia; nasce vazio e o
#                        provisionamento o preenche
#                        da resposta do register.
#   E2E_LEMMY_DIRETORIO o diretório deste harness
#                        (padrão: o do script).
#   E2E_BANCADA_CA_EXTRA  arquivo de CA a anexar ao
#                        bundle (a raiz do GoToSocial,
#                        na rodada conjunta — quem
#                        passa é o runner). É a
#                        presença dela que liga a
#                        afirmação da federação de
#                        saída: sem par, não há
#                        federação pra afirmar. E o
#                        arquivo É a loja de
#                        confiança do daemon do par,
#                        na posição canônica
#                        (<harness do par>/.bancada/
#                        ca-raiz.crt): é dessa
#                        posição que a colheita
#                        conjunta (#106) deriva o
#                        par — o compose do restart
#                        e o wrapper da sonda dele —
#                        pra entregar a raiz DESTE
#                        harness à loja dele antes
#                        da afirmação. Fora da
#                        posição, a fiação não é
#                        derivável e a morte é
#                        ERR_PROVISIONAMENTO_CONFIANCA.
#   E2E_LEMMY_DRIVER   caminho do driver do Lemmy no
#                        checkout: a âncora da árvore
#                        quando este harness é COPIADO
#                        pra fora dela (o runner copia
#                        os harnesses pra área da
#                        rodada; sem a âncora, a
#                        raiz derivada do caminho
#                        não é a do repo e a lib
#                        some — a lição do ticket
#                        #41 no harness do Trama).
#
# A janela do boot é a dos SUTs pesados (minutos,
# não os 120s dos leves): E2E_TIMEOUT_BOOT tem
# padrão 600 aqui — o backend migrando o banco
# demora o que demora, e a espera nomeada é quem
# diz.

set -u

DIR=${E2E_LEMMY_DIRETORIO:-$(cd "$(dirname "$0")" && pwd)}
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
# caminho DESTE script (servidores/lemmy tem dois
# níveis dentro da árvore). Quando o script é a cópia
# que o runner faz pra área da rodada, o caminho dele
# não é a árvore — aí quem ancora é a env do driver,
# como no harness do Trama; sem árvore de nenhum dos
# dois jeitos, a morte é nomeada ANTES de qualquer
# chamada — espera silenciosamente quebrada foi o
# defeito derivado do ticket #41.
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
if [ ! -f "$RAIZ/lib/esperar.sh" ] \
  && [ -n "${E2E_LEMMY_DRIVER:-}" ]; then
  RAIZ=$(cd "$(dirname "$E2E_LEMMY_DRIVER")/../.." && pwd)
fi
if [ ! -f "$RAIZ/lib/esperar.sh" ]; then
  erro ERR_PROVISIONAMENTO_ARVORE "lib/esperar.sh não encontrada a partir de $DIR (harness copiado sem E2E_LEMMY_DRIVER?)"
fi
# shellcheck source=../../lib/esperar.sh
. "$RAIZ/lib/esperar.sh"

# o ambiente do processo vence o .env (é como o
# runner injeta a rodada); o .env é o valor de repouso
VERSAO=${E2E_LEMMY_VERSAO:-$(le_env E2E_LEMMY_VERSAO)}
DIGEST=${E2E_LEMMY_DIGEST:-$(le_env E2E_LEMMY_DIGEST)}
DIGEST_POSTGRES=${E2E_LEMMY_DIGEST_POSTGRES:-$(le_env E2E_LEMMY_DIGEST_POSTGRES)}
DIGEST_PICTRS=${E2E_LEMMY_DIGEST_PICTRS:-$(le_env E2E_LEMMY_DIGEST_PICTRS)}
TOKEN=$(le_env E2E_LEMMY_TOKEN)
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
# dos env_files que a geração da config produz
# (.config/docker.env e .config/pictrs.env), e roda
# como passo 2b, logo depois dela (ticket #116).
# ----------------------------------------------------------------

if [ -z "$VERSAO" ] \
  || ! printf '%s' "$VERSAO" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  erro ERR_PROVISIONAMENTO_PINO "E2E_LEMMY_VERSAO malformada no .env: '$VERSAO' (esperado X.Y.Z — ver env.example)"
fi
for par in "$DIGEST:E2E_LEMMY_DIGEST" \
  "$DIGEST_POSTGRES:E2E_LEMMY_DIGEST_POSTGRES" \
  "$DIGEST_PICTRS:E2E_LEMMY_DIGEST_PICTRS"; do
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
# entre os dois é fork ou drift, e morre aqui). A
# major do Postgres (19) e a versão do pictrs
# (0.5.25) são constantes do compose deste harness:
# quem as confere contra o registro é a suíte, e o
# digest é o que o .env manda.
if ! grep -qF "dessalines/lemmy:$VERSAO@sha256:$DIGEST" \
  "$DIR/compose.yaml" \
  || ! grep -qF "pgautoupgrade/pgautoupgrade:19-alpine@sha256:$DIGEST_POSTGRES" \
    "$DIR/compose.yaml" \
  || ! grep -qF "asonix/pictrs:0.5.25@sha256:$DIGEST_PICTRS" \
    "$DIR/compose.yaml"; then
  erro ERR_PROVISIONAMENTO_PINO "o compose não carrega os pinos do .env (versão/digests fora das imagens): pino é dado conferido, não texto solto"
fi

# a rede declarada neste compose é a canônica, a do
# dono — e ela existe (o GoToSocial já subiu). Rede
# com outro nome nunca existiu ao vivo (ticket #37);
# rede ausente é o outro lado que não subiu. As duas
# coisas morrem aqui, nomeadas (a régua do ticket #33,
# agora nos seis SUTs).
NOME_REDE=$(sed -n 's/.*name: \(.*_bancada\)/\1/p' \
  "$DIR/compose.yaml" | head -n 1)
if [ "$NOME_REDE" != "bancada-gotosocial_bancada" ]; then
  erro ERR_PROVISIONAMENTO_REDE "o compose declara a rede '$NOME_REDE'; a canônica da bancada é bancada-gotosocial_bancada (a do dono, o harness do GoToSocial)"
fi
if ! docker network inspect bancada-gotosocial_bancada \
  >/dev/null 2>&1; then
  erro ERR_PROVISIONAMENTO_REDE "a rede bancada-gotosocial_bancada não existe: o harness do GoToSocial (o dono) ainda não subiu"
fi
if [ ! -f "$DIR/config.hjson.molde" ]; then
  erro ERR_PROVISIONAMENTO_CONFIG "o molde da config (config.hjson.molde) não está em $DIR: harness incompleto"
fi

# ----------------------------------------------------------------
# Os diretórios que a sonda monta, criados pelo
# script com o modo da régua (nunca pelo daemon como
# root:root, ticket #24)
# ----------------------------------------------------------------

mkdir -p "$DIR/.bancada"
garante_modo "$DIR/.bancada" 755
ESTADO=${TMPDIR:-/tmp}/e2e-lemmy-$RUN_ID
mkdir -p "$ESTADO"
garante_modo "$ESTADO" 777
TMP_EF=$(mktemp -d)
garante_modo "$TMP_EF" 777
trap 'rm -rf "$TMP_EF"' EXIT

# ----------------------------------------------------------------
# Os segredos da instância, gerados no host, ANTES
# do boot: a senha do Postgres (o banco nasce com
# ela, e a config gerada a carrega), a senha do
# admin (a do bloco setup da config — é com ela que
# o login de cada corrida entra; 24 hex, dentro da
# faixa de 10–60 caracteres que a struct do setup
# exige) e a chave do pictrs (o backend a apresenta
# a cada upload e a cada leitura de imagem). Eles
# pousam no .env (modo 600). Quem já existe é
# reaproveitado: segredo regenerado invalidaria a
# instância viva (o banco não troca a própria senha
# por uma config nova, e o admin não troca a dele
# por um setup novo — o bloco setup só vale na
# primeira subida).
# ----------------------------------------------------------------

segredo_falta() {
  # segredo_falta <chave>: 0 se a chave não tem valor
  # utilizável no .env.
  local v
  v=$(le_env "E2E_LEMMY_$1")
  [ -z "$v" ]
}

if segredo_falta DB_SENHA \
  || segredo_falta ADMIN_SENHA \
  || segredo_falta PICTRS_CHAVE; then
  touch "$ENV_ARQ"
  chmod 600 "$ENV_ARQ" \
    || erro ERR_PROVISIONAMENTO_PERMISSAO "sem permissão pra ajustar o modo de $ENV_ARQ pra 600"
  if segredo_falta DB_SENHA; then
    grava_env E2E_LEMMY_DB_SENHA \
      "$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  fi
  if segredo_falta ADMIN_SENHA; then
    grava_env E2E_LEMMY_ADMIN_SENHA \
      "$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  fi
  if segredo_falta PICTRS_CHAVE; then
    grava_env E2E_LEMMY_PICTRS_CHAVE \
      "$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  fi
  for chave in DB_SENHA ADMIN_SENHA PICTRS_CHAVE; do
    if segredo_falta "$chave"; then
      erro ERR_PROVISIONAMENTO "a geração do segredo $chave falhou"
    fi
  done
  printf 'segredos da instância gerados no host e gravados no .env\n'
fi
DB_SENHA=$(le_env E2E_LEMMY_DB_SENHA)
ADMIN_SENHA=$(le_env E2E_LEMMY_ADMIN_SENHA)
PICTRS_CHAVE=$(le_env E2E_LEMMY_PICTRS_CHAVE)

# ----------------------------------------------------------------
# A config gerada: .config/config.hjson nasce do
# molde com os segredos substituídos;
# .config/docker.env carrega as credenciais do
# Postgres e .config/pictrs.env a chave do pictrs,
# na forma dos env_files do compose — os três fora
# de versionamento. Os modos divergem por desenho
# (ticket #120): o config.hjson é MONTADO :ro no
# backend e lido pelo processo dele (o uid 1000 da
# imagem), de outro dono — nasce 644, legível por
# outro dono (não carrega segredo que o próprio
# contêiner não receba), e o diretório .config, que
# é a própria montagem do diretório, fica pinado em
# 755; o docker.env e o pictrs.env, que o compose
# lê no host via env_file (não são montagem),
# seguem 600. Molde com marcador por substituir é
# morte nomeada: config pela metade não sobe em
# silêncio.
# ----------------------------------------------------------------

mkdir -p "$DIR/.config"
garante_modo "$DIR/.config" 755
sed -e "s/__DB_SENHA__/$DB_SENHA/g" \
  -e "s/__ADMIN_SENHA__/$ADMIN_SENHA/g" \
  -e "s/__PICTRS_CHAVE__/$PICTRS_CHAVE/g" \
  "$DIR/config.hjson.molde" >"$DIR/.config/config.hjson"
if grep -q '__' "$DIR/.config/config.hjson"; then
  erro ERR_PROVISIONAMENTO_CONFIG "a config gerada ainda carrega marcador por substituir (o molde divergiu dos segredos): config pela metade não sobe"
fi
garante_modo "$DIR/.config/config.hjson" 644
{
  printf 'POSTGRES_USER=lemmy\n'
  printf 'POSTGRES_PASSWORD=%s\n' "$DB_SENHA"
  printf 'POSTGRES_DB=lemmy\n'
} >"$DIR/.config/docker.env"
garante_modo "$DIR/.config/docker.env" 600
{
  printf 'PICTRS__SERVER__API_KEY=%s\n' "$PICTRS_CHAVE"
} >"$DIR/.config/pictrs.env"
garante_modo "$DIR/.config/pictrs.env" 600
printf 'config gerada do molde (.config/config.hjson modo 644 — montado no backend; .config/docker.env e .config/pictrs.env modo 600 — env_file no host)\n'

# ----------------------------------------------------------------
# Passo 2b: a validação do compose, com os env_files
# já gerados. É o único preflight cuja superfície (o
# compose real) lê artefatos que o próprio
# provisionamento gera: o compose declara env_file:
# .config/docker.env e .config/pictrs.env e o
# compose config resolve os env_files na validação —
# rodar antes da geração aborta "env file not found"
# com o compose válido (medido ao vivo na tentativa
# 1 da rodada viva do Misskey, ticket #116).
# Preflight que depende de artefato gerado roda
# DEPOIS da geração desse artefato; a morte segue
# nomeada ERR_PROVISIONAMENTO e segue antes de
# qualquer contêiner.
# ----------------------------------------------------------------

compose config -q >/dev/null 2>&1 \
  || erro ERR_PROVISIONAMENTO "compose inválido em $DIR/compose.yaml"

# ----------------------------------------------------------------
# Caddy e a CA deste harness (a raiz nasce assíncrona
# ao up: a extração é sob a espera nomeada LEMMY_CA,
# a lição do ticket #41)
# ----------------------------------------------------------------

compose up -d caddy >/dev/null \
  || erro ERR_PROVISIONAMENTO "o Caddy de tested.local não subiu"

extrai_ca() {
  compose cp \
    caddy:/data/caddy/pki/authorities/local/root.crt \
    "$DIR/.bancada/ca-raiz.crt" >/dev/null 2>&1
}
esperar LEMMY_CA extrai_ca "$ESPERA_TIMEOUT_BOOT" \
  >/dev/null \
  || erro ERR_PROVISIONAMENTO_CA "a raiz da CA interna do Caddy não apareceu em ${ESPERA_TIMEOUT_BOOT}s"
garante_modo "$DIR/.bancada" 755
garante_modo "$DIR/.bancada/ca-raiz.crt" 644
garante_modo "$ESTADO" 777
garante_modo "$TMP_EF" 777

# o bundle da fiação conjunta: a raiz deste harness
# e, quando o runner a passa, a raiz extra (a do
# GoToSocial) — é ele que o processo do backend
# valida (via SSL_CERT_FILE, a loja do sistema) e
# que a sonda usa como --cacert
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
  printf '%s\n' '# Gerado por servidores/lemmy/provisionar.sh — não editar.'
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
API_ERRO=""

api() {
  # api <metodo> <caminho> [corpo-json] [token]:
  # uma chamada na API REST do produto pela sonda,
  # com o JWT em Authorization: Bearer quando há
  # token (a forma que a linha 0.19.22 aceita).
  # Preenche API_COD, API_CORPO e API_ERRO (o
  # .error do produto, "" sem erro); quem chama
  # julga o código.
  local metodo=$1 caminho=$2 corpo=${3:-} token=${4:-}
  local resp
  if [ -n "$corpo" ]; then
    if [ -n "$token" ]; then
      resp=$(sonda -sS -X "$metodo" \
        -H 'Content-Type: application/json' \
        -H "Authorization: Bearer $token" \
        --data "$corpo" -w '|HTTP:%{http_code}' \
        "https://tested.local$caminho" 2>/dev/null) || {
        API_COD="000"
        API_CORPO=""
        API_ERRO=""
        return 1
      }
    else
      resp=$(sonda -sS -X "$metodo" \
        -H 'Content-Type: application/json' \
        --data "$corpo" -w '|HTTP:%{http_code}' \
        "https://tested.local$caminho" 2>/dev/null) || {
        API_COD="000"
        API_CORPO=""
        API_ERRO=""
        return 1
      }
    fi
  else
    if [ -n "$token" ]; then
      resp=$(sonda -sS -X "$metodo" \
        -H "Authorization: Bearer $token" \
        -w '|HTTP:%{http_code}' \
        "https://tested.local$caminho" 2>/dev/null) || {
        API_COD="000"
        API_CORPO=""
        API_ERRO=""
        return 1
      }
    else
      resp=$(sonda -sS -X "$metodo" \
        -w '|HTTP:%{http_code}' \
        "https://tested.local$caminho" 2>/dev/null) || {
        API_COD="000"
        API_CORPO=""
        API_ERRO=""
        return 1
      }
    fi
  fi
  API_COD=${resp##*|HTTP:}
  API_CORPO=${resp%|HTTP:*}
  API_ERRO=$(printf '%s' "$API_CORPO" \
    | jq -r '.error // ""' 2>/dev/null || true)
  return 0
}

trecho() {
  # trecho <corpo>: o corpo numa linha só,
  # cortado — o bastante pra causa ser legível
  # no log sem despejar o documento inteiro.
  printf '%s' "$1" | tr '\n' ' ' | head -c 200
}

# ----------------------------------------------------------------
# O preparo do volume do pictrs (a classe do ticket
# #122 — a irmã de gravação da régua de leitura do
# #120): o volume nomeado arquivos-pictrs nasce do
# daemon como root:root, e o processo do pictrs é o
# não-root da imagem pinada (uid 991:991, o USER
# pictrs do Dockerfile da tag), sem passo de
# entrypoint como root que acerte o volume — a
# primeira escrita em /mnt (o upload de mídia)
# morreria EACCES. O one-off prepara (o molde do
# archelon, ticket #49) acerta o DONO do volume pro
# uid do processo, pelo compose run, ANTES de a
# composição subir; a falha dele é morte nomeada do
# provisionamento. Só o dono se acerta: o modo e os
# demais caminhos ficam intocados. (O volume do
# banco não entra nesta classe: a imagem do
# Postgres tem entrypoint como root que acerta o
# próprio volume.)
# ----------------------------------------------------------------

compose --profile prepara run --rm --no-deps prepara \
  >/dev/null \
  || erro ERR_PROVISIONAMENTO "o preparo do volume do pictrs falhou (o dono de /mnt pro uid 991, o processo do pictrs)"
printf 'volume do pictrs preparado: o dono de /mnt acertado pro uid do processo (991)\n'

# ----------------------------------------------------------------
# A composição inteira e a espera do boot (a janela
# dos SUTs pesados: LEMMY_BOOT sobre o orçamento de
# E2E_TIMEOUT_BOOT, padrão 600 aqui) — o boot é
# confirmado pelo GET /api/v3/site respondendo 200
# pela sonda: servir a API é ter migrado o banco e
# ter lido a config, incluindo o bloco setup da
# primeira subida — afirmar é a sonda passar, não
# presumir.
# ----------------------------------------------------------------

compose up -d >/dev/null \
  || erro ERR_PROVISIONAMENTO "a composição do Lemmy não subiu"

sonda_boot() {
  [ "$(sonda_http https://tested.local/api/v3/site)" = "200" ]
}
esperar LEMMY_BOOT sonda_boot "$ESPERA_TIMEOUT_BOOT" \
  >/dev/null \
  || erro ERR_PROVISIONAMENTO "o Lemmy não respondeu GET /api/v3/site em ${ESPERA_TIMEOUT_BOOT}s"

# ----------------------------------------------------------------
# O admin, pelo LOGIN: a conta raiz nasce do bloco
# setup da config na primeira subida do backend (o
# bypass oficial do wizard: sem UI), e o login com
# a senha do .env devolve o JWT dela — por corrida,
# nunca persistido. Login recusado é morte nomeada:
# o admin não nasceu do setup, e nada mais se
# corrige sem ele.
# ----------------------------------------------------------------

api POST /api/v3/user/login "$(jq -cn \
  --arg u raiz --arg p "$ADMIN_SENHA" \
  '{username_or_email: $u, password: $p}')" \
  || erro ERR_PROVISIONAMENTO "o login do admin falhou (transporte)"
TOKEN_ADMIN=$(printf '%s' "$API_CORPO" | jq -r '.jwt // ""')
if [ "$API_COD" != "200" ] || [ -z "$TOKEN_ADMIN" ] \
  || [ "$TOKEN_ADMIN" = "null" ]; then
  erro ERR_PROVISIONAMENTO "o login do admin devolveu HTTP $API_COD (erro do produto: ${API_ERRO:-nenhum}): a conta do bloco setup não entrou — o admin não nasceu da config"
fi
printf 'admin dentro pelo login (a conta do bloco setup da config)\n'

# ----------------------------------------------------------------
# A guarda central do R1 — as duas chaves corrigidas
# e LIDAS DE VOLTA (na forma que a fonte da tag
# impôs ao mapa): a TERCEIRA chave (o fetch
# assinado, ticket #141) também nasce contra a
# bancada e tem o passo próprio logo depois desta
# leitura de volta — ela não é campo do EditSite.
# O site nasce com
# federation_enabled == false e
# registration_mode == RequireApplication, os dois
# como ESTADO DO SITE (o LocalSite), não como
# config — esquecer qualquer uma nasce como rodada
# muda ou bia presa em fila de aprovação, sem erro
# óbvio. A correção é pelo EditSite com o JWT do
# admin — PUT /api/v3/site com o objeto COMPLETO
# do formulário projetado do site lido (o POST
# desta rota é o CreateSite, cujo name é
# obrigatório: foi ele que a tentativa 1 da
# rodada viva mediu, HTTP 400 missing field
# `name` — a correção do ticket #136, desenhada
# em docs/lemmy.md) —, e a leitura de
# volta é pelo GET /api/v3/site: federação fora de
# true é ERR_PROVISIONAMENTO_FEDERACAO; modo fora
# de Open, verificação de e-mail ligada ou captcha
# ligado (os outros dois muros do registro sem UI)
# é ERR_PROVISIONAMENTO_REGISTRO. Corrigir sem ler
# de volta é presumir — a classe de defeito que
# esta bancada mais paga.
# ----------------------------------------------------------------

site_local() {
  # site_local <campo-jq>: lê o campo do local_site
  # do GET /api/v3/site corrente (a leitura é
  # pública; quem julga é quem chama).
  api GET /api/v3/site "" "" \
    || erro ERR_PROVISIONAMENTO_FEDERACAO "o GET /api/v3/site falhou (transporte): a leitura de volta do site não aconteceu"
  if [ "$API_COD" != "200" ]; then
    erro ERR_PROVISIONAMENTO_FEDERACAO "o GET /api/v3/site devolveu HTTP $API_COD: $(trecho "$API_CORPO")"
  fi
  printf '%s' "$API_CORPO" \
    | jq -r ".site_view.local_site.$1"
}

site_corpo_edicao() {
  # site_corpo_edicao: o corpo do EditSite — o
  # objeto COMPLETO do formulário (os 44 campos
  # da struct da tag, crates/api_common/src/
  # site.rs), projetado do GET /api/v3/site
  # corrente, com as duas chaves do R1 aplicadas
  # por cima. Os campos saem de onde a leitura os
  # expõe: os do site, os do local_site, os
  # rate_limit_* do local_site_rate_limit e o
  # discussion_languages da resposta. Os que a
  # leitura não expõe na forma do formulário
  # (allowed_instances, blocked_instances,
  # blocked_urls, taglines) vão PRESENTES como
  # null: no formulário, null é "sem mudança" —
  # é campo ausente que a desserialização
  # recusa (a forma medida no CreateSite, o POST
  # desta rota, na tentativa 1: docs/lemmy.md,
  # ticket #136). Devolve 1 sem corpo se a
  # leitura falhar; quem chama morre nomeado.
  api GET /api/v3/site "" "" || return 1
  [ "$API_COD" = "200" ] || return 1
  printf '%s' "$API_CORPO" | jq -c '
    {name: .site_view.site.name,
     sidebar: .site_view.site.sidebar,
     description: .site_view.site.description,
     icon: .site_view.site.icon,
     banner: .site_view.site.banner,
     enable_downvotes: .site_view.local_site.enable_downvotes,
     enable_nsfw: .site_view.local_site.enable_nsfw,
     community_creation_admin_only: .site_view.local_site.community_creation_admin_only,
     require_email_verification: .site_view.local_site.require_email_verification,
     application_question: .site_view.local_site.application_question,
     private_instance: .site_view.local_site.private_instance,
     default_theme: .site_view.local_site.default_theme,
     default_post_listing_type: .site_view.local_site.default_post_listing_type,
     default_sort_type: .site_view.local_site.default_sort_type,
     legal_information: .site_view.local_site.legal_information,
     application_email_admins: .site_view.local_site.application_email_admins,
     hide_modlog_mod_names: .site_view.local_site.hide_modlog_mod_names,
     discussion_languages: .discussion_languages,
     slur_filter_regex: .site_view.local_site.slur_filter_regex,
     actor_name_max_length: .site_view.local_site.actor_name_max_length,
     rate_limit_message: .site_view.local_site_rate_limit.message,
     rate_limit_message_per_second: .site_view.local_site_rate_limit.message_per_second,
     rate_limit_post: .site_view.local_site_rate_limit.post,
     rate_limit_post_per_second: .site_view.local_site_rate_limit.post_per_second,
     rate_limit_register: .site_view.local_site_rate_limit.register,
     rate_limit_register_per_second: .site_view.local_site_rate_limit.register_per_second,
     rate_limit_image: .site_view.local_site_rate_limit.image,
     rate_limit_image_per_second: .site_view.local_site_rate_limit.image_per_second,
     rate_limit_comment: .site_view.local_site_rate_limit.comment,
     rate_limit_comment_per_second: .site_view.local_site_rate_limit.comment_per_second,
     rate_limit_search: .site_view.local_site_rate_limit.search,
     rate_limit_search_per_second: .site_view.local_site_rate_limit.search_per_second,
     federation_enabled: true,
     federation_debug: .site_view.local_site.federation_debug,
     captcha_enabled: .site_view.local_site.captcha_enabled,
     captcha_difficulty: .site_view.local_site.captcha_difficulty,
     allowed_instances: null,
     blocked_instances: null,
     blocked_urls: null,
     taglines: null,
     registration_mode: "Open",
     reports_email_admins: .site_view.local_site.reports_email_admins,
     content_warning: .site_view.site.content_warning,
     default_post_listing_mode: .site_view.local_site.default_post_listing_mode}'
}

FEDERACAO=$(site_local federation_enabled)
MODO_REGISTRO=$(site_local registration_mode)
if [ "$FEDERACAO" != "true" ] \
  || [ "$MODO_REGISTRO" != "Open" ]; then
  CORPO_EDICAO=$(site_corpo_edicao)
  [ -n "$CORPO_EDICAO" ] \
    || erro ERR_PROVISIONAMENTO_FEDERACAO "o objeto do EditSite não foi montado: a leitura do site corrente falhou"
  api PUT /api/v3/site "$CORPO_EDICAO" "$TOKEN_ADMIN" \
    || erro ERR_PROVISIONAMENTO_FEDERACAO "o EditSite falhou (transporte): as chaves do site não foram corrigidas"
  if [ "$API_COD" != "200" ]; then
    erro ERR_PROVISIONAMENTO_FEDERACAO "o EditSite devolveu HTTP $API_COD (erro do produto: ${API_ERRO:-nenhum}): $(trecho "$API_CORPO")"
  fi
  printf 'as chaves do site corrigidas pelo EditSite (federation_enabled=true, registration_mode=Open)\n'
fi
FEDERACAO=$(site_local federation_enabled)
if [ "$FEDERACAO" != "true" ]; then
  erro ERR_PROVISIONAMENTO_FEDERACAO "a federação não leu de volta true (o /api/v3/site diz federation_enabled='${FEDERACAO:-ausente}'): ligar sem ler de volta é presumir — a guarda do R1 do mapa do #126"
fi
MODO_REGISTRO=$(site_local registration_mode)
EMAIL_VERIF=$(site_local require_email_verification)
CAPTCHA=$(site_local captcha_enabled)
if [ "$MODO_REGISTRO" != "Open" ] \
  || [ "$EMAIL_VERIF" != "false" ] \
  || [ "$CAPTCHA" != "false" ]; then
  erro ERR_PROVISIONAMENTO_REGISTRO "o registro sem UI não está aberto (o /api/v3/site diz registration_mode='${MODO_REGISTRO:-ausente}', require_email_verification='${EMAIL_VERIF:-ausente}', captcha_enabled='${CAPTCHA:-ausente}'): a bia nasceria presa em aprovação, verificação ou captcha que a coreografia não atravessa"
fi
printf 'federação ligada e registro aberto, lidos de volta pelo /api/v3/site (a guarda do R1)\n'

# ----------------------------------------------------------------
# A TERCEIRA CHAVE DO R1 — o fetch assinado
# (federation_signed_fetch), na forma que a fonte
# da tag impôs (ticket #141; o desenho e as
# citações em docs/lemmy.md, § «A correção da
# assinatura do fetch»): o fetcher da crate pinada
# assina os fetches de resolução (a desreferência
# e o WebFinger) quando a config carrega o ator de
# assinatura, e o Lemmy o liga NA PARTIDA, com o
# ator do site, quando o estado do site o diz. A
# chave nasce false (a migração
# apub-signed-fetch) e NÃO tem setter de API nem
# de config nesta versão: o EditSite nem tem o
# campo — mandá-lo no corpo seria ignorado em
# silêncio pela desserialização. O canal é o
# estado persistido do site, no banco DA PRÓPRIA
# composição: a gravação pelo psql (a senha é a
# que o harness gera e guarda no .env; vai como
# ambiente do exec, nunca impressa nem no
# comando), o RESTART do backend (a config de
# federação é montada na partida — gravar sem
# reiniciar é a meia-correção: o estado diz true
# e o fetch segue sem assinatura) e a LEITURA DE
# VOLTA pelo GET /api/v3/site, a mesma das irmãs.
# O JWT do admin sobrevive ao restart: o segredo
# dele é uma linha da tabela secret do próprio
# banco (a fonte, de novo). Fora de true na
# leitura, a morte é ERR_PROVISIONAMENTO_FEDERACAO
# nomeada. E a distinção que separa este passo do
# improviso vedado no cabeçalho: lá a vedação é
# RECUPERAR conta/token por fora da API
# (inventar estado que o produto não modela);
# aqui a escrita aciona o interruptor que o
# produto modela, documenta e consome, na
# persistência dele, sobre a composição que é do
# harness — quem assina é o produto, com a chave
# dele, pelo caminho dele. Já true na primeira
# leitura, nada se grava nem se reinicia: a
# partida que vale é a que leu o estado
# persistido, e toda partida desta composição o
# lê (a idempotência da chave).
# ----------------------------------------------------------------

ASSINACAO=$(site_local federation_signed_fetch)
if [ "$ASSINACAO" != "true" ]; then
  compose exec -T -e PGPASSWORD="$DB_SENHA" db \
    psql -U lemmy -d lemmy -tAc \
    "UPDATE local_site SET federation_signed_fetch = true" \
    >/dev/null \
    || erro ERR_PROVISIONAMENTO_FEDERACAO "a gravação do federation_signed_fetch no banco da composição falhou (o exec do psql): a terceira chave do R1 não foi gravada"
  compose restart lemmy >/dev/null \
    || erro ERR_PROVISIONAMENTO_FEDERACAO "o restart do backend depois da gravação da terceira chave falhou: a partida que lê a chave não aconteceu"
  esperar LEMMY_BOOT sonda_boot "$ESPERA_TIMEOUT_BOOT" \
    >/dev/null \
    || erro ERR_PROVISIONAMENTO_FEDERACAO "o backend não voltou do restart da terceira chave em ${ESPERA_TIMEOUT_BOOT}s: a partida que lê a chave não se afirmou"
  printf 'terceira chave gravada no estado do site e o backend reiniciado (a partida que a lê)\n'
fi
ASSINACAO=$(site_local federation_signed_fetch)
if [ "$ASSINACAO" != "true" ]; then
  erro ERR_PROVISIONAMENTO_FEDERACAO "o fetch assinado não leu de volta true (o /api/v3/site diz federation_signed_fetch='${ASSINACAO:-ausente}'): sem ele, a resolução sai sem assinatura e morre no Authorized Fetch da contraparte (o HTTP 401 da tentativa 4) — a guarda do R1 do mapa do #126, na forma do ticket #141"
fi
printf 'fetch assinado ligado e lido de volta (federation_signed_fetch=true — a terceira chave do R1)\n'

# ----------------------------------------------------------------
# A comunidade fixa da rodada: bancada@tested.local,
# criada pelo admin se a leitura por nome a não
# achar, e LIDA DE VOLTA — ela tem que existir com
# posting_restricted_to_mods == false (a bia posta
# nela como membro comum; comunidade restrita a
# moderadores é ERR_PROVISIONAMENTO_COMUNIDADE
# nomeado). A comunidade é configuração fixa do
# harness — como uma sala fixa —, não uma segunda
# usuária: as ações do driver seguem sendo da bia;
# é a comunidade que assina a distribuição do que
# ela faz.
# ----------------------------------------------------------------

api GET "/api/v3/community?name=bancada" "" "$TOKEN_ADMIN" \
  || erro ERR_PROVISIONAMENTO_COMUNIDADE "a leitura da comunidade bancada falhou (transporte)"
if [ "$API_COD" = "404" ]; then
  api POST /api/v3/community "$(jq -cn \
    '{name: "bancada", title: "Bancada"}')" \
    "$TOKEN_ADMIN" \
    || erro ERR_PROVISIONAMENTO_COMUNIDADE "a criação da comunidade bancada falhou (transporte)"
  if [ "$API_COD" != "200" ]; then
    erro ERR_PROVISIONAMENTO_COMUNIDADE "a criação da comunidade bancada devolveu HTTP $API_COD (erro do produto: ${API_ERRO:-nenhum}): $(trecho "$API_CORPO")"
  fi
  printf 'comunidade bancada criada pelo admin\n'
  api GET "/api/v3/community?name=bancada" "" "$TOKEN_ADMIN" \
    || erro ERR_PROVISIONAMENTO_COMUNIDADE "a leitura de volta da comunidade bancada falhou (transporte)"
fi
if [ "$API_COD" != "200" ]; then
  erro ERR_PROVISIONAMENTO_COMUNIDADE "a leitura da comunidade bancada devolveu HTTP $API_COD (erro do produto: ${API_ERRO:-nenhum})"
fi
RESTRITA=$(printf '%s' "$API_CORPO" | jq -r \
  '.community_view.community.posting_restricted_to_mods')
if [ "$RESTRITA" != "false" ]; then
  erro ERR_PROVISIONAMENTO_COMUNIDADE "a comunidade bancada não está aberta a membros (o produto diz posting_restricted_to_mods=$RESTRITA): a bia não postaria nela como membro comum"
fi
printf 'comunidade bancada afirmada (posting_restricted_to_mods=false, lida de volta)\n'

# ----------------------------------------------------------------
# A bia, pelo REGISTRO PÚBLICO: com o modo aberto
# afirmado acima, o POST /api/v3/user/register
# devolve o JWT dela NA RESPOSTA (o token sem dança
# deste produto). JWT nulo na resposta é o modo
# errado denunciado pelo próprio registro
# (registration_created) — morte
# ERR_PROVISIONAMENTO_REGISTRO, nunca um improviso.
# E a fragilidade é a do molde: não há superfície
# oficial de recuperação — JWT do .env morto com a
# conta já existente é ERR_PROVISIONAMENTO_TOKEN
# nomeado (a senha foi descartada por desenho); a
# saída é derrubar os volumes e provisionar do
# zero. JWT válido no .env dispensa o registro (a
# segunda corrida é idempotente — a validade é
# afirmada pelo my_user do /api/v3/site com o
# próprio token).
# ----------------------------------------------------------------

token_valido() {
  # token_valido <token>: 0 se ele autentica (o
  # /api/v3/site com o token devolve my_user).
  local tok=$1
  [ -n "$tok" ] || return 1
  api GET /api/v3/site "" "$tok" || return 1
  [ "$API_COD" = "200" ] \
    && [ "$(printf '%s' "$API_CORPO" \
      | jq -r '.my_user // "" | type')" = "object" ]
}

if token_valido "$TOKEN"; then
  printf 'token da bia reaproveitado (ainda autentica)\n'
else
  if [ -n "$TOKEN" ]; then
    erro ERR_PROVISIONAMENTO_TOKEN "o JWT da bia no .env não autentica e a conta já existe: a senha dela foi descartada por desenho e o produto não tem superfície oficial de recuperação; derrube os volumes e provisione do zero"
  fi
  SENHA_BIA=$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')
  api POST /api/v3/user/register "$(jq -cn \
    --arg u bia --arg p "$SENHA_BIA" \
    '{username: $u, password: $p, password_verify: $p}')" \
    || erro ERR_PROVISIONAMENTO_REGISTRO "o register da bia falhou (transporte)"
  NOVO_TOKEN=$(printf '%s' "$API_CORPO" | jq -r '.jwt // ""')
  if [ "$API_ERRO" = "username_already_exists" ]; then
    erro ERR_PROVISIONAMENTO_TOKEN "a conta bia já existe e o JWT dela não está no .env: a senha foi descartada por desenho e o produto não tem superfície oficial de recuperação; derrube os volumes e provisione do zero"
  fi
  if [ "$API_COD" != "200" ] || [ -z "$NOVO_TOKEN" ] \
    || [ "$NOVO_TOKEN" = "null" ]; then
    erro ERR_PROVISIONAMENTO_REGISTRO "o register da bia devolveu HTTP $API_COD sem JWT (erro do produto: ${API_ERRO:-nenhum}, registration_created: $(printf '%s' "$API_CORPO" | jq -r '.registration_created // ""')): com o modo aberto afirmado, JWT nulo é o modo errado denunciado pelo próprio registro"
  fi
  TOKEN=$NOVO_TOKEN
  grava_env E2E_LEMMY_TOKEN "$TOKEN"
  printf 'conta criada pelo register: bia (o JWT pousou no .env; a senha serviu à chamada e foi descartada)\n'
fi

# ----------------------------------------------------------------
# As verificações nomeadas das superfícies públicas
# — dos DOIS atores: a bia (Person) e a comunidade
# (Group). É a comunidade que distribui: sem o ator
# Group servido com publicKey, a rodada não tem
# quem assine.
# ----------------------------------------------------------------

# As sondas deste bloco IMPRIMEM o observado —
# código HTTP e trecho do corpo, a cada sondagem,
# e a evidência no sucesso (ticket #77): espera que
# expira nomeia a última resposta real da sonda,
# nunca vazio.
WF_BIA="https://tested.local/.well-known/webfinger?resource=acct:bia@tested.local"
WF_COM="https://tested.local/.well-known/webfinger?resource=acct:bancada@tested.local"

WF_ALVO=""
WF_HANDLE=""
webfinger_ok() {
  # webfinger_ok: o WebFinger de WF_HANDLE (a URL
  # em WF_ALVO) respondendo 200 com o subject dele
  # — sonda sem argumentos, na assinatura do
  # esperar da lib (nome, sonda, timeout).
  local resp corpo cod
  resp=$(sonda -w '|HTTP:%{http_code}' \
    "$WF_ALVO" 2>/dev/null) || {
    printf 'webfinger de %s: a sonda falhou no transporte\n' "$WF_HANDLE"
    return 1
  }
  cod=${resp##*|HTTP:}
  corpo=${resp%|HTTP:*}
  if [ "$cod" = "200" ] \
    && printf '%s' "$corpo" | grep -q "acct:$WF_HANDLE"; then
    printf 'webfinger de %s servido (HTTP 200): %s\n' \
      "$WF_HANDLE" "$(printf '%s' "$corpo" \
        | jq -r '.subject // ""' 2>/dev/null)"
    return 0
  fi
  printf 'webfinger de %s ainda não: HTTP %s, corpo: %s\n' \
    "$WF_HANDLE" "$cod" "$(trecho "$corpo")"
  return 1
}

ATOR_ALVO=""
ATOR_ROTULO=""
ator_ok() {
  # ator_ok: o ator em ATOR_ALVO respondendo 200
  # com publicKey — sonda sem argumentos, como o
  # webfinger_ok.
  local resp corpo cod
  resp=$(sonda -H 'Accept: application/activity+json' \
    -w '|HTTP:%{http_code}' "$ATOR_ALVO" \
    2>/dev/null) || {
    printf 'ator %s: a sonda falhou no transporte\n' "$ATOR_ROTULO"
    return 1
  }
  cod=${resp##*|HTTP:}
  corpo=${resp%|HTTP:*}
  if [ "$cod" = "200" ] \
    && printf '%s' "$corpo" | grep -q 'publicKey'; then
    printf 'ator %s servido com publicKey (HTTP 200): %s\n' \
      "$ATOR_ROTULO" "$(printf '%s' "$corpo" \
        | jq -r '.publicKey.id // .id // ""' \
          2>/dev/null)"
    return 0
  fi
  printf 'ator %s ainda não: HTTP %s, corpo: %s\n' \
    "$ATOR_ROTULO" "$cod" "$(trecho "$corpo")"
  return 1
}

WF_ALVO=$WF_BIA
WF_HANDLE="bia@tested.local"
esperar LEMMY_WEBFINGER webfinger_ok \
  "$ESPERA_TIMEOUT_PROPAGACAO" >/dev/null \
  || erro ERR_PROVISIONAMENTO "o WebFinger da bia não confirmou em ${ESPERA_TIMEOUT_PROPAGACAO}s"

ATOR_BIA_URL=$(sonda "$WF_BIA" 2>/dev/null \
  | jq -r '.links[] | select(.rel == "self") | .href // ""' \
    2>/dev/null || true)
if [ -z "$ATOR_BIA_URL" ]; then
  erro ERR_PROVISIONAMENTO "o WebFinger da bia não traz o link self do ator"
fi
ATOR_ALVO=$ATOR_BIA_URL
ATOR_ROTULO="da bia"
esperar LEMMY_ATOR ator_ok \
  "$ESPERA_TIMEOUT_PROPAGACAO" >/dev/null \
  || erro ERR_PROVISIONAMENTO "o ator da bia ($ATOR_BIA_URL) não confirmou com publicKey em ${ESPERA_TIMEOUT_PROPAGACAO}s"

OUTBOX_URL=$(sonda -H 'Accept: application/activity+json' \
  "$ATOR_BIA_URL" 2>/dev/null \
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
esperar LEMMY_OUTBOX outbox_ok \
  "$ESPERA_TIMEOUT_PROPAGACAO" >/dev/null \
  || erro ERR_PROVISIONAMENTO "a outbox da bia ($OUTBOX_URL) não respondeu 200 em ${ESPERA_TIMEOUT_PROPAGACAO}s"

WF_ALVO=$WF_COM
WF_HANDLE="bancada@tested.local"
esperar LEMMY_WEBFINGER_COMUNIDADE webfinger_ok \
  "$ESPERA_TIMEOUT_PROPAGACAO" >/dev/null \
  || erro ERR_PROVISIONAMENTO "o WebFinger da comunidade não confirmou em ${ESPERA_TIMEOUT_PROPAGACAO}s"

ATOR_COM_URL=$(sonda "$WF_COM" 2>/dev/null \
  | jq -r '.links[] | select(.rel == "self") | .href // ""' \
    2>/dev/null || true)
if [ -z "$ATOR_COM_URL" ]; then
  erro ERR_PROVISIONAMENTO "o WebFinger da comunidade não traz o link self do ator"
fi
ATOR_ALVO=$ATOR_COM_URL
ATOR_ROTULO="da comunidade"
esperar LEMMY_ATOR_COMUNIDADE ator_ok \
  "$ESPERA_TIMEOUT_PROPAGACAO" >/dev/null \
  || erro ERR_PROVISIONAMENTO "o ator da comunidade ($ATOR_COM_URL) não confirmou com publicKey em ${ESPERA_TIMEOUT_PROPAGACAO}s"
TIPO_COM=$(sonda -H 'Accept: application/activity+json' \
  "$ATOR_COM_URL" 2>/dev/null \
  | jq -r '.type // ""' 2>/dev/null || true)
if [ "$TIPO_COM" != "Group" ]; then
  erro ERR_PROVISIONAMENTO "o ator da comunidade não é um Group (o produto diz type='${TIPO_COM:-ausente}'): quem distribui nesta bancada é o ator Group da comunidade (FEP-1b12)"
fi
printf 'os dois atores afirmados: a bia (Person) e a comunidade (Group), com publicKey\n'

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
# afirmação não roda. A afirmação se faz pela
# superfície comum: a RESOLUÇÃO da alice pelo
# caminho do driver (o GET /api/v3/resolve_object
# com a URL do ator dela no q da query, com o JWT
# da bia — a rota é só GET na tabela de rotas da
# tag; o POST que esta chamada fazia respondeu
# HTTP 405 ao vivo, tentativa 3, ticket #139), que
# exercita a federação de saída de ponta a ponta
# (DNS, TLS com a CA da bancada, a busca do ator e
# a resposta). Falha — inclusive o erro nomeado do
# produto, couldnt_find_object — imprime o
# diagnóstico e morre ERR_PROVISIONAMENTO_FEDERACAO:
# afirmar é exercitar e julgar o resultado
# nomeado, nunca presumir do boot.
# ----------------------------------------------------------------

afirma_federacao() {
  # afirma_federacao: resolve a alice pelo
  # resolve_object e julga a resposta — 200 é a
  # federação de saída exercitada; fora dele, o
  # observado é impresso ANTES da morte (é ele que
  # o pacote da rodada carrega).
  api GET "/api/v3/resolve_object?q=$(jq -rn \
    --arg q 'https://probe.local/users/alice' \
    '$q | @uri')" "" "$TOKEN" || true
  if [ "$API_COD" != "200" ]; then
    printf 'resolve_object de alice@probe.local: HTTP %s, corpo: %s\n' \
      "$API_COD" "$(trecho "$API_CORPO")" >&2
    erro ERR_PROVISIONAMENTO_FEDERACAO "a federação de saída não se afirmou: a resolução da alice (resolve_object, o caminho do driver) devolveu HTTP $API_COD — a saída impressa acima é o diagnóstico (o erro nomeado do produto mora nela)"
  fi
  printf 'federação de saída afirmada pela resolução da alice (resolve_object com a URL do ator dela)\n'
}

if [ -n "$CA_EXTRA" ]; then
  # a colheita primeiro (#106): a afirmação exercita
  # a desreferência do par pra cá, e é a entrega da
  # confiança que a torna possível — afirmar antes
  # dela é a tentativa 9 do Pixelfed
  entrega_confianca_ao_par
  afirma_federacao
fi

printf 'PROVISIONAMENTO LEMMY: VERDE (bia@tested.local, Lemmy %s)\n' \
  "$VERSAO"
