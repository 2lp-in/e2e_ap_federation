#!/usr/bin/env bash
# misskey-curl.sh — stub do curl pra API do Misskey
# 2026.12.0 (ticket #112), pros testes offline do
# driver e do provisionamento. Reproduz a superfície
# MEDIDA no mapa do #9 (comentário 27127) e conferida
# na fonte da tag na abertura do ciclo (docs/
# misskey.md):
#
#   A API é POST JSON uniforme: POST /api/<endpoint>
#   com o token NATIVO no corpo (campo `i`) — sem
#   header de autorização, sem OAuth. Os erros
#   carregam o código nomeado do produto em
#   .error.code (NO_SUCH_NOTE,
#   FAILED_TO_RESOLVE_REMOTE_USER,
#   INCORRECT_INITIAL_PASSWORD, NO_SUCH_USER).
#
#   admin/accounts/create: sem raiz e sem token,
#   valida o setupPassword contra a config DESTE
#   mundo (o .config/default.yml do diretório do
#   stub) e devolve o MeDetailed MAIS o campo
#   `token` — o token nativo da conta criada, uma
#   vez, na resposta. Com a raiz existente, exige o
#   token dela. A federação nasce 'none' na meta
#   deste mundo (o arquivo meta-federation; ausente
#   é 'none'): admin/update-meta grava o modo e
#   admin/meta o lê de volta — com o knob
#   E2E_MISSKEY_STUB_META_TRAVADA=1, o update-meta
#   responde sucesso SEM gravar (a deriva que a
#   leitura de volta do R1 existe pra pegar).
#
#   O mundo de CADA instância (contas, tokens,
#   arquivos do drive, a meta) mora em
#   E2E_MISSKEY_STUB_DIR — nas suítes, o diretório
#   do harness copiado; sem ele, cai pra rede. A
#   REDE compartilhada (E2E_GTS_STUB_REDE) é a do
#   driver falso (posts/, seguidos/, curtidas/,
#   reposts/, bloqueios/, contas/): é ela que faz
#   os stubs se enxergarem — um post da rede servido
#   por este stub ganha a forma de note do Misskey,
#   com `uri` na forma canônica da rede (a do falso,
#   https://falso.local/posts/<id>, como nos outros
#   stubs — é ela que o outro lado resolve), o mapa
#   `reactions` somado das curtidas da rede (curtir
#   é reagir ❤️) e o `renoteCount` dos reposts da
#   rede. O corpus do post criado é INFERIDO do
#   texto publicado (inferir_corpus, o molde dos
#   outros stubs): é por ele que o lado falso
#   resolve o post pelo nome do corpus.
#
#   users/show com {username, host}: host remoto é
#   RESOLUÇÃO — a conta precisa existir nas contas
#   da rede, senão o erro nomeado do produto,
#   FAILED_TO_RESOLVE_REMOTE_USER. Sem host (ou o
#   próprio), é leitura local: NO_SUCH_USER.
#
#   drive/files/create é multipart (o token no
#   campo `i` de formulário); o alt do arquivo mora
#   no campo `comment` dele (drive/files/update).
#
# Superfícies públicas: GET / (a página do boot),
# WebFinger, o ator (com publicKey) e a outbox.
#
# Qualquer outra chamada é erro nomeado no stderr:
# o stub não finge o que o driver e o
# provisionamento não usam.

set -u

REDE=${E2E_GTS_STUB_REDE:?E2E_GTS_STUB_REDE é obrigatório}
DIR=${E2E_MISSKEY_STUB_DIR:-$REDE}
mkdir -p "$DIR/contas" "$DIR/tokens" "$DIR/arquivos" \
  "$REDE/posts" "$REDE/seguidos" "$REDE/curtidas" \
  "$REDE/reposts" "$REDE/bloqueios" "$REDE/contas"

# ----------------------------------------------------------------
# A forma de chamada do curl
# ----------------------------------------------------------------

SAIDA=""
FORMATO=""
METODO=GET
DADOS=""
URL=""
FORM_CAMPOS=()
while [ $# -gt 0 ]; do
  case $1 in
    -o | --output)
      SAIDA=$2
      shift 2
      ;;
    -w | --write-out)
      FORMATO=$2
      shift 2
      ;;
    -X | --request)
      METODO=$2
      shift 2
      ;;
    --data | --data-raw | --data-binary | --data-ascii | -d)
      DADOS=$2
      METODO=POST
      shift 2
      ;;
    -F | --form)
      FORM_CAMPOS+=("$2")
      shift 2
      ;;
    -H | --header | -b | --cookie | -c | --cookie-jar | \
      --max-time | --connect-timeout | -A | --user-agent | \
      -e | --referer | --cacert | --retry)
      shift 2
      ;;
    -*)
      shift
      ;;
    *)
      URL=$1
      shift
      ;;
  esac
done

if [ -z "$URL" ]; then
  printf 'stub misskey-curl: URL ausente\n' >&2
  exit 2
fi

DOMINIO=${URL#*://}
DOMINIO=${DOMINIO%%/*}
DOMINIO=${DOMINIO%%:*}
CAMINHO=/${URL#*://*/}
CAMINHO=${CAMINHO%%\?*}

responde() {
  # responde <codigo> <corpo>
  if [ -n "$SAIDA" ]; then
    printf '%s' "$2" >"$SAIDA"
  else
    printf '%s' "$2"
  fi
  if [ -n "$FORMATO" ]; then
    local fmt=${FORMATO//'%{http_code}'/$1}
    printf '%s' "$fmt"
  fi
  exit 0
}

erro_json() {
  # erro_json <http> <codigo-do-produto> <mensagem>:
  # o corpo de erro sai COMPACTO (jq -c) — é a forma
  # em que o código nomeado do produto é lido por
  # quem consome a API crua, como o produto o serve
  responde "$1" "$(jq -cn --arg c "$2" --arg m "$3" \
    '{error: {message: $m, code: $c, id: "stub-misskey"}}')"
}

corpo_campo() {
  # corpo_campo <filtro-jq>: lê do corpo JSON da
  # chamada ("" sem corpo ou sem o campo)
  if [ -n "$DADOS" ]; then
    printf '%s' "$DADOS" | jq -r "$1" 2>/dev/null || true
  fi
}

form_campo() {
  # form_campo <nome>: o valor do campo de
  # formulário (multipart), "" sem ele
  local c nome
  for c in ${FORM_CAMPOS[@]+"${FORM_CAMPOS[@]}"}; do
    nome=${c%%=*}
    if [ "$nome" = "$1" ]; then
      printf '%s' "${c#*=}"
      return 0
    fi
  done
}

TOKEN_API=$(corpo_campo '.i // ""')
if [ -z "$TOKEN_API" ]; then
  TOKEN_API=$(form_campo i)
fi

# ----------------------------------------------------------------
# Contas, tokens e o mundo
# ----------------------------------------------------------------

conta_arquivo() {
  # conta_arquivo <handle>: o arquivo da conta —
  # deste mundo primeiro, depois o da rede
  if [ -f "$DIR/contas/$1" ]; then
    printf '%s\n' "$DIR/contas/$1"
    return 0
  fi
  if [ -f "$REDE/contas/$1" ]; then
    printf '%s\n' "$REDE/contas/$1"
    return 0
  fi
  return 1
}

conta_campo() {
  # conta_campo <handle> <campo> <padrao>
  local arq
  arq=$(conta_arquivo "$1") || {
    printf '%s\n' "$3"
    return 0
  }
  local v
  v=$(sed -n "s/^$2=//p" "$arq" | head -n 1)
  printf '%s\n' "${v:-$3}"
}

quem() {
  # quem: o handle dono do token da chamada; sai 1
  # sem token ou com token desconhecido
  [ -n "$TOKEN_API" ] || return 1
  if [ -f "$DIR/tokens/$TOKEN_API" ]; then
    cat "$DIR/tokens/$TOKEN_API"
    return 0
  fi
  if [ -f "$REDE/tokens/$TOKEN_API" ]; then
    cat "$REDE/tokens/$TOKEN_API"
    return 0
  fi
  return 1
}

id_de_handle() {
  printf 'u-%s\n' "${1//@/-}"
}

handle_de_id() {
  # handle_de_id <id>: procura a conta pelo id,
  # nos dois mundos
  local arq handle
  for arq in "$DIR/contas"/* "$REDE/contas"/*; do
    [ -f "$arq" ] || continue
    handle=$(basename "$arq")
    if [ "$(id_de_handle "$handle")" = "$1" ]; then
      printf '%s\n' "$handle"
      return 0
    fi
  done
  return 1
}

usuario_json() {
  # usuario_json <handle>: o User do produto —
  # host null pra conta local, o domínio pra
  # remota; isLocked do arquivo da conta
  local handle=$1 username dominio locked papel host
  username=$(conta_campo "$handle" username "${handle%%@*}")
  dominio=$(conta_campo "$handle" domain "${handle#*@}")
  locked=$(conta_campo "$handle" locked "false")
  papel=$(conta_campo "$handle" papel "")
  if [ "$dominio" = "$DOMINIO" ]; then
    host=null
  else
    host="\"$dominio\""
  fi
  local admin=false
  [ "$papel" = "raiz" ] && admin=true
  jq -n \
    --arg id "$(id_de_handle "$handle")" \
    --arg username "$username" \
    --argjson host "$host" \
    --argjson locked "$locked" \
    --argjson admin "$admin" \
    '{id: $id, username: $username, host: $host,
      name: $username, isLocked: $locked,
      isAdmin: $admin, isModerator: false,
      isBot: false, isCat: false}'
}

exige_quem() {
  # exige_quem: preenche QUEM ou responde o 401 do
  # produto e sai
  QUEM=$(quem) || erro_json 401 AUTHENTICATION_FAILED \
    "Authentication failed. Please make sure that you are logged in."
  export QUEM
}

# ----------------------------------------------------------------
# Posts da rede, na forma de notes
# ----------------------------------------------------------------

meta_post() {
  sed -n "s/^$2=//p" "$REDE/posts/$1.meta" 2>/dev/null | head -n 1
}

ref_de() {
  # ref_de <id>: a referência canônica do post — a
  # gravada na meta, ou a forma do driver falso
  local ref
  ref=$(meta_post "$1" ref)
  if [ -n "$ref" ]; then
    printf '%s\n' "$ref"
  else
    printf 'https://falso.local/posts/%s\n' "$1"
  fi
}

id_por_ref() {
  # id_por_ref <referência>: o id do post da rede
  # com aquela referência; sai 1 sem correspondente
  local meta_arq id
  for meta_arq in "$REDE/posts"/*.meta; do
    [ -e "$meta_arq" ] || continue
    id=${meta_arq##*/}
    id=${id%.meta}
    if [ "$(ref_de "$id")" = "$1" ]; then
      printf '%s\n' "$id"
      return 0
    fi
  done
  return 1
}

conta_marcas() {
  local n=0 f
  for f in "$REDE/$1/$2"/*; do
    [ -e "$f" ] || continue
    n=$((n + 1))
  done
  printf '%s\n' "$n"
}

nota_json() {
  # nota_json <id> <quem>: o Note do produto sobre
  # o post da rede — texto cru (não HTML), cw
  # nativo, o mapa de reações somado das curtidas
  # (cada curtida da rede é a reação ❤️ de um
  # handle), myReaction de quem pergunta
  local id=$1 quem_handle=${2:-}
  local autor texto cw arquivo alt resp_ref resp_id
  autor=$(meta_post "$id" autor)
  texto=$(cat "$REDE/posts/$id.txt" 2>/dev/null || true)
  cw=$(meta_post "$id" cw)
  arquivo=$(meta_post "$id" arquivo)
  alt=""
  [ -f "$REDE/posts/$id.alt" ] && alt=$(cat "$REDE/posts/$id.alt")
  resp_ref=$(meta_post "$id" resposta_a)
  resp_id=null
  if [ -n "$resp_ref" ]; then
    local rid
    rid=$(id_por_ref "$resp_ref") || rid=""
    [ -n "$rid" ] && resp_id="\"$rid\""
  fi
  local renote_id
  renote_id=$(meta_post "$id" renote)
  local n_curtidas reacoes minha
  n_curtidas=$(conta_marcas curtidas "$id")
  if [ "$n_curtidas" -gt 0 ]; then
    reacoes="{\"❤️\": $n_curtidas}"
  else
    reacoes="{}"
  fi
  minha=null
  if [ -n "$quem_handle" ] \
    && [ -f "$REDE/curtidas/$id/$quem_handle" ]; then
    minha="\"❤️\""
  fi
  local arquivos="[]"
  if [ -n "$arquivo" ]; then
    arquivos=$(jq -n --arg id "$arquivo" --arg alt "$alt" \
      --arg url "https://$DOMINIO/files/$arquivo" \
      '[{id: $id, name: "foto.png", comment: $alt,
         url: $url, type: "image/png"}]')
  fi
  jq -n \
    --arg id "$id" \
    --arg uri "$(ref_de "$id")" \
    --arg texto "$texto" \
    --arg cw "$cw" \
    --argjson usuario "$(usuario_json "$autor")" \
    --argjson reacoes "$reacoes" \
    --argjson minha "$minha" \
    --argjson resp "$resp_id" \
    --arg renote "$renote_id" \
    --argjson n_renotes "$(conta_marcas reposts "$id")" \
    --argjson arquivos "$arquivos" \
    '{id: $id, createdAt: "2026-12-26T00:00:00.000Z",
      userId: $usuario.id, user: $usuario,
      text: (if $texto == "" then null else $texto end),
      cw: (if $cw == "" then null else $cw end),
      visibility: "public", uri: $uri,
      replyId: $resp,
      renoteId: (if $renote == "" then null else $renote end),
      fileIds: [$arquivos[].id], files: $arquivos,
      reactions: $reacoes, myReaction: $minha,
      renoteCount: $n_renotes, repliesCount: 0}'
}

post_vivo() {
  # post_vivo <id>: existe e não é tombstone
  [ -f "$REDE/posts/$1.meta" ] \
    && [ "$(meta_post "$1" apagado)" != "1" ]
}

inferir_corpus() {
  # inferir_corpus <texto> <cw>: casa o texto
  # publicado com o corpus da rodada (marcador já
  # substituído) e devolve o corpus_id — é o que a
  # rede falsa grava na meta, pros dois lados
  # resolverem pelo mesmo nome (o molde dos outros
  # stubs da bancada).
  local texto=$1 cw=$2 dir=${E2E_CORPUS_DIR:-} run=${E2E_RUN_ID:-}
  [ -n "$dir" ] || return 1
  local arq id primeira corpo esperado
  for arq in "$dir"/P*.txt; do
    [ -f "$arq" ] || continue
    id=$(basename "$arq" .txt)
    primeira=$(head -n 1 "$arq")
    case $primeira in
      "CW: "*)
        [ "$cw" = "${primeira#CW: }" ] || continue
        if [ -z "$(sed -n '2p' "$arq")" ]; then
          corpo=$(tail -n +3 "$arq")
        else
          corpo=$(tail -n +2 "$arq")
        fi
        ;;
      *)
        [ -z "$cw" ] || continue
        corpo=$(cat "$arq")
        ;;
    esac
    esperado=$(printf '%s' "$corpo" | sed "s/{{run_id}}/$run/g")
    if [ "$esperado" = "$texto" ]; then
      printf '%s\n' "$id"
      return 0
    fi
  done
  return 1
}

# ----------------------------------------------------------------
# Superfícies públicas (GET)
# ----------------------------------------------------------------

if [ "$METODO" = "GET" ]; then
  case $CAMINHO in
    /)
      responde 200 '<!doctype html><html><head><title>Misskey</title></head><body>Misskey (stub da bancada)</body></html>'
      ;;
    /.well-known/webfinger)
      recurso=${URL#*\?}
      recurso=$(printf '%s' "$recurso" \
        | sed -e 's/%3[aA]/:/g' -e 's/%40/@/g')
      handle=${recurso#*resource=acct:}
      handle=${handle%%&*}
      username=${handle%%@*}
      if conta_arquivo "$handle" >/dev/null \
        && [ "$(conta_campo "$handle" domain "$DOMINIO")" = "$DOMINIO" ]; then
        responde 200 "$(jq -n --arg s "acct:$handle" \
          --arg href "https://$DOMINIO/users/$username" \
          '{subject: $s, links: [{rel: "self",
            type: "application/activity+json",
            href: $href}]}')"
      fi
      responde 404 '{}'
      ;;
    /users/*)
      resto=${CAMINHO#/users/}
      username=${resto%%/*}
      handle="$username@$DOMINIO"
      if ! conta_arquivo "$handle" >/dev/null; then
        responde 404 '{}'
      fi
      case $resto in
        */outbox)
          responde 200 "$(jq -n \
            --arg id "https://$DOMINIO/users/$username/outbox" \
            '{id: $id, type: "OrderedCollection",
              totalItems: 0, first: ($id + "?page=true")}')"
          ;;
        */*)
          responde 404 '{}'
          ;;
        *)
          responde 200 "$(jq -n \
            --arg id "https://$DOMINIO/users/$username" \
            --arg username "$username" \
            '{id: $id, type: "Person",
              preferredUsername: $username,
              inbox: ($id + "/inbox"),
              outbox: ($id + "/outbox"),
              publicKey: {id: ($id + "#main-key"),
                type: "Key", owner: $id,
                publicKeyPem: "-----BEGIN PUBLIC KEY-----\nstub-misskey\n-----END PUBLIC KEY-----"}}')"
          ;;
      esac
      ;;
    *)
      responde 404 '{}'
      ;;
  esac
fi

# ----------------------------------------------------------------
# A API (POST /api/<endpoint>)
# ----------------------------------------------------------------

case $CAMINHO in
  /api/i)
    exige_quem
    responde 200 "$(usuario_json "$QUEM")"
    ;;
  /api/admin/accounts/create)
    username=$(corpo_campo '.username // ""')
    senha=$(corpo_campo '.password // ""')
    setup=$(corpo_campo '.setupPassword // ""')
    if [ -z "$username" ] || [ -z "$senha" ]; then
      erro_json 400 INVALID_PARAM \
        "username and password are required."
    fi
    handle="$username@$DOMINIO"
    if [ -f "$DIR/contas/$handle" ]; then
      erro_json 400 DUPLICATED_USERNAME \
        "Username already used."
    fi
    papel=""
    if [ -n "$TOKEN_API" ]; then
      # com token: só a raiz cria — e o token tem
      # que ser o dela
      criador=$(quem) \
        || erro_json 401 AUTHENTICATION_FAILED \
          "Authentication failed."
      if [ "$(conta_campo "$criador" papel "")" != "raiz" ]; then
        erro_json 403 ACCESS_DENIED "Access denied."
      fi
    else
      # sem token: a primeira conta, pelo
      # setupPassword da config DESTE mundo — a
      # forma conferida na fonte da tag
      if [ -f "$DIR/raiz" ]; then
        erro_json 403 ACCESS_DENIED \
          "Access denied (the root account already exists)."
      fi
      esperado=""
      if [ -f "$DIR/.config/default.yml" ]; then
        esperado=$(sed -n 's/^setupPassword: *//p' \
          "$DIR/.config/default.yml" | head -n 1 \
          | tr -d "'\"")
      fi
      if [ "$setup" != "$esperado" ]; then
        erro_json 400 INCORRECT_INITIAL_PASSWORD \
          "Initial password is incorrect."
      fi
      papel=raiz
      printf '%s\n' "$handle" >"$DIR/raiz"
    fi
    # a conta nasce aberta; com o knob
    # E2E_MISSKEY_STUB_CONTA_TRANCADA=1, nasce
    # TRANCADA — a deriva que a afirmação da conta
    # aberta do provisionamento existe pra pegar
    # (a lição do #62: afirmar, nunca presumir)
    trancada=false
    [ "${E2E_MISSKEY_STUB_CONTA_TRANCADA:-}" = "1" ] \
      && trancada=true
    {
      printf 'username=%s\n' "$username"
      printf 'domain=%s\n' "$DOMINIO"
      printf 'locked=%s\n' "$trancada"
      [ -n "$papel" ] && printf 'papel=%s\n' "$papel"
    } >"$DIR/contas/$handle"
    # e a conta passa a EXISTIR na rede
    # compartilhada, na forma canônica dela
    # (username/domain/locked, sem o papel, que é
    # deste mundo): é por esse registro que o
    # outro stub a resolve como conta remota — o
    # lookup do GoToSocial procura a conta em
    # $REDE/contas, como o registra_conta dos
    # outros stubs grava. Sem ele, o mundo local
    # se enxerga e o par não: a bia existia pro
    # Misskey e o passo 3 morria ERR_DRIVER_ALVO
    # no driver do GtS (achado da integração do
    # #113, configuração 18 — a certificação do
    # filho A não exercia o par com
    # provisionamento conjunto)
    if [ ! -f "$REDE/contas/$handle" ]; then
      printf 'username=%s\ndomain=%s\nlocked=%s\n' \
        "$username" "$DOMINIO" "$trancada" \
        >"$REDE/contas/$handle"
    fi
    mkdir -p "$DIR/senhas"
    printf '%s\n' "$senha" >"$DIR/senhas/$handle"
    token="token-misskey-$username"
    printf '%s\n' "$handle" >"$DIR/tokens/$token"
    responde 200 "$(usuario_json "$handle" \
      | jq --arg t "$token" '. + {token: $t}')"
    ;;
  /api/admin/update-meta)
    exige_quem
    if [ "$(conta_campo "$QUEM" papel "")" != "raiz" ]; then
      erro_json 403 ACCESS_DENIED "Access denied."
    fi
    modo=$(corpo_campo '.federation // ""')
    if [ -n "$modo" ] \
      && [ "${E2E_MISSKEY_STUB_META_TRAVADA:-}" != "1" ]; then
      # a deriva do knob: responde sucesso sem
      # gravar — a leitura de volta é quem pega
      printf '%s\n' "$modo" >"$DIR/meta-federation"
    fi
    responde 204 ''
    ;;
  /api/admin/meta)
    exige_quem
    if [ "$(conta_campo "$QUEM" papel "")" != "raiz" ]; then
      erro_json 403 ACCESS_DENIED "Access denied."
    fi
    modo=none
    [ -f "$DIR/meta-federation" ] \
      && modo=$(head -n 1 "$DIR/meta-federation")
    responde 200 "$(jq -n --arg f "$modo" \
      '{version: "2026.12.0", federation: $f,
        name: "Misskey da bancada (stub)"}')"
    ;;
  /api/users/show)
    uid=$(corpo_campo '.userId // ""')
    username=$(corpo_campo '.username // ""')
    host=$(corpo_campo '.host // ""')
    if [ -n "$uid" ]; then
      handle=$(handle_de_id "$uid") \
        || erro_json 404 NO_SUCH_USER "No such user."
      responde 200 "$(usuario_json "$handle")"
    fi
    if [ -z "$username" ]; then
      erro_json 400 INVALID_PARAM "username or userId required."
    fi
    if [ -z "$host" ] || [ "$host" = "$DOMINIO" ]; then
      handle="$username@$DOMINIO"
      conta_arquivo "$handle" >/dev/null \
        || erro_json 404 NO_SUCH_USER "No such user."
      responde 200 "$(usuario_json "$handle")"
    fi
    # host remoto: RESOLUÇÃO — a conta tem que
    # existir no mundo da rede, senão o erro
    # nomeado do produto
    handle="$username@$host"
    if [ -f "$REDE/contas/$handle" ]; then
      responde 200 "$(usuario_json "$handle")"
    fi
    erro_json 404 FAILED_TO_RESOLVE_REMOTE_USER \
      "Failed to resolve remote user."
    ;;
  /api/users/relation)
    exige_quem
    uid=$(corpo_campo '.userId // ""')
    alvo=$(handle_de_id "$uid") \
      || erro_json 404 NO_SUCH_USER "No such user."
    seguindo=false
    [ -f "$REDE/seguidos/$QUEM/$alvo" ] && seguindo=true
    bloqueando=false
    [ -f "$REDE/bloqueios/$QUEM/$alvo" ] && bloqueando=true
    responde 200 "$(jq -n --arg id "$uid" \
      --argjson s "$seguindo" --argjson b "$bloqueando" \
      '{id: $id, isFollowing: $s, isFollowed: false,
        isBlocking: $b, isBlocked: false, isMuted: false,
        hasPendingFollowRequestFromYou: false,
        hasPendingFollowRequestToYou: false}')"
    ;;
  /api/following/create)
    exige_quem
    uid=$(corpo_campo '.userId // ""')
    alvo=$(handle_de_id "$uid") \
      || erro_json 404 NO_SUCH_USER "No such user."
    mkdir -p "$REDE/seguidos/$QUEM"
    : >"$REDE/seguidos/$QUEM/$alvo"
    responde 200 "$(usuario_json "$alvo")"
    ;;
  /api/blocking/create)
    exige_quem
    uid=$(corpo_campo '.userId // ""')
    alvo=$(handle_de_id "$uid") \
      || erro_json 404 NO_SUCH_USER "No such user."
    mkdir -p "$REDE/bloqueios/$QUEM"
    : >"$REDE/bloqueios/$QUEM/$alvo"
    responde 200 "$(usuario_json "$alvo")"
    ;;
  /api/notes/create)
    exige_quem
    renote=$(corpo_campo '.renoteId // ""')
    if [ -n "$renote" ]; then
      # o renote puro: a marca na rede (é ela que
      # o renoteCount lê) e o note-renote
      post_vivo "$renote" \
        || erro_json 404 NO_SUCH_NOTE "No such note."
      mkdir -p "$REDE/reposts/$renote"
      : >"$REDE/reposts/$renote/$QUEM"
    fi
    n=0
    [ -f "$REDE/contador" ] && n=$(cat "$REDE/contador")
    n=$((n + 1))
    printf '%s\n' "$n" >"$REDE/contador"
    id=$n
    texto=$(corpo_campo '.text // ""')
    cw=$(corpo_campo '.cw // ""')
    reply=$(corpo_campo '.replyId // ""')
    resp_ref=""
    if [ -n "$reply" ]; then
      post_vivo "$reply" \
        || erro_json 404 NO_SUCH_NOTE "No such note."
      resp_ref=$(ref_de "$reply")
    fi
    arquivo=$(corpo_campo '.fileIds[0] // ""')
    corpus=$(inferir_corpus "$texto" "$cw" || true)
    {
      printf 'autor=%s\n' "$QUEM"
      printf 'corpus=%s\n' "$corpus"
      printf 'resposta_a=%s\n' "$resp_ref"
      printf 'apagado=0\n'
      printf 'cw=%s\n' "$cw"
      printf 'arquivo=%s\n' "$arquivo"
      printf 'renote=%s\n' "$renote"
    } >"$REDE/posts/$id.meta"
    printf '%s\n' "$texto" >"$REDE/posts/$id.txt"
    if [ -n "$arquivo" ] && [ -f "$DIR/arquivos/$arquivo" ]; then
      alt_arq=$(sed -n 's/^comentario=//p' \
        "$DIR/arquivos/$arquivo" | head -n 1)
      printf '%s\n' "$alt_arq" >"$REDE/posts/$id.alt"
    fi
    responde 200 "$(jq -n \
      --argjson note "$(nota_json "$id" "$QUEM")" \
      '{createdNote: $note}')"
    ;;
  /api/notes/show)
    nid=$(corpo_campo '.noteId // ""')
    if post_vivo "$nid"; then
      responde 200 "$(nota_json "$nid" "$(quem 2>/dev/null || true)")"
    fi
    erro_json 404 NO_SUCH_NOTE "No such note."
    ;;
  /api/notes/delete)
    exige_quem
    nid=$(corpo_campo '.noteId // ""')
    if post_vivo "$nid" \
      && [ "$(meta_post "$nid" autor)" = "$QUEM" ]; then
      sed -i 's/^apagado=.*/apagado=1/' "$REDE/posts/$nid.meta"
      responde 204 ''
    fi
    erro_json 404 NO_SUCH_NOTE "No such note."
    ;;
  /api/notes/reactions/create)
    exige_quem
    nid=$(corpo_campo '.noteId // ""')
    reacao=$(corpo_campo '.reaction // ""')
    post_vivo "$nid" \
      || erro_json 404 NO_SUCH_NOTE "No such note."
    mkdir -p "$REDE/curtidas/$nid"
    printf '%s\n' "${reacao:-❤️}" >"$REDE/curtidas/$nid/$QUEM"
    responde 204 ''
    ;;
  /api/notes/timeline)
    exige_quem
    limite=$(corpo_campo '.limit // "20"')
    itens=""
    for meta_arq in "$REDE/posts"/*.meta; do
      [ -e "$meta_arq" ] || continue
      id=${meta_arq##*/}
      id=${id%.meta}
      post_vivo "$id" || continue
      autor=$(meta_post "$id" autor)
      visivel=1
      if [ "$autor" != "$QUEM" ]; then
        visivel=0
        [ -f "$REDE/seguidos/$QUEM/$autor" ] && visivel=1
        resp_ref=$(meta_post "$id" resposta_a)
        if [ -n "$resp_ref" ]; then
          rid=$(id_por_ref "$resp_ref") || rid=""
          if [ -n "$rid" ] \
            && [ "$(meta_post "$rid" autor)" = "$QUEM" ]; then
            visivel=1
          fi
        fi
      fi
      [ -f "$REDE/bloqueios/$QUEM/$autor" ] && visivel=0
      [ -f "$REDE/bloqueios/$autor/$QUEM" ] && visivel=0
      [ "$visivel" = "1" ] || continue
      itens="$itens $id"
    done
    # os ids da rede são numéricos: ordem
    # decrescente, com o limite do produto
    ordenados=$(printf '%s\n' $itens | sort -rn | head -n "$limite")
    saida="[]"
    for id in $ordenados; do
      saida=$(printf '%s' "$saida" | jq \
        --argjson note "$(nota_json "$id" "$QUEM")" \
        '. + [$note]')
    done
    responde 200 "$saida"
    ;;
  /api/users/followers | /api/users/following)
    uid=$(corpo_campo '.userId // ""')
    alvo=$(handle_de_id "$uid") \
      || erro_json 404 NO_SUCH_USER "No such user."
    itens="[]"
    if [ "$CAMINHO" = "/api/users/followers" ]; then
      for d in "$REDE"/seguidos/*/; do
        [ -d "$d" ] || continue
        seguidor=$(basename "${d%/}")
        [ -f "$d$alvo" ] || continue
        itens=$(printf '%s' "$itens" | jq \
          --argjson f "$(usuario_json "$seguidor")" \
          --argjson t "$(usuario_json "$alvo")" \
          '. + [{id: ("rel-" + $f.id), followerId: $f.id,
                 follower: $f, followeeId: $t.id,
                 followee: $t}]')
      done
    else
      for f in "$REDE/seguidos/$alvo"/*; do
        [ -e "$f" ] || continue
        seguido=$(basename "$f")
        itens=$(printf '%s' "$itens" | jq \
          --argjson fo "$(usuario_json "$alvo")" \
          --argjson fe "$(usuario_json "$seguido")" \
          '. + [{id: ("rel-" + $fe.id),
                 followerId: $fo.id, follower: $fo,
                 followeeId: $fe.id, followee: $fe}]')
      done
    fi
    responde 200 "$itens"
    ;;
  /api/drive/files/create)
    exige_quem
    nome=$(form_campo name)
    comentario=$(form_campo comment)
    n=0
    [ -f "$DIR/contador-arquivos" ] \
      && n=$(cat "$DIR/contador-arquivos")
    n=$((n + 1))
    printf '%s\n' "$n" >"$DIR/contador-arquivos"
    fid="arq$n"
    {
      printf 'nome=%s\n' "${nome:-foto.png}"
      printf 'comentario=%s\n' "$comentario"
    } >"$DIR/arquivos/$fid"
    responde 200 "$(jq -n --arg id "$fid" \
      --arg nome "${nome:-foto.png}" \
      --arg comentario "$comentario" \
      --arg url "https://$DOMINIO/files/$fid" \
      '{id: $id, name: $nome,
        comment: (if $comentario == "" then null
                  else $comentario end),
        url: $url, type: "image/png"}')"
    ;;
  /api/drive/files/update)
    exige_quem
    fid=$(corpo_campo '.fileId // ""')
    comentario=$(corpo_campo '.comment // ""')
    [ -f "$DIR/arquivos/$fid" ] \
      || erro_json 404 NO_SUCH_FILE "No such file."
    sed -i "s/^comentario=.*/comentario=$comentario/" \
      "$DIR/arquivos/$fid"
    nome=$(sed -n 's/^nome=//p' "$DIR/arquivos/$fid" | head -n 1)
    responde 200 "$(jq -n --arg id "$fid" \
      --arg nome "$nome" --arg comentario "$comentario" \
      --arg url "https://$DOMINIO/files/$fid" \
      '{id: $id, name: $nome, comment: $comentario,
        url: $url, type: "image/png"}')"
    ;;
  /api/ap/show)
    uri=$(corpo_campo '.uri // ""')
    id=$(id_por_ref "$uri") \
      || erro_json 404 NO_SUCH_OBJECT "No such object."
    post_vivo "$id" \
      || erro_json 404 NO_SUCH_OBJECT "No such object."
    responde 200 "$(jq -n \
      --argjson note "$(nota_json "$id" "$(quem 2>/dev/null || true)")" \
      '{type: "Note", object: $note}')"
    ;;
  *)
    printf 'stub misskey-curl: endpoint não simulado: %s %s\n' \
      "$METODO" "$CAMINHO" >&2
    erro_json 404 NO_SUCH_ENDPOINT \
      "stub: endpoint não simulado: $CAMINHO"
    ;;
esac
