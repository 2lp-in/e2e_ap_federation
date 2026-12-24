#!/usr/bin/env bash
# trama-curl.sh — stub do curl que simula as superfícies
# do Trama pros testes offline do driver
# (drivers/trama) e do provisionamento
# (servidores/trama). NÃO é o Trama: é um duplo das
# superfícies que o driver e o provisionamento falam,
# no mesmo padrão do stub do GoToSocial (ticket #5) —
# a federação de verdade só a prova viva mede
# (docs/trama.md).
#
# Superfícies simuladas, por host da URL:
#
#   tested.local (o Trama):
#     POST /micropub/media   upload (multipart -F file=)
#     POST /micropub         criar (JSON ou form) e
#                            gerir (action=delete)
#     GET  /micropub?q=source[&url=]  posts próprios
#     GET  /healthz, /.well-known/webfinger, /ap/actor,
#          /ap/outbox        as sondas do provisionamento
#
#   <domínio do par> (a descoberta AP pública que o
#   driver usa pra resolver post do par por corpus):
#     GET /.well-known/webfinger, GET /users/<u> (actor),
#     GET /users/<u>/outbox  com os posts do par da rede
#
#   falso.local (a página canônica de um post da rede,
#   onde o driver lê as reações):
#     GET /posts/<id>        HTML com a linha-resumo de
#                            reações e a lista de replies
#
# Mundo: o diretório E2E_TRAMA_STUB_REDE, no formato
# EXATO da rede do driver falso (posts/<id>.meta|.txt,
# seguidos/, curtidas/, reposts/, bloqueios/, contador)
# — é isso que deixa a suíte de contrato rodar pares
# mistos (falso × trama): os dois lados enxergam a
# mesma rede. Por cima dela, o que é só desta API:
# tokens/ (token → handle, semeado pelos testes ou pelo
# token-create do stub do docker) e midias/.
#
# Convenções do mundo simulado:
# - A referência canônica de um post é a da rede falsa
#   (https://falso.local/posts/<id>): é a forma que o
#   driver falso, do outro lado da suíte, resolve.
# - O corpus de um post publicado é inferido do texto
#   (inferir_corpus, como no stub do GoToSocial): casa o
#   texto — e o summary, quando há — com o item do
#   corpus da rodada, marcador {{run_id}} já
#   substituído, e grava o corpus_id na meta.
# - Token vale pelo arquivo tokens/<token> com o handle
#   dentro; token desconhecido é 401, como o Bearer do Trama responde.
# - A página de um post traz a linha-resumo no formato
#   que o render real produz ("N curtidas · N
#   respostas · N reposts · …") e um item por reply
#   recebido, com a referência e o conteúdo dele — é
#   contra esta página que as observações de reação do
#   driver são testadas (a fragilidade de ler HTML é a
#   lacuna lumen/trama#105, nomeada em docs/trama.md).

set -u

REDE=${E2E_TRAMA_STUB_REDE:?E2E_TRAMA_STUB_REDE é obrigatório}
mkdir -p "$REDE/posts" "$REDE/seguidos" "$REDE/curtidas" \
  "$REDE/reposts" "$REDE/bloqueios" "$REDE/tokens" \
  "$REDE/midias"
[ -f "$REDE/contador" ] || printf '1\n' >"$REDE/contador"

# ----------------------------------------------------------------
# Argumentos (a forma de chamada que o driver e o
# provisionamento usam)
# ----------------------------------------------------------------

METODO=GET
URL=""
TOKEN=""
HDR_ACCEPT=""
DADOS=""
SAIDA=""
FORMATO=""
CABECALHOS=""
LOCATION=""
FORM_FILE=""
FORM_CAMPOS=""
while [ $# -gt 0 ]; do
  case $1 in
    -X)
      METODO=$2
      shift 2
      ;;
    -H)
      case $2 in
        "Authorization: Bearer "*) TOKEN=$(printf '%s' "$2" | sed 's/^Authorization: Bearer //') ;;
        "Accept: "*) HDR_ACCEPT=${2#Accept: } ;;
      esac
      shift 2
      ;;
    --data | --data-urlencode | -d)
      DADOS=${DADOS:+$DADOS&}$2
      shift 2
      ;;
    -F)
      case $2 in
        file=@*) FORM_FILE=${2#file=@} ;;
        *) FORM_CAMPOS=${FORM_CAMPOS:+$FORM_CAMPOS&}$2 ;;
      esac
      shift 2
      ;;
    -o)
      SAIDA=$2
      shift 2
      ;;
    -w)
      FORMATO=$2
      shift 2
      ;;
    -D)
      CABECALHOS=$2
      shift 2
      ;;
    --max-time | --connect-timeout | --cacert | --resolve)
      shift 2
      ;;
    http://* | https://*)
      URL=$1
      shift
      ;;
    *)
      shift
      ;;
  esac
done

# o registro das chamadas (ticket #43): a URL e o
# Accept de cada chamada vão pro chamadas.log, no
# molde do stub do GoToSocial — é ele que a suíte
# confere pra saber que as buscas às superfícies AP
# declararam application/activity+json (a negociação
# de conteúdo do SUT responde 307 sem o cabeçalho)
printf 'url %s\n' "$URL" >>"$REDE/chamadas.log"
printf 'accept %s\n' "${HDR_ACCEPT:--}" >>"$REDE/chamadas.log"

HOST=${URL#*://}
HOST=${HOST%%/*}
CAMINHO=/${URL#*://*/}
QUERY=""
case $URL in
  *\?*)
    QUERY=${URL#*\?}
    CAMINHO=${CAMINHO%%\?*}
    ;;
esac

responde() {
  # responde <codigo> <corpo>
  if [ -n "$CABECALHOS" ]; then
    {
      printf 'HTTP/1.1 %s Stub\n' "$1"
      if [ -n "$LOCATION" ]; then
        printf 'location: %s\n' "$LOCATION"
      fi
      printf '\n'
    } >"$CABECALHOS"
  fi
  if [ -n "$SAIDA" ]; then
    printf '%s' "$2" >"$SAIDA"
  else
    printf '%s' "$2"
  fi
  if [ -n "$FORMATO" ]; then
    printf '%s' "${FORMATO//'%{http_code}'/$1}"
  fi
}

erro_json() {
  responde "$1" "$(jq -n --arg e "$2" '{error: $e}')"
  exit 0
}

# ----------------------------------------------------------------
# Rede falsa: posts e metadados
# ----------------------------------------------------------------

meta() {
  sed -n "s/^$2=//p" "$REDE/posts/$1.meta" | head -n 1
}

proximo_id() {
  local n
  n=$(cat "$REDE/contador")
  printf '%s\n' $((n + 1)) >"$REDE/contador"
  printf '%s\n' "$n"
}

ref_de() {
  printf 'https://falso.local/posts/%s\n' "$1"
}

id_de_ref() {
  # id_de_ref <referência>: o id da rede, ou vazio.
  case $1 in
    https://falso.local/posts/*) printf '%s\n' "${1##*/}" ;;
    *) printf '\n' ;;
  esac
}

inferir_corpus() {
  # inferir_corpus <texto> <summary>: o corpus_id cujo
  # texto (marcador substituído pelo run_id) e CW casam
  # com o publicado; vazio sem casamento.
  local texto=$1 summary=$2 dir=${E2E_CORPUS_DIR:-} run=${E2E_RUN_ID:-}
  [ -n "$dir" ] || return 0
  local f id esperado cw corpo norm
  norm=$(printf '%s' "$texto" | tr '\n\t' '  ' \
    | sed -e 's/  */ /g' -e 's/^ //' -e 's/ $//')
  for f in "$dir"/P*.txt; do
    [ -f "$f" ] || continue
    id=$(basename "$f" .txt)
    cw=""
    corpo=$(cat "$f")
    case $(head -n 1 "$f") in
      "CW: "*)
        cw=$(head -n 1 "$f" | sed 's/^CW: //')
        corpo=$(tail -n +3 "$f")
        ;;
    esac
    esperado=$(printf '%s' "${corpo//\{\{run_id\}\}/$run}" \
      | tr '\n\t' '  ' | sed -e 's/  */ /g' -e 's/^ //' -e 's/ $//')
    if [ "$norm" = "$esperado" ] && [ "$summary" = "$cw" ]; then
      printf '%s\n' "$id"
      return 0
    fi
  done
}

grava_post() {
  # grava_post <autor> <texto> <summary> <resposta_a>:
  # cria o post na rede e imprime o id.
  local autor=$1 texto=$2 summary=$3 resposta=$4
  local id corpus
  id=$(proximo_id)
  corpus=$(inferir_corpus "$texto" "$summary" || true)
  {
    printf 'autor=%s\n' "$autor"
    printf 'corpus=%s\n' "$corpus"
    printf 'resposta_a=%s\n' "$resposta"
    printf 'apagado=0\n'
    printf 'cw=%s\n' "$summary"
    printf 'midia=\n'
  } >"$REDE/posts/$id.meta"
  printf '%s\n' "$texto" >"$REDE/posts/$id.txt"
  printf '%s\n' "$id"
}

conta_dir() {
  # conta_dir <dir>: quantos arquivos há no diretório.
  local n=0 f
  for f in "$1"/*; do
    [ -e "$f" ] && n=$((n + 1))
  done
  printf '%s\n' "$n"
}

autenticado() {
  # autenticado: imprime o handle do token, ou sai 1.
  [ -n "$TOKEN" ] && [ -f "$REDE/tokens/$TOKEN" ] || return 1
  cat "$REDE/tokens/$TOKEN"
}

# ----------------------------------------------------------------
# Superfícies do Trama (host tested.local)
# ----------------------------------------------------------------

if [ "$HOST" = "tested.local" ]; then
  case "$CAMINHO" in
    /healthz)
      responde 200 'ok'
      exit 0
      ;;
    /.well-known/webfinger)
      [ -f "$REDE/trama-setup" ] || erro_json 404 'identidade ainda não criada'
      responde 200 "$(jq -n '{
        subject: "acct:bia@tested.local",
        links: [{
          rel: "self",
          type: "application/activity+json",
          href: "https://tested.local/ap/actor"
        }]}')"
      exit 0
      ;;
    /ap/actor)
      [ -f "$REDE/trama-setup" ] || erro_json 404 'identidade ainda não criada'
      responde 200 "$(jq -n '{
        id: "https://tested.local/ap/actor",
        type: "Person",
        preferredUsername: "bia",
        inbox: "https://tested.local/ap/inbox",
        outbox: "https://tested.local/ap/outbox",
        publicKey: {
          id: "https://tested.local/ap/actor#main-key",
          owner: "https://tested.local/ap/actor",
          publicKeyPem: "-----BEGIN PUBLIC KEY-----\nstub\n-----END PUBLIC KEY-----"
        }}')"
      exit 0
      ;;
    /ap/outbox)
      responde 200 "$(jq -n '{
        id: "https://tested.local/ap/outbox",
        type: "OrderedCollection", totalItems: 0}')"
      exit 0
      ;;
    /micropub/media)
      HANDLE=$(autenticado) || erro_json 401 'token inválido'
      [ -n "$FORM_FILE" ] || erro_json 400 'file ausente'
      N=$(proximo_id)
      cp "$FORM_FILE" "$REDE/midias/$N.png"
      # como o servidor real: 201, URL no Location, corpo vazio
      LOCATION="https://tested.local/media/$N.png"
      responde 201 ''
      exit 0
      ;;
    /micropub)
      HANDLE=$(autenticado) || erro_json 401 'token inválido'
      if [ "$METODO" = "GET" ]; then
        case $QUERY in
          *q=source*)
            URL_ALVO=""
            case $QUERY in
              *url=*)
                # o driver manda a URL crua como último
                # parâmetro (sem & nem # nas canônicas)
                URL_ALVO=${QUERY#*url=}
                ;;
            esac
            ITENS="[]"
            for m in "$REDE/posts"/*.meta; do
              [ -f "$m" ] || continue
              pid=$(basename "$m" .meta)
              [ "$(meta "$pid" autor)" = "$HANDLE" ] || continue
              [ "$(meta "$pid" apagado)" = "1" ] && continue
              pref=$(ref_de "$pid")
              if [ -n "$URL_ALVO" ] && [ "$URL_ALVO" != "$pref" ]; then
                continue
              fi
              ITENS=$(printf '%s' "$ITENS" | jq \
                --arg u "$pref" \
                --arg c "$(cat "$REDE/posts/$pid.txt")" \
                --arg s "$(meta "$pid" cw)" \
                '. + [{type: ["h-entry"], properties: (
                   {url: [$u], content: [$c]}
                   + (if $s != "" then {summary: [$s]} else {} end)
                 )}]')
            done
            if [ -n "$URL_ALVO" ] \
              && [ "$ITENS" = "[]" ]; then
              erro_json 404 'post não encontrado'
            fi
            responde 200 "$(jq -n --argjson i "$ITENS" '{items: $i}')"
            exit 0
            ;;
          *q=config*)
            responde 200 '{}'
            exit 0
            ;;
          *)
            erro_json 400 'q não suportada pelo stub'
            ;;
        esac
      fi
      # POST: gestão (JSON action=delete) ou criação.
      case $(printf '%s' "$DADOS" | jq -r '.action // ""' 2>/dev/null || true) in
        delete)
          ALVO=$(printf '%s' "$DADOS" | jq -r '.url // ""')
          AID=$(id_de_ref "$ALVO")
          if [ -z "$AID" ] || [ ! -f "$REDE/posts/$AID.meta" ]; then
            erro_json 404 'post não encontrado'
          fi
          sed -i 's/^apagado=.*/apagado=1/' "$REDE/posts/$AID.meta"
          responde 200 ''
          exit 0
          ;;
      esac
      # Criação JSON (a forma do driver).
      TEXTO=$(printf '%s' "$DADOS" | jq -r '.properties.content[0] // ""' 2>/dev/null || true)
      SUMMARY=$(printf '%s' "$DADOS" | jq -r '.properties.summary[0] // ""' 2>/dev/null || true)
      RESPOSTA=$(printf '%s' "$DADOS" | jq -r '.properties."in-reply-to"[0] // ""' 2>/dev/null || true)
      LIKE=$(printf '%s' "$DADOS" | jq -r '.properties."like-of"[0] // ""' 2>/dev/null || true)
      REPOST=$(printf '%s' "$DADOS" | jq -r '.properties."repost-of"[0] // ""' 2>/dev/null || true)
      if [ -n "$LIKE" ] || [ -n "$REPOST" ]; then
        ALVO_REF=$LIKE
        [ -n "$REPOST" ] && ALVO_REF=$REPOST
        AID=$(id_de_ref "$ALVO_REF")
        if [ -z "$AID" ] || [ ! -f "$REDE/posts/$AID.meta" ]; then
          erro_json 400 'alvo da reação não existe no stub'
        fi
        if [ -n "$LIKE" ]; then
          mkdir -p "$REDE/curtidas/$AID"
          : >"$REDE/curtidas/$AID/$HANDLE"
        else
          mkdir -p "$REDE/reposts/$AID"
          : >"$REDE/reposts/$AID/$HANDLE"
        fi
        NID=$(grava_post "$HANDLE" "" "" "")
        LOCATION=$(ref_de "$NID")
        responde 201 ''
        exit 0
      fi
      NID=$(grava_post "$HANDLE" "$TEXTO" "$SUMMARY" "$RESPOSTA")
      if [ -n "$(printf '%s' "$DADOS" | jq -r '.properties.photo[0].value // .properties.photo[0] // ""' 2>/dev/null || true)" ]; then
        sed -i 's/^midia=.*/midia=1/' "$REDE/posts/$NID.meta"
        ALT=$(printf '%s' "$DADOS" | jq -r '.properties.photo[0].alt // ""' 2>/dev/null || true)
        printf '%s\n' "$ALT" >"$REDE/posts/$NID.alt"
      fi
      LOCATION=$(ref_de "$NID")
      responde 201 ''
      exit 0
      ;;
  esac
  erro_json 404 "superfície do Trama não simulada: $CAMINHO"
fi

# ----------------------------------------------------------------
# Página canônica de um post da rede (host falso.local)
# ----------------------------------------------------------------

if [ "$HOST" = "falso.local" ]; then
  case $CAMINHO in
    /posts/*)
      PID=${CAMINHO#/posts/}
      if [ ! -f "$REDE/posts/$PID.meta" ] \
        || [ "$(meta "$PID" apagado)" = "1" ]; then
        responde 404 '<html><body>não encontrado</body></html>'
        exit 0
      fi
      NCUR=$(conta_dir "$REDE/curtidas/$PID")
      NREP=0
      for m in "$REDE/posts"/*.meta; do
        [ -f "$m" ] || continue
        rid=$(basename "$m" .meta)
        [ "$(meta "$rid" resposta_a)" = "$(ref_de "$PID")" ] || continue
        [ "$(meta "$rid" apagado)" = "1" ] && continue
        NREP=$((NREP + 1))
      done
      NREPOST=$(conta_dir "$REDE/reposts/$PID")
      ITENS=""
      for m in "$REDE/posts"/*.meta; do
        [ -f "$m" ] || continue
        rid=$(basename "$m" .meta)
        [ "$(meta "$rid" resposta_a)" = "$(ref_de "$PID")" ] || continue
        [ "$(meta "$rid" apagado)" = "1" ] && continue
        ITENS="$ITENS<li class=\"reaction\"><a class=\"u-url\" href=\"$(ref_de "$rid")\">$(meta "$rid" autor)</a> <span class=\"reaction-content\">$(cat "$REDE/posts/$rid.txt")</span></li>
"
      done
      responde 200 "<html><body><section id=\"reactions\">
<p class=\"reactions-summary\">$NCUR curtidas · $NREP respostas · $NREPOST reposts · 0 citações · 0 bookmarks · 0 menções · 0 rsvps</p>
<ul class=\"reactions\">
$ITENS</ul></section></body></html>"
      exit 0
      ;;
  esac
  erro_json 404 "página não simulada: $CAMINHO"
fi

# ----------------------------------------------------------------
# Descoberta AP pública do par (qualquer outro host):
# WebFinger → actor → outbox, sobre os posts dele na rede
# ----------------------------------------------------------------

case $CAMINHO in
  /.well-known/webfinger)
    USER=""
    case $QUERY in
      *resource=acct:*)
        USER=$(printf '%s' "${QUERY#*resource=acct:}" | cut -d'@' -f1)
        ;;
    esac
    [ -n "$USER" ] || erro_json 400 'resource sem acct'
    responde 200 "$(jq -n --arg h "https://$HOST/users/$USER" '{
      subject: ("acct:" + $h),
      links: [{rel: "self", type: "application/activity+json", href: $h}]}')"
    exit 0
    ;;
  /users/*/outbox)
    USER=${CAMINHO#/users/}
    USER=${USER%/outbox}
    HANDLE_PAR="$USER@$HOST"
    ITENS="[]"
    for m in "$REDE/posts"/*.meta; do
      [ -f "$m" ] || continue
      pid=$(basename "$m" .meta)
      [ "$(meta "$pid" autor)" = "$HANDLE_PAR" ] || continue
      [ "$(meta "$pid" apagado)" = "1" ] && continue
      ITENS=$(printf '%s' "$ITENS" | jq \
        --arg id "$(ref_de "$pid")" \
        --arg c "<p>$(cat "$REDE/posts/$pid.txt")</p>" \
        --arg s "$(meta "$pid" cw)" \
        '. + [{type: "Create", object: ({
           id: $id, type: "Note", content: $c
         } + (if $s != "" then {summary: $s} else {} end))}]')
    done
    responde 200 "$(jq -n --argjson i "$ITENS" '{
      type: "OrderedCollectionPage", orderedItems: $i}')"
    exit 0
    ;;
  /users/*)
    USER=${CAMINHO#/users/}
    responde 200 "$(jq -n --arg id "https://$HOST/users/$USER" '{
      id: $id, type: "Person",
      outbox: ($id + "/outbox"),
      inbox: ($id + "/inbox")}')"
    exit 0
    ;;
esac

erro_json 404 "superfície não simulada: $HOST$CAMINHO"
