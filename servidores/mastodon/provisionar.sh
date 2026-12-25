#!/usr/bin/env bash
# provisionar.sh — provisionamento determinístico do
# Mastodon como tested server (SUT) da bancada
# (tickets #7/#68): confere o pino (versão + digests,
# como PARÂMETRO — a decisão do ticket #70), gera os
# segredos da instância por one-off ANTES do boot,
# prepara o banco por one-off, sobe o Caddy de
# tested.local, extrai a CA interna, monta o bundle
# conjunto, sobe a composição inteira (web, streaming,
# sidekiq, db, redis), cria a conta da bia pelo
# tootctl, obtém o token dela pela dança app +
# authorization code e verifica as superfícies
# públicas (WebFinger, ator, outbox) e o estado da
# conta — tudo com esperas nomeadas, sem passo manual.
# O desenho é docs/mastodon.md; o mapa da superfície
# real está no ticket #7.
#
# Pré-condição da rodada conjunta: o harness do
# GoToSocial já subiu — é ele o dono da rede selada
# (bancada-gotosocial_bancada), da subnet dela e da CA
# de probe.local. Sem a rede, este provisionamento
# morre nomeado no preflight (ERR_PROVISIONAMENTO_REDE):
# SUT sozinho não federa com ninguém, e rede criada
# por fora esconderia a ausência do outro lado.
#
# A senha da bia NÃO é persistida: o tootctl a imprime
# UMA vez no stdout da criação, ela serve à dança da
# mesma corrida e é descartada. Se uma corrida
# posterior achar o token inválido sem ter a senha
# (a conta já existe), a recuperação é o one-off
# `tootctl accounts modify --reset-password`, que
# imprime a senha nova uma vez — a dança recomeça
# dela. Senha em arquivo nenhum, nunca.
#
# Configuração (do .env DESTE diretório — ver
# env.example; nunca valor em arquivo versionado):
#   E2E_MASTODON_VERSAO   a linha pinada (5.0.4, a
#                          corrente; a stack final
#                          roda também a 4.7.10 com os
#                          digests dela — o pino é
#                          parâmetro, não fork).
#   E2E_MASTODON_DIGEST   o digest da imagem do
#                          produto naquela versão.
#   E2E_MASTODON_STREAMING_DIGEST
#                          o digest da imagem do
#                          streaming naquela versão.
#   E2E_MASTODON_EMAIL    o e-mail da bia.
#   E2E_MASTODON_TOKEN    o token da bia; nasce vazio
#                          e o provisionamento o
#                          preenche pela dança.
#   E2E_MASTODON_DIRETORIO o diretório deste harness
#                          (padrão: o do script).
#   E2E_BANCADA_CA_EXTRA  arquivo de CA a anexar ao
#                          bundle (a raiz do GoToSocial,
#                          na rodada conjunta — quem
#                          passa é o runner).
#   E2E_MASTODON_DRIVER   caminho do driver do
#                          Mastodon no checkout: a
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
# A janela do boot é a da decisão do #70 (minutos,
# não os 120s dos SUTs leves): E2E_TIMEOUT_BOOT tem
# padrão 600 aqui — a pilha Rails + Node demora o
# que demora, e a espera nomeada é quem diz.

set -u

DIR=${E2E_MASTODON_DIRETORIO:-$(cd "$(dirname "$0")" && pwd)}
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
# caminho DESTE script (servidores/mastodon tem dois
# níveis dentro da árvore). Quando o script é a cópia
# que o runner faz pra área da rodada, o caminho dele
# não é a árvore — aí quem ancora é a env do driver,
# como no harness do Trama; sem árvore de nenhum dos
# dois jeitos, a morte é nomeada ANTES de qualquer
# chamada — espera silenciosamente quebrada foi o
# defeito derivado do ticket #41.
RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
if [ ! -f "$RAIZ/lib/esperar.sh" ] \
  && [ -n "${E2E_MASTODON_DRIVER:-}" ]; then
  RAIZ=$(cd "$(dirname "$E2E_MASTODON_DRIVER")/../.." && pwd)
fi
if [ ! -f "$RAIZ/lib/esperar.sh" ]; then
  erro ERR_PROVISIONAMENTO_ARVORE "lib/esperar.sh não encontrada a partir de $DIR (harness copiado sem E2E_MASTODON_DRIVER?)"
fi
# shellcheck source=../../lib/esperar.sh
. "$RAIZ/lib/esperar.sh"

# o ambiente do processo vence o .env (é como o
# runner injeta a rodada); o .env é o valor de repouso
VERSAO=${E2E_MASTODON_VERSAO:-$(le_env E2E_MASTODON_VERSAO)}
DIGEST=${E2E_MASTODON_DIGEST:-$(le_env E2E_MASTODON_DIGEST)}
DIGEST_STREAMING=${E2E_MASTODON_STREAMING_DIGEST:-$(le_env E2E_MASTODON_STREAMING_DIGEST)}
EMAIL=${E2E_MASTODON_EMAIL:-$(le_env E2E_MASTODON_EMAIL)}
EMAIL=${EMAIL:-bia@tested.local}
TOKEN=$(le_env E2E_MASTODON_TOKEN)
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
# Preflight: o pino, a rede e o compose — tudo
# nomeado, tudo antes de gerar segredo ou subir
# qualquer coisa (a árvore incompleta e o pino vazio
# morrem aqui, não no meio da rodada: tickets #20/#37)
# ----------------------------------------------------------------

if [ -z "$VERSAO" ] \
  || ! printf '%s' "$VERSAO" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  erro ERR_PROVISIONAMENTO_PINO "E2E_MASTODON_VERSAO malformada no .env: '$VERSAO' (esperado X.Y.Z — ver env.example)"
fi
for par in "$DIGEST:E2E_MASTODON_DIGEST" \
  "$DIGEST_STREAMING:E2E_MASTODON_STREAMING_DIGEST"; do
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
# o pino tem que FLUIR pro compose: a interpolação
# versão+digest nas duas imagens é o que faz da
# versão parâmetro — compose com a imagem cravada é
# fork disfarçado
if ! grep -qF 'mastodon:v${E2E_MASTODON_VERSAO' "$DIR/compose.yaml" \
  || ! grep -qF '@sha256:${E2E_MASTODON_DIGEST' "$DIR/compose.yaml" \
  || ! grep -qF '@sha256:${E2E_MASTODON_STREAMING_DIGEST' "$DIR/compose.yaml"; then
  erro ERR_PROVISIONAMENTO_PINO "o compose não interpola o pino (versão/digests fora das imagens): o pino é parâmetro, não fork"
fi

# a rede declarada neste compose é a canônica, a do
# dono — e ela existe (o GoToSocial já subiu). Rede
# com outro nome nunca existiu ao vivo (ticket #37);
# rede ausente é o outro lado que não subiu. As duas
# coisas morrem aqui, nomeadas (a régua do ticket #33,
# agora nos três SUTs).
NOME_REDE=$(sed -n 's/.*name: \(.*_bancada\)/\1/p' \
  "$DIR/compose.yaml" | head -n 1)
if [ "$NOME_REDE" != "bancada-gotosocial_bancada" ]; then
  erro ERR_PROVISIONAMENTO_REDE "o compose declara a rede '$NOME_REDE'; a canônica da bancada é bancada-gotosocial_bancada (a do dono, o harness do GoToSocial)"
fi
if ! docker network inspect bancada-gotosocial_bancada \
  >/dev/null 2>&1; then
  erro ERR_PROVISIONAMENTO_REDE "a rede bancada-gotosocial_bancada não existe: o harness do GoToSocial (o dono) ainda não subiu"
fi
# a subnet da rede do dono e o ALLOWED_PRIVATE_ADDRESSES
# deste compose têm que ser O MESMO CIDR: a knob fora
# da subnet é SSRF liberado pro lugar errado (ou
# federação morta pro lugar certo) — a coerência é
# preflight, não descoberta da rodada
SUBNET_DONO=$(sed -n 's/.*subnet: //p' \
  "$RAIZ/servidores/gotosocial/compose.yaml" | head -n 1)
ALLOWLIST=$(sed -n 's/.*ALLOWED_PRIVATE_ADDRESSES: *//p' \
  "$DIR/compose.yaml" | head -n 1 | tr -d '"')
if [ -z "$SUBNET_DONO" ] || [ "$ALLOWLIST" != "$SUBNET_DONO" ]; then
  erro ERR_PROVISIONAMENTO_REDE "ALLOWED_PRIVATE_ADDRESSES ('$ALLOWLIST') difere da subnet da rede do dono ('$SUBNET_DONO'): a knob da rede selada é o CIDR da bancada, nem mais nem menos"
fi
# a knob da postura de federação (ticket #77), na
# mesma régua: na 5.0 o padrão de AUTHORIZED_FETCH
# é `actors` — o documento do ator só sai pra
# busca ASSINADA, e a sonda da bancada não é
# servidor federado nem tem chave. Sem a knob em
# `none` no compose, a verificação do ator lá
# embaixo é impossível por construção e a espera
# morre em 120s de silêncio (a tentativa 3 da
# rodada viva): a coerência é preflight, aqui —
# os valores declarados no compose, todos, têm
# que ser exatamente `none`
POSTURAS=$(sed -n 's/.*AUTHORIZED_FETCH: *//p' \
  "$DIR/compose.yaml" | tr -d '"' | sort -u)
if [ "$POSTURAS" != "none" ]; then
  erro ERR_PROVISIONAMENTO_REDE "AUTHORIZED_FETCH ('$POSTURAS') fora de 'none' no compose: na 5.0 o padrão (actors) só serve o ator a busca assinada e a sonda da bancada não tem chave — a postura da bancada é 'none', declarada no compose"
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
ESTADO=${TMPDIR:-/tmp}/e2e-mastodon-$RUN_ID
mkdir -p "$ESTADO"
garante_modo "$ESTADO" 777
TMP_EF=$(mktemp -d)
garante_modo "$TMP_EF" 777
trap 'rm -rf "$TMP_EF"' EXIT

# ----------------------------------------------------------------
# Os segredos da instância, por one-off, ANTES do
# boot: sem SECRET_KEY_BASE, OTP_SECRET, o par VAPID
# e as três chaves de criptografia o Mastodon RECUSA
# subir (o mapa do #7) — então eles nascem aqui, do
# próprio software, e pousam no .env (modo 600) com o
# prefixo do harness. Quem já existe é reaproveitado:
# segredo regenerado invalidaria a instância viva.
# A senha do banco interno nasce no mesmo bloco (é
# segredo como os outros; o db e os serviços a leem
# do mesmo .env).
# ----------------------------------------------------------------

segredo_falta() {
  # segredo_falta <chave>: 0 se a chave não tem valor
  # utilizável no .env nem no ambiente.
  local v
  v=$(le_env "E2E_MASTODON_$1")
  [ -z "$v" ]
}

oneoff() {
  # oneoff <args...>: um comando one-off no serviço
  # web, com a saída capturada em ONEOFF_SAIDA.
  ONEOFF_SAIDA=$(compose run --rm web "$@") \
    || erro ERR_PROVISIONAMENTO "o one-off falhou: $*"
}

if segredo_falta SECRET_KEY_BASE \
  || segredo_falta OTP_SECRET \
  || segredo_falta DB_SENHA \
  || segredo_falta VAPID_PRIVATE_KEY \
  || segredo_falta VAPID_PUBLIC_KEY \
  || segredo_falta ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY \
  || segredo_falta ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY \
  || segredo_falta ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT; then
  touch "$ENV_ARQ"
  chmod 600 "$ENV_ARQ" \
    || erro ERR_PROVISIONAMENTO_PERMISSAO "sem permissão pra ajustar o modo de $ENV_ARQ pra 600"
  if segredo_falta SECRET_KEY_BASE; then
    oneoff bundle exec rails secret
    grava_env E2E_MASTODON_SECRET_KEY_BASE \
      "$(printf '%s' "$ONEOFF_SAIDA" | tail -n 1 | tr -d '[:space:]')"
  fi
  if segredo_falta OTP_SECRET; then
    oneoff bundle exec rails secret
    grava_env E2E_MASTODON_OTP_SECRET \
      "$(printf '%s' "$ONEOFF_SAIDA" | tail -n 1 | tr -d '[:space:]')"
  fi
  if segredo_falta DB_SENHA; then
    oneoff bundle exec rails secret
    grava_env E2E_MASTODON_DB_SENHA \
      "$(printf '%s' "$ONEOFF_SAIDA" | tail -n 1 | tr -d '[:space:]')"
  fi
  if segredo_falta VAPID_PRIVATE_KEY \
    || segredo_falta VAPID_PUBLIC_KEY; then
    oneoff bundle exec rake mastodon:webpush:generate_vapid_key
    grava_env E2E_MASTODON_VAPID_PRIVATE_KEY \
      "$(printf '%s' "$ONEOFF_SAIDA" | sed -n 's/^VAPID_PRIVATE_KEY=//p' | head -n 1)"
    grava_env E2E_MASTODON_VAPID_PUBLIC_KEY \
      "$(printf '%s' "$ONEOFF_SAIDA" | sed -n 's/^VAPID_PUBLIC_KEY=//p' | head -n 1)"
  fi
  if segredo_falta ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY \
    || segredo_falta ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY \
    || segredo_falta ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT; then
    oneoff bundle exec rails db:encryption:init
    grava_env E2E_MASTODON_ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY \
      "$(printf '%s' "$ONEOFF_SAIDA" | sed -n 's/^ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=//p' | head -n 1)"
    grava_env E2E_MASTODON_ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY \
      "$(printf '%s' "$ONEOFF_SAIDA" | sed -n 's/^ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=//p' | head -n 1)"
    grava_env E2E_MASTODON_ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT \
      "$(printf '%s' "$ONEOFF_SAIDA" | sed -n 's/^ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=//p' | head -n 1)"
  fi
  # segredo que o one-off não devolveu é morte
  # nomeada aqui, não boot recusado adiante
  for chave in SECRET_KEY_BASE OTP_SECRET DB_SENHA \
    VAPID_PRIVATE_KEY VAPID_PUBLIC_KEY \
    ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY \
    ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY \
    ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT; do
    if segredo_falta "$chave"; then
      erro ERR_PROVISIONAMENTO "o one-off não devolveu o segredo $chave"
    fi
  done
  printf 'segredos da instância gerados por one-off e gravados no .env\n'
fi

# o preparo do banco, one-off, antes do up: cria o
# schema e roda as migrações (db:prepare é
# idempotente por desenho — rodar de novo é o uso
# normal dele)
compose run --rm web bundle exec rails db:prepare >/dev/null \
  || erro ERR_PROVISIONAMENTO "o db:prepare falhou"
printf 'banco preparado (db:prepare)\n'

# ----------------------------------------------------------------
# Caddy e a CA deste harness (a raiz nasce assíncrona
# ao up: a extração é sob a espera nomeada
# MASTODON_CA, a lição do ticket #41)
# ----------------------------------------------------------------

compose up -d caddy >/dev/null \
  || erro ERR_PROVISIONAMENTO "o Caddy de tested.local não subiu"

extrai_ca() {
  compose cp \
    caddy:/data/caddy/pki/authorities/local/root.crt \
    "$DIR/.bancada/ca-raiz.crt" >/dev/null 2>&1
}
esperar MASTODON_CA extrai_ca "$ESPERA_TIMEOUT_BOOT" \
  >/dev/null \
  || erro ERR_PROVISIONAMENTO_CA "a raiz da CA interna do Caddy não apareceu em ${ESPERA_TIMEOUT_BOOT}s"
garante_modo "$DIR/.bancada" 755
garante_modo "$DIR/.bancada/ca-raiz.crt" 644
garante_modo "$ESTADO" 777
garante_modo "$TMP_EF" 777

# o bundle da fiação conjunta: a raiz deste harness
# e, quando o runner a passa, a raiz extra (a do
# GoToSocial) — é ele que os serviços validam via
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
# dos outros harnesses: --profile sonda, -T,
# --no-deps, as quatro montagens e o bundle como CA
# — divergência entre os wrappers é defeito (a
# lição do ticket #37).
# ----------------------------------------------------------------

CURL_BANCADA=$DIR/.bancada/curl-bancada.sh
{
  printf '%s\n' '#!/usr/bin/env bash'
  printf '%s\n' '# Gerado por servidores/mastodon/provisionar.sh — não editar.'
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
# da decisão do #70: minutos — MASTODON_BOOT sobre o
# orçamento de E2E_TIMEOUT_BOOT, padrão 600 aqui)
# ----------------------------------------------------------------

compose up -d >/dev/null \
  || erro ERR_PROVISIONAMENTO "a composição do Mastodon não subiu"

sonda_boot() {
  [ "$(sonda_http https://tested.local/api/v2/instance)" = "200" ]
}
esperar MASTODON_BOOT sonda_boot "$ESPERA_TIMEOUT_BOOT" \
  >/dev/null \
  || erro ERR_PROVISIONAMENTO "o Mastodon não respondeu /api/v2/instance em ${ESPERA_TIMEOUT_BOOT}s"

# ----------------------------------------------------------------
# A conta da bia: o WebFinger dela respondendo
# dispensa o tootctl (a conta já existe — criar de
# novo é erro). Sem ele: o create one-off, com a
# senha capturada do stdout (a linha `New password:`)
# pra dança DESTA corrida — ela não pousa em arquivo
# nenhum.
# ----------------------------------------------------------------

SENHA_BIA=""
if [ "$(sonda_http "$WF_URL")" != "200" ]; then
  SAIDA_TOOTCTL=$(compose run --rm web bundle exec tootctl \
    accounts create bia --email "$EMAIL" \
    --confirmed --approve 2>/dev/null) \
    || erro ERR_PROVISIONAMENTO "o tootctl accounts create falhou"
  SENHA_BIA=$(printf '%s' "$SAIDA_TOOTCTL" \
    | sed -n 's/^New password: //p' | head -n 1)
  if [ -z "$SENHA_BIA" ]; then
    erro ERR_PROVISIONAMENTO "o tootctl não devolveu a senha da bia no stdout (New password:)"
  fi
  printf 'conta criada pelo tootctl: bia (%s)\n' "$EMAIL"
fi

# ----------------------------------------------------------------
# O token da bia: o da rodada vale enquanto autenticar
# (verify_credentials); sem ele ou recusado, a dança
# app + authorization code o obtém — não há comando
# de token no tootctl e o password grant foi removido
# (o mapa do #7). A dança é pela sonda, com o jar de
# cookies no estado da rodada, e cada passo tem o
# código esperado afirmado: passo fora da ordem é
# ERR_PROVISIONAMENTO_OAUTH, nunca tolerância. Os
# POSTs de formulário web (sign_in e a aprovação)
# submetem o formulário como a página o entregou,
# na mesma sessão — o Mastodon é Rails com
# protect_from_forgery (a lição do #73: sem o
# token, o POST morre em 422 antes de a senha ser
# verificada) e com a sessão no cookie e o reset
# de CSRF do Devise no login (a lição do #75: o
# token da página só valida com a sessão que a
# resposta dela devolveu — cada busca de página
# de formulário guarda o cookie da resposta, e
# cada POST submete os campos ocultos daquele
# formulário, todos, com escopo de formulário).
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

campos_formulario() {
  # campos_formulario <html> <action>: os campos
  # ocultos do PRIMEIRO formulário com esse action
  # na página, um nome=valor por linha, na ordem
  # do documento — a submissão como a página a
  # entregou (#75). O escopo é o formulário, nunca
  # a página inteira: a página de consentimento
  # tem dois formulários pro mesmo action com
  # tokens por formulário distintos, e a colheita
  # de página inteira acerta o token por acidente
  # de ordem (e, com .* guloso, o do último
  # formulário da linha) — nunca por construção.
  printf '%s' "$1" | awk -v act="$2" '
    BEGIN { dentro = 0 }
    {
      linha = $0
      if (!dentro) {
        if (index(linha, "<form") \
          && index(linha, "action=\"" act "\"")) {
          dentro = 1
        } else {
          next
        }
      }
      resto = linha
      while (1) {
        ii = index(resto, "<input")
        ci = index(resto, "</form>")
        if (ci > 0 && (ii == 0 || ci < ii)) { exit }
        if (ii == 0) { break }
        resto = substr(resto, ii)
        j = index(resto, ">")
        if (j == 0) { break }
        tag = substr(resto, 1, j)
        if (index(tag, "type=\"hidden\"")) { print tag }
        resto = substr(resto, j + 1)
      }
      if (index(linha, "</form>")) { exit }
    }' | while IFS= read -r tag; do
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
  # submete_formulario <jar> <url> <action> <html>
  # <cabec|-> [campo=valor ...]: POST no url com
  # os campos ocultos do formulário de <action>
  # extraídos de <html>, mais os campos extras
  # (as credenciais do sign_in), na sessão do jar
  # (o jar entra E sai: -b e -c — a sessão que a
  # resposta trouxer é a da dança). Imprime o
  # código HTTP; com <cabec>, os cabeçalhos da
  # resposta pousam nesse arquivo (o Location da
  # aprovação). Formulário sem authenticity_token
  # é morte nomeada aqui: a dança não posta
  # formulário sem ele (#73).
  local jar=$1 url=$2 acao=$3 html=$4 cabec=$5
  shift 5
  local campos args=() linha extra cod
  campos=$(campos_formulario "$html" "$acao")
  if ! printf '%s\n' "$campos" \
    | grep -q '^authenticity_token='; then
    erro ERR_PROVISIONAMENTO_OAUTH "o formulário de $acao não trouxe authenticity_token (a dança não posta formulário sem ele)"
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
  opcoes+=("${args[@]}" -o /dev/null
    -w '%{http_code}' "$url")
  cod=$(sonda "${opcoes[@]}" 2>/dev/null) || cod="000"
  printf '%s' "$cod"
}

danca_oauth() {
  # dança_oauth <senha>: roda a dança inteira e
  # imprime o access token obtido.
  local senha=$1 jar=$ESTADO/cookies.txt
  local cabec=$ESTADO/cabecalhos.txt
  rm -f "$jar" "$cabec"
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
  # 2. a abertura do fluxo: GET no authorize grava a
  # sessão e redireciona pro sign_in (302)
  local cod
  cod=$(sonda -c "$jar" -o /dev/null -w '%{http_code}' \
    "https://tested.local/oauth/authorize?client_id=$cid&redirect_uri=$REDIR_OOB_ENC&response_type=code&scope=read+write+follow" \
    2>/dev/null) || cod="000"
  if [ "$cod" != "302" ]; then
    erro ERR_PROVISIONAMENTO_OAUTH "a abertura do authorize devolveu HTTP $cod (esperado 302)"
  fi
  # 3. o sign_in: os POSTs de formulário do Mastodon
  # exigem o authenticity_token da sessão (Rails,
  # protect_from_forgery with: :exception — a
  # superfície medida no #73: sem o token, 422 antes
  # de a senha ser verificada; foi a morte da
  # tentativa 1 da rodada viva). A página de login
  # vem primeiro, na MESMA sessão (o cookie da
  # resposta guardado: -b e -c), e o POST submete o
  # formulário dela como a página o entregou — os
  # campos ocultos daquele formulário, com escopo
  # de formulário (#75) — mais as credenciais, que
  # são os campos visíveis dela.
  local pagina_login
  pagina_login=$(sonda -b "$jar" -c "$jar" \
    https://tested.local/auth/sign_in 2>/dev/null) \
    || erro ERR_PROVISIONAMENTO_OAUTH "a página de login falhou (transporte)"
  cod=$(submete_formulario "$jar" \
    https://tested.local/auth/sign_in \
    '/auth/sign_in' "$pagina_login" - \
    "user[email]=$EMAIL" "user[password]=$senha")
  if [ "$cod" != "302" ]; then
    erro ERR_PROVISIONAMENTO_OAUTH "o sign_in devolveu HTTP $cod (esperado 302)"
  fi
  # 4. o authorize de novo, já com dona: a página de
  # consentimento (200, com o formulário dela). O
  # cookie da resposta é GUARDADO (-b e -c): a
  # sessão é cookie_store e o token CSRF bruto foi
  # resetado no sign_in (o Devise) — o token novo
  # mora na sessão que ESTA resposta devolve, e
  # descartá-la é postar o token certo com a
  # sessão errada (a morte da tentativa 2, #75).
  local pagina
  pagina=$(sonda -b "$jar" -c "$jar" \
    "https://tested.local/oauth/authorize?client_id=$cid&redirect_uri=$REDIR_OOB_ENC&response_type=code&scope=read+write+follow" \
    2>/dev/null) \
    || erro ERR_PROVISIONAMENTO_OAUTH "o authorize com sessão falhou (transporte)"
  printf '%s' "$pagina" | grep -q 'action="/oauth/authorize"' \
    || erro ERR_PROVISIONAMENTO_OAUTH "o authorize não devolveu a página de consentimento"
  # 5. a aprovação: POST no authorize → 302 com o
  # código no Location. O POST submete o
  # formulário de consentimento como a página o
  # entregou: os sete campos ocultos DO
  # formulário de aprovar (o token dele — a
  # página tem um segundo formulário, o de negar,
  # com o token dele, que não aprova: tokens por
  # formulário — e client_id, redirect_uri,
  # code_challenge, code_challenge_method, state,
  # response_type e scope como vieram), sem
  # reconstruir subconjunto nenhum.
  cod=$(submete_formulario "$jar" \
    https://tested.local/oauth/authorize \
    '/oauth/authorize' "$pagina" "$cabec")
  if [ "$cod" != "302" ]; then
    erro ERR_PROVISIONAMENTO_OAUTH "a aprovação devolveu HTTP $cod (esperado 302)"
  fi
  local codigo
  codigo=$(sed -n 's/^[Ll]ocation: .*code=//p' "$cabec" \
    | head -n 1 | tr -d '\r\n ')
  if [ -z "$codigo" ]; then
    erro ERR_PROVISIONAMENTO_OAUTH "a aprovação não devolveu código no Location"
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
    # perdeu com a corrida dela: a recuperação é o
    # reset-password do tootctl (a senha nova é
    # impressa uma vez, como a da criação)
    SAIDA_RESET=$(compose run --rm web bundle exec tootctl \
      accounts modify bia --reset-password 2>/dev/null) \
      || erro ERR_PROVISIONAMENTO_OAUTH "o tootctl accounts modify --reset-password falhou"
    SENHA_BIA=$(printf '%s' "$SAIDA_RESET" \
      | sed -n 's/^New password: //p' | head -n 1)
    if [ -z "$SENHA_BIA" ]; then
      erro ERR_PROVISIONAMENTO_OAUTH "o reset-password não devolveu a senha nova no stdout (New password:)"
    fi
    printf 'senha da bia renovada pelo reset-password (recuperação do token)\n'
  fi
  NOVO_TOKEN=$(danca_oauth "$SENHA_BIA")
  if [ -z "$NOVO_TOKEN" ]; then
    erro ERR_PROVISIONAMENTO_OAUTH "a dança não devolveu access token"
  fi
  grava_env E2E_MASTODON_TOKEN "$NOVO_TOKEN"
  TOKEN=$NOVO_TOKEN
  token_valido "$TOKEN" \
    || erro ERR_PROVISIONAMENTO_OAUTH "o token recém-obtido não autentica a bia"
  printf 'token da bia obtido pela dança OAuth e gravado no .env\n'
fi

# ----------------------------------------------------------------
# As verificações nomeadas da superfície pública — e
# a afirmação do estado da conta (a lição do ticket
# #62: a bia nasce ABERTA por desenho do Mastodon,
# mas aberto AFIRMADO, nunca presumido — conta
# trancada é ERR_PROVISIONAMENTO_TRANCADA nomeado,
# não Follow que nunca materializa)
# ----------------------------------------------------------------

# As sondas deste bloco IMPRIMEM o observado —
# código HTTP e trecho do corpo, a cada sondagem,
# e a evidência no sucesso (ticket #77): a forma
# antiga capturava o corpo numa variável, não
# imprimia nada nem no sucesso nem na falha, e a
# espera que expirava relatava «última saída da
# sonda: (vazia)» — a resposta real (o 401 da
# postura actors) foi descartada em silêncio por
# 120s na tentativa 3. Espera que expira nomeia a
# última resposta real da sonda, nunca vazio.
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
esperar MASTODON_WEBFINGER webfinger_ok \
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
esperar MASTODON_ATOR ator_ok \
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
esperar MASTODON_OUTBOX outbox_ok \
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

printf 'PROVISIONAMENTO MASTODON: VERDE (bia@tested.local, Mastodon %s)\n' \
  "$VERSAO"
