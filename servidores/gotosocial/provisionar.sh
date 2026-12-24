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
#                      (padrão: o diretório deste script).
#   E2E_GTS_DRIVER     o driver do GtS (padrão: o deste
#                      repo, derivado da raiz — da posição
#                      do harness, ou da posição do driver
#                      quando ele é explícito). Sem a
#                      árvore completa (drivers/, lib/,
#                      corpus/) o script morre com
#                      ERR_PROVISIONAMENTO_ARVORE: o
#                      harness não é copiável sozinho pra
#                      área, copia-se o checkout inteiro
#                      (correção do ticket #20).
#   E2E_GTS_URL        base da instância (padrão
#                      https://probe.local, sem porta:
#                      não há porta publicada no host —
#                      correção do ticket #22); explícita
#                      vence o padrão.
#   E2E_CURL           o comando HTTP de base (padrão
#                      curl; os testes offline injetam o
#                      stub). Depois do boot, as chamadas
#                      passam pelo wrapper que este script
#                      monta em .bancada/curl-bancada.sh:
#                      um `docker compose run` do serviço
#                      sonda (imagem de curl pinada), que
#                      executa o curl DENTRO da rede
#                      selada — probe.local resolve pelo
#                      alias e o TLS é conferido pela raiz
#                      da CA interna extraída do Caddy
#                      (--cacert /ca/ca-raiz.crt, montada
#                      de .bancada/), exportado ao driver
#                      como E2E_GTS_CURL (ticket #22).
#                      Nada de porta publicada, nada de
#                      --resolve, nada de /etc/hosts,
#                      nada de -k.
#   E2E_RUN_ID         id usado no marcador do P1 (padrão
#                      "provisionamento").
# Do .env do harness: E2E_GTS_SENHA_ALICE (obrigatória)
# e E2E_GTS_TOKEN (este script preenche).
#
# Ordem (ticket #27, pós-4ª rodada do
# tulipa-infra#303): escrita administrativa pela CLI do
# GtS roda como processo separado sobre o SQLite e NÃO
# invalida o cache em memória do daemon em execução — a
# conta criada fica gravada no banco e invisível pro
# servidor (WebFinger e ator em 404 pela espera inteira).
# Régua: toda escrita pela CLI é seguida de restart do
# serviço e de nova espera de boot nomeada, antes de
# qualquer sonda que dependa dela. Hoje a única escrita
# é o `admin account create` da seção 2 (a conta nasce
# confirmada; não há confirmar/promover no script) —
# comando administrativo futuro já nasce sob a régua.
#
# OAuth (ticket #29, pós-5ª rodada do
# tulipa-infra#303): a sessão do fluxo nasce na ABERTURA
# do /oauth/authorize — é ela quem grava redirect_uri e
# os parâmetros do app na sessão (e responde 303 pro
# sign_in); o login vem depois, com o cookie dessa
# sessão, e responde 302 (não 200); a página de
# consentimento não tem campo nenhum a colher (só o
# botão de aprovação); o POST dela, de corpo vazio,
# responde 302 com o código no cabeçalho Location.
# Régua da seção 3: cada passo espera o seu código
# exato — divergência morre nomeada no passo que
# divergiu, nunca empurrada pro passo seguinte.
# Authorize chamado sobre sessão nascida no sign_in é
# 500 no servidor real ("key redirect_uri not found in
# session"): a ordem é a correção, não a tolerância.
#
# Authorized Fetch (ticket #31, pós-6ª rodada do
# tulipa-infra#303): o documento do ator é superfície de
# federação e o 0.22.6 o protege com Authorized Fetch —
# GET /users/alice sem HTTP Signature responde 401
# ("http request wasn't signed or http signature was
# invalid: (verifier)"), com Bearer também, e não há
# flag de servidor pra desligar: o middleware
# AuthenticateFederatedRequest impõe. A sonda do ator
# (seção 6) busca ASSINADA, como um par remoto faria:
# identidade própria da bancada — a identidade-sonda, em
# sonda/ ao lado deste script (par RSA fixo versionado;
# o documento público dela é servido pelo Caddy em
# sonda.local) —, string de assinatura (request-target)
# host date, Date fresco a cada tentativa, assinatura
# calculada no host com openssl (a imagem da sonda é só
# curl, sem openssl; os cabeçalhos viajam como -H pelo
# wrapper). A ferramenta inteira é conferida no
# preflight, antes do boot (chave presente, openssl
# presente, assinar-e-verificar com o par):
# ERR_PROVISIONAMENTO_ASSINATURA. E pra o daemon
# VERIFICAR a assinatura, ele desreferencia o keyId —
# o documento da sonda é HTTPS da CA interna, e a loja
# de confiança dele ganha essa raiz pelo SSL_CERT_FILE
# do compose (a montagem /ca-bancada do diretório
# .bancada): dentro da rede selada, a CA da bancada é a
# âncora, como o desenho do Caddyfile previa desde o #5.
#
# Nome da rede (ticket #37, pós-preparação da rodada
# inaugural no tulipa-infra#378): a rede da bancada
# nasce do `name:` deste compose (projeto
# bancada-gotosocial → rede bancada-gotosocial_bancada)
# e o harness do SUT a consome como externa por esse
# nome. A primeira versão do harness do Trama declarava
# outro nome (e2e-gotosocial_bancada, que nunca existiu
# ao vivo) e a preparação da rodada inaugural morreu
# nele. Régua: o nome canônico é conferido nos
# preflights dos DOIS provisionamentos, antes do boot —
# aqui, o dono confere o próprio `name:`; lá, o
# consumidor confere o nome externo que declara. A
# morte é a do preflight de rede:
# ERR_PROVISIONAMENTO_REDE.
#
# SSRF (ticket #33, pós-7ª rodada do
# tulipa-infra#303): desreferenciar o keyId também é
# DISCAGEM do cliente HTTP do daemon, e o 0.22.6 recusa
# discar pra faixas privadas/reservadas por padrão
# ("dial within blocked / reserved IP range"):
# sonda.local resolve pro IP da rede interna da bancada
# e a busca assinada da 7ª rodada morreu em 401 sem o
# daemon sequer buscar o documento da sonda. A exceção
# é declarada e estreita: o http-client.allow-ips do
# compose (GTS_HTTP_CLIENT_ALLOW_IPS) com a sub-rede
# exata da bancada — a mesma do ipam e do
# trusted-proxies; a allowlist é conferida ANTES dos
# bloqueios hardcoded e todo o resto da proteção segue
# de pé, com Authorized Fetch e verificação de
# assinatura intactos: a bancada declara a própria LAN
# confiável pro cliente HTTP, não desliga proteção
# nenhuma. E a coerência dos três lugares onde o CIDR
# mora é conferida no preflight de rede deste script,
# antes do boot: divergência ou allowlist ausente é
# ERR_PROVISIONAMENTO_REDE.
#
# Destrave da alice (ticket #62, do mecanismo
# identificado no ticket #59): a conta criada pela CLI
# nasce LOCKED por desenho do GoToSocial 0.22.6 — o
# `admin account create` monta a conta sem o campo
# Locked e o modelo o declara com default:true (a suíte
# do próprio GtS o afirma) — e com o alvo locked, o
# worker do Follow grava o FollowRequest e retorna em
# silêncio: sem relação, sem Accept, sem erro, sem log
# (a 3ª tentativa da rodada viva do archelon,
# tulipa-infra#406, mediu; o #59 nomeou). A coreografia
# não aprova pedido nenhum, então a bancada roda com a
# alice destravada por desenho: a seção 4, logo depois
# do perfil, manda `locked=false` pelo
# update_credentials no token dela e AFIRMA o resultado
# pelo verify_credentials — locked tem que voltar false
# antes de o test server ser declarado pronto, senão a
# morte é ERR_PROVISIONAMENTO_DESTRAVE. Destrave sem
# afirmação seria o mesmo silêncio com outro nome.
#
# Permissões (ticket #24, pós-3ª rodada do
# tulipa-infra#303): a sonda roda como uid 100
# (curlimages/curl) e lê/escreve os artefatos montados
# nela — a CA em /ca, o corpo/jar no tmp, a mídia do
# corpus pela montagem da raiz. Todo artefato montado
# nasce com o modo garantido e conferido por este
# script (CA 644, .bancada 755, tmp 777, estado 777), e
# o diretório de estado é criado AQUI, como quem roda o
# script, antes de o wrapper existir — montagem de
# caminho inexistente nasceria do daemon como root:root
# e o driver não escreveria o estado. Sem garantia de
# permissão, o erro é ERR_PROVISIONAMENTO_PERMISSAO.

set -u

DIR=${E2E_GTS_DIRETORIO:-$(cd "$(dirname "$0")" && pwd)}
ENV_ARQ=$DIR/.env
RUN_ID=${E2E_RUN_ID:-provisionamento}
EMAIL=alice@probe.local
HANDLE=alice@probe.local
BIO="Usuária padrão do test server da bancada e2e de federação."

morrer() {
  printf 'ERR_PROVISIONAMENTO_%s: %s\n' "$1" "$2" >&2
  exit 2
}

garante_modo() {
  # garante_modo <caminho> <modo>: aplica o modo e confere
  # o resultado — é a garantia da classe de permissões do
  # ticket #24: a sonda (uid 100) só acessa o artefato
  # montado se o modo estiver de pé. Aplicar sem conferir
  # não é garantia; conferir sem aplicar não fecha a
  # classe (umask de quem roda decide o padrão). Sem o
  # modo conferido, erro nomeado.
  local caminho=$1 modo=$2 atual
  chmod "$modo" "$caminho" 2>/dev/null \
    || morrer PERMISSAO "chmod $modo falhou em $caminho — sem o modo garantido a sonda (uid 100) não acessa o artefato montado"
  atual=$(stat -c %a "$caminho" 2>/dev/null) || atual=""
  [ "$atual" = "$modo" ] \
    || morrer PERMISSAO "modo de $caminho é ${atual:-<ilegível>}, não $modo — sem o modo garantido a sonda (uid 100) não acessa o artefato montado"
}

le_env() {
  # le_env <chave>: o valor da chave no .env do harness
  # (vazio quando a chave não está lá)
  sed -n "s/^$1=//p" "$ENV_ARQ" | head -n 1
}

[ -f "$ENV_ARQ" ] \
  || morrer AMBIENTE ".env não encontrado em $DIR (copie do env.example)"
SENHA=$(le_env E2E_GTS_SENHA_ALICE)
[ -n "$SENHA" ] \
  || morrer AMBIENTE "E2E_GTS_SENHA_ALICE vazia no .env de $DIR"

# URL efetiva: a explícita vence; senão o padrão da
# bancada, sem porta (não há porta publicada — #22)
URL=${E2E_GTS_URL:-https://probe.local}
URL=${URL%/}

# Comando HTTP de base; depois do boot ele é substituído
# pelo wrapper da sonda (seção 1)
CURL_BASE=${E2E_CURL:-${E2E_GTS_CURL:-curl}}
CURL=$CURL_BASE
export E2E_GTS_CURL=$CURL

# Árvore do instrumento: driver, lib/ e corpus/ moram na
# raiz do repo. Com E2E_GTS_DRIVER explícito, a raiz sai
# da posição do driver; sem ele, da posição do harness
# (servidores/gotosocial). Árvore incompleta é erro
# nomeado com a instrução de correção — nunca improviso.
if [ -n "${E2E_GTS_DRIVER:-}" ]; then
  DRIVER=$E2E_GTS_DRIVER
  RAIZ_DRV=$(cd "$(dirname "$DRIVER")/../.." 2>/dev/null && pwd || true)
else
  RAIZ_DRV=$(cd "$DIR/../.." 2>/dev/null && pwd || true)
  DRIVER=${RAIZ_DRV:-}/drivers/gotosocial/driver.sh
fi
FALTA=""
[ -n "$RAIZ_DRV" ] || FALTA="$FALTA raiz-do-repo"
[ -x "$DRIVER" ] || FALTA="$FALTA drivers/gotosocial/driver.sh"
[ -f "${RAIZ_DRV:-}/lib/esperar.sh" ] || FALTA="$FALTA lib/esperar.sh"
[ -f "${RAIZ_DRV:-}/lib/texto.sh" ] || FALTA="$FALTA lib/texto.sh"
[ -f "${RAIZ_DRV:-}/corpus/P1.txt" ] || FALTA="$FALTA corpus/P1.txt"
[ -f "${RAIZ_DRV:-}/corpus/P3.png" ] || FALTA="$FALTA corpus/P3.png"
[ -z "$FALTA" ] \
  || morrer ARVORE "árvore incompleta (falta:$FALTA) a partir de ${RAIZ_DRV:-<desconhecida>} — o provisionamento precisa do checkout inteiro do repo (drivers/, lib/, corpus/): copie a árvore completa pra área da rodada, ou aponte E2E_GTS_DRIVER pro driver dentro de um checkout completo"
CORPUS_DIR=$RAIZ_DRV/corpus
# a foto do corpus atravessa a montagem da raiz e é lida
# pela sonda (o -F do avatar na seção 4, e o upload de
# mídia do driver na rodada): o modo dela é garantido
# AQUI, no lugar — checkout nasce com o umask de quem
# copiou (660 sob umask 007) e a sonda não pode ser quem
# descobre isso no meio da rodada (ticket #24). O git
# não versiona modo fora do bit executável: garantir o
# 644 não suja a árvore.
garante_modo "$CORPUS_DIR/P3.png" 644
# shellcheck source=../../lib/esperar.sh
. "$RAIZ_DRV/lib/esperar.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
# o tmp é montado na sonda, que escreve o corpo e o jar
# lá dentro como uid 100: o 700 do mktemp é a classe do
# ticket #24 (curl erro 23 na 3ª rodada) — nasce 777,
# garantido e conferido (é efêmero: some no fim da rodada)
garante_modo "$TMP" 777
CORPO=$TMP/corpo
JAR=$TMP/cookies

# ----------------------------------------------------------------
# Preflight da assinatura (ticket #31): a ferramenta da
# busca assinada do ator, conferida ANTES do boot — a
# espera do passo 6 não é lugar de descobrir chave
# faltando nem openssl quebrado
# ----------------------------------------------------------------

SONDA_DIR=$DIR/sonda
SONDA_CHAVE=$SONDA_DIR/chaves/sonda.priv.pem
SONDA_PUB=$SONDA_DIR/chaves/sonda.pub.pem
SONDA_KEY_ID="https://sonda.local/users/sonda#main-key"
[ -f "$SONDA_CHAVE" ] && [ -f "$SONDA_PUB" ] \
  || morrer ASSINATURA "identidade-sonda não encontrada em $SONDA_DIR/chaves (sonda.priv.pem/sonda.pub.pem) — a busca do ator sob Authorized Fetch assina com ela"
command -v openssl >/dev/null 2>&1 \
  || morrer ASSINATURA "openssl não encontrado no host — a busca do ator sob Authorized Fetch assina com ele"
# assinar-e-verificar de prova com o par versionado: a
# ferramenta inteira (chave legível, openssl íntegro,
# par casado) se prova aqui, uma vez
printf 'bancada-e2e: prova de assinatura da identidade-sonda\n' \
  >"$TMP/prova.txt"
openssl dgst -sha256 -sign "$SONDA_CHAVE" \
  -out "$TMP/prova.sig" "$TMP/prova.txt" >/dev/null 2>&1 \
  && openssl dgst -sha256 -verify "$SONDA_PUB" \
    -signature "$TMP/prova.sig" "$TMP/prova.txt" \
    >/dev/null 2>&1 \
  || morrer ASSINATURA "o par da identidade-sonda não assina/verifica — chave ilegível ou par descasado em $SONDA_DIR/chaves"

# ----------------------------------------------------------------
# Preflight de rede (ticket #33): a coerência da fiação
# que a desreferência da identidade-sonda consome — a
# sub-rede declarada no ipam do compose, a allowlist
# SSRF do cliente HTTP do daemon e o trusted-proxies
# têm que ser o MESMO CIDR. Sem a allowlist (ou com ela
# divergente), o httpclient real recusa a faixa no meio
# da espera do passo 6: confere-se aqui, antes do boot,
# e a morte é nomeada
# ----------------------------------------------------------------

COMPOSE_ARQ=$DIR/compose.yaml
[ -f "$COMPOSE_ARQ" ] \
  || morrer REDE "compose.yaml não encontrado em $DIR — a fiação de rede da bancada não é conferível"
extrai_do_compose() {
  # extrai_do_compose <padrao-sed>: o valor da primeira
  # linha do compose que casa com o padrão, sem aspas
  # nem espaços (os valores conferidos são CIDRs)
  sed -n "$1" "$COMPOSE_ARQ" | head -n 1 | tr -d '"[:space:]'
}
SUBNET_BANCADA=$(extrai_do_compose \
  's/^[[:space:]]*-[[:space:]]*subnet:[[:space:]]*//p')
ALLOW_BANCADA=$(extrai_do_compose \
  's/^[[:space:]]*GTS_HTTP_CLIENT_ALLOW_IPS:[[:space:]]*//p')
PROXIES_BANCADA=$(extrai_do_compose \
  's/^[[:space:]]*GTS_TRUSTED_PROXIES:[[:space:]]*//p')
[ -n "$SUBNET_BANCADA" ] && [ -n "$ALLOW_BANCADA" ] \
  && [ -n "$PROXIES_BANCADA" ] \
  || morrer REDE "fiação de rede incompleta no compose de $DIR (subnet=${SUBNET_BANCADA:-<ausente>}, allow-ips=${ALLOW_BANCADA:-<ausente>}, trusted-proxies=${PROXIES_BANCADA:-<ausente>}) — sem a allowlist declarada, o httpclient do daemon recusa a desreferência da identidade-sonda (ticket #33)"
[ "$ALLOW_BANCADA" = "$SUBNET_BANCADA" ] \
  && [ "$PROXIES_BANCADA" = "$SUBNET_BANCADA" ] \
  || morrer REDE "fiação de rede divergente no compose de $DIR (subnet=$SUBNET_BANCADA, allow-ips=$ALLOW_BANCADA, trusted-proxies=$PROXIES_BANCADA) — os três lugares declaram a sub-rede da bancada e têm que dizer o mesmo CIDR (ticket #33)"
# e o nome do projeto (ticket #37): é do `name:` DESTE
# compose que sai a rede bancada-gotosocial_bancada,
# que o harness do SUT consome como externa na rodada
# conjunta — o nome canônico é do dono da rede, e
# divergência aqui só apareceria no preflight do outro
# lado, no meio da rodada. Confere-se aqui, antes do
# boot, com a mesma morte nomeada (a preparação da
# rodada inaugural, tulipa-infra#378, achou os lados
# divergentes com o nome que nunca existiu ao vivo)
NOME_PROJETO=$(extrai_do_compose 's/^name:[[:space:]]*//p')
[ "$NOME_PROJETO" = "bancada-gotosocial" ] \
  || morrer REDE "o projeto do compose de $DIR é ${NOME_PROJETO:-<ausente>}, não bancada-gotosocial — a rede da bancada é bancada-gotosocial_bancada e o harness do SUT a consome por esse nome (ticket #37)"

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
  # a busca do ator é ASSINADA (ticket #31): sob
  # Authorized Fetch, o 0.22.6 só entrega o documento a
  # quem se apresenta como um par remoto — assinatura
  # calculada aqui, no host, a cada tentativa (o Date é
  # fresco: assinatura velha não prova nada), e os
  # cabeçalhos viajam como -H comuns pelo wrapper da
  # sonda. Sem assinatura válida, o corpo que volta é o
  # 401 do middleware — sem publicKey, e a espera expira:
  # foi a 6ª rodada inteira.
  local data string b64 host_url
  data=$(date -u '+%a, %d %b %Y %H:%M:%S GMT')
  host_url=${URL#*://}
  host_url=${host_url%%/*}
  string="(request-target): get /users/alice
host: $host_url
date: $data"
  b64=$(printf '%s' "$string" \
    | openssl dgst -sha256 -sign "$SONDA_CHAVE" \
    | openssl base64 -A) || return 1
  cod_http GET "$URL/users/alice" \
    -H 'Accept: application/activity+json' \
    -H "Date: $data" \
    -H "Signature: keyId=\"$SONDA_KEY_ID\",algorithm=\"rsa-sha256\",headers=\"(request-target) host date\",signature=\"$b64\"" \
    >/dev/null
  grep -q 'publicKey' "$CORPO"
}

# a régua de comparação é a da lib do instrumento
# shellcheck source=../../lib/texto.sh
. "$RAIZ_DRV/lib/texto.sh"
normaliza() {
  normaliza_texto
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
# 1. Boot — e o transporte por dentro da rede (ticket #22)
# ----------------------------------------------------------------

# o .bancada nasce ANTES do up (ticket #31): ele é a
# origem de DUAS montagens — a /ca da sonda (ticket #22)
# e a /ca-bancada do daemon, a loja de confiança dele
# pra desreferenciar a identidade-sonda (o SSL_CERT_FILE
# do compose). Origem de montagem que nasce na criação
# do contêiner é do daemon, root:root — a classe do
# ticket #24, na origem das duas montagens
BANCADA_DIR=$DIR/.bancada
mkdir -p "$BANCADA_DIR" \
  || morrer PERMISSAO "não criei $BANCADA_DIR — é a origem das montagens /ca e /ca-bancada"
# a origem das montagens tem que ser atravessável pelo
# uid 100 da sonda, qualquer que seja o umask de quem roda
garante_modo "$BANCADA_DIR" 755

(cd "$DIR" && docker compose up -d) \
  || morrer BOOT "docker compose up falhou em $DIR"

# Não há porta publicada (a do #20 nunca abriu: rede
# `internal: true` não encaminha `ports:` pro host no
# Engine 29.2.1 — laudo da 2ª rodada do tulipa-infra#303)
# e o host não resolve probe.local: o transporte é um
# contêiner sonda DENTRO da rede selada. Extrai a raiz da
# PKI do Caddy pra .bancada/ do harness e monta o wrapper
# que roda o curl pela sonda, conferindo o TLS por ela.
# Sem a raiz, erro nomeado — nunca -k, nunca --resolve,
# nunca /etc/hosts, nunca porta.
CA=$BANCADA_DIR/ca-raiz.crt
extrai_ca() {
  (cd "$DIR" && docker compose cp \
    caddy:/data/caddy/pki/authorities/local/root.crt \
    "$CA") >/dev/null 2>&1 && [ -s "$CA" ]
}
esperar GTS_CA extrai_ca "$ESPERA_TIMEOUT_BOOT" >/dev/null \
  || morrer CA "não extraí a raiz da CA interna do Caddy (docker compose cp) em $DIR — sem ela não há chamada HTTP confiável pro test server"
# o compose cp preserva o modo do arquivo dentro do
# contêiner (0600 na PKI do Caddy): extraída, a raiz é
# ilegível pra sonda (curl erro 77 — a causa raiz do
# GTS_BOOT da 3ª rodada). Nasce legível por garantia
# deste script, nunca por acaso (ticket #24).
garante_modo "$CA" 644
# montagens de identidade de caminho do `run`: os
# caminhos que as chamadas usam (-o e jar no tmp, mídia
# do corpus na raiz, estado do driver) valem iguais dos
# dois lados
ESTADO_DIR=${E2E_GTS_ESTADO:-${TMPDIR:-/tmp}/e2e-gotosocial-$RUN_ID}
# o estado nasce AQUI, como quem roda o script, antes de
# o wrapper existir: montado antes de existir, o daemon
# o criaria como root:root e o driver não escreveria
# posts.tsv/bloqueios.txt (3ª rodada, ticket #24)
mkdir -p "$ESTADO_DIR" \
  || morrer PERMISSAO "não criei o diretório de estado $ESTADO_DIR — ele tem que nascer do provisionamento, nunca do daemon"
garante_modo "$ESTADO_DIR" 777
WRAPPER=$BANCADA_DIR/curl-bancada.sh
{
  printf '#!/usr/bin/env bash\n'
  printf '# gerado pelo provisionar.sh (ticket #22): roda o\n'
  printf '# curl DENTRO da rede selada, pelo servico sonda\n'
  printf '# do compose — probe.local resolve pelo alias da\n'
  printf '# rede e o TLS e conferido pela raiz da CA\n'
  printf '# interna montada em /ca. Sem porta publicada.\n'
  printf 'exec docker compose --project-directory %q -f %q --profile sonda run --rm -T --no-deps -v %q -v %q -v %q -v %q sonda --cacert /ca/ca-raiz.crt "$@"\n' \
    "$DIR" "$DIR/compose.yaml" \
    "$BANCADA_DIR:/ca:ro" \
    "$RAIZ_DRV:$RAIZ_DRV" \
    "$TMP:$TMP" \
    "$ESTADO_DIR:$ESTADO_DIR"
} >"$WRAPPER"
chmod +x "$WRAPPER"
CURL=$WRAPPER
export E2E_GTS_CURL=$WRAPPER
printf 'ok - CA interna extraída; chamadas via sonda (rede selada)\n'

esperar GTS_BOOT sonda_boot "$ESPERA_TIMEOUT_BOOT" >/dev/null \
  || morrer BOOT "a instância não respondeu em ${ESPERA_TIMEOUT_BOOT}s"
printf 'ok - instância no ar\n'

# ----------------------------------------------------------------
# 2. Usuária (CLI do próprio GtS; criada já confirmada —
#    e seguida de restart do daemon, ticket #27)
# ----------------------------------------------------------------

if sonda_webfinger; then
  printf 'ok - alice já existe, criação pulada\n'
else
  (cd "$DIR" && docker compose exec -T gotosocial \
    /gotosocial/gotosocial admin account create \
    --username alice --email "$EMAIL" --password "$SENHA") \
    || morrer USUARIA "admin account create falhou"
  # o create escreveu no SQLite por fora do daemon: ele
  # não enxerga a alice até reiniciar (o cache em memória
  # não é invalidado — causa raiz da 4ª rodada do
  # tulipa-infra#303, ticket #27). Quem escreve por fora
  # paga o restart, com o boot esperado de novo e
  # nomeado, ANTES da sonda da usuária: nunca a sonda
  # esperando um cache que não se invalida sozinho.
  (cd "$DIR" && docker compose restart gotosocial) \
    || morrer USUARIA "restart do gotosocial após o create falhou"
  esperar GTS_REINICIO sonda_boot "$ESPERA_TIMEOUT_BOOT" \
    >/dev/null \
    || morrer USUARIA "a instância não voltou do restart em ${ESPERA_TIMEOUT_BOOT}s"
  esperar GTS_USUARIA sonda_webfinger "$ESPERA_TIMEOUT_PROPAGACAO" \
    >/dev/null \
    || morrer USUARIA "alice não apareceu no WebFinger"
  printf 'ok - alice criada pela CLI e daemon reiniciado\n'
fi

# ----------------------------------------------------------------
# 3. Token da API (fluxo OAuth do 0.22.6, na ordem real —
#    ticket #29)
# ----------------------------------------------------------------

cod=$(cod_http POST "$URL/api/v1/apps" \
  -H 'Content-Type: application/json' \
  --data '{"client_name":"bancada-e2e","redirect_uris":"urn:ietf:wg:oauth:2.0:oob","scopes":"read write"}')
[ "$cod" = "200" ] || morrer OAUTH "POST /api/v1/apps devolveu $cod"
CID=$(jq -r '.client_id // ""' "$CORPO")
CSEG=$(jq -r '.client_secret // ""' "$CORPO")
[ -n "$CID" ] && [ -n "$CSEG" ] \
  || morrer OAUTH "aplicação sem client_id/client_secret"

# a dança web, na ordem que o servidor real impõe
# (sondagem ao vivo da 5ª rodada do tulipa-infra#303):
# quem abre o fluxo é o authorize — ele grava os
# parâmetros na sessão e responde 303 pro sign_in; o
# login, com o cookie dessa sessão, responde 302; a
# página de consentimento não tem campo a colher; e o
# POST dela responde 302 com o código no Location
CABEC=$TMP/cabecalhos
cod=$(cod_http GET "$URL/oauth/authorize?client_id=$CID&redirect_uri=urn:ietf:wg:oauth:2.0:oob&response_type=code&scope=read+write" \
  -c "$JAR")
[ "$cod" = "303" ] \
  || morrer OAUTH "abertura em GET /oauth/authorize devolveu $cod (esperado o 303 que grava a sessão)"
cod=$(cod_http POST "$URL/auth/sign_in" -b "$JAR" -c "$JAR" \
  --data-urlencode "username=$EMAIL" \
  --data-urlencode "password=$SENHA")
[ "$cod" = "302" ] \
  || morrer OAUTH "login recusado (HTTP $cod) — a senha do .env é a da conta?"

# leitura do consentimento: quem carrega os parâmetros
# é a sessão, a URL vai pura; a página se reconhece pelo
# formulário dela — campo nenhum é colhido (não há)
cod=$(cod_http GET "$URL/oauth/authorize" -b "$JAR")
[ "$cod" = "200" ] \
  || morrer OAUTH "GET /oauth/authorize (consentimento) devolveu $cod"
grep -q 'action="/oauth/authorize"' "$CORPO" \
  || morrer OAUTH "página de consentimento sem formulário reconhecível"
# aprovação: corpo vazio, e o código out-of-band vem no
# cabeçalho Location do 302 (/oauth/oob?code=...) —
# despejado pelo -D, nunca raspado da página humana
cod=$(cod_http POST "$URL/oauth/authorize" -b "$JAR" -D "$CABEC")
[ "$cod" = "302" ] \
  || morrer OAUTH "POST /oauth/authorize devolveu $cod"
CODIGO=$(sed -n 's/^[Ll]ocation: //p' "$CABEC" | tr -d '\r' \
  | sed -n 's/.*[?&]code=\([^&[:space:]]*\).*/\1/p' | head -n 1)
[ -n "$CODIGO" ] \
  || morrer OAUTH "código out-of-band não encontrado no Location do consentimento"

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

# o destrave da alice (ticket #62): ela nasceu locked
# por desenho (cabeçalho deste script) — o destrave é
# pela API, no token dela, e é AFIRMADO na sequência
# pelo verify_credentials: locked tem que voltar false,
# senão a morte é nomeada AQUI, nunca o test server
# declarado pronto com a alice trancada em silêncio
cod=$("$CURL" -sS --max-time 30 -X PATCH \
  "$URL/api/v1/accounts/update_credentials" \
  -H "Authorization: Bearer $TOKEN" \
  -F "locked=false" \
  -o "$CORPO" -w '%{http_code}')
[ "$cod" = "200" ] \
  || morrer DESTRAVE "update_credentials com locked=false devolveu $cod"
cod=$(cod_http GET "$URL/api/v1/accounts/verify_credentials" \
  -H "Authorization: Bearer $TOKEN")
[ "$cod" = "200" ] \
  || morrer DESTRAVE "verify_credentials devolveu $cod na afirmação do destrave"
# (sem `//` do jq: ele trata false como vazio e a
# afirmação leria "ausente" justamente no destrave bom)
LOCKED=$(jq -r 'if .locked == false then "false"
  elif .locked == true then "true"
  else "ausente" end' "$CORPO")
[ "$LOCKED" = "false" ] \
  || morrer DESTRAVE "a alice segue com locked=${LOCKED} depois do update_credentials — o destrave não pegou, e o Follow do passo 2 estacionaria como FollowRequest em silêncio (ticket #59)"
printf 'ok - alice destravada e afirmada (locked=false)\n'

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
