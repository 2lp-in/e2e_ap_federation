#!/usr/bin/env bash
# drivers/trama/driver.sh — driver do Trama como
# servidor sob teste, no contrato do ticket #4
# (docs/driver.md), pro ticket #6: a rodada inaugural.
# O desenho completo — e o porquê de cada escolha —
# está em docs/trama.md; o essencial:
#
# - TUDO pela API Micropub com o token de operadora
#   que o provisionamento cria pela CLI trama-identity
#   (POST/GET /micropub, POST /micropub/media), nunca
#   pela interface web.
# - O Trama declara NOVE das treze operações. seguir e
#   bloquear não existem no produto (lumen/trama#101 e
#   lumen/trama#104); seguidoras e seguindo não são
#   observáveis (as coleções ActivityPub só expõem
#   contagens) — as quatro saem ERR_DRIVER_NAO_SUPORTADO,
#   nomeado, sem contorno.
# - As contagens (curtidas/reposts) e a confirmação de
#   replies recebidas leem a página pública canônica da
#   entrada, que é onde o Trama expõe as reações hoje
#   (linha-resumo de render_reactions) — fragilidade
#   nomeada em lumen/trama#105.
# - Post do PAR se resolve pela descoberta ActivityPub
#   pública (WebFinger → ator → outbox), casando o
#   conteúdo normalizado com o corpus — a mesma técnica
#   do driver do GoToSocial.
#
# Configuração (ambiente, molde do env.example):
#   E2E_TRAMA_URL    base do SUT (https://tested.local)
#   E2E_TRAMA_TOKEN  Bearer da bia (trama-identity)
#   E2E_TRAMA_ESTADO diretório de estado do driver
#   E2E_TRAMA_CURL   comando HTTP (padrão: curl)
#   E2E_TRAMA_PAR_URL base do par (padrão: https://<domínio do par>)
#
# Erros nomeados do contrato, na primeira linha do
# stderr, com saída 2: ERR_DRIVER_INTERFACE,
# ERR_DRIVER_CORPUS, ERR_DRIVER_NAO_SUPORTADO,
# ERR_DRIVER_AUTENTICACAO, ERR_DRIVER_PUBLICACAO,
# ERR_DRIVER_ALVO. Observação que não sabe responder
# sai 2 (ALVO), nunca 1.

set -u

RAIZ=$(cd "$(dirname "$0")/../.." && pwd)

USUARIA=${E2E_USUARIA:-}
PAR=${E2E_PAR:-}
RUN_ID=${E2E_RUN_ID:-}
CORPUS_DIR=${E2E_CORPUS_DIR:-$RAIZ/corpus}

URL=${E2E_TRAMA_URL:-https://tested.local}
URL=${URL%/}
TOKEN=${E2E_TRAMA_TOKEN:-}
CURL=${E2E_TRAMA_CURL:-curl}
ESTADO=${E2E_TRAMA_ESTADO:-${TMPDIR:-/tmp}/e2e-trama-${RUN_ID:-sem-run}}
PAR_URL=${E2E_TRAMA_PAR_URL:-https://${PAR#*@}}
PAR_URL=${PAR_URL%/}
DOMINIO_PROPRIO=${USUARIA#*@}

# shellcheck source=../../lib/texto.sh
. "$RAIZ/lib/texto.sh"

mkdir -p "$ESTADO"
POSTS=$ESTADO/posts.tsv
[ -f "$POSTS" ] || : >"$POSTS"
CABECALHOS=$ESTADO/.cabecalhos
RESPOSTA=$ESTADO/.resposta

erro() {
  local codigo=$1
  shift
  printf '%s: %s\n' "$codigo" "$*" >&2
  exit 2
}

# ----------------------------------------------------------------
# HTTP
# ----------------------------------------------------------------

HTTP_CODIGO=0
HTTP_CORPO=""

# http <método> <url-ou-caminho> [corpo-json]: chamada
# autenticada à API do SUT. Corpo e cabeçalhos ficam
# nos arquivos de trabalho; o código, em HTTP_CODIGO.
http() {
  local metodo=$1 alvo=$2 corpo=${3-}
  case $alvo in
    http://* | https://*) ;;
    *) alvo=$URL$alvo ;;
  esac
  local args=(-sS -X "$metodo" -D "$CABECALHOS" -o "$RESPOSTA"
    -H "Authorization: Bearer $TOKEN"
    -H "Accept: application/json"
    -w '%{http_code}')
  if [ -n "$corpo" ]; then
    args+=(-H "Content-Type: application/json" -d "$corpo")
  fi
  HTTP_CODIGO=$($CURL "${args[@]}" "$alvo" 2>"$ESTADO/.curl.err") \
    || HTTP_CODIGO=000
  HTTP_CORPO=$(cat "$RESPOSTA" 2>/dev/null || true)
}

# http_publico <url>: leitura pública (descoberta do
# par, páginas canônicas) — SEM o token da bia: a
# credencial do SUT não vaza pro par nem é necessária
# nas superfícies públicas.
http_publico() {
  local alvo=$1 aceita=${2:-application/activity+json}
  HTTP_CODIGO=$($CURL -sS -D "$CABECALHOS" -o "$RESPOSTA" \
    -H "Accept: $aceita" -w '%{http_code}' "$alvo" \
    2>"$ESTADO/.curl.err") || HTTP_CODIGO=000
  HTTP_CORPO=$(cat "$RESPOSTA" 2>/dev/null || true)
}

cabecalho() {
  tr -d '\r' <"$CABECALHOS" \
    | sed -n "s/^[Ll]ocation: //p" | tail -n 1
}

# falha_http <operação>: classifica a falha da última
# chamada autenticada e sai com o erro nomeado.
falha_http() {
  local op=$1
  case $HTTP_CODIGO in
    401 | 403)
      erro ERR_DRIVER_AUTENTICACAO \
        "$op recusada pelo SUT (HTTP $HTTP_CODIGO): $HTTP_CORPO"
      ;;
    *)
      erro ERR_DRIVER_PUBLICACAO \
        "$op falhou no SUT (HTTP $HTTP_CODIGO): $HTTP_CORPO"
      ;;
  esac
}

exige_config() {
  [ -n "$TOKEN" ] \
    || erro ERR_DRIVER_INTERFACE \
      "E2E_TRAMA_TOKEN não definido (o token da bia, do provisionamento)"
}

# ----------------------------------------------------------------
# Corpus (a mesma leitura do driver do GoToSocial)
# ----------------------------------------------------------------

eh_corpus() { [[ $1 =~ ^P[1-9][0-9]*$ ]]; }

corpus_formado() {
  case $1 in
    P1 | P2 | P3 | P4) ;;
    *)
      if eh_corpus "$1"; then
        erro ERR_DRIVER_CORPUS \
          "item de corpus desconhecido nesta rodada: $1"
      fi
      erro ERR_DRIVER_INTERFACE \
        "alvo não é referência nem corpus_id bem-formado: $1"
      ;;
  esac
}

corpus_arquivo() {
  local f=$CORPUS_DIR/$1.txt
  [ -f "$f" ] || erro ERR_DRIVER_CORPUS \
    "arquivo do corpus não encontrado: $f (E2E_CORPUS_DIR=$CORPUS_DIR)"
  printf '%s' "$f"
}

# corpus_partes <id>: emite CW<TAB>CORPO, com o marcador
# {{run_id}} substituído.
corpus_partes() {
  local f
  f=$(corpus_arquivo "$1")
  local cw="" corpo
  if [ "$(head -n 1 "$f" | cut -c1-4)" = "CW: " ]; then
    cw=$(head -n 1 "$f" | cut -c5-)
    corpo=$(tail -n +3 "$f")
  else
    corpo=$(cat "$f")
  fi
  corpo=${corpo//\{\{run_id\}\}/$RUN_ID}
  cw=${cw//\{\{run_id\}\}/$RUN_ID}
  printf '%s\t%s' "$cw" "$corpo"
}

# ----------------------------------------------------------------
# Estado: o que este driver publicou e o que resolveu
# do par (referência, corpus, autor, apagado).
# ----------------------------------------------------------------

registra() {
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" >>"$POSTS"
}

# campo_estado <ref> <n>: o campo n do registro da ref.
campo_estado() {
  awk -F '\t' -v r="$1" -v n="$2" \
    '$1 == r { v = $n } END { if (v != "") print v }' "$POSTS"
}

ref_estado() {
  awk -F '\t' -v c="$1" -v a="$2" \
    '$2 == c && $3 == a { v = $1 } END { if (v != "") print v }' \
    "$POSTS"
}

marca_apagado() {
  awk -F '\t' -v r="$1" 'BEGIN { OFS = "\t" }
    $1 == r { $4 = 1 } { print }' "$POSTS" >"$POSTS.tmp"
  mv "$POSTS.tmp" "$POSTS"
}

# ----------------------------------------------------------------
# Os posts próprios, pela API (q=source)
# ----------------------------------------------------------------

# lista_proprios: os itens de q=source (JSON por linha:
# url, content, summary).
lista_proprios() {
  http GET "/micropub?q=source"
  [ "$HTTP_CODIGO" = "200" ] || falha_http "q=source"
  printf '%s' "$HTTP_CORPO" | jq -c '
    .items[]? | {
      url: (.properties.url[0] // .url // ""),
      content: (.properties.content[0] // ""),
      summary: (.properties.summary[0] // "")
    }'
}

# casa_item <corpus> <content> <summary>: o item casa
# com o corpus (conteúdo e CW normalizados)?
casa_item() {
  local partes cw corpo
  partes=$(corpus_partes "$1")
  cw=${partes%%$'\t'*}
  corpo=${partes#*$'\t'}
  [ "$(printf '%s' "$2" | normaliza_texto)" = "$(printf '%s' "$corpo" | normaliza_texto)" ] \
    || return 1
  [ -z "$cw" ] \
    || [ "$(printf '%s' "$3" | normaliza_texto)" = "$(printf '%s' "$cw" | normaliza_texto)" ]
}

# ref_propria_viva <corpus>: a referência do post
# próprio do corpus, conferida na API agora.
ref_propria_viva() {
  local alvo=$1 item url conteudo resumo
  while IFS= read -r item; do
    [ -n "$item" ] || continue
    url=$(printf '%s' "$item" | jq -r .url)
    conteudo=$(printf '%s' "$item" | jq -r .content)
    resumo=$(printf '%s' "$item" | jq -r .summary)
    if casa_item "$alvo" "$conteudo" "$resumo"; then
      printf '%s' "$url"
      return 0
    fi
  done <<EOF
$(lista_proprios)
EOF
  return 1
}

# ref_propria <corpus>: estado primeiro, API depois.
ref_propria() {
  local ref
  ref=$(ref_estado "$1" "$USUARIA")
  if [ -n "$ref" ] \
    && [ "$(campo_estado "$ref" 4)" != "1" ]; then
    printf '%s' "$ref"
    return 0
  fi
  ref=$(ref_propria_viva "$1") || return 1
  registra "$ref" "$1" "$USUARIA" 0
  printf '%s' "$ref"
}

# ----------------------------------------------------------------
# O par, pela descoberta ActivityPub pública
# ----------------------------------------------------------------

# ref_par <corpus>: a referência do post do par, pelo
# outbox público dele (WebFinger → ator → outbox),
# casando o conteúdo normalizado.
ref_par() {
  local alvo=$1 conhecida
  conhecida=$(ref_estado "$alvo" "$PAR")
  if [ -n "$conhecida" ]; then
    printf '%s' "$conhecida"
    return 0
  fi
  http_publico \
    "$PAR_URL/.well-known/webfinger?resource=acct:$PAR" \
    "application/jrd+json"
  [ "$HTTP_CODIGO" = "200" ] || return 1
  local ator
  ator=$(printf '%s' "$HTTP_CORPO" | jq -r '
    .links[]? | select(.rel == "self") | .href' | head -n 1)
  [ -n "$ator" ] || return 1
  http_publico "$ator"
  [ "$HTTP_CODIGO" = "200" ] || return 1
  local outbox
  outbox=$(printf '%s' "$HTTP_CORPO" | jq -r '.outbox // ""')
  [ -n "$outbox" ] || return 1
  http_publico "$outbox"
  [ "$HTTP_CODIGO" = "200" ] || return 1
  if ! printf '%s' "$HTTP_CORPO" | jq -e '.orderedItems' \
    >/dev/null 2>&1; then
    local primeira
    primeira=$(printf '%s' "$HTTP_CORPO" | jq -r '
      if (.first | type) == "string" then .first
      else .first.id // "" end')
    [ -n "$primeira" ] || return 1
    http_publico "$primeira"
    [ "$HTTP_CODIGO" = "200" ] || return 1
  fi
  local partes cw corpo item id conteudo resumo
  partes=$(corpus_partes "$alvo")
  cw=${partes%%$'\t'*}
  corpo=${partes#*$'\t'}
  while IFS= read -r item; do
    [ -n "$item" ] || continue
    id=$(printf '%s' "$item" | jq -r '.id // .url // ""')
    conteudo=$(printf '%s' "$item" | jq -r '
      (.object // .) | .content // ""')
    resumo=$(printf '%s' "$item" | jq -r '
      (.object // .) | .summary // ""')
    if [ "$(printf '%s' "$conteudo" | normaliza_texto)" \
      = "$(printf '%s' "$corpo" | normaliza_texto)" ] \
      && { [ -z "$cw" ] \
        || [ "$(printf '%s' "$resumo" | normaliza_texto)" \
          = "$(printf '%s' "$cw" | normaliza_texto)" ]; }; then
      registra "$id" "$alvo" "$PAR" 0
      printf '%s' "$id"
      return 0
    fi
  done <<EOF
$(printf '%s' "$HTTP_CORPO" | jq -c '.orderedItems[]?')
EOF
  return 1
}

# alvo_existe <ref>: a referência responde? 404 é
# ausência provada; 401/403 contam como existência
# (Authorized Fetch recusa sem provar ausência).
alvo_existe() {
  http_publico "$1"
  case $HTTP_CODIGO in
    404 | 410) return 1 ;;
    000) return 1 ;;
    *) return 0 ;;
  esac
}

# resolve_alvo <alvo>: corpus do par ou referência,
# pra as ações sobre post do par (curtir/repostar/
# responder). Sai ERR_DRIVER_ALVO quando não resolve.
resolve_alvo() {
  local alvo=$1
  if eh_corpus "$alvo"; then
    corpus_formado "$alvo"
    local ref
    ref=$(ref_par "$alvo") \
      || erro ERR_DRIVER_ALVO \
        "nenhum post do par casa com o corpus $alvo no outbox dele"
    printf '%s' "$ref"
    return 0
  fi
  case $alvo in
    http://* | https://*) ;;
    *) erro ERR_DRIVER_INTERFACE "alvo malformado: $alvo" ;;
  esac
  alvo_existe "$alvo" \
    || erro ERR_DRIVER_ALVO \
      "a referência não responde no par: $alvo"
  printf '%s' "$alvo"
}

# ----------------------------------------------------------------
# A página canônica e as reações (lumen/trama#105)
# ----------------------------------------------------------------

# pagina <ref>: baixa a página pública da entrada;
# HTTP_CODIGO guarda o desfecho.
pagina() {
  http_publico "$1" "text/html"
}

# contagem_pagina <rótulo>: o N da linha-resumo da
# página já baixada ("N curtidas · N respostas · …").
contagem_pagina() {
  printf '%s' "$HTTP_CORPO" \
    | grep -oE "[0-9]+ $1" | head -n 1 | grep -oE '^[0-9]+'
}

# ref_reacao <ref-própria> <corpus>: a referência da
# reação do par com o conteúdo do corpus, lida da
# página da entrada própria — é como uma reply remota
# ancorada se torna observável no Trama hoje.
ref_reacao() {
  pagina "$1"
  [ "$HTTP_CODIGO" = "200" ] || return 1
  local partes corpo alvo_norm linha ref
  partes=$(corpus_partes "$2")
  corpo=${partes#*$'\t'}
  alvo_norm=$(printf '%s' "$corpo" | normaliza_texto)
  # Caminho 1: a linha da reação traz conteúdo e href
  # juntos (a forma do mundo simulado e de HTML simples).
  while IFS= read -r linha; do
    [ -n "$linha" ] || continue
    if printf '%s' "$(printf '%s' "$linha" | normaliza_texto)" \
      | grep -qF "$alvo_norm"; then
      ref=$(printf '%s' "$linha" \
        | grep -oE 'href="https?://[^"]+"' | head -n 1 \
        | cut -d'"' -f2)
      if [ -n "$ref" ]; then
        printf '%s' "$ref"
        return 0
      fi
    fi
  done <<EOF
$(printf '%s' "$HTTP_CORPO" | grep 'reaction-content' || true)
EOF
  # Caminho 2: a página inteira casa e há exatamente
  # uma reação com href — a referência é ela.
  if printf '%s' "$(printf '%s' "$HTTP_CORPO" | normaliza_texto)" \
    | grep -qF "$alvo_norm"; then
    local refs n
    refs=$(printf '%s' "$HTTP_CORPO" \
      | sed -n '/reacoes/,$p' \
      | grep -oE 'href="https?://[^"]+"' \
      | cut -d'"' -f2 | grep -v "$DOMINIO_PROPRIO" || true)
    n=$(printf '%s\n' "$refs" | grep -c .)
    if [ "$n" -eq 1 ]; then
      printf '%s' "$refs"
      return 0
    fi
  fi
  return 1
}

# ----------------------------------------------------------------
# Publicação (Micropub)
# ----------------------------------------------------------------

# cria_entrada <jq-args...>: POST /micropub com as
# propriedades montadas pelos chamadores via jq;
# devolve a referência (Location).
cria_entrada() {
  local corpo
  # Micropub: os valores das propriedades são arrays
  # (photo e category já nascem arrays via --argjson)
  corpo=$(jq -nc "$@" '{type: ["h-entry"], properties: (
    $ARGS.named | with_entries(
      .value |= (if type == "array" then . else [.] end)))}')
  http POST "/micropub" "$corpo"
  case $HTTP_CODIGO in
    201 | 202) ;;
    *) falha_http "criação Micropub" ;;
  esac
  local ref
  ref=$(cabecalho)
  [ -n "$ref" ] \
    || erro ERR_DRIVER_PUBLICACAO \
      "o SUT criou a entrada mas não devolveu Location"
  printf '%s' "$ref"
}

# sobe_midia <corpus>: a URL da mídia do corpus, pelo
# endpoint de mídia (o alt vai na criação do post).
sobe_midia() {
  local img=$CORPUS_DIR/$1.png
  [ -f "$img" ] || erro ERR_DRIVER_CORPUS \
    "imagem do corpus não encontrada: $img"
  HTTP_CODIGO=$($CURL -sS -D "$CABECALHOS" -o "$RESPOSTA" \
    -H "Authorization: Bearer $TOKEN" \
    -F "file=@$img" -w '%{http_code}' "$URL/micropub/media" \
    2>"$ESTADO/.curl.err") || HTTP_CODIGO=000
  HTTP_CORPO=$(cat "$RESPOSTA" 2>/dev/null || true)
  case $HTTP_CODIGO in
    201 | 200) ;;
    *) falha_http "upload de mídia" ;;
  esac
  local ref
  ref=$(cabecalho)
  if [ -z "$ref" ]; then
    ref=$(printf '%s' "$HTTP_CORPO" | jq -r '.url // ""')
  fi
  [ -n "$ref" ] \
    || erro ERR_DRIVER_PUBLICACAO \
      "o upload não devolveu a URL da mídia"
  printf '%s' "$ref"
}

# publica <corpus> [jq-args extras]: monta e publica o
# item do corpus; devolve e registra a referência.
publica() {
  local alvo=$1
  shift
  local partes cw corpo
  partes=$(corpus_partes "$alvo")
  cw=${partes%%$'\t'*}
  corpo=${partes#*$'\t'}
  local args=(--arg content "$corpo")
  if [ -n "$cw" ]; then
    args+=(--arg summary "$cw")
  fi
  # hashtags do corpo viram category, como o corpus
  # manda (a forma que o Trama publica no objeto AP)
  local tags
  tags=$(printf '%s' "$corpo" | grep -oE '#[[:alnum:]_-]+' \
    | tr -d '#' | sort -u || true)
  if [ -n "$tags" ]; then
    local cats_json
    cats_json=$(printf '%s\n' "$tags" | jq -R . | jq -sc .)
    args+=(--argjson category "$cats_json")
  fi
  if [ -f "$CORPUS_DIR/$alvo.png" ]; then
    local midia alt
    midia=$(sobe_midia "$alvo") || exit 2
    alt=$(cat "$CORPUS_DIR/$alvo.alt.txt")
    args+=(--argjson photo \
      "[{\"value\": $(jq -n --arg v "$midia" '$v'), \"alt\": $(jq -n --arg a "$alt" '$a')}]")
  fi
  local ref
  ref=$(cria_entrada "${args[@]}" "$@") || exit 2
  registra "$ref" "$alvo" "$USUARIA" 0
  printf '%s' "$ref"
}

# ----------------------------------------------------------------
# Operações do contrato
# ----------------------------------------------------------------

op_capacidades() {
  printf '%s\n' postar responder curtir repostar deletar \
    "recebeu?" curtidas reposts "sumiu?"
}

op_postar() {
  corpus_formado "$1"
  publica "$1"
}

op_responder() {
  local ref
  ref=$(resolve_alvo "$1") || exit 2
  corpus_formado "$2"
  publica "$2" --arg "in-reply-to" "$ref"
}

op_curtir() {
  local ref
  ref=$(resolve_alvo "$1") || exit 2
  http POST "/micropub" \
    "$(jq -nc --arg u "$ref" \
      '{type: ["h-entry"], properties: {"like-of": [$u]}}')"
  case $HTTP_CODIGO in
    201 | 202) ;;
    *) falha_http "curtir (like-of)" ;;
  esac
}

op_repostar() {
  local ref
  ref=$(resolve_alvo "$1") || exit 2
  http POST "/micropub" \
    "$(jq -nc --arg u "$ref" \
      '{type: ["h-entry"], properties: {"repost-of": [$u]}}')"
  case $HTTP_CODIGO in
    201 | 202) ;;
    *) falha_http "repostar (repost-of)" ;;
  esac
}

# ref_propria_ou_alvo <alvo>: corpus ou referência de
# post PRÓPRIO, vivo — pras operações que só fazem
# sentido sobre o que é da bia (deletar, contagens).
ref_propria_ou_alvo() {
  local alvo=$1
  if eh_corpus "$alvo"; then
    corpus_formado "$alvo"
    local ref
    ref=$(ref_propria "$alvo") \
      || erro ERR_DRIVER_ALVO \
        "nenhum post próprio vivo casa com o corpus $alvo"
    printf '%s' "$ref"
    return 0
  fi
  case $alvo in
    http://* | https://*) ;;
    *) erro ERR_DRIVER_INTERFACE "alvo malformado: $alvo" ;;
  esac
  if [ "$(campo_estado "$alvo" 3)" = "$USUARIA" ] \
    && [ "$(campo_estado "$alvo" 4)" != "1" ]; then
    printf '%s' "$alvo"
    return 0
  fi
  local item url
  while IFS= read -r item; do
    [ -n "$item" ] || continue
    url=$(printf '%s' "$item" | jq -r .url)
    if [ "$url" = "$alvo" ]; then
      printf '%s' "$alvo"
      return 0
    fi
  done <<EOF
$(lista_proprios)
EOF
  erro ERR_DRIVER_ALVO \
    "a referência não é um post próprio vivo: $alvo"
}

op_deletar() {
  local alvo=$1
  if eh_corpus "$alvo"; then
    corpus_formado "$alvo"
    local conhecida
    conhecida=$(ref_estado "$alvo" "$USUARIA")
    if [ -n "$conhecida" ] \
      && [ "$(campo_estado "$conhecida" 4)" = "1" ]; then
      return 0
    fi
  fi
  local ref
  ref=$(ref_propria_ou_alvo "$alvo") || exit 2
  http POST "/micropub" \
    "$(jq -nc --arg u "$ref" '{action: "delete", url: $u}')"
  case $HTTP_CODIGO in
    200 | 202 | 204 | 404) ;;
    *) falha_http "deletar (action=delete)" ;;
  esac
  marca_apagado "$ref"
}

op_recebeu() {
  local alvo=$1
  if eh_corpus "$alvo"; then
    corpus_formado "$alvo"
    # a forma observável hoje: reply do par ancorada
    # num post próprio, como reação (docs/trama.md).
    # Post avulso do par não é ingerido pelo Trama
    # (lumen/trama#102): a resposta honesta é 1.
    local propria item url ref
    while IFS= read -r item; do
      [ -n "$item" ] || continue
      url=$(printf '%s' "$item" | jq -r .url)
      if ref=$(ref_reacao "$url" "$alvo"); then
        registra "$ref" "$alvo" "$PAR" 0
        printf '%s' "$ref"
        return 0
      fi
    done <<EOF
$(lista_proprios)
EOF
    return 1
  fi
  case $alvo in
    http://* | https://*) ;;
    *) erro ERR_DRIVER_INTERFACE "alvo malformado: $alvo" ;;
  esac
  # referência: é post próprio (q=source) ou reação
  # ancorada num post próprio.
  local item url
  while IFS= read -r item; do
    [ -n "$item" ] || continue
    url=$(printf '%s' "$item" | jq -r .url)
    if [ "$url" = "$alvo" ]; then
      printf '%s' "$alvo"
      return 0
    fi
    pagina "$url"
    if [ "$HTTP_CODIGO" = "200" ] \
      && printf '%s' "$HTTP_CORPO" | grep -qF "$alvo"; then
      printf '%s' "$alvo"
      return 0
    fi
  done <<EOF
$(lista_proprios)
EOF
  if [ -n "$(campo_estado "$alvo" 1)" ]; then
    return 1
  fi
  erro ERR_DRIVER_ALVO \
    "referência nunca vista por este SUT: $alvo"
}

op_contagem() {
  local rotulo=$1 alvo=$2 ref
  ref=$(ref_propria_ou_alvo "$alvo") || exit 2
  pagina "$ref"
  if [ "$HTTP_CODIGO" = "404" ] || [ "$HTTP_CODIGO" = "410" ]; then
    erro ERR_DRIVER_ALVO \
      "a página do post não existe mais: $ref"
  fi
  [ "$HTTP_CODIGO" = "200" ] \
    || erro ERR_DRIVER_ALVO \
      "a página do post não respondeu (HTTP $HTTP_CODIGO): $ref"
  local n
  n=$(contagem_pagina "$rotulo")
  [ -n "$n" ] \
    || erro ERR_DRIVER_ALVO \
      "a página não traz a contagem de $rotulo: $ref"
  printf '%s' "$n"
}

op_sumiu() {
  local alvo=$1
  if eh_corpus "$alvo"; then
    corpus_formado "$alvo"
    # post próprio do corpus: vivo é 1, sumiu é 0.
    if ref_propria_viva "$alvo" >/dev/null; then
      return 1
    fi
    if [ -n "$(ref_estado "$alvo" "$USUARIA")" ]; then
      return 0
    fi
    # post do par: vivo enquanto for reação observável
    # ou estiver no outbox dele.
    local propria item url
    while IFS= read -r item; do
      [ -n "$item" ] || continue
      url=$(printf '%s' "$item" | jq -r .url)
      if ref_reacao "$url" "$alvo" >/dev/null; then
        return 1
      fi
    done <<EOF
$(lista_proprios)
EOF
    if ref_par "$alvo" >/dev/null; then
      return 1
    fi
    if [ -n "$(ref_estado "$alvo" "$PAR")" ]; then
      return 0
    fi
    erro ERR_DRIVER_ALVO \
      "nenhum post conhecido (próprio ou do par) do corpus $alvo"
  fi
  case $alvo in
    http://* | https://*) ;;
    *) erro ERR_DRIVER_INTERFACE "alvo malformado: $alvo" ;;
  esac
  local conhecida_autor
  conhecida_autor=$(campo_estado "$alvo" 3)
  if [ "$conhecida_autor" = "$USUARIA" ]; then
    local item url
    while IFS= read -r item; do
      [ -n "$item" ] || continue
      url=$(printf '%s' "$item" | jq -r .url)
      [ "$url" = "$alvo" ] && return 1
    done <<EOF
$(lista_proprios)
EOF
    return 0
  fi
  if [ "$conhecida_autor" = "$PAR" ]; then
    if ref_par "$(campo_estado "$alvo" 2)" >/dev/null \
      || alvo_existe "$alvo"; then
      return 1
    fi
    return 0
  fi
  erro ERR_DRIVER_ALVO \
    "referência nunca vista por este driver: $alvo"
}

# ----------------------------------------------------------------
# Despacho
# ----------------------------------------------------------------

uso() {
  printf 'uso: %s <operação> [argumentos]\n' "$0" >&2
  exit 2
}

OP=${1:-}
[ -n "$OP" ] || {
  printf 'ERR_DRIVER_INTERFACE: operação não informada\n' >&2
  uso
}
shift

case $OP in
  capacidades)
    [ $# -eq 0 ] || erro ERR_DRIVER_INTERFACE \
      "capacidades não aceita argumentos"
    op_capacidades
    ;;
  seguir | bloquear)
    [ $# -eq 1 ] || erro ERR_DRIVER_INTERFACE \
      "$OP espera exatamente 1 argumento (a usuária)"
    [[ $1 =~ ^[^@[:space:]]+@[^@[:space:]]+$ ]] \
      || erro ERR_DRIVER_INTERFACE "usuária malformada: $1"
    if [ "$OP" = "seguir" ]; then
      erro ERR_DRIVER_NAO_SUPORTADO \
        "o Trama não segue atores remotos (lumen/trama#101)"
    fi
    erro ERR_DRIVER_NAO_SUPORTADO \
      "o Trama não emite Block nem bloqueia pela API (lumen/trama#104)"
    ;;
  seguidoras | seguindo)
    [ $# -eq 0 ] || erro ERR_DRIVER_INTERFACE \
      "$OP não aceita argumentos"
    erro ERR_DRIVER_NAO_SUPORTADO \
      "as coleções do Trama só expõem contagens; handles não são observáveis (docs/trama.md)"
    ;;
  postar)
    [ $# -eq 1 ] || erro ERR_DRIVER_INTERFACE \
      "postar espera exatamente 1 argumento (o corpus_id)"
    exige_config
    op_postar "$1"
    ;;
  responder)
    [ $# -eq 2 ] || erro ERR_DRIVER_INTERFACE \
      "responder espera 2 argumentos (o alvo e o corpus_id)"
    exige_config
    op_responder "$1" "$2"
    ;;
  curtir | repostar)
    [ $# -eq 1 ] || erro ERR_DRIVER_INTERFACE \
      "$OP espera exatamente 1 argumento (o alvo)"
    exige_config
    if [ "$OP" = "curtir" ]; then op_curtir "$1"; else op_repostar "$1"; fi
    ;;
  deletar)
    [ $# -eq 1 ] || erro ERR_DRIVER_INTERFACE \
      "deletar espera exatamente 1 argumento (o alvo)"
    exige_config
    op_deletar "$1"
    ;;
  recebeu?)
    [ $# -eq 1 ] || erro ERR_DRIVER_INTERFACE \
      "recebeu? espera exatamente 1 argumento (o alvo)"
    exige_config
    op_recebeu "$1"
    ;;
  curtidas | reposts)
    [ $# -eq 1 ] || erro ERR_DRIVER_INTERFACE \
      "$OP espera exatamente 1 argumento (o alvo)"
    exige_config
    if [ "$OP" = "curtidas" ]; then
      op_contagem curtidas "$1"
    else
      op_contagem reposts "$1"
    fi
    ;;
  sumiu?)
    [ $# -eq 1 ] || erro ERR_DRIVER_INTERFACE \
      "sumiu? espera exatamente 1 argumento (o alvo)"
    exige_config
    op_sumiu "$1"
    ;;
  *)
    erro ERR_DRIVER_INTERFACE "operação desconhecida: $OP"
    ;;
esac
