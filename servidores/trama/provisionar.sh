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
#      (ERR_PROVISIONAMENTO_REDE). O nome da rede é
#      canônico e conferido dos dois lados (correção do
#      ticket #37): bancada-gotosocial_bancada, o nome
#      que o projeto bancada-gotosocial do dono cria —
#      a primeira versão deste harness declarava
#      e2e-gotosocial_bancada, nome que nunca existiu ao
#      vivo, e a preparação da rodada inaugural
#      (tulipa-infra#378) morreu nele. Este preflight
#      confere o nome que o compose DESTE harness
#      declara contra a constante antes de qualquer up;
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
#      rede internal, ticket #22): /healthz respondendo.
#      O wrapper que fala com a sonda tem paridade
#      funcional com o do GoToSocial (correção do ticket
#      #37; o da primeira versão era pobre: sem profile,
#      sem montagens, CA errada): --profile sonda,
#      -T --no-deps, montagens de identidade de caminho
#      (.bancada em /ca, a raiz do repo, o tmp efêmero e
#      o diretório de estado — os dois últimos criados
#      AQUI, com o modo conferido, na régua do #24: é no
#      estado que o driver grava -D/-o das chamadas, e
#      montagem nascida do daemon seria root:root) e o
#      TLS validado pelo BUNDLE da fiação conjunta
#      (/ca/ca-bundle.crt), porque este lado também
#      consulta https://probe.local;
#   4. a identidade: se o WebFinger ainda não responde,
#      roda o trama-identity setup pela CLI (a senha vai
#      por -e, nunca por argumento) e espera o ator
#      público com a chave; o caminho da CLI dentro do
#      contêiner é o que o Dockerfile do Trama instala
#      (/usr/local/bin/trama-identity, conferido no
#      commit pinado — a primeira versão presumia
#      /app/trama-identity, que não existe na imagem;
#      a suíte guarda a conferência na fixture
#      tests/fixtures/layout-trama.txt, ticket #39);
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
# E2E_TRAMA_DRIVER, quando aponta pro driver do Trama
# dentro de um checkout completo, é a âncora da árvore
# do instrumento (lib/) quando este harness é copiado
# pra fora dela — o mundo do runner (ticket #41).
#
# Saída: 0 com "PROVISIONAMENTO TRAMA: VERDE"; 2 com
# ERR_PROVISIONAMENTO_* nomeado na primeira linha do
# stderr; 1 em falha sem nome próprio (a saída do
# comando que falhou acompanha).

set -u

DIR=${E2E_TRAMA_DIRETORIO:-$(cd "$(dirname "$0")" && pwd)}
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
# a raiz da árvore do instrumento (lib/esperar.sh e a
# montagem da raiz no wrapper): pelo caminho do
# script, quando ele mora no checkout
# (servidores/trama → ../..); quando o harness é
# COPIADO pra fora da árvore — o mundo do runner,
# que copia os dois harnesses pra área da rodada —
# a âncora é o driver dentro de um checkout
# completo, via E2E_TRAMA_DRIVER: o mesmo desenho
# do harness do GoToSocial com E2E_GTS_DRIVER.
if [ -n "${E2E_TRAMA_DRIVER:-}" ]; then
  RAIZ=$(cd "$(dirname "$E2E_TRAMA_DRIVER")/../.." 2>/dev/null && pwd || true)
else
  RAIZ=$(cd "$SCRIPT_DIR/../.." 2>/dev/null && pwd || true)
fi
ENV_ARQ=$DIR/.env
BANCADA_DIR=$DIR/.bancada
CA=$BANCADA_DIR/ca-raiz.crt
BUNDLE=$BANCADA_DIR/ca-bundle.crt
WRAPPER=$BANCADA_DIR/curl-bancada.sh
RUN_ID=${E2E_RUN_ID:-provisionamento}

# o tmp efêmero e o diretório de estado que o wrapper
# monta na sonda (paridade com o harness do GoToSocial,
# ticket #37): nascem AQUI, como quem roda o script,
# com o modo garantido e conferido (a régua do ticket
# #24 — a sonda roda como uid 100 e escreve o corpo e
# os -D/-o do driver nesses caminhos; montagem de
# caminho inexistente nasceria do daemon como root:root
# e o driver não escreveria o estado)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
ESTADO_DIR=${E2E_TRAMA_ESTADO:-${TMPDIR:-/tmp}/e2e-trama-$RUN_ID}

TIMEOUT_BOOT=${E2E_TIMEOUT_BOOT:-120}
TIMEOUT_PROPAGACAO=${E2E_TIMEOUT_PROPAGACAO:-60}
export E2E_ESPERA_INTERVALO=${E2E_ESPERA_INTERVALO:-2}

erro() {
  printf '%s: %s\n' "$1" "$2" >&2
  exit 2
}

passo() { printf '== %s ==\n' "$1"; }

# a lib de esperas é da árvore do instrumento: sem
# ela, a morte é nomeada AQUI, no começo — a fonte
# falhando em silêncio virava `esperar: command not
# found` no meio do provisionamento, e as esperas
# sem guarda nem percebiam (quem expôs foi a
# correção do TRAMA_CA do ticket #41: a primeira
# espera COM guarda deste script, que cobrou a
# função que não existia no mundo do runner).
[ -n "$RAIZ" ] && [ -f "$RAIZ/lib/esperar.sh" ] \
  || erro ERR_PROVISIONAMENTO_ARVORE \
    "não achei lib/esperar.sh a partir de ${RAIZ:-<desconhecida>} — o provisionamento precisa da árvore do instrumento: rode do checkout, ou aponte E2E_TRAMA_DRIVER pro driver dentro de um checkout completo"

# shellcheck source=../../lib/esperar.sh
. "$RAIZ/lib/esperar.sh"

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

# garante_modo <caminho> <modo>: a régua do ticket #24
# — caminho que outro uid precisa ler/escrever nasce
# com o modo conferido por stat, e divergência é erro
# nomeado. Vale pra arquivo E pra diretório (correção
# do ticket #37: a primeira versão só agia sobre
# arquivo regular e devolvia 0 em silêncio pra
# diretório — o tmp e o estado do wrapper teriam
# nascido com o modo do umask, e a sonda (uid 100) não
# escreveria neles).
garante_modo() {
  local arq=$1 modo=$2 atual
  [ -e "$arq" ] || return 0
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
# o nome canônico da rede (ticket #37): quem a cria é o
# dono — o projeto bancada-gotosocial do harness do
# GoToSocial — e o nome que ESTE compose declara como
# externa tem que ser o dele, conferido aqui, antes do
# up (a régua do #33, agora nos dois lados: divergência
# morre nomeada no preflight, nunca no meio da rodada)
REDE_CANONICA=bancada-gotosocial_bancada
REDE_DECLARADA=$(sed -n 's/^[[:space:]][[:space:]]*name:[[:space:]]*//p' \
  "$DIR/compose.yaml" | tail -n 1 | tr -d '"[:space:]')
[ "$REDE_DECLARADA" = "$REDE_CANONICA" ] \
  || erro ERR_PROVISIONAMENTO_REDE \
    "o compose deste harness declara a rede externa como ${REDE_DECLARADA:-<ausente>}, mas a rede canônica da bancada é $REDE_CANONICA (quem a cria é o harness do GoToSocial, projeto bancada-gotosocial — ticket #37)"
docker network inspect "$REDE_CANONICA" >/dev/null 2>&1 \
  || erro ERR_PROVISIONAMENTO_REDE \
    "a rede selada $REDE_CANONICA não existe: o harness do GoToSocial sobe primeiro (ele é o dono da rede)"
"${COMPOSE[@]}" config -q \
  || erro ERR_PROVISIONAMENTO_CONFIG \
    "o compose do harness não valida (docker compose config -q)"

# ----------------------------------------------------------------
# 1. Sobe (sem porta publicada)
# ----------------------------------------------------------------

mkdir -p "$BANCADA_DIR"
# o tmp e o estado que o wrapper monta nascem antes de
# qualquer chamada da sonda, com o modo conferido
# (régua do #24, no molde do harness do GoToSocial)
garante_modo "$TMP" 777
mkdir -p "$ESTADO_DIR" \
  || erro ERR_PROVISIONAMENTO_PERMISSAO \
    "não criei o diretório de estado $ESTADO_DIR — ele tem que nascer do provisionamento, nunca do daemon"
garante_modo "$ESTADO_DIR" 777
: >"$BUNDLE"
passo "TRAMA_SOBE"
"${COMPOSE[@]}" up -d --build \
  || erro ERR_PROVISIONAMENTO_SUBIDA \
    "docker compose up -d --build falhou no harness do Trama"

# ----------------------------------------------------------------
# 2. A CA deste harness e o bundle do SUT
# ----------------------------------------------------------------

passo "TRAMA_CA"
# a raiz só existe depois que o Caddy gera a PKI
# local do tls internal — geração assíncrona ao up:
# extrair uma vez só é correr contra ela (a rodada
# inaugural na main 909c472 perdeu a corrida e
# morreu aqui, ticket #41). A extração é sondada
# pela espera nomeada, no molde do esperar GTS_CA
# extrai_ca do harness do GoToSocial; a morte
# nomeada é só depois de esgotada a espera.
extrai_ca() {
  "${COMPOSE[@]}" cp \
    caddy:/data/caddy/pki/authorities/local/root.crt \
    "$CA" >/dev/null 2>&1 && [ -s "$CA" ]
}
esperar TRAMA_CA extrai_ca "$TIMEOUT_BOOT" >/dev/null \
  || erro ERR_PROVISIONAMENTO_CA \
    "não consegui extrair a raiz da CA do Caddy do harness depois de ${TIMEOUT_BOOT}s de espera nomeada (a PKI local do Caddy não gerou o root.crt)"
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
# rede selada, em paridade funcional com o wrapper do
# GoToSocial (ticket #37) — profile da sonda, run
# efêmero sem dependências, as montagens de identidade
# de caminho (.bancada em /ca, a raiz do repo, o tmp e
# o estado, pra os caminhos valerem iguais dos dois
# lados) e o TLS validado pelo BUNDLE da fiação
# conjunta: este lado também consulta
# https://probe.local, cuja raiz é a do outro harness.
# O --env-file fica: o compose deste harness interpola
# ${E2E_TRAMA_REPO:?} do .env.
{
  printf '#!/usr/bin/env bash\n'
  printf '# Gerado por servidores/trama/provisionar.sh — não edite.\n'
  printf '# Roda o curl DENTRO da rede selada, pelo serviço sonda\n'
  printf '# do compose — tested.local e probe.local resolvem pelos\n'
  printf '# aliases da rede e o TLS é conferido pelo bundle da\n'
  printf '# fiação conjunta montado em /ca. Sem porta publicada.\n'
  printf 'exec docker compose --env-file %q --project-directory %q -f %q --profile sonda run --rm -T --no-deps -v %q -v %q -v %q -v %q sonda --cacert /ca/ca-bundle.crt "$@"\n' \
    "$ENV_ARQ" "$DIR" "$DIR/compose.yaml" \
    "$BANCADA_DIR:/ca:ro" \
    "$RAIZ:$RAIZ" \
    "$TMP:$TMP" \
    "$ESTADO_DIR:$ESTADO_DIR"
} >"$WRAPPER"
chmod +x "$WRAPPER"
export E2E_TRAMA_CURL=$WRAPPER

# ----------------------------------------------------------------
# 3–4. Boot e identidade, por sonda
# ----------------------------------------------------------------

sonda() { "$WRAPPER" -sS -o /dev/null -w '%{http_code}' "$1" 2>/dev/null; }

# sonda_ap <url>: a mesma sonda, declarando o Accept
# de ActivityPub. As superfícies AP do SUT fazem
# negociação de conteúdo: sem o cabeçalho, respondem
# 307 pra / com corpo vazio em vez do documento
# (ticket #43) — foi assim que a rodada inaugural na
# main 58b4632 morreu na confirmação do ator, com a
# espera queimando os 60s contra um redirecionamento.
# Os outros chamadores da mesma superfície já o
# mandavam (a busca assinada do ator no harness do
# GoToSocial, o http_publico do driver); as buscas
# fora da classe (saúde, WebFinger) ficam na sonda
# simples — Accept de AP nelas seria ruído.
sonda_ap() {
  "$WRAPPER" -sS -o /dev/null -w '%{http_code}' \
    -H 'Accept: application/activity+json' "$1" 2>/dev/null
}

passo "TRAMA_BOOT"
esperar TRAMA_BOOT \
  '[ "$(sonda https://tested.local/healthz)" = "200" ]' \
  "$TIMEOUT_BOOT"

ator_pronto() {
  [ "$(sonda_ap https://tested.local/ap/actor)" = "200" ]
}

if ! ator_pronto; then
  passo "TRAMA_SETUP"
  "${COMPOSE[@]}" exec -T -e "TRAMA_PASSWORD=$SENHA" \
    trama /usr/local/bin/trama-identity setup \
    || erro ERR_PROVISIONAMENTO_IDENTIDADE \
      "trama-identity setup falhou no contêiner do SUT"
fi

passo "TRAMA_WEBFINGER"
esperar TRAMA_WEBFINGER \
  '[ "$(sonda https://tested.local/.well-known/webfinger?resource=acct:bia@tested.local)" = "200" ]' \
  "$TIMEOUT_PROPAGACAO"

passo "TRAMA_ATOR"
esperar TRAMA_ATOR ator_pronto "$TIMEOUT_PROPAGACAO"
ATOR=$("$WRAPPER" -sS \
  -H 'Accept: application/activity+json' \
  https://tested.local/ap/actor)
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
    /usr/local/bin/trama-identity token-create bancada-e2e \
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
  '[ "$(sonda_ap https://tested.local/ap/outbox)" = "200" ]' \
  "$TIMEOUT_PROPAGACAO"

printf 'PROVISIONAMENTO TRAMA: VERDE\n'
printf 'SUT em https://tested.local (rede selada, sem porta no host)\n'
printf 'driver: E2E_TRAMA_URL=https://tested.local E2E_TRAMA_CURL=%s\n' \
  "$WRAPPER"
