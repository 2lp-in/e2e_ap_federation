#!/usr/bin/env bash
# provisionar.sh — provisionamento determinístico do
# Pixelfed como tested server (SUT) da bancada
# (tickets #8/#82): confere os pinos (versão +
# digests, literais no compose e no .env), gera os
# segredos da instância no host ANTES do boot
# (APP_KEY e as senhas do MySQL), sobe o Caddy de
# tested.local, extrai a CA interna, monta o bundle
# conjunto, sobe a composição inteira (app, horizon,
# scheduler, db, redis), AFIRMA as migrações do
# AUTORUN pelo migrate:status, roda os one-offs
# oficiais (instance:actor, passport:keys,
# passport:client), cria a conta da bia pelo
# user:create, obtém o token dela pela dança app +
# authorization code (Laravel/Passport), verifica
# as superfícies públicas (WebFinger, ator, outbox)
# e o estado da conta e — no contexto conjunto, com
# a CA do par presente — ENTREGA a própria raiz à
# loja de confiança do par (a colheita conjunta do
# ticket #106: é ela que a afirmação consome, e a
# colheita do runner só chegaria depois deste
# provisionamento) e AFIRMA a federação de
# saída pelo diagnóstico oficial do produto
# (app:federation, a guarda do ticket #101) — tudo
# com esperas nomeadas, sem passo manual. O desenho
# é docs/pixelfed.md; o mapa da superfície real
# está no ticket #8.
#
# Pré-condição da rodada conjunta: o harness do
# GoToSocial já subiu — é ele o dono da rede selada
# (bancada-gotosocial_bancada), da subnet dela e da
# CA de probe.local. Sem a rede, este provisionamento
# morre nomeado no preflight (ERR_PROVISIONAMENTO_REDE):
# SUT sozinho não federa com ninguém, e rede criada
# por fora esconderia a ausência do outro lado.
#
# A BARREIRA DA REDE SELADA NÃO É DESTE SCRIPT (a
# decisão do ticket #84): o validateUrl do produto
# recusa host que resolve pra IP não-global e não há
# knob — diferente do Mastodon, aqui NÃO há
# preflight de coerência de knob, porque não há
# knob nenhuma pra conferir. As superfícies que
# este provisionamento verifica são servidas pelo
# SUT a quem pede de dentro da rede; a federação
# SUT→par é a rodada viva, e ela espera o #84.
# Nenhum bypass é embutido aqui.
#
# A senha da bia NÃO é persistida: ela é gerada no
# host na corrida do user:create, serve à dança da
# mesma corrida e é descartada. E o produto NÃO tem
# CLI de reset de senha (a fragilidade nomeada de
# docs/pixelfed.md): se uma corrida posterior achar
# o token inválido com a conta já existente, não há
# recuperação pela superfície oficial — a morte é
# ERR_PROVISIONAMENTO_OAUTH nomeando a causa, nunca
# um improviso por fora da API (tinker, SQL).
#
# Configuração (do .env DESTE diretório — ver
# env.example; nunca valor em arquivo versionado):
#   E2E_PIXELFED_VERSAO   a linha pinada (0.15.2).
#   E2E_PIXELFED_DIGEST   o digest da imagem do
#                          produto naquela versão.
#   E2E_PIXELFED_DIGEST_MYSQL
#                          o digest da imagem
#                          mysql:8.4 (a linha do
#                          ticket #89).
#   E2E_PIXELFED_DIGEST_REDIS
#                          o digest da imagem
#                          redis:8-alpine.
#   E2E_PIXELFED_EMAIL    o e-mail da bia.
#   E2E_PIXELFED_TOKEN    o token da bia; nasce vazio
#                          e o provisionamento o
#                          preenche pela dança.
#   E2E_PIXELFED_DIRETORIO o diretório deste harness
#                          (padrão: o do script).
#   E2E_BANCADA_CA_EXTRA  arquivo de CA a anexar ao
#                          bundle (a raiz do GoToSocial,
#                          na rodada conjunta — quem
#                          passa é o runner). É a
#                          presença dela que liga a
#                          afirmação da federação de
#                          saída (#101): sem par, não
#                          há federação pra afirmar.
#                          E o arquivo É a loja de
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
#   E2E_PIXELFED_DRIVER   caminho do driver do
#                          Pixelfed no checkout: a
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
# padrão 600 aqui — a pilha PHP + MySQL demora o
# que demora, e a espera nomeada é quem diz.

set -u

DIR=${E2E_PIXELFED_DIRETORIO:-$(cd "$(dirname "$0")" && pwd)}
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
# caminho DESTE script (servidores/pixelfed tem dois
# níveis dentro da árvore). Quando o script é a cópia
# que o runner faz pra área da rodada, o caminho dele
# não é a árvore — aí quem ancora é a env do driver,
# como no harness do Trama; sem árvore de nenhum dos
# dois jeitos, a morte é nomeada ANTES de qualquer
# chamada — espera silenciosamente quebrada foi o
# defeito derivado do ticket #41.
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
if [ ! -f "$RAIZ/lib/esperar.sh" ] \
  && [ -n "${E2E_PIXELFED_DRIVER:-}" ]; then
  RAIZ=$(cd "$(dirname "$E2E_PIXELFED_DRIVER")/../.." && pwd)
fi
if [ ! -f "$RAIZ/lib/esperar.sh" ]; then
  erro ERR_PROVISIONAMENTO_ARVORE "lib/esperar.sh não encontrada a partir de $DIR (harness copiado sem E2E_PIXELFED_DRIVER?)"
fi
# shellcheck source=../../lib/esperar.sh
. "$RAIZ/lib/esperar.sh"

# o ambiente do processo vence o .env (é como o
# runner injeta a rodada); o .env é o valor de repouso
VERSAO=${E2E_PIXELFED_VERSAO:-$(le_env E2E_PIXELFED_VERSAO)}
DIGEST=${E2E_PIXELFED_DIGEST:-$(le_env E2E_PIXELFED_DIGEST)}
DIGEST_MYSQL=${E2E_PIXELFED_DIGEST_MYSQL:-$(le_env E2E_PIXELFED_DIGEST_MYSQL)}
DIGEST_REDIS=${E2E_PIXELFED_DIGEST_REDIS:-$(le_env E2E_PIXELFED_DIGEST_REDIS)}
EMAIL=${E2E_PIXELFED_EMAIL:-$(le_env E2E_PIXELFED_EMAIL)}
EMAIL=${EMAIL:-bia@tested.local}
TOKEN=$(le_env E2E_PIXELFED_TOKEN)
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
# nomeado, tudo antes de gerar segredo ou subir
# qualquer coisa (a árvore incompleta e o pino vazio
# morrem aqui, não no meio da rodada: tickets #20/#37)
# ----------------------------------------------------------------

if [ -z "$VERSAO" ] \
  || ! printf '%s' "$VERSAO" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  erro ERR_PROVISIONAMENTO_PINO "E2E_PIXELFED_VERSAO malformada no .env: '$VERSAO' (esperado X.Y.Z — ver env.example)"
fi
for par in "$DIGEST:E2E_PIXELFED_DIGEST" \
  "$DIGEST_MYSQL:E2E_PIXELFED_DIGEST_MYSQL" \
  "$DIGEST_REDIS:E2E_PIXELFED_DIGEST_REDIS"; do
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
if ! grep -qF "ghcr.io/pixelfed/pixelfed:v$VERSAO@sha256:$DIGEST" \
  "$DIR/compose.yaml" \
  || ! grep -qF "mysql:8.4@sha256:$DIGEST_MYSQL" \
    "$DIR/compose.yaml" \
  || ! grep -qF "redis:8-alpine@sha256:$DIGEST_REDIS" \
    "$DIR/compose.yaml"; then
  erro ERR_PROVISIONAMENTO_PINO "o compose não carrega os pinos do .env (versão/digests fora das imagens): pino é dado conferido, não texto solto"
fi

# a rede declarada neste compose é a canônica, a do
# dono — e ela existe (o GoToSocial já subiu). Rede
# com outro nome nunca existiu ao vivo (ticket #37);
# rede ausente é o outro lado que não subiu. As duas
# coisas morrem aqui, nomeadas (a régua do ticket #33,
# agora nos quatro SUTs). Sem preflight de knob de
# rede: o Pixelfed não tem knob pra rede selada (a
# barreira do #84) — não há valor pra conferir
# coerência, e fingir um seria inventar superfície.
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
# Os diretórios que a sonda monta, criados pelo
# script com o modo da régua (nunca pelo daemon como
# root:root, ticket #24)
# ----------------------------------------------------------------

mkdir -p "$DIR/.bancada"
garante_modo "$DIR/.bancada" 755
ESTADO=${TMPDIR:-/tmp}/e2e-pixelfed-$RUN_ID
mkdir -p "$ESTADO"
garante_modo "$ESTADO" 777
TMP_EF=$(mktemp -d)
garante_modo "$TMP_EF" 777
trap 'rm -rf "$TMP_EF"' EXIT

# ----------------------------------------------------------------
# Os segredos da instância, gerados no host, ANTES
# do boot: sem APP_KEY o Laravel recusa servir, e
# sem as senhas o MySQL nasce com outra credencial
# que a dos processos PHP. Eles nascem aqui, no
# formato que o produto espera (o APP_KEY é o do
# `key:generate`: 'base64:' + 32 bytes aleatórios em
# base64), e pousam no .env (modo 600). Quem já
# existe é reaproveitado: segredo regenerado
# invalidaria a instância viva (o APP_KEY cifra as
# sessões e os tokens do Passport).
# ----------------------------------------------------------------

segredo_falta() {
  # segredo_falta <chave>: 0 se a chave não tem valor
  # utilizável no .env.
  local v
  v=$(le_env "E2E_PIXELFED_$1")
  [ -z "$v" ]
}

if segredo_falta APP_KEY \
  || segredo_falta DB_SENHA \
  || segredo_falta DB_SENHA_ROOT; then
  touch "$ENV_ARQ"
  chmod 600 "$ENV_ARQ" \
    || erro ERR_PROVISIONAMENTO_PERMISSAO "sem permissão pra ajustar o modo de $ENV_ARQ pra 600"
  if segredo_falta APP_KEY; then
    grava_env E2E_PIXELFED_APP_KEY \
      "base64:$(head -c 32 /dev/urandom | base64 | tr -d '\n')"
  fi
  if segredo_falta DB_SENHA; then
    grava_env E2E_PIXELFED_DB_SENHA \
      "$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  fi
  if segredo_falta DB_SENHA_ROOT; then
    grava_env E2E_PIXELFED_DB_SENHA_ROOT \
      "$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  fi
  for chave in APP_KEY DB_SENHA DB_SENHA_ROOT; do
    if segredo_falta "$chave"; then
      erro ERR_PROVISIONAMENTO "a geração do segredo $chave falhou"
    fi
  done
  printf 'segredos da instância gerados no host e gravados no .env\n'
fi

# ----------------------------------------------------------------
# Caddy e a CA deste harness (a raiz nasce assíncrona
# ao up: a extração é sob a espera nomeada
# PIXELFED_CA, a lição do ticket #41)
# ----------------------------------------------------------------

compose up -d caddy >/dev/null \
  || erro ERR_PROVISIONAMENTO "o Caddy de tested.local não subiu"

extrai_ca() {
  compose cp \
    caddy:/data/caddy/pki/authorities/local/root.crt \
    "$DIR/.bancada/ca-raiz.crt" >/dev/null 2>&1
}
esperar PIXELFED_CA extrai_ca "$ESPERA_TIMEOUT_BOOT" \
  >/dev/null \
  || erro ERR_PROVISIONAMENTO_CA "a raiz da CA interna do Caddy não apareceu em ${ESPERA_TIMEOUT_BOOT}s"
garante_modo "$DIR/.bancada" 755
garante_modo "$DIR/.bancada/ca-raiz.crt" 644
garante_modo "$ESTADO" 777
garante_modo "$TMP_EF" 777

# o bundle da fiação conjunta: a raiz deste harness
# e, quando o runner a passa, a raiz extra (a do
# GoToSocial) — é ele que os processos PHP validam
# (via SSL_CERT_FILE e pelo ini da bancada, os dois
# canais do #101) e que a sonda usa como --cacert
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
  printf '%s\n' '# Gerado por servidores/pixelfed/provisionar.sh — não editar.'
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
# A composição inteira e a espera do boot (a janela
# dos SUTs pesados: PIXELFED_BOOT sobre o orçamento
# de E2E_TIMEOUT_BOOT, padrão 600 aqui) — o boot é
# afirmado pela superfície de saúde MEDIDA do
# produto: o endpoint de instância da API
# (/api/v1/instance, o molde do GtS e do Mastodon).
# O /up que o oficial declara NÃO é rota da tag
# (a declaração health: do bootstrap é morta com o
# using: próprio das rotas — a medição do ticket
# #91, em docs/pixelfed.md): sonda nele é boot que
# nunca confirma, com o app de pé. É a mesma
# superfície do HEALTHCHECK_PATH do compose, e a
# coerência dos dois é afirmada na suíte.
# ----------------------------------------------------------------

compose up -d >/dev/null \
  || erro ERR_PROVISIONAMENTO "a composição do Pixelfed não subiu"

sonda_boot() {
  [ "$(sonda_http https://tested.local/api/v1/instance)" = "200" ]
}
esperar PIXELFED_BOOT sonda_boot "$ESPERA_TIMEOUT_BOOT" \
  >/dev/null \
  || erro ERR_PROVISIONAMENTO "o Pixelfed não respondeu /api/v1/instance em ${ESPERA_TIMEOUT_BOOT}s"

# ----------------------------------------------------------------
# As migrações, AFIRMADAS: quem as roda é o AUTORUN
# do app no boot — afirmar é ler o estado pelo
# one-off oficial (migrate:status sem NADA pendente),
# não presumir do boot (a régua da casa: fato é o
# que a superfície devolve)
# ----------------------------------------------------------------

oneoff() {
  # oneoff <args do artisan...>: um comando one-off
  # no serviço app, com a saída capturada em
  # ONEOFF_SAIDA. A forma é NÃO INTERATIVA por
  # construção (a guarda do ticket #93): -T (sem
  # pseudo-TTY), o stdin em /dev/null (EOF imediato)
  # e --no-interaction ao fim dos args — pergunta
  # nenhuma espera resposta aqui: ou o comando tem
  # todas as opções de que precisa, ou morre nomeado
  # na hora, nunca pendurado (a morte da tentativa 3
  # da rodada viva foi um prompt esperando 900s).
  ONEOFF_SAIDA=$(compose run --rm -T app php artisan "$@" --no-interaction </dev/null) \
    || erro ERR_PROVISIONAMENTO "o one-off falhou: php artisan $*"
}

oneoff migrate:status
if printf '%s' "$ONEOFF_SAIDA" | grep -q 'Pending'; then
  erro ERR_PROVISIONAMENTO_MIGRACOES "o migrate:status ainda mostra migração pendente depois do boot (o AUTORUN não completou)"
fi
printf 'migrações afirmadas pelo migrate:status (nada pendente)\n'

# os one-offs oficiais do guia do produto, depois
# das migrações (o instance:actor e o cliente do
# Passport escrevem no banco): o ator da instância,
# as chaves do Passport e o cliente pessoal (a
# superfície OAuth completa do produto, mesmo a
# dança sendo o caminho do token — OAUTH_PAT_ENABLED
# segue desligado, como o exemplo oficial traz).
# O cliente pessoal vai com --provider=users
# EXPLÍCITO: sem ele, o comando do Passport PERGUNTA
# o provider (a fonte da v13.10.0, a que a tag fixa —
# a medição está em docs/pixelfed.md, ticket #93);
# users é o único provider do config/auth.php da tag.
oneoff instance:actor
oneoff passport:keys
oneoff passport:client --personal --name bancada-e2e \
  --provider=users
printf 'one-offs oficiais: instance:actor, passport:keys, passport:client\n'

# ----------------------------------------------------------------
# A conta da bia: o WebFinger dela respondendo
# dispensa o user:create (a conta já existe — criar
# de novo é erro). Sem ele: o create one-off, com
# TODAS as opções e --confirm_email=1 (nesse caminho
# a CLI não pergunta nada — o mapa do #8), e a senha
# gerada no host pra dança DESTA corrida — ela não
# pousa em arquivo nenhum.
# ----------------------------------------------------------------

SENHA_BIA=""
if [ "$(sonda_http "$WF_URL")" != "200" ]; then
  SENHA_BIA=$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')
  oneoff user:create --name Bia --username bia \
    --email "$EMAIL" --password "$SENHA_BIA" \
    --confirm_email=1
  printf 'conta criada pelo user:create: bia (%s)\n' "$EMAIL"
fi

# ----------------------------------------------------------------
# O token da bia: o da rodada vale enquanto autenticar
# (verify_credentials); sem ele ou recusado, a dança
# app + authorization code o obtém — o token pessoal
# do Passport exigiria ligar o OAUTH_PAT_ENABLED,
# que o produto traz desligado (a alternativa recusada
# do mapa). A dança é pela sonda, com o jar de
# cookies no estado da rodada, e cada passo tem o
# código esperado afirmado: passo fora da ordem é
# ERR_PROVISIONAMENTO_OAUTH, nunca tolerância. Os
# POSTs de formulário web (login e a aprovação)
# submetem o formulário como a página o entregou, na
# mesma sessão — o Laravel exige o `_token` CSRF da
# sessão em todo POST de formulário (sem ele, 419
# antes de a senha ser verificada) e REGENERA o id
# da sessão no login (a lição do #75 na forma Laravel
# dela: o cookie de TODAS as respostas é guardado,
# -b e -c, porque é ele que carrega a sessão
# regenerada — descartá-la é submeter o resto da
# dança com uma sessão morta). "Como a página o
# entregou" inclui o ACTION: na tag ele é ABSOLUTO
# (o route() do Laravel renderiza a URL inteira), e
# é nele que a dança posta — presumir o action
# relativo e casá-lo por literal foi a morte da
# tentativa 4 da rodada viva (#95): o formulário
# nunca casava, o `_token` nunca era colhido e o
# login nunca acontecia.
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

REDIR_OOB='urn:ietf:wg:oauth:2.0:oob'
REDIR_OOB_ENC='urn%3Aietf%3Awg%3Aoauth%3A2.0%3Aoob'

seleciona_formulario() {
  # seleciona_formulario <html> <caminho> <modo>
  # [sem_metodo]: o motor da dança. Percorre a
  # página e seleciona o formulário cujo action
  # RENDERIZADO termina no <caminho> — a tag
  # renderiza actions absolutos (o route() do
  # Laravel), e casar o action por literal presumido
  # foi a morte da tentativa 4 (#95); identificar
  # pelo caminho final casa as duas formas, a
  # absoluta da tag e a relativa que outra página
  # entregue. Com <modo>=campos, imprime as tags
  # dos campos ocultos do formulário selecionado;
  # com <modo>=acao, imprime o action como
  # renderizado. Com sem_metodo, os formulários
  # que carregam um campo `_method` são pulados:
  # na página de consentimento medida da tag, o
  # formulário de NEGAR (com `_method=DELETE`) vem
  # ANTES do de aprovar, os dois com o mesmo
  # action — colher "o primeiro" é submeter a
  # negação. Os formulários das páginas medidas
  # têm a tag de abertura numa linha só e os
  # campos ocultos de uma linha (os templates da
  # tag, conferidos no #95) — é sobre essa
  # superfície que o motor anda; vários
  # formulários na mesma linha (a forma em que os
  # stubs servem as páginas) são percorridos em
  # sequência, um candidato por vez.
  local html=$1 caminho=$2 modo=$3 sem_metodo=0
  [ "${4:-}" = "sem_metodo" ] && sem_metodo=1
  printf '%s' "$html" | awk \
    -v cam="$caminho" -v modo="$modo" \
    -v sem_metodo="$sem_metodo" '
    function action_renderizado(tag,    i, v, j) {
      i = index(tag, "action=\"")
      if (i == 0) { return "" }
      v = substr(tag, i + 8)
      j = index(v, "\"")
      if (j == 0) { return "" }
      return substr(v, 1, j - 1)
    }
    function termina_no_caminho(valor) {
      return length(valor) >= length(cam) \
        && substr(valor, length(valor) \
          - length(cam) + 1) == cam
    }
    BEGIN { dentro = 0; n = 0; tem_metodo = 0; acao = "" }
    {
      resto = $0
      while (1) {
        if (!dentro) {
          fi = index(resto, "<form")
          if (fi == 0) { break }
          resto = substr(resto, fi)
          j = index(resto, ">")
          if (j == 0) { break }
          a = action_renderizado(substr(resto, 1, j))
          if (a != "" && termina_no_caminho(a)) {
            dentro = 1; n = 0; tem_metodo = 0; acao = a
            resto = substr(resto, j + 1)
          } else {
            resto = substr(resto, 6)
          }
          continue
        }
        ii = index(resto, "<input")
        ci = index(resto, "</form>")
        if (ci > 0 && (ii == 0 || ci < ii)) {
          if (!(sem_metodo && tem_metodo)) {
            if (modo == "acao") {
              print acao
            } else {
              for (k = 1; k <= n; k++) { print tags[k] }
            }
            exit
          }
          dentro = 0; n = 0; tem_metodo = 0; acao = ""
          resto = substr(resto, ci + 7)
          continue
        }
        if (ii == 0) { break }
        resto = substr(resto, ii)
        j = index(resto, ">")
        if (j == 0) { break }
        tag = substr(resto, 1, j)
        if (index(tag, "type=\"hidden\"")) {
          n++; tags[n] = tag
          if (index(tag, "name=\"_method\"")) {
            tem_metodo = 1
          }
        }
        resto = substr(resto, j + 1)
      }
    }'
}

acao_formulario() {
  # acao_formulario <html> <caminho> [sem_metodo]:
  # o action RENDERIZADO do formulário selecionado
  # (absoluto ou relativo, como a página o
  # entregou); vazio se a página não tem esse
  # formulário.
  seleciona_formulario "$1" "$2" acao "${3:-}"
}

campos_formulario() {
  # campos_formulario <html> <caminho>
  # [sem_metodo]: os campos ocultos do formulário
  # selecionado (o motor é o seleciona_formulario),
  # um nome=valor por linha, na ordem do documento
  # — a submissão como a página a entregou (#75).
  # O escopo é o formulário, nunca a página
  # inteira: a página de consentimento tem três
  # formulários (negar, aprovar e logout), e a
  # colheita de página inteira misturaria os
  # campos de todos.
  seleciona_formulario "$1" "$2" campos "${3:-}" \
    | while IFS= read -r tag; do
      nome=$(printf '%s' "$tag" \
        | sed -n 's/.*name="\([^"]*\)".*/\1/p' \
        | head -n 1)
      valor=$(printf '%s' "$tag" \
        | sed -n 's/.*value="\([^"]*\)".*/\1/p' \
        | head -n 1)
      valor=$(printf '%s' "$valor" \
        | sed 's/&amp;/\&/g')
      if [ -n "$nome" ]; then
        printf '%s=%s\n' "$nome" "$valor"
      fi
    done
}

submete_formulario() {
  # submete_formulario <jar> <html> <caminho>
  # <sem_metodo|-> <cabec|-> <corpo|->
  # [campo=valor ...]:
  # POST no action RENDERIZADO do formulário
  # selecionado em <html>, com os campos ocultos
  # dele, mais os campos extras (as credenciais
  # do login), na sessão do jar (o jar entra E
  # sai: -b e -c — a sessão que a resposta trouxer
  # é a da dança). O action relativo resolve
  # contra a base da instância; action de outro
  # host é morte nomeada — a dança posta onde a
  # página da instância manda, nunca pra fora da
  # bancada. Imprime o código HTTP; com <cabec>,
  # os cabeçalhos da resposta pousam nesse arquivo;
  # com <corpo>, o corpo da resposta pousa nesse
  # arquivo (é dele que a aprovação OOB entrega o
  # código — a seção do #97, abaixo). Formulário
  # sem o `_token` do Laravel é morte nomeada
  # aqui: a dança não posta formulário sem ele
  # (sem ele é 419 certo).
  local jar=$1 html=$2 caminho=$3 modo=$4 cabec=$5
  local corpo=$6
  shift 6
  local campos acao url args=() linha extra cod
  if [ "$modo" = "sem_metodo" ]; then
    campos=$(campos_formulario "$html" "$caminho" sem_metodo)
    acao=$(acao_formulario "$html" "$caminho" sem_metodo)
  else
    campos=$(campos_formulario "$html" "$caminho")
    acao=$(acao_formulario "$html" "$caminho")
  fi
  if [ -z "$acao" ]; then
    erro ERR_PROVISIONAMENTO_OAUTH "a página não trouxe formulário com action terminando em $caminho"
  fi
  case $acao in
    https://tested.local/*)
      url=$acao
      ;;
    /*)
      url="https://tested.local$acao"
      ;;
    *)
      erro ERR_PROVISIONAMENTO_OAUTH "o action renderizado ($acao) não é da instância — a dança não posta fora da bancada"
      ;;
  esac
  if ! printf '%s\n' "$campos" \
    | grep -q '^_token='; then
    erro ERR_PROVISIONAMENTO_OAUTH "o formulário de $caminho não trouxe _token (a dança não posta formulário sem ele)"
  fi
  while IFS= read -r linha; do
    [ -n "$linha" ] || continue
    args+=(--data-urlencode "$linha")
  done <<EOF
$campos
EOF
  for extra in "$@"; do
    args+=(--data-urlencode "$extra")
  done
  local opcoes=(-b "$jar" -c "$jar" -X POST)
  if [ "$cabec" != "-" ]; then
    opcoes+=(-D "$cabec")
  fi
  opcoes+=("${args[@]}")
  if [ "$corpo" != "-" ]; then
    opcoes+=(-o "$corpo")
  else
    opcoes+=(-o /dev/null)
  fi
  opcoes+=(-w '%{http_code}' "$url")
  cod=$(sonda "${opcoes[@]}" 2>/dev/null) || cod="000"
  printf '%s' "$cod"
}

danca_oauth() {
  # dança_oauth <senha>: roda a dança inteira e
  # imprime o access token obtido.
  local senha=$1 jar=$ESTADO/cookies.txt
  local corpo=$ESTADO/resposta-aprovacao.json
  rm -f "$jar" "$corpo"
  # 1. o app da bancada (POST /api/v1/apps, sem auth)
  local resp_app cid cseg
  resp_app=$(sonda -sS -X POST \
    -H 'Content-Type: application/json' \
    --data '{"client_name":"bancada-e2e","redirect_uris":"urn:ietf:wg:oauth:2.0:oob","scopes":"read write follow"}' \
    https://tested.local/api/v1/apps 2>/dev/null) \
    || erro ERR_PROVISIONAMENTO_OAUTH "a criação do app falhou (transporte)"
  cid=$(printf '%s' "$resp_app" | jq -r '.client_id // ""')
  cseg=$(printf '%s' "$resp_app" | jq -r '.client_secret // ""')
  if [ -z "$cid" ] || [ -z "$cseg" ]; then
    erro ERR_PROVISIONAMENTO_OAUTH "a criação do app não devolveu client_id/client_secret"
  fi
  # 2. a abertura do fluxo: GET no authorize grava
  # os parâmetros na sessão e redireciona pro login
  # do Laravel (302)
  local cod
  cod=$(sonda -c "$jar" -o /dev/null -w '%{http_code}' \
    "https://tested.local/oauth/authorize?client_id=$cid&redirect_uri=$REDIR_OOB_ENC&response_type=code&scope=read+write+follow" \
    2>/dev/null) || cod="000"
  if [ "$cod" != "302" ]; then
    erro ERR_PROVISIONAMENTO_OAUTH "a abertura do authorize devolveu HTTP $cod (esperado 302)"
  fi
  # 3. o login: os POSTs de formulário do Laravel
  # exigem o `_token` CSRF da sessão (sem ele, 419
  # antes de a senha ser verificada). A página de
  # login vem primeiro, na MESMA sessão (o cookie
  # da resposta guardado: -b e -c), e o POST submete
  # o formulário dela como a página o entregou —
  # os campos ocultos daquele formulário, com
  # escopo de formulário — mais as credenciais,
  # que são os campos visíveis dela (email e
  # password, os nomes do Laravel).
  local pagina_login
  pagina_login=$(sonda -b "$jar" -c "$jar" \
    https://tested.local/login 2>/dev/null) \
    || erro ERR_PROVISIONAMENTO_OAUTH "a página de login falhou (transporte)"
  cod=$(submete_formulario "$jar" \
    "$pagina_login" '/login' - - - \
    "email=$EMAIL" "password=$senha")
  if [ "$cod" != "302" ]; then
    erro ERR_PROVISIONAMENTO_OAUTH "o login devolveu HTTP $cod (esperado 302)"
  fi
  # 4. o authorize de novo, já com dona: a página de
  # consentimento (200 — a view própria do produto,
  # com os formulários dela: negar primeiro,
  # aprovar segundo, logout depois; a medição está
  # no #95). A página é afirmada pelo formulário de
  # APROVAR existir nela (o selecionado pelo
  # discriminador medido), nunca por um grep do
  # action presumido. O cookie da resposta é
  # GUARDADO (-b e -c): a sessão foi REGENERADA no
  # login e o id novo é o desta sessão — descartar
  # qualquer cookie da dança é continuar com uma
  # sessão que o servidor não conhece mais.
  local pagina
  pagina=$(sonda -b "$jar" -c "$jar" \
    "https://tested.local/oauth/authorize?client_id=$cid&redirect_uri=$REDIR_OOB_ENC&response_type=code&scope=read+write+follow" \
    2>/dev/null) \
    || erro ERR_PROVISIONAMENTO_OAUTH "o authorize com sessão falhou (transporte)"
  if [ -z "$(acao_formulario "$pagina" \
    '/oauth/authorize' sem_metodo)" ]; then
    erro ERR_PROVISIONAMENTO_OAUTH "o authorize não devolveu a página de consentimento"
  fi
  # 5. a aprovação: POST no action renderizado do
  # formulário de aprovar → 200 com o código em
  # JSON no CORPO. O approve NÃO é o do Passport:
  # é o controlador próprio do produto
  # (OobAuthorizationController), e pro
  # redirect_uri OOB — a URN que esta dança
  # registra no app e pede no authorize — ele
  # responde JSON ({code, state}), sem redirect; o
  # 302 com o código no Location é a forma do
  # Passport padrão, que esse controlador
  # sobrescreve (medido na tag, #97 — presumir o
  # 302 foi a morte da tentativa 5: o código
  # chegou no corpo do 200 e a dança o descartou).
  # A forma tolerada é a medida, não as duas: o
  # ramo OOB é o único alcançável deste
  # controlador pra dança que fixa a URN, e outra
  # forma é deriva nomeada. O POST submete o
  # formulário de consentimento como a página o
  # entregou: os campos ocultos DO formulário de
  # APROVAR (o `_token` da sessão, o `auth_token`
  # do Passport deste pedido, e os parâmetros como
  # vieram). A página tem ANTES dele o formulário
  # de negar (com _method=DELETE), que NÃO aprova:
  # a seleção é pelo discriminador medido — o de
  # aprovar é o que não carrega `_method`
  # (sem_metodo); submeter o errado é
  # access_denied, não código.
  cod=$(submete_formulario "$jar" \
    "$pagina" '/oauth/authorize' sem_metodo - "$corpo")
  if [ "$cod" != "200" ]; then
    erro ERR_PROVISIONAMENTO_OAUTH "a aprovação devolveu HTTP $cod (esperado 200 — a forma OOB medida da tag: o código em JSON no corpo)"
  fi
  local codigo
  codigo=$(jq -r '.code // ""' "$corpo" 2>/dev/null)
  if [ -z "$codigo" ]; then
    erro ERR_PROVISIONAMENTO_OAUTH "a aprovação não devolveu código no corpo JSON"
  fi
  # 6. a troca do código pelo token
  local resp_tok
  resp_tok=$(sonda -sS -X POST \
    --data-urlencode 'grant_type=authorization_code' \
    --data-urlencode "code=$codigo" \
    --data-urlencode "client_id=$cid" \
    --data-urlencode "client_secret=$cseg" \
    --data-urlencode "redirect_uri=$REDIR_OOB" \
    https://tested.local/oauth/token 2>/dev/null) \
    || erro ERR_PROVISIONAMENTO_OAUTH "a troca do código falhou (transporte)"
  printf '%s' "$resp_tok" | jq -r '.access_token // ""'
}

if token_valido "$TOKEN"; then
  printf 'token da bia reaproveitado (ainda autentica)\n'
else
  if [ -z "$SENHA_BIA" ]; then
    # a conta já existia e a senha da criação se
    # perdeu com a corrida dela — e o produto NÃO
    # tem CLI de reset de senha: não há recuperação
    # pela superfície oficial (a fragilidade nomeada
    # de docs/pixelfed.md). A morte é nomeada com a
    # causa, nunca um improviso por fora da API.
    erro ERR_PROVISIONAMENTO_OAUTH "o token do .env não autentica e a senha da bia não é desta corrida (a conta já existia): o Pixelfed não tem CLI de reset de senha — sem superfície oficial de recuperação"
  fi
  NOVO_TOKEN=$(danca_oauth "$SENHA_BIA")
  if [ -z "$NOVO_TOKEN" ]; then
    erro ERR_PROVISIONAMENTO_OAUTH "a dança não devolveu access token"
  fi
  grava_env E2E_PIXELFED_TOKEN "$NOVO_TOKEN"
  TOKEN=$NOVO_TOKEN
  token_valido "$TOKEN" \
    || erro ERR_PROVISIONAMENTO_OAUTH "o token recém-obtido não autentica a bia"
  printf 'token da bia obtido pela dança OAuth e gravado no .env\n'
fi

# ----------------------------------------------------------------
# As verificações nomeadas da superfície pública — e
# a afirmação do estado da conta (a lição do ticket
# #62: a bia nasce ABERTA por desenho do produto,
# mas aberto AFIRMADO, nunca presumido — conta
# trancada é ERR_PROVISIONAMENTO_TRANCADA nomeado,
# não Follow que nunca materializa)
# ----------------------------------------------------------------

# As sondas deste bloco IMPRIMEM o observado —
# código HTTP e trecho do corpo, a cada sondagem,
# e a evidência no sucesso (ticket #77): espera que
# expira nomeia a última resposta real da sonda,
# nunca vazio.
trecho() {
  # trecho <corpo>: o corpo numa linha só,
  # cortado — o bastante pra causa ser legível
  # no log sem despejar o documento inteiro.
  printf '%s' "$1" | tr '\n' ' ' | head -c 200
}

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
esperar PIXELFED_WEBFINGER webfinger_ok \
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
esperar PIXELFED_ATOR ator_ok \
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
esperar PIXELFED_OUTBOX outbox_ok \
  "$ESPERA_TIMEOUT_PROPAGACAO" >/dev/null \
  || erro ERR_PROVISIONAMENTO "a outbox da bia ($OUTBOX_URL) não respondeu 200 em ${ESPERA_TIMEOUT_PROPAGACAO}s"

# a afirmação do estado da conta: verify_credentials
# com o campo locked lido SEM o // do jq (que trata
# false como vazio — a armadilha do #62)
CORPO_VERIFY=$(sonda -H "Authorization: Bearer $TOKEN" \
  https://tested.local/api/v1/accounts/verify_credentials \
  2>/dev/null) \
  || erro ERR_PROVISIONAMENTO "o verify_credentials da bia falhou (transporte)"
TRANCADA=$(printf '%s' "$CORPO_VERIFY" | jq -r '.locked')
if [ "$TRANCADA" != "false" ]; then
  erro ERR_PROVISIONAMENTO_TRANCADA "a bia não nasceu aberta (verify_credentials diz locked=$TRANCADA): seguir ela exigiria aprovação que a coreografia não dá"
fi

# ----------------------------------------------------------------
# A colheita conjunta, no ponto do consumo (ticket
# #106) — só no contexto conjunto, e ANTES da
# afirmação abaixo: é ela que a afirmação consome.
# A confiança do GtS no certificado de um SUT
# existe nesta bancada pela colheita do runner
# (anexar a raiz do SUT à loja do daemon, reiniciar
# e esperar o boot conjunto) — mas ela roda DEPOIS
# que este provisionamento volta, e a afirmação de
# federação roda DENTRO dele: a tentativa 8 provou
# o #101 item a item e morreu na busca do ator
# (401), e a discriminação do #103, capturada na
# tentativa 9 pelo pacote parcial do #104, mostrou
# o porquê — pra verificar a assinatura daqui, o
# GtS desreferencia a chave em tested.local e a
# verificação TLS morre contra a candidata de mesmo
# nome e outra chave (a raiz do próprio harness
# dele): a loja do daemon ainda não tem a raiz
# DESTE harness. Os SUTs anteriores nunca pagaram
# este elo porque a direção GtS→SUT só era
# exercida na coreografia, depois da colheita do
# runner; o Pixelfed é o primeiro cujo
# provisionamento afirma a federação contra o par.
# A correção é a colheita ANÁLOGA, na mesma forma
# medida do runner, feita por quem consome: a CA
# extra É o arquivo de confiança do par na posição
# canônica — dela se derivam o compose e o wrapper
# do par; a raiz deste harness é anexada se ainda
# não consta (a guarda de presença do runner, pela
# 2ª linha do PEM — presente, nada se faz, e a
# colheita do runner vira no-op pra este SUT); com
# append, o daemon reinicia pelo compose dele e o
# boot conjunto é esperado pela sonda dele
# (GTS_REINICIO_CONJUNTO, a espera do runner —
# quem reinicia paga a espera, a lição do #45).
# Forma inderivável, append, restart ou boot
# falhando: ERR_PROVISIONAMENTO_CONFIANCA nomeado,
# ANTES de o diagnóstico rodar — afirmar contra um
# par cuja confiança não foi entregue é repetir a
# tentativa 9. Nenhuma verificação é relaxada em
# lado nenhum: a confiança se estabelece nomeando
# a CA certa, como no #101.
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
# A federação de saída, AFIRMADA (a guarda do
# ticket #101) — só no contexto conjunto: é quando
# o runner passa a CA do par (E2E_BANCADA_CA_EXTRA)
# que existe par pra federar; SUT sozinho não
# federa com ninguém, e a afirmação não roda. A
# tentativa 7 da rodada viva morreu no passo 2 em
# silêncio: a busca com resolve=true devolveu a
# lista vazia e NENHUM WebFinger chegou ao GtS — o
# fetch do PHP morreu no handshake TLS (a âncora
# dele dependia só do SSL_CERT_FILE, o canal do
# ambiente que o consumidor PHP/Guzzle nunca tinha
# exercido nesta bancada; o ini da bancada, no
# compose, é o outro canal) e o produto, por
# desenho, engole a exceção sem registrar nada.
# Afirmar é exercitar a busca de saída DE DENTRO
# do processo PHP pela superfície oficial de
# diagnóstico do produto e julgar o resultado
# nomeado — nunca presumir do boot.
# ----------------------------------------------------------------

extrai_json() {
  # extrai_json <saída>: imprime o objeto JSON de
  # uma saída MISTA de one-off — o ÚLTIMO bloco
  # iniciado por uma linha '{', dele até o fim da
  # saída. É o extrator dos consumidores de saída
  # estruturada deste harness (hoje, só a
  # afirmação abaixo): o compose run nasce um
  # contêiner novo do app, e o entrypoint da
  # imagem (serversideup/php, AUTORUN_ENABLED=
  # true) imprime o banner e as etapas de
  # inicialização (Runtime, storage:link,
  # config:clear, migrate, optimize) ANTES de
  # executar o comando — a saída medida da
  # tentativa 10 (ticket #108) é ruído + objeto,
  # nunca o objeto sozinho, e presumir o stdout
  # puro foi o defeito que matou aquela rodada
  # com o diagnóstico verde. O ruído medido é
  # prefixo: depois do objeto, nada — um bloco
  # que não fecha como JSON é recusado pelo jq
  # de quem chama, nunca tolerado aqui. Sem bloco
  # nenhum, imprime nada: quem chama julga a
  # ausência como a forma fora da medida.
  printf '%s\n' "$1" | awk '
    /^\{/ { bloco = $0; dentro = 1; next }
    dentro { bloco = bloco "\n" $0 }
    END { if (dentro) print bloco }'
}

afirma_federacao() {
  # afirma_federacao: roda o diagnóstico oficial
  # (app:federation, grupo remote, --json) e
  # afirma pelo JSON o check do WebFinger da alice
  # com status ok. A forma da chamada é a dos
  # one-offs (o cinto do #93: -T, o stdin em
  # /dev/null, --no-interaction), mas a morte é
  # DESTA afirmação, não a genérica do oneoff: o
  # que falhou aqui não é um one-off qualquer — é
  # a federação de saída que não se provou. O
  # comando sai 1 quando qualquer check é fail
  # (a forma medida da tag); quem julga é o check
  # nomeado no JSON, não o código de saída. O JSON
  # é lido do OBJETO EXTRAÍDO da saída mista (o
  # extrai_json acima, a correção do #108): a
  # saída crua carrega o ruído do entrypoint antes
  # do objeto, e o jq sobre ela morre no texto
  # pré-JSON mesmo com o diagnóstico verde. Fora
  # da forma afirmada (comando morto, objeto
  # ausente ou ilegível, check ausente ou
  # não-ok), a saída do diagnóstico é impressa
  # ANTES da morte: é ela que o pacote da rodada
  # carrega — o erro medido, não o silêncio da
  # tentativa 7.
  local saida objeto status
  # sem set -e, a saída fica capturada mesmo com o
  # comando saindo 1 (a forma com check em fail):
  # é o JSON dele que a afirmação julga
  saida=$(compose run --rm -T app php artisan \
    app:federation --remote=@alice@probe.local \
    --only=remote --json --no-interaction \
    </dev/null)
  objeto=$(extrai_json "$saida")
  status=""
  if [ -n "$objeto" ]; then
    status=$(printf '%s' "$objeto" | jq -r \
      '[.results[]? | select(.label == "WebFinger acct:alice@probe.local") | .status] | first // ""' \
      2>/dev/null) || status=""
  fi
  if [ "$status" != "ok" ]; then
    printf '%s\n' "$saida" >&2
    erro ERR_PROVISIONAMENTO_FEDERACAO "o diagnóstico de federação do produto não afirmou o WebFinger de alice@probe.local (status lido: '${status:-ausente}'; a saída do app:federation está impressa acima): a federação de saída do PHP não se provou contra o par"
  fi
  printf 'federação de saída afirmada pelo app:federation (WebFinger acct:alice@probe.local: ok)\n'
}

if [ -n "$CA_EXTRA" ]; then
  # a colheita primeiro (#106): a afirmação exercita
  # a desreferência do par pra cá, e é a entrega da
  # confiança que a torna possível — afirmar antes
  # dela é a tentativa 9
  entrega_confianca_ao_par
  afirma_federacao
fi

printf 'PROVISIONAMENTO PIXELFED: VERDE (bia@tested.local, Pixelfed %s)\n' \
  "$VERSAO"
