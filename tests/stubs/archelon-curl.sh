#!/usr/bin/env bash
# archelon-curl.sh — stub do curl que simula a API do
# archelon pros testes offline do driver
# (drivers/archelon) e do provisionamento
# (servidores/archelon). NÃO é o archelon: é um duplo
# da superfície dele, no mesmo padrão de prova do stub
# do GoToSocial (ticket #5) — a federação de verdade
# só a prova viva mede (docs/archelon.md).
#
# O stub fala a forma de chamada que o driver e o
# provisionamento usam:
#
#   curl -sS -X <METODO> <URL> [-H 'Authorization: Bearer T']
#        [-H 'Content-Type: application/json' --data <json>]
#        [-F campo=valor | -F file=@<arq>] [-o <arq>]
#        [-w '<formato com %{http_code}>']
#
# e responde como o curl: corpo no stdout (ou no -o) e
# o formato do -w expandido no stdout, depois do corpo.
#
# Mundo do stub: o diretório E2E_ARCHELON_STUB_REDE,
# com EXATAMENTE o formato da rede do driver falso
# (posts/<id>.meta|.txt|.alt, seguidos/, curtidas/,
# reposts/, bloqueios/, contador) — é isso que deixa a
# suíte de contrato rodar pares mistos (falso ×
# archelon): os dois lados enxergam a mesma rede. Por
# cima dela, o stub guarda o que é só da API: contas/
# (handle → registro) e tokens/ (token → handle, como
# o `archelon token create` do stub do docker semeia).
#
# Convenções do mundo simulado:
# - A referência canônica de um post é a da rede falsa
#   (https://falso.local/posts/<id>): é a forma que o
#   driver falso, do outro lado da suíte, resolve — a
#   suíte repassa referências entre os lados sem
#   traduzir.
# - O conteúdo sai renderizado como a API real
#   devolve: HTML em <p>, menção remota como link com
#   o domínio FORA do texto visível, hashtag como
#   link. É contra esta renderização que a
#   normalização do driver é testada.
# - Token vale pelo arquivo tokens/<token> com o
#   handle dentro; os testes semeiam os arquivos, o
#   token create do stub do docker os cria.
# - Conta nasce no primeiro uso autenticado do handle
#   (e pelo init do stub do docker).
# - A superfície pública é a do archelon real:
#   WebFinger com o link `self` pro ator em
#   https://<domínio>/@<usuária> (é o caminho que o
#   provisionamento segue, sem presumir), o documento
#   do ator com publicKey, inbox e outbox, a outbox
#   como OrderedCollection e /api/v2/instance. NÃO há
#   OAuth, sessão web nem Authorized Fetch neste
#   mundo: a automação do archelon é token de CLI e o
#   ator é público — simular o que o software não tem
#   ensinaria a bancada a esperar o que a rodada viva
#   não encontra (o contraste com o stub do
#   GoToSocial, tickets #29/#31, é deliberado).
# - A MÍDIA V2 É SÍNCRONA, como a real MEDIDA
#   (rodada viva, tulipa-infra#406, 4ª tentativa;
#   ticket #64): o POST responde 200 com a mídia
#   pronta, `url` preenchida já na resposta — na
#   fonte da 26.12.9 o processamento é em processo
#   e o doc do módulo de mídia diz "nunca 202". E
#   NÃO EXISTE GET /api/v2/media/<id>: cai no 404
#   do roteador, como o real; a leitura de mídia
#   solta é só a v1. A forma anterior deste stub
#   (202, `url: null`, URL na segunda sonda)
#   reproduzia a semântica do Mastodon que a
#   prosa do autor sugere — e escondia a
#   presunção do driver, que sondou a rota
#   inexistente por 120s na rodada viva. O knob
#   E2E_ARCHELON_STUB_MIDIA_SEM_URL=1 faz o POST
#   responder 200 com `url: null`: é o mundo em
#   que o driver tem que morrer nomeado, sem
#   postar com mídia não pronta.
# - A RESOLUÇÃO DE CONTAS é a MEDIDA na rodada
#   viva (tulipa-infra#406, 2ª tentativa; ticket
#   #55): o `accounts/lookup` do archelon real NÃO
#   resolve handle remoto — só enxerga conta já
#   conhecida da instância (na fonte: "só contas
#   já conhecidas, sem WebFinger"). O stub separa
#   os dois fatos que a rede compartilhada mistura:
#   `contas/` é quem EXISTE no mundo; `conhecidas/
#   <host>/` é quem cada instância (o host da URL)
#   já CONHECE. O lookup só responde conta local
#   da instância ou remota já conhecida dela;
#   handle remoto desconhecido é 404, sem
#   resolução nem efeito colateral. Quem resolve
#   é a busca v2 com `resolve=true` e handle
#   exato: marca a conta conhecida da instância e
#   a devolve; sem `resolve`, a busca de contas só
#   enxerga o que a instância já conhece. Antes
#   desta simulação, o stub respondia o lookup por
#   existência do registro e a presunção "lookup
#   resolve" passava invisível nas suítes.

set -u

REDE=${E2E_ARCHELON_STUB_REDE:?E2E_ARCHELON_STUB_REDE é obrigatório}
mkdir -p "$REDE/posts" "$REDE/seguidos" "$REDE/curtidas" \
  "$REDE/reposts" "$REDE/bloqueios" "$REDE/contas" \
  "$REDE/tokens" "$REDE/midias" "$REDE/conhecidas"

# ----------------------------------------------------------------
# Argumentos (a forma de chamada documentada acima)
# ----------------------------------------------------------------

METODO=GET
URL=""
TOKEN=""
HDR_ACCEPT=""
DADOS=""
SAIDA=""
FORMATO=""
FORM_FILE=""
FORM_DESC=""
while [ $# -gt 0 ]; do
  case $1 in
    -X)
      METODO=$2
      shift 2
      ;;
    -H)
      case $2 in
        "Authorization: Bearer "*) TOKEN=${2#Authorization: Bearer } ;;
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
        description=*) FORM_DESC=${2#description=} ;;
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
    --max-time | --connect-timeout)
      shift 2
      ;;
    --resolve | --cacert)
      # o wrapper do provisionamento injeta estes dois;
      # o stub os registra pra prova conferir
      printf '%s %s\n' "${1#--}" "$2" >>"$REDE/chamadas.log"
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

# a URL e o Accept de cada chamada vão pro registro: é
# ele que a prova usa pra conferir a negociação de
# conteúdo das buscas AP (a régua do ticket #43)
printf 'url %s\n' "$URL" >>"$REDE/chamadas.log"
printf 'accept %s\n' "${HDR_ACCEPT:--}" >>"$REDE/chamadas.log"

HOST=${URL#*://}
HOST=${HOST%%/*}
CAMINHO=/${URL#*://*/}
CAMINHO=${CAMINHO%%\?*}
QUERY=""
case $URL in
  *\?*) QUERY=${URL#*\?} ;;
esac

responde() {
  # responde <codigo> <corpo>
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
  # erro_json <codigo> <mensagem>
  responde "$1" "$(jq -n --arg e "$2" '{error: $e}')"
  exit 0
}

# ----------------------------------------------------------------
# Contas e autenticação
# ----------------------------------------------------------------

registra_conta() {
  # registra_conta <handle>: cria o registro se não existe.
  local handle=$1
  if [ ! -f "$REDE/contas/$handle" ]; then
    printf 'username=%s\ndomain=%s\n' "${handle%@*}" "${handle#*@}" \
      >"$REDE/contas/$handle"
  fi
}

handle_do_token() {
  if [ -n "$TOKEN" ] && [ -f "$REDE/tokens/$TOKEN" ]; then
    cat "$REDE/tokens/$TOKEN"
    return 0
  fi
  return 1
}

# ----------------------------------------------------------------
# Conhecimento de contas por instância (o fato medido
# do #55: existir no mundo ≠ ser conhecida desta
# instância — o lookup só enxerga a conhecida)
# ----------------------------------------------------------------

local_da_instancia() {
  # local_da_instancia <handle>: a conta é da própria
  # instância (o domínio é o host da URL chamada).
  [ "${1#*@}" = "$HOST" ]
}

conhecida_da_instancia() {
  # conhecida_da_instância <handle>: local, ou remota
  # que esta instância já resolveu (a busca com
  # resolve=true é quem marca — ver o /api/v2/search).
  local_da_instancia "$1" \
    || [ -f "$REDE/conhecidas/$HOST/$1" ]
}

marca_conhecida() {
  # marca_conhecida <handle>: a resolução apresenta a
  # conta a esta instância; daí em diante o lookup a
  # enxerga, como no archelon real.
  mkdir -p "$REDE/conhecidas/$HOST"
  : >"$REDE/conhecidas/$HOST/$1"
}

# Autentica a chamada de API: sai com o handle em QUEM.
QUEM=""
autentica() {
  QUEM=$(handle_do_token) \
    || erro_json 401 "The access token is invalid."
  registra_conta "$QUEM"
}

conta_json() {
  # conta_json <handle> <host-de-quem-ve>: o acct sai sem
  # domínio pra conta local de quem vê, completo pra
  # remota. O ator do archelon mora em /@<usuária> — é
  # esse o uri/url da conta.
  local handle=$1 host=$2 user=${1%@*} dom=${1#*@} acct
  if [ "$host" = "$dom" ]; then acct=$user; else acct=$handle; fi
  jq -n \
    --arg id "acct-$handle" \
    --arg username "$user" \
    --arg acct "$acct" \
    --arg uri "https://$dom/@$user" \
    --arg url "https://$dom/@$user" \
    '{id: $id, username: $username, acct: $acct, uri: $uri,
      url: $url, display_name: $username, note: "",
      followers_count: 0, following_count: 0, statuses_count: 0}'
}

# ----------------------------------------------------------------
# Posts (a rede compartilhada com o driver falso)
# ----------------------------------------------------------------

meta() {
  sed -n "s/^$2=//p" "$REDE/posts/$1.meta" | head -n 1
}

renderiza() {
  # renderiza <texto>: o HTML que a API devolveria —
  # escapa, linka menção (domínio fora do texto) e
  # hashtag, paragrupa.
  local texto=$1
  texto=$(printf '%s' "$texto" \
    | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')
  texto=$(printf '%s' "$texto" | sed -E \
    's|@([A-Za-z0-9_]+)@([A-Za-z0-9.-]+)|<a href="https://\2/@\1" class="u-url mention">@<span>\1</span></a>|g')
  texto=$(printf '%s' "$texto" | sed -E \
    's|#([A-Za-z0-9_]+)|<a href="https://tags.local/tags/\1" class="mention hashtag">#<span>\1</span></a>|g')
  texto=$(printf '%s' "$texto" | sed ':a;N;$!ba;s/\n/<br \/>/g')
  printf '<p>%s</p>' "$texto"
}

status_json() {
  # status_json <id> <host>: objeto de status da API, ou
  # nada (sai 1) se o post não existe ou está apagado.
  local id=$1 host=$2
  [ -f "$REDE/posts/$id.meta" ] || return 1
  [ "$(meta "$id" apagado)" = "1" ] && return 1
  local autor corpus resp cw midia texto conta ncur nrep resp_id
  autor=$(meta "$id" autor)
  corpus=$(meta "$id" corpus)
  resp=$(meta "$id" resposta_a)
  cw=$(meta "$id" cw)
  midia=$(meta "$id" midia)
  texto=$(cat "$REDE/posts/$id.txt")
  conta=$(conta_json "$autor" "$host")
  ncur=0
  nrep=0
  local f
  for f in "$REDE/curtidas/$id"/*; do
    [ -e "$f" ] && ncur=$((ncur + 1))
  done
  for f in "$REDE/reposts/$id"/*; do
    [ -e "$f" ] && nrep=$((nrep + 1))
  done
  resp_id=null
  case $resp in
    https://falso.local/posts/*) resp_id="\"${resp##*/}\"" ;;
  esac
  local midias='[]'
  if [ -n "$midia" ]; then
    local alt=""
    [ -f "$REDE/posts/$id.alt" ] && alt=$(cat "$REDE/posts/$id.alt")
    midias=$(jq -n --arg id "midia-$id" --arg alt "$alt" \
      --arg url "https://$host/files/$midia" \
      '[{id: $id, type: "image", url: $url, description: $alt}]')
  fi
  jq -n \
    --arg id "$id" \
    --arg uri "https://falso.local/posts/$id" \
    --arg url "https://falso.local/posts/$id" \
    --arg content "$(renderiza "$texto")" \
    --arg spoiler "$cw" \
    --argjson conta "$conta" \
    --argjson midias "$midias" \
    --argjson ncur "$ncur" \
    --argjson nrep "$nrep" \
    --argjson resp_id "$resp_id" \
    '{id: $id, uri: $uri, url: $url, content: $content,
      spoiler_text: $spoiler, visibility: "public",
      favourites_count: $ncur, reblogs_count: $nrep,
      replies_count: 0, in_reply_to_id: $resp_id,
      account: $conta, media_attachments: $midias,
      mentions: [], tags: [], emojis: []}'
}

observavel_por() {
  # observavel_por <id> <handle>: o corte de bloqueio
  # dos dois sentidos, como na rede falsa.
  local id=$1 quem=$2 autor
  autor=$(meta "$id" autor)
  [ "$autor" = "$quem" ] && return 0
  [ -f "$REDE/bloqueios/$quem/$autor" ] && return 1
  [ -f "$REDE/bloqueios/$autor/$quem" ] && return 1
  return 0
}

proximo_id() {
  local n=0
  [ -f "$REDE/contador" ] && n=$(cat "$REDE/contador")
  n=$((n + 1))
  printf '%s\n' "$n" >"$REDE/contador"
  printf 'p%s' "$n"
}

inferir_corpus() {
  # inferir_corpus <texto> <spoiler>: casa o texto
  # publicado com o corpus da rodada (marcador já
  # substituído) e devolve o corpus_id — é o que a rede
  # falsa grava na meta, pra os dois lados resolverem
  # pelo mesmo nome.
  local texto=$1 spoiler=$2 dir=${E2E_CORPUS_DIR:-} run=${E2E_RUN_ID:-}
  [ -n "$dir" ] || return 1
  local arq id primeira corpo esperado
  for arq in "$dir"/P*.txt; do
    [ -f "$arq" ] || continue
    id=$(basename "$arq" .txt)
    primeira=$(head -n 1 "$arq")
    case $primeira in
      "CW: "*)
        [ "$spoiler" = "${primeira#CW: }" ] || continue
        if [ -z "$(sed -n '2p' "$arq")" ]; then
          corpo=$(tail -n +3 "$arq")
        else
          corpo=$(tail -n +2 "$arq")
        fi
        ;;
      *)
        [ -z "$spoiler" ] || continue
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
# Superfície pública (sem token)
# ----------------------------------------------------------------

case $CAMINHO in
  /api/v1/instance | /api/v2/instance)
    responde 200 "$(jq -n \
      '{version: "4.8.0-alpha.3 (compatible; archelon)",
        title: "archelon-stub", domain: "tested.local"}')"
    exit 0
    ;;
  /.well-known/webfinger)
    handle=${QUERY#*resource=acct:}
    handle=${handle%%&*}
    # decodifica o %40 do acct, se veio codificado
    handle=${handle//\%40/@}
    if [ -f "$REDE/contas/$handle" ]; then
      user=${handle%@*}
      dom=${handle#*@}
      responde 200 "$(jq -n \
        --arg s "acct:$handle" \
        --arg href "https://$dom/@$user" \
        '{subject: $s, links: [
          {rel: "self", type: "application/activity+json",
           href: $href}]}')"
    else
      erro_json 404 "Record not found"
    fi
    exit 0
    ;;
  /@*/outbox)
    user=${CAMINHO#/@}
    user=${user%/outbox}
    achou=""
    for c in "$REDE/contas"/*; do
      [ -f "$c" ] || continue
      h=$(basename "$c")
      if [ "${h%@*}" = "$user" ]; then
        achou=$h
        break
      fi
    done
    if [ -n "$achou" ]; then
      dom=${achou#*@}
      responde 200 "$(jq -n \
        --arg id "https://$dom/@$user/outbox" \
        '{id: $id, type: "OrderedCollection",
          totalItems: 0}')"
    else
      erro_json 404 "Record not found"
    fi
    exit 0
    ;;
  /@*)
    user=${CAMINHO#/@}
    achou=""
    for c in "$REDE/contas"/*; do
      [ -f "$c" ] || continue
      h=$(basename "$c")
      if [ "${h%@*}" = "$user" ]; then
        achou=$h
        break
      fi
    done
    if [ -n "$achou" ]; then
      dom=${achou#*@}
      responde 200 "$(jq -n \
        --arg id "https://$dom/@$user" \
        --arg user "$user" \
        --arg pk "https://$dom/@$user#main-key" \
        --arg inbox "https://$dom/@$user/inbox" \
        --arg outbox "https://$dom/@$user/outbox" \
        '{id: $id, type: "Person", preferredUsername: $user,
          inbox: $inbox, outbox: $outbox,
          publicKey: {id: $pk, type: "Key",
            publicKeyPem: "-----BEGIN PUBLIC KEY-----\nSTUB\n-----END PUBLIC KEY-----"}}')"
    else
      erro_json 404 "Record not found"
    fi
    exit 0
    ;;
esac

# ----------------------------------------------------------------
# API autenticada
# ----------------------------------------------------------------

autentica

case $CAMINHO in
  /api/v1/accounts/verify_credentials)
    responde 200 "$(conta_json "$QUEM" "$HOST")"
    ;;
  /api/v1/accounts/lookup)
    handle=${QUERY#*acct=}
    handle=${handle%%&*}
    handle=${handle//\%40/@}
    # o lookup real NÃO resolve: só conta conhecida
    # desta instância (local ou já resolvida por ela);
    # a remota desconhecida é 404, sem WebFinger
    # nenhum — o fato medido do #55
    if [ -f "$REDE/contas/$handle" ] \
      && conhecida_da_instancia "$handle"; then
      responde 200 "$(conta_json "$handle" "$HOST")"
    else
      erro_json 404 "Record not found"
    fi
    ;;
  /api/v1/accounts/*/follow | /api/v1/accounts/*/block)
    alvo_id=${CAMINHO#/api/v1/accounts/}
    alvo_id=${alvo_id%/*}
    alvo=${alvo_id#acct-}
    [ -f "$REDE/contas/$alvo" ] || erro_json 404 "Record not found"
    if [ "${CAMINHO%/follow}" != "$CAMINHO" ]; then
      mkdir -p "$REDE/seguidos/$QUEM"
      : >"$REDE/seguidos/$QUEM/$alvo"
      responde 200 "$(jq -n --arg id "$alvo_id" \
        '{id: $id, following: true, requested: false,
          followed_by: false, blocking: false}')"
    else
      mkdir -p "$REDE/bloqueios/$QUEM"
      : >"$REDE/bloqueios/$QUEM/$alvo"
      responde 200 "$(jq -n --arg id "$alvo_id" \
        '{id: $id, following: false, requested: false,
          followed_by: false, blocking: true}')"
    fi
    ;;
  /api/v1/accounts/*/followers | /api/v1/accounts/*/following)
    alvo_id=${CAMINHO#/api/v1/accounts/}
    alvo_id=${alvo_id%/*}
    alvo=${alvo_id#acct-}
    [ -f "$REDE/contas/$alvo" ] || erro_json 404 "Record not found"
    lista='[]'
    if [ "${CAMINHO%/followers}" != "$CAMINHO" ]; then
      for d in "$REDE"/seguidos/*/; do
        [ -d "$d" ] || continue
        if [ -f "$d$alvo" ]; then
          h=$(basename "${d%/}")
          lista=$(printf '%s' "$lista" | jq \
            --argjson c "$(conta_json "$h" "$HOST")" '. + [$c]')
        fi
      done
    else
      for f in "$REDE/seguidos/$alvo"/*; do
        [ -e "$f" ] || continue
        h=$(basename "$f")
        lista=$(printf '%s' "$lista" | jq \
          --argjson c "$(conta_json "$h" "$HOST")" '. + [$c]')
      done
    fi
    responde 200 "$lista"
    ;;
  /api/v1/accounts/*/statuses)
    alvo_id=${CAMINHO#/api/v1/accounts/}
    alvo_id=${alvo_id%/*}
    alvo=${alvo_id#acct-}
    [ -f "$REDE/contas/$alvo" ] || erro_json 404 "Record not found"
    lista='[]'
    for m in "$REDE/posts"/*.meta; do
      [ -e "$m" ] || continue
      id=${m##*/}
      id=${id%.meta}
      [ "$(meta "$id" autor)" = "$alvo" ] || continue
      [ "$(meta "$id" apagado)" = "1" ] && continue
      observavel_por "$id" "$QUEM" || continue
      sj=$(status_json "$id" "$HOST") || continue
      lista=$(printf '%s' "$lista" | jq --argjson s "$sj" '. + [$s]')
    done
    responde 200 "$lista"
    ;;
  /api/v1/statuses)
    # POST: publica como a usuária do token
    texto=$(printf '%s' "$DADOS" | jq -r '.status // ""')
    spoiler=$(printf '%s' "$DADOS" | jq -r '.spoiler_text // ""')
    resp_api=$(printf '%s' "$DADOS" | jq -r '.in_reply_to_id // ""')
    resp_ref=""
    if [ -n "$resp_api" ]; then
      resp_ref="https://falso.local/posts/$resp_api"
    fi
    corpus=$(inferir_corpus "$texto" "$spoiler" || true)
    id=$(proximo_id)
    midia=""
    alt=""
    tem_midia=$(printf '%s' "$DADOS" | jq -r \
      'if (.media_ids // []) | length > 0 then .media_ids[0] else "" end')
    if [ -n "$tem_midia" ]; then
      midia=${corpus:-post}.png
      [ -f "$REDE/midias/$tem_midia" ] && alt=$(cat "$REDE/midias/$tem_midia")
    fi
    {
      printf 'autor=%s\n' "$QUEM"
      printf 'corpus=%s\n' "$corpus"
      printf 'resposta_a=%s\n' "$resp_ref"
      printf 'apagado=0\n'
      printf 'cw=%s\n' "$spoiler"
      printf 'midia=%s\n' "$midia"
    } >"$REDE/posts/$id.meta"
    printf '%s\n' "$texto" >"$REDE/posts/$id.txt"
    [ -n "$alt" ] && printf '%s\n' "$alt" >"$REDE/posts/$id.alt"
    responde 200 "$(status_json "$id" "$HOST")"
    ;;
  /api/v1/statuses/*)
    resto=${CAMINHO#/api/v1/statuses/}
    id=${resto%%/*}
    acao=${resto#"$id"}
    case $acao in
      "")
        if [ "$METODO" = "DELETE" ]; then
          if [ -f "$REDE/posts/$id.meta" ] \
            && [ "$(meta "$id" apagado)" != "1" ]; then
            sj=$(status_json "$id" "$HOST")
            sed -i 's/^apagado=.*/apagado=1/' "$REDE/posts/$id.meta"
            responde 200 "$sj"
          else
            erro_json 404 "Record not found"
          fi
        else
          if sj=$(status_json "$id" "$HOST"); then
            responde 200 "$sj"
          else
            erro_json 404 "Record not found"
          fi
        fi
        ;;
      /favourite | /reblog)
        [ -f "$REDE/posts/$id.meta" ] \
          || erro_json 404 "Record not found"
        [ "$(meta "$id" apagado)" = "1" ] \
          && erro_json 404 "Record not found"
        if [ "$acao" = "/favourite" ]; then
          mkdir -p "$REDE/curtidas/$id"
          : >"$REDE/curtidas/$id/$QUEM"
        else
          mkdir -p "$REDE/reposts/$id"
          : >"$REDE/reposts/$id/$QUEM"
        fi
        responde 200 "$(status_json "$id" "$HOST")"
        ;;
      *)
        erro_json 404 "Record not found"
        ;;
    esac
    ;;
  /api/v2/media)
    # POST síncrono, como o real medido (#64): 200
    # com a mídia pronta, a URL já na resposta do
    # upload — não há processamento posterior
    id="midia-$(proximo_id)"
    printf '%s\n' "$FORM_DESC" >"$REDE/midias/$id"
    if [ "${E2E_ARCHELON_STUB_MIDIA_SEM_URL:-}" = "1" ]; then
      responde 200 "$(jq -n --arg id "$id" \
        --arg desc "$FORM_DESC" \
        '{id: $id, type: "image", url: null,
          preview_url: null, description: $desc}')"
    else
      responde 200 "$(jq -n --arg id "$id" \
        --arg url "https://$HOST/files/$id.png" \
        --arg desc "$FORM_DESC" \
        '{id: $id, type: "image", url: $url,
          preview_url: $url, description: $desc}')"
    fi
    ;;
  /api/v2/media/*)
    # a rota NÃO EXISTE na 26.12.9 (a leitura de
    # mídia solta é só a v1): 404 do roteador,
    # como o real — quem sondar aqui espera pra
    # sempre, que foi a morte do passo 9 ao vivo
    erro_json 404 "Record not found"
    ;;
  /api/v1/media/*)
    id=${CAMINHO#/api/v1/media/}
    if [ -f "$REDE/midias/$id" ]; then
      responde 200 "$(jq -n --arg id "$id" \
        --arg url "https://$HOST/files/$id.png" \
        --arg desc "$(cat "$REDE/midias/$id")" \
        '{id: $id, type: "image", url: $url,
          preview_url: $url, description: $desc}')"
    else
      erro_json 404 "Record not found"
    fi
    ;;
  /api/v2/search)
    q=$(printf '%s' "$QUERY" | tr '&' '\n' | sed -n 's/^q=//p')
    q=${q//\%3A/:}
    q=${q//\%2F//}
    q=${q//\%40/@}
    tipo=$(printf '%s' "$QUERY" | tr '&' '\n' | sed -n 's/^type=//p')
    resolve=$(printf '%s' "$QUERY" | tr '&' '\n' | sed -n 's/^resolve=//p')
    achou='[]'
    contas_achadas='[]'
    case $q in
      https://falso.local/posts/*)
        id=${q##*/}
        if [ -f "$REDE/posts/$id.meta" ] \
          && observavel_por "$id" "$QUEM" \
          && sj=$(status_json "$id" "$HOST"); then
          achou=$(jq -n --argjson s "$sj" '[$s]')
        fi
        ;;
      *@*)
        # handle exato: a busca de contas. Com
        # resolve=true ela RESOLVE (WebFinger, na
        # fonte): marca a conta conhecida desta
        # instância e a devolve. Sem resolve, só
        # enxerga a que a instância já conhece —
        # a régua medida do #55
        case $tipo in
          "" | accounts)
            if [ -f "$REDE/contas/$q" ]; then
              if [ "$resolve" = "true" ]; then
                marca_conhecida "$q"
                contas_achadas=$(jq -n \
                  --argjson c "$(conta_json "$q" "$HOST")" '[$c]')
              elif conhecida_da_instancia "$q"; then
                contas_achadas=$(jq -n \
                  --argjson c "$(conta_json "$q" "$HOST")" '[$c]')
              fi
            fi
            ;;
        esac
        ;;
    esac
    responde 200 "$(jq -n --argjson ac "$contas_achadas" \
      --argjson st "$achou" \
      '{accounts: $ac, statuses: $st, hashtags: []}')"
    ;;
  *)
    erro_json 404 "Record not found"
    ;;
esac
exit 0
