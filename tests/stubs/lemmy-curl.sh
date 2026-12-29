#!/usr/bin/env bash
# lemmy-curl.sh — stub do curl pra API do Lemmy
# 0.19.22 (ticket #130), pros testes offline do
# driver e do provisionamento. Reproduz a superfície
# MEDIDA no mapa do #126 (comentário 30361) e
# conferida na fonte da tag na abertura do ciclo
# (docs/lemmy.md):
#
#   A API é REST JSON em /api/v3/…, com o JWT no
#   Authorization: Bearer (a forma que a linha
#   0.19.22 aceita). Os erros são {"error": "<nome>"}
#   — couldnt_find_person, couldnt_find_object,
#   couldnt_find_community, couldnt_find_post,
#   couldnt_find_comment, incorrect_login.
#
#   O admin nasce do bloco setup da config DESTE
#   mundo (o .config/config.hjson do diretório do
#   stub): como o backend real na primeira subida,
#   o stub o materializa da config na primeira
#   chamada que precisa dele. O site nasce com as
#   duas chaves contra a bancada (o R1 do mapa, na
#   forma corrigida da fonte): federation_enabled
#   false e registration_mode RequireApplication,
#   como ESTADO DO SITE (o arquivo site deste mundo)
#   — o PUT /api/v3/site (EditSite, só admin) as
#   corrige, e o GET as lê de volta. Com o knob
#   E2E_LEMMY_STUB_SITE_TRAVADA=1, o EditSite
#   responde sucesso SEM aplicar nada; com
#   E2E_LEMMY_STUB_REGISTRO_TRAVADO=1, aplica tudo
#   MENOS o registration_mode — as derivas que as
#   leituras de volta do provisionamento existem
#   pra pegar.
#
#   A TABELA DE ROTAS do site, como a tag a tem e a
#   tentativa 1 da rodada viva a mediu (ticket
#   #136): POST /api/v3/site é o CreateSite — o
#   primeiro campo do formulário é name,
#   obrigatório; sem ele, a desserialização recusa
#   com HTTP 400 na forma exata medida
#   ({"error":"unknown","message":"Json deserialize
#   error: missing field `name` at line 1 column
#   N"}); com ele, o site deste mundo já nasceu
#   site_setup: site_already_exists. A edição é o
#   PUT. (Até o #136 este stub tratava o POST como
#   EditSite e aceitava o payload parcial: era a
#   presunção do desenho do filho A, que a rodada
#   viva desfez.)
#
#   Register com o modo aberto devolve o JWT na
#   resposta; com RequireApplication, devolve
#   jwt null e registration_created true (o modo
#   errado denunciado pelo próprio registro).
#
#   A comunidade fixa nasce pelo POST
#   /api/v3/community e mora no arquivo comunidade
#   deste mundo; com o knob
#   E2E_LEMMY_STUB_COMUNIDADE_RESTRITA=1, ela nasce
#   posting_restricted_to_mods=true — a deriva da
#   leitura de volta da comunidade.
#
#   O mundo de CADA instância (contas locais,
#   tokens, o site, a comunidade, os arquivos do
#   pictrs) mora em E2E_LEMMY_STUB_DIR — nas suítes,
#   o diretório do harness copiado; sem ele, cai pra
#   rede. A REDE compartilhada (E2E_GTS_STUB_REDE)
#   é a do driver falso (posts/, contas/, curtidas/,
#   bloqueios/): é ela que faz os stubs se
#   enxergarem. Post da rede servido por este stub
#   ganha a forma de PostView do Lemmy (o corpo no
#   body, o título no name, counts.upvotes contados
#   das marcas de curtida da rede, counts.score =
#   upvotes − downvotes das marcas de voto
#   negativo); comentário da rede (post com
#   resposta_a) ganha a forma de CommentView. O
#   corpus do post criado é INFERIDO do corpo
#   publicado (inferir_corpus, o molde dos outros
#   stubs): é por ele que o lado falso resolve o
#   post pelo nome do corpus.
#
#   A TERCEIRA CHAVE DO R1 (ticket #141): o
#   federation_signed_fetch — o estado do site que
#   diz se o fetch de saída sai ASSINADO. A fonte da
#   tag mediu: a crate activitypub_federation
#   pinada (0.5.12) assina o fetch (a desreferência
#   e o WebFinger, pela mesma função) se a config
#   carrega o ator de assinatura, e o Lemmy o liga
#   NA PARTIDA com o ator do site quando o estado o
#   diz (src/lib.rs). A chave nasce FALSE (a
#   migração apub-signed-fetch: DEFAULT FALSE; a
#   criação do site não a liga) e NÃO tem setter de
#   API nem de config nesta versão: o EditSite nem
#   tem o campo (mandá-lo no corpo é ignorado em
#   silêncio — este stub o ignora igual), e a
#   leitura mora no GET /api/v3/site. Neste mundo:
#   o site_json lê a chave do ESTADO (o arquivo
#   site; nasce false — até este ticket o stub a
#   fixava em true, presunção embutida); a virada é
#   pelo banco (o exec do psql no stub do docker)
#   seguida de restart; e quem governa o fetch é a
#   leitura DA PARTIDA (o arquivo site-boot, que o
#   stub do docker grava no up e no restart do
#   backend com o valor do estado naquela hora).
#   Sem o fetch assinado vigente, resolver um ATOR
#   REMOTO morre couldnt_find_object: é a forma
#   exata da tentativa 4 da rodada viva (o fetch
#   sem assinatura morre no Authorized Fetch da
#   contraparte, HTTP 401, e o produto tenta
#   parsear o corpo do 401 como objeto e falha).
#
#   A FRONTEIRA MEDIDA do produto, neste stub: o
#   resolve_object resolve o que tem contexto de
#   comunidade (post da comunidade, comentário
#   nela) e a conta remota conhecida; o post AVULSO
#   de Person remota (sem comunidade, sem resposta)
#   responde couldnt_find_object — post de pessoa
#   sem comunidade não é ingerido, por desenho.
#
# Superfícies públicas: GET / (a página do boot),
# WebFinger, os atores (Person da bia e Group da
# comunidade, com publicKey) e a outbox.
#
# Chamada em caminho modelado com o método errado
# responde 405 (a forma do actix: a rota existe, o
# método não — ticket #139); qualquer outra chamada
# é erro nomeado no stderr: o stub não finge o que
# o driver e o provisionamento não usam.

set -u

REDE=${E2E_GTS_STUB_REDE:?E2E_GTS_STUB_REDE é obrigatório}
DIR=${E2E_LEMMY_STUB_DIR:-$REDE}
mkdir -p "$DIR/contas" "$DIR/tokens" "$DIR/arquivos" \
  "$DIR/senhas" \
  "$REDE/posts" "$REDE/contas" "$REDE/curtidas" \
  "$REDE/votos-negativos" "$REDE/bloqueios" \
  "$REDE/seguidos"

# ----------------------------------------------------------------
# A forma de chamada do curl
# ----------------------------------------------------------------

SAIDA=""
FORMATO=""
METODO=GET
METODO_EXPLICITO=""
DADOS=""
URL=""
TOKEN_API=""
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
      METODO_EXPLICITO=1
      shift 2
      ;;
    --data | --data-raw | --data-binary | --data-ascii | -d)
      DADOS=$2
      # o --data só implica POST sem -X explícito
      # (a semântica do curl de verdade; com -X
      # PUT, o corpo vai no PUT — #136)
      [ -n "$METODO_EXPLICITO" ] || METODO=POST
      shift 2
      ;;
    -F | --form)
      FORM_CAMPOS+=("$2")
      shift 2
      ;;
    -H | --header)
      case $2 in
        "Authorization: Bearer "*)
          TOKEN_API=${2#Authorization: Bearer }
          ;;
      esac
      shift 2
      ;;
    -b | --cookie | -c | --cookie-jar | \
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
  printf 'stub lemmy-curl: URL ausente\n' >&2
  exit 2
fi

DOMINIO=${URL#*://}
DOMINIO=${DOMINIO%%/*}
DOMINIO=${DOMINIO%%:*}
CAMINHO_QUERY=${URL#*://*/}
CAMINHO=/${CAMINHO_QUERY%%\?*}
QUERY=""
case $CAMINHO_QUERY in
  *\?*) QUERY=${CAMINHO_QUERY#*\?} ;;
esac

param() {
  # param <nome>: o valor do parâmetro da query
  # ("" sem ele)
  printf '%s' "$QUERY" | tr '&' '\n' \
    | sed -n "s/^$1=//p" | head -n 1
}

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
  # erro_json <http> <nome-do-produto>: o corpo de
  # erro do Lemmy é {"error": "<nome>"} — é o nome
  # que quem consome carrega na mensagem
  responde "$1" "$(jq -cn --arg e "$2" '{error: $e}')"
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

exige_quem() {
  # exige_quem: preenche QUEM ou responde o 401 do
  # produto e sai
  QUEM=$(quem) || erro_json 401 incorrect_login \
    "Incorrect login."
  export QUEM
}

id_de_handle() {
  printf 'p-%s\n' "${1//@/-}"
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

ator_de() {
  # ator_de <handle>: a URL do ator Person — a
  # forma que o produto serve (/u/<nome>)
  printf 'https://%s/u/%s\n' "${1#*@}" "${1%%@*}"
}

person_json() {
  # person_json <handle>: o Person do produto
  local handle=$1 username dominio local
  username=${handle%%@*}
  dominio=${handle#*@}
  local=false
  [ "$dominio" = "$DOMINIO" ] && local=true
  jq -n \
    --arg id "$(id_de_handle "$handle")" \
    --arg name "$username" \
    --arg actor "$(ator_de "$handle")" \
    --argjson local "$local" \
    '{id: $id, name: $name, display_name: null,
      avatar: null, banned: false, published: "2026-12-28T00:00:00Z",
      actor_id: $actor, local: $local, deleted: false,
      bot_account: false, instance_id: 1}'
}

person_view_json() {
  jq -n --argjson p "$(person_json "$1")" \
    '{person: $p,
      counts: {id: $p.id, person_id: $p.id,
        post_count: 0, post_score: 0,
        comment_count: 0, comment_score: 0}}'
}

# ----------------------------------------------------------------
# O site: o estado nasce contra a bancada (o R1)
# ----------------------------------------------------------------

site_campo() {
  # site_campo <campo> <padrao>: o estado do site
  # deste mundo (o arquivo site); os padrões são os
  # medidos do produto ao nascer
  local v=""
  if [ -f "$DIR/site" ]; then
    v=$(sed -n "s/^$1=//p" "$DIR/site" | head -n 1)
  fi
  printf '%s\n' "${v:-$2}"
}

site_grava() {
  # site_grava <campo> <valor>
  touch "$DIR/site"
  if grep -q "^$1=" "$DIR/site"; then
    sed -i "s|^$1=.*|$1=$2|" "$DIR/site"
  else
    printf '%s=%s\n' "$1" "$2" >>"$DIR/site"
  fi
}

site_boot_campo() {
  # site_boot_campo <campo> <padrao>: o estado com
  # que o backend DESTE mundo nasceu na última
  # partida (o arquivo site-boot, gravado pelo stub
  # do docker no up e no restart do backend). A
  # config de federação do produto é montada na
  # partida (src/lib.rs da tag): é esta leitura,
  # não o estado cru, que governa o comportamento
  # do fetch — gravar a chave sem reiniciar não
  # assina nada (ticket #141).
  local v=""
  if [ -f "$DIR/site-boot" ]; then
    v=$(sed -n "s/^$1=//p" "$DIR/site-boot" | head -n 1)
  fi
  printf '%s\n' "${v:-$2}"
}

site_json() {
  # site_json: o GetSiteResponse — site_view com o
  # local_site do estado, e o my_user de quem chama
  local meu=null
  if QUEM_TMP=$(quem 2>/dev/null); then
    meu=$(jq -n --argjson pv "$(person_view_json "$QUEM_TMP")" \
      '{local_user_view: {local_user: {id: 1},
         person: $pv.person},
        follows: [], moderates: [], community_blocks: [],
        instance_blocks: [], person_blocks: [],
        discussion_languages: []}')
  fi
  local nome_site="Bancada Lemmy"
  [ -f "$DIR/site-nome" ] && nome_site=$(cat "$DIR/site-nome")
  jq -n \
    --arg nome "$nome_site" \
    --arg ator "https://$DOMINIO/" \
    --arg rm "$(site_campo registration_mode RequireApplication)" \
    --argjson fed "$(site_campo federation_enabled false)" \
    --argjson fsf "$(site_campo federation_signed_fetch false)" \
    --argjson cap "$(site_campo captcha_enabled false)" \
    --argjson email "$(site_campo require_email_verification false)" \
    --argjson meu "$meu" \
    '{site_view: {
       site: {id: 1, name: $nome, sidebar: null,
         published: "2026-12-28T00:00:00Z", actor_id: $ator,
         last_refreshed_at: "2026-12-28T00:00:00Z",
         inbox_url: ($ator + "site_inbox"), local: true,
         private_key: null, public_key: "stub-lemmy",
         instance_id: 1},
       local_site: {id: 1, site_id: 1, site_setup: true,
         enable_downvotes: true, enable_nsfw: true,
         community_creation_admin_only: false,
         require_email_verification: $email,
         application_question: null, private_instance: false,
         default_theme: "browser",
         default_post_listing_type: "Local",
         legal_information: null, hide_modlog_mod_names: false,
         application_email_admins: false,
         slur_filter_regex: null, actor_name_max_length: 20,
         federation_enabled: $fed, captcha_enabled: $cap,
         captcha_difficulty: "medium",
         published: "2026-12-28T00:00:00Z", updated: null,
         registration_mode: $rm, reports_email_admins: false,
         federation_signed_fetch: $fsf,
         default_post_listing_mode: "List",
         default_sort_type: "Active"},
       local_site_rate_limit: {id: 1, local_site_id: 1,
         message: 999, message_per_second: 60,
         post: 50, post_per_second: 600,
         register: 20, register_per_second: 3600,
         image: 24, image_per_second: 3600,
         comment: 100, comment_per_second: 600,
         search: 100, search_per_second: 600,
         published: "2026-12-28T00:00:00Z", updated: null},
       counts: {id: 1, site_id: 1, users: 2, posts: 0,
         comments: 0, communities: 1, users_active_day: 2,
         users_active_week: 2, users_active_month: 2,
         users_active_half_year: 2}},
     admins: [], version: "0.19.22", my_user: $meu,
     all_languages: [], discussion_languages: [],
     taglines: [], custom_emojis: [], blocked_urls: []}'
}

# ----------------------------------------------------------------
# O admin do setup: materializado da config, como o
# backend na primeira subida
# ----------------------------------------------------------------

cfg_campo() {
  # cfg_campo <arquivo> <campo>: o primeiro valor
  # entre aspas da linha do campo na config gerada
  # (a forma hjson do molde: campo: "valor")
  awk -F'"' -v c="$2" '$0 ~ c { print $2; exit }' "$1"
}

garante_admin() {
  # garante_admin: se a config deste mundo declara
  # o bloco setup e a conta do admin ainda não
  # existe, ela nasce — username e senha da config,
  # o nome do site pro site-nome. É a primeira
  # subida do backend, na forma do stub.
  local cfg=$DIR/.config/config.hjson
  [ -f "$cfg" ] || return 0
  local username senha nome_site handle
  username=$(cfg_campo "$cfg" admin_username)
  [ -n "$username" ] || return 0
  handle="$username@$DOMINIO"
  [ -f "$DIR/contas/$handle" ] && return 0
  senha=$(cfg_campo "$cfg" admin_password)
  nome_site=$(cfg_campo "$cfg" site_name)
  {
    printf 'username=%s\n' "$username"
    printf 'domain=%s\n' "$DOMINIO"
    printf 'locked=false\n'
    printf 'papel=admin\n'
  } >"$DIR/contas/$handle"
  printf '%s\n' "$senha" >"$DIR/senhas/$handle"
  [ -n "$nome_site" ] \
    && printf '%s\n' "$nome_site" >"$DIR/site-nome"
  # e o admin passa a EXISTIR na rede compartilhada,
  # na forma canônica dela (sem o papel, que é deste
  # mundo) — o molde do registra_conta dos outros
  # stubs
  if [ ! -f "$REDE/contas/$handle" ]; then
    printf 'username=%s\ndomain=%s\nlocked=false\n' \
      "$username" "$DOMINIO" >"$REDE/contas/$handle"
  fi
}

eh_admin() {
  # eh_admin <handle>: o papel admin é deste mundo
  [ "$(conta_campo "$1" papel "")" = "admin" ]
}

# ----------------------------------------------------------------
# A comunidade fixa
# ----------------------------------------------------------------

comunidade_campo() {
  # comunidade_campo <campo> <padrao>
  local v=""
  if [ -f "$DIR/comunidade" ]; then
    v=$(sed -n "s/^$1=//p" "$DIR/comunidade" | head -n 1)
  fi
  printf '%s\n' "${v:-$2}"
}

comunidade_json() {
  # comunidade_json: o Community do produto
  local nome titulo restrito
  nome=$(comunidade_campo name "")
  [ -n "$nome" ] || return 1
  titulo=$(comunidade_campo title "")
  restrito=$(comunidade_campo posting_restricted_to_mods false)
  jq -n \
    --arg id "$(comunidade_campo id 1)" \
    --arg name "$nome" --arg title "$titulo" \
    --arg actor "https://$DOMINIO/c/$nome" \
    --argjson restrito "$restrito" \
    '{id: ($id | tonumber), name: $name, title: $title,
      description: null, removed: false,
      published: "2026-12-28T00:00:00Z", deleted: false,
      nsfw: false, actor_id: $actor, local: true,
      hidden: false,
      posting_restricted_to_mods: $restrito,
      instance_id: 1}'
}

comunidade_view_json() {
  jq -n --argjson c "$(comunidade_json)" \
    '{community: $c, subscribed: "NotSubscribed",
      blocked: false,
      counts: {id: $c.id, community_id: $c.id,
        subscribers: 0, posts: 0, comments: 0,
        published: "2026-12-28T00:00:00Z",
        users_active_day: 0, users_active_week: 0,
        users_active_month: 0, users_active_half_year: 0,
        hot_rank: 0}}'
}

# ----------------------------------------------------------------
# Posts da rede, nas formas de PostView/CommentView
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

comunidade_do_item() {
  # comunidade_do_item <id>: a comunidade do
  # item — a dele, ou a do post de que ele é
  # comentário: no produto o comentário mora na
  # comunidade do post, por construção (a criação
  # local copia o campo; o comentário que nasce
  # fora chega sem ele, e é do post pai que a
  # comunidade dele se lê). Medido na trilha de
  # grupo (ticket #132): sem a derivação, o
  # comentário remoto some da listagem da
  # comunidade que o distribui
  local c pai
  c=$(meta_post "$1" comunidade)
  if [ -z "$c" ]; then
    pai=$(id_por_ref "$(meta_post "$1" resposta_a)" || true)
    [ -n "$pai" ] && c=$(meta_post "$pai" comunidade)
  fi
  printf '%s\n' "$c"
}

id_local() {
  # id_local <id-da-rede>: o id numérico com que
  # o produto apresenta o item nas views — os ids
  # do Lemmy são inteiros locais: o item nascido
  # aqui já tem o id numérico da rede; o item de
  # fora (cujo id na rede falsa é o da instância
  # de origem, ex. p7) ganha um número estável,
  # alocado do contador compartilhado e lembrado
  # em lemmy-ids/ — a referência canônica segue
  # sendo o ap_id; o número é a forma local.
  # Medido na trilha de grupo (ticket #132): sem
  # ele, a view do comentário remoto quebra (o id
  # de fora não é número) e o voto/resposta sobre
  # ele não têm endereço
  local id=$1 mapa n
  case $id in
    '' | *[!0-9]*) ;;
    *)
      printf '%s\n' "$id"
      return 0
      ;;
  esac
  mapa="$REDE/lemmy-ids/$id"
  if [ -f "$mapa" ]; then
    cat "$mapa"
    return 0
  fi
  n=$(cat "$REDE/contador" 2>/dev/null || echo 100)
  printf '%s\n' $((n + 1)) >"$REDE/contador"
  mkdir -p "$REDE/lemmy-ids"
  printf '%s\n' "$n" >"$mapa"
  printf '%s\n' "$n"
}

id_da_rede() {
  # id_da_rede <id-local>: o inverso de id_local —
  # o id da rede por trás do número apresentado
  # nas views; número sem mapa é ele mesmo
  # (nasceu aqui)
  local f
  for f in "$REDE/lemmy-ids"/*; do
    [ -e "$f" ] || continue
    if [ "$(cat "$f")" = "$1" ]; then
      basename "$f"
      return 0
    fi
  done
  printf '%s\n' "$1"
}

post_vivo() {
  # post_vivo <id>: existe e não é tombstone
  [ -f "$REDE/posts/$1.meta" ] \
    && [ "$(meta_post "$1" apagado)" != "1" ]
}

comunidade_lite_json() {
  # comunidade_lite_json <nome>: a comunidade de um
  # post, na forma enxuta das views (o id é o da
  # comunidade deste mundo quando ela é a deste
  # domínio; comunidades de fora não são deste stub)
  local nome=$1
  if [ "$nome" = "$(comunidade_campo name "")" ]; then
    comunidade_json
    return 0
  fi
  jq -n --arg name "$nome" \
    '{id: 0, name: $name, title: $name, removed: false,
      published: "2026-12-28T00:00:00Z", deleted: false,
      nsfw: false, actor_id: ("https://externo.invalid/c/" + $name),
      local: false, hidden: false,
      posting_restricted_to_mods: false, instance_id: 0}'
}

post_json() {
  # post_json <id> <quem>: o PostView do produto
  # sobre o post da rede — o corpo no body, o
  # título no name, os counts das marcas da rede
  local id=$1 quem_handle=${2:-}
  local autor texto titulo url alt apagado
  autor=$(meta_post "$id" autor)
  texto=$(cat "$REDE/posts/$id.txt" 2>/dev/null || true)
  titulo=$(meta_post "$id" titulo)
  url=$(meta_post "$id" midia)
  alt=$(meta_post "$id" alt)
  apagado=false
  [ "$(meta_post "$id" apagado)" = "1" ] && apagado=true
  local up down meu_voto=null n_comentarios=0 mref m
  up=$(conta_marcas curtidas "$id")
  down=$(conta_marcas votos-negativos "$id")
  if [ -n "$quem_handle" ]; then
    if [ -f "$REDE/curtidas/$id/$quem_handle" ]; then
      meu_voto=1
    elif [ -f "$REDE/votos-negativos/$id/$quem_handle" ]; then
      meu_voto=-1
    fi
  fi
  for mref in "$REDE/posts"/*.meta; do
    [ -e "$mref" ] || continue
    m=${mref##*/}
    m=${m%.meta}
    if [ "$(meta_post "$m" resposta_a)" = "$(ref_de "$id")" ] \
      && [ "$(meta_post "$m" apagado)" != "1" ]; then
      n_comentarios=$((n_comentarios + 1))
    fi
  done
  jq -n \
    --argjson post "$(jq -n \
      --argjson id "$(id_local "$id")" \
      --arg name "$titulo" \
      --arg body "$texto" \
      --arg url "$url" \
      --arg alt "$alt" \
      --arg ap_id "$(ref_de "$id")" \
      --argjson deleted "$apagado" \
      --argjson creator "$(person_json "$autor")" \
      --arg creator_id "$(id_de_handle "$autor")" \
      --argjson community "$(comunidade_lite_json "$(meta_post "$id" comunidade)")" \
      '{id: $id, name: $name,
        creator_id: $creator_id,
        community_id: $community.id,
        removed: false, locked: false,
        published: "2026-12-28T00:00:00Z", updated: null,
        deleted: $deleted, nsfw: false,
        embed_title: null, embed_description: null,
        thumbnail_url: null,
        ap_id: $ap_id, local: ($creator.local // false),
        embed_video_url: null, language_id: 0,
        featured_community: false, featured_local: false}
       + (if $url != "" then {url: $url} else {} end)
       + (if $body != "" then {body: $body} else {} end)
       + (if $alt != "" then {alt_text: $alt} else {} end)')" \
    --argjson creator "$(person_json "$autor")" \
    --argjson community "$(comunidade_lite_json "$(meta_post "$id" comunidade)")" \
    --argjson up "$up" --argjson down "$down" \
    --argjson comentarios "$n_comentarios" \
    --argjson meu "$meu_voto" \
    '{post: $post, creator: $creator, community: $community,
      counts: {id: $post.id, post_id: $post.id,
        comments: $comentarios,
        score: ($up - $down), upvotes: $up, downvotes: $down,
        published: "2026-12-28T00:00:00Z",
        newest_comment_time_necro: "2026-12-28T00:00:00Z",
        newest_comment_time: "2026-12-28T00:00:00Z"},
      creator_banned_from_community: false,
      creator_is_admin: false, creator_is_moderator: false,
      subscribed: "NotSubscribed", saved: false, read: false,
      creator_blocked: false, my_vote: $meu}'
}

comentario_json() {
  # comentario_json <id> <quem>: o CommentView do
  # produto sobre o comentário da rede (post com
  # resposta_a) — o post pai vem da resposta_a, os
  # counts das marcas, como no post
  local id=$1 quem_handle=${2:-}
  local autor texto apagado resp_ref post_id post_titulo
  autor=$(meta_post "$id" autor)
  texto=$(cat "$REDE/posts/$id.txt" 2>/dev/null || true)
  apagado=false
  [ "$(meta_post "$id" apagado)" = "1" ] && apagado=true
  resp_ref=$(meta_post "$id" resposta_a)
  post_id=$(id_por_ref "$resp_ref" || true)
  post_titulo=""
  [ -n "$post_id" ] && post_titulo=$(meta_post "$post_id" titulo)
  # o post pai, na view, pelo id local dele
  post_id_local=$(id_local "${post_id:-0}")
  local up down meu_voto=null
  up=$(conta_marcas curtidas "$id")
  down=$(conta_marcas votos-negativos "$id")
  if [ -n "$quem_handle" ]; then
    if [ -f "$REDE/curtidas/$id/$quem_handle" ]; then
      meu_voto=1
    elif [ -f "$REDE/votos-negativos/$id/$quem_handle" ]; then
      meu_voto=-1
    fi
  fi
  jq -n \
    --argjson comment "$(jq -n \
      --argjson id "$(id_local "$id")" \
      --arg content "$texto" \
      --arg ap_id "$(ref_de "$id")" \
      --argjson deleted "$apagado" \
      --argjson post_id "$post_id_local" \
      --arg creator_id "$(id_de_handle "$autor")" \
      '{id: $id, creator_id: $creator_id,
        post_id: $post_id, content: $content,
        removed: false,
        published: "2026-12-28T00:00:00Z", updated: null,
        deleted: $deleted, ap_id: $ap_id,
        local: false, path: ("0." + ($id | tostring)),
        distinguished: false, language_id: 0}')" \
    --argjson creator "$(person_json "$autor")" \
    --argjson post "$(jq -n \
      --argjson id "$post_id_local" --arg name "$post_titulo" \
      '{id: $id, name: $name}')" \
    --argjson community "$(comunidade_lite_json "$(comunidade_do_item "$id")")" \
    --argjson up "$up" --argjson down "$down" \
    --argjson meu "$meu_voto" \
    '{comment: $comment, creator: $creator, post: $post,
      community: $community,
      counts: {id: $comment.id, comment_id: $comment.id,
        score: ($up - $down), upvotes: $up, downvotes: $down,
        published: "2026-12-28T00:00:00Z", child_count: 0},
      creator_banned_from_community: false,
      creator_is_admin: false, creator_is_moderator: false,
      subscribed: "NotSubscribed", saved: false,
      creator_blocked: false, my_vote: $meu}'
}

inferir_corpus() {
  # inferir_corpus <texto>: casa o texto publicado
  # com o corpus da rodada (marcador já
  # substituído) e devolve o corpus_id — é o que a
  # rede falsa grava na meta, pros dois lados
  # resolverem pelo mesmo nome (o molde dos outros
  # stubs da bancada). Sem CW: o Lemmy não tem o
  # campo, e o corpo comparável é o texto inteiro.
  local texto=$1 dir=${E2E_CORPUS_DIR:-} run=${E2E_RUN_ID:-}
  [ -n "$dir" ] || return 1
  local arq id primeira corpo esperado
  for arq in "$dir"/P*.txt; do
    [ -f "$arq" ] || continue
    id=$(basename "$arq" .txt)
    primeira=$(head -n 1 "$arq")
    case $primeira in
      "CW: "*) continue ;;
      *) corpo=$(cat "$arq") ;;
    esac
    esperado=$(printf '%s' "$corpo" | sed "s/{{run_id}}/$run/g")
    if [ "$esperado" = "$texto" ]; then
      printf '%s\n' "$id"
      return 0
    fi
  done
  return 1
}

bloqueado_por() {
  # bloqueado_por <quem> <autor>: o conteúdo do
  # autor some das listagens de quem bloqueou (o
  # efeito local do user/block, na forma da rede)
  [ -f "$REDE/bloqueios/$1/$2" ]
}

# ----------------------------------------------------------------
# O despacho
# ----------------------------------------------------------------

garante_admin

case "$METODO $CAMINHO" in

  # ---- a página do boot -----------------------------------------
  "GET /")
    responde 200 '<html><head><title>Lemmy</title></head><body>Lemmy</body></html>'
    ;;

  # ---- o site: a leitura e a correção das chaves ----------------
  "GET /api/v3/site")
    responde 200 "$(site_json)"
    ;;
  "POST /api/v3/site")
    # o POST desta rota é o CreateSite (a tabela de
    # rotas da tag, medida na tentativa 1 — #136):
    # a desserialização roda antes do handler, e o
    # primeiro campo do formulário é name,
    # obrigatório — sem ele, o 400 na forma exata
    # medida (a coluna é o fim do corpo); com ele, o
    # site deste mundo já nasceu site_setup, e
    # criar de novo é site_already_exists
    if [ "$(corpo_campo 'if has("name") then "sim" else "" end')" \
      != "sim" ]; then
      msg="Json deserialize error: missing field \`name\` at line 1 column ${#DADOS}"
      responde 400 "$(jq -cn --arg m "$msg" \
        '{error: "unknown", message: $m}')"
    fi
    exige_quem
    eh_admin "$QUEM" \
      || erro_json 401 couldnt_find_person \
        "couldnt_find_person"
    erro_json 400 site_already_exists \
      "site_already_exists"
    ;;
  "PUT /api/v3/site")
    # o PUT é o EditSite: só admin; aplica os
    # campos PRESENTES do formulário (campo ausente
    # é None = sem mudança) e grava o corpo recebido
    # no mundo (editsite-corpo) — é dele que a suíte
    # afirma o objeto completo do #136. O
    # federation_signed_fetch NÃO é campo do
    # formulário (a struct da tag não o tem, ticket
    # #141): um corpo que o carregue o vê ignorado
    # aqui, como a desserialização do produto o
    # ignora — ele não é aplicado abaixo, de
    # propósito.
    exige_quem
    eh_admin "$QUEM" \
      || erro_json 401 couldnt_find_person \
        "couldnt_find_person"
    printf '%s' "$DADOS" >"$DIR/editsite-corpo"
    if [ "${E2E_LEMMY_STUB_SITE_TRAVADO:-}" != "1" ]; then
      nome=$(corpo_campo '.name // ""')
      if [ -n "$nome" ]; then
        printf '%s\n' "$nome" >"$DIR/site-nome"
      fi
      fed=$(corpo_campo 'if .federation_enabled == null then "" else (.federation_enabled | tostring) end')
      if [ -n "$fed" ]; then
        site_grava federation_enabled "$fed"
      fi
      if [ "${E2E_LEMMY_STUB_REGISTRO_TRAVADO:-}" != "1" ]; then
        modo=$(corpo_campo '.registration_mode // ""')
        if [ -n "$modo" ]; then
          site_grava registration_mode "$modo"
        fi
      fi
      cap=$(corpo_campo 'if .captcha_enabled == null then "" else (.captcha_enabled | tostring) end')
      if [ -n "$cap" ]; then
        site_grava captcha_enabled "$cap"
      fi
      email=$(corpo_campo 'if .require_email_verification == null then "" else (.require_email_verification | tostring) end')
      if [ -n "$email" ]; then
        site_grava require_email_verification "$email"
      fi
    fi
    responde 200 "$(site_json)"
    ;;

  # ---- contas: registro e login ----------------------------------
  "POST /api/v3/user/register")
    username=$(corpo_campo '.username // ""')
    senha=$(corpo_campo '.password // ""')
    handle="$username@$DOMINIO"
    if [ -f "$DIR/contas/$handle" ]; then
      erro_json 400 username_already_exists \
        "username_already_exists"
    fi
    {
      printf 'username=%s\n' "$username"
      printf 'domain=%s\n' "$DOMINIO"
      printf 'locked=false\n'
    } >"$DIR/contas/$handle"
    printf '%s\n' "$senha" >"$DIR/senhas/$handle"
    if [ "$(site_campo registration_mode RequireApplication)" \
      = "RequireApplication" ]; then
      printf 'pendente=1\n' >>"$DIR/contas/$handle"
      responde 200 '{"jwt":null,"registration_created":true,"verify_email_sent":false}'
    fi
    # o registro aberto materializa a conta na rede
    # compartilhada, na forma canônica dela
    cp "$DIR/contas/$handle" "$REDE/contas/$handle"
    token="token-lemmy-$username"
    printf '%s\n' "$handle" >"$DIR/tokens/$token"
    responde 200 "$(jq -cn --arg t "$token" \
      '{jwt: $t, registration_created: false,
        verify_email_sent: false}')"
    ;;
  "POST /api/v3/user/login")
    ident=$(corpo_campo '.username_or_email // ""')
    senha=$(corpo_campo '.password // ""')
    handle="$ident@$DOMINIO"
    if [ ! -f "$DIR/contas/$handle" ] \
      || [ "$(cat "$DIR/senhas/$handle" 2>/dev/null || true)" != "$senha" ]; then
      erro_json 401 incorrect_login "Incorrect login."
    fi
    if grep -q '^pendente=1$' "$DIR/contas/$handle"; then
      erro_json 400 registration_application_pending \
        "registration_application_pending"
    fi
    token="token-lemmy-$ident"
    printf '%s\n' "$handle" >"$DIR/tokens/$token"
    responde 200 "$(jq -cn --arg t "$token" \
      '{jwt: $t, registration_created: false,
        verify_email_sent: false}')"
    ;;

  # ---- a pessoa: a leitura (a resolução do par) ------------------
  "GET /api/v3/user")
    alvo_nome=$(param username)
    case $alvo_nome in
      *@*) alvo=$alvo_nome ;;
      *) alvo="$alvo_nome@$DOMINIO" ;;
    esac
    conta_arquivo "$alvo" >/dev/null \
      || erro_json 404 couldnt_find_person \
        "couldnt_find_person"
    responde 200 "$(jq -n \
      --argjson pv "$(person_view_json "$alvo")" \
      '{person_view: $pv, comments: [], posts: [],
        moderates: []}')"
    ;;
  "POST /api/v3/user/block")
    exige_quem
    alvo_id=$(corpo_campo '.person_id // ""')
    quer=$(corpo_campo 'if .block == null then "" else (.block | tostring) end')
    alvo=$(handle_de_id "$alvo_id") \
      || erro_json 404 couldnt_find_person \
        "couldnt_find_person"
    mkdir -p "$REDE/bloqueios/$QUEM"
    if [ "$quer" = "true" ]; then
      : >"$REDE/bloqueios/$QUEM/$alvo"
    else
      rm -f "$REDE/bloqueios/$QUEM/$alvo"
    fi
    responde 200 "$(jq -n \
      --argjson pv "$(person_view_json "$alvo")" \
      --argjson b "${quer:-false}" \
      '{person_view: $pv, blocked: $b}')"
    ;;

  # ---- a comunidade: criar e ler ---------------------------------
  "POST /api/v3/community")
    exige_quem
    nome=$(corpo_campo '.name // ""')
    titulo=$(corpo_campo '.title // ""')
    if [ "$(comunidade_campo name "")" = "$nome" ]; then
      erro_json 400 community_already_exists \
        "community_already_exists"
    fi
    restrito=false
    [ "${E2E_LEMMY_STUB_COMUNIDADE_RESTRITA:-}" = "1" ] \
      && restrito=true
    {
      printf 'id=1\n'
      printf 'name=%s\n' "$nome"
      printf 'title=%s\n' "$titulo"
      printf 'posting_restricted_to_mods=%s\n' "$restrito"
    } >"$DIR/comunidade"
    # a comunidade passa a EXISTIR na rede, como
    # conta de grupo resolvível
    handle_grupo="$nome@$DOMINIO"
    if [ ! -f "$REDE/contas/$handle_grupo" ]; then
      {
        printf 'username=%s\n' "$nome"
        printf 'domain=%s\n' "$DOMINIO"
        printf 'locked=false\n'
        printf 'grupo=1\n'
      } >"$REDE/contas/$handle_grupo"
    fi
    responde 200 "$(jq -n \
      --argjson cv "$(comunidade_view_json)" \
      '{community_view: $cv, discussion_languages: []}')"
    ;;
  "GET /api/v3/community")
    nome=$(param name)
    if [ -z "$nome" ]; then
      idc=$(param id)
      [ "$idc" = "$(comunidade_campo id "")" ] \
        && nome=$(comunidade_campo name "")
    fi
    if [ -z "$nome" ] \
      || [ "$nome" != "$(comunidade_campo name "")" ]; then
      erro_json 404 couldnt_find_community \
        "couldnt_find_community"
    fi
    responde 200 "$(jq -n \
      --argjson cv "$(comunidade_view_json)" \
      '{community_view: $cv, moderators: [],
        discussion_languages: []}')"
    ;;

  # ---- posts: criar, ler, listar, votar, deletar -----------------
  "POST /api/v3/post")
    exige_quem
    titulo=$(corpo_campo '.name // ""')
    texto=$(corpo_campo '.body // ""')
    url_post=$(corpo_campo '.url // ""')
    alt=$(corpo_campo '.alt_text // ""')
    cid=$(corpo_campo '.community_id // ""')
    [ "$cid" = "$(comunidade_campo id "")" ] \
      || erro_json 404 couldnt_find_community \
        "couldnt_find_community"
    if [ -z "$titulo" ]; then
      erro_json 400 post_title_empty "post_title_empty"
    fi
    nome_comunidade=$(comunidade_campo name "")
    corpus=$(inferir_corpus "$texto" || true)
    id=$(cat "$REDE/contador" 2>/dev/null || echo 100)
    printf '%s\n' $((id + 1)) >"$REDE/contador"
    {
      printf 'autor=%s\n' "$QUEM"
      printf 'corpus=%s\n' "$corpus"
      printf 'comunidade=%s\n' "$nome_comunidade"
      printf 'resposta_a=\n'
      printf 'apagado=0\n'
      printf 'cw=\n'
      printf 'midia=%s\n' "$url_post"
      printf 'alt=%s\n' "$alt"
      printf 'titulo=%s\n' "$titulo"
      printf 'ref=https://%s/post/%s\n' "$DOMINIO" "$id"
    } >"$REDE/posts/$id.meta"
    printf '%s' "$texto" >"$REDE/posts/$id.txt"
    responde 200 "$(jq -n \
      --argjson pv "$(post_json "$id" "$QUEM")" \
      '{post_view: $pv}')"
    ;;
  "GET /api/v3/post")
    id=$(id_da_rede "$(param id)")
    if [ -z "$id" ] || [ ! -f "$REDE/posts/$id.meta" ] \
      || [ -n "$(meta_post "$id" resposta_a)" ]; then
      erro_json 404 couldnt_find_post "couldnt_find_post"
    fi
    QUEM_OPC=$(quem || true)
    responde 200 "$(jq -n \
      --argjson pv "$(post_json "$id" "${QUEM_OPC:-}")" \
      --argjson cv "$(comunidade_view_json)" \
      '{post_view: $pv, community_view: $cv,
        moderators: [], cross_posts: []}')"
    ;;
  "GET /api/v3/post/list")
    QUEM_OPC=$(quem || true)
    limite=$(param limit)
    limite=${limite:-10}
    itens="[]"
    for meta_arq in "$REDE/posts"/*.meta; do
      [ -e "$meta_arq" ] || continue
      pid=${meta_arq##*/}
      pid=${pid%.meta}
      [ -z "$(meta_post "$pid" resposta_a)" ] || continue
      [ "$(meta_post "$pid" apagado)" != "1" ] || continue
      [ "$(meta_post "$pid" comunidade)" \
        = "$(comunidade_campo name "")" ] || continue
      [ -n "$QUEM_OPC" ] \
        && bloqueado_por "$QUEM_OPC" "$(meta_post "$pid" autor)" \
        && continue
      itens=$(jq -c \
        --argjson pv "$(post_json "$pid" "${QUEM_OPC:-}")" \
        '. + [$pv]' <<<"$itens")
    done
    itens=$(jq -c \
      'sort_by(-.post.id) | .[0:($ARGS.positional[0] | tonumber)]' \
      --args "$limite" <<<"$itens")
    responde 200 "$(jq -n --argjson p "$itens" '{posts: $p}')"
    ;;
  "POST /api/v3/post/like")
    exige_quem
    id=$(id_da_rede "$(corpo_campo '.post_id // ""')")
    placar=$(corpo_campo '.score // ""')
    if [ -z "$id" ] || [ ! -f "$REDE/posts/$id.meta" ] \
      || [ -n "$(meta_post "$id" resposta_a)" ] \
      || ! post_vivo "$id"; then
      erro_json 404 couldnt_find_post "couldnt_find_post"
    fi
    mkdir -p "$REDE/curtidas/$id" "$REDE/votos-negativos/$id"
    case $placar in
      1)
        rm -f "$REDE/votos-negativos/$id/$QUEM"
        : >"$REDE/curtidas/$id/$QUEM"
        ;;
      -1)
        rm -f "$REDE/curtidas/$id/$QUEM"
        : >"$REDE/votos-negativos/$id/$QUEM"
        ;;
      0)
        rm -f "$REDE/curtidas/$id/$QUEM" \
          "$REDE/votos-negativos/$id/$QUEM"
        ;;
    esac
    responde 200 "$(jq -n \
      --argjson pv "$(post_json "$id" "$QUEM")" \
      '{post_view: $pv}')"
    ;;
  "POST /api/v3/post/delete")
    exige_quem
    id=$(id_da_rede "$(corpo_campo '.post_id // ""')")
    quer=$(corpo_campo 'if .deleted == null then "" else (.deleted | tostring) end')
    if [ -z "$id" ] || [ ! -f "$REDE/posts/$id.meta" ]; then
      erro_json 404 couldnt_find_post "couldnt_find_post"
    fi
    if [ "$(meta_post "$id" autor)" != "$QUEM" ]; then
      erro_json 403 not_authorized "not_authorized"
    fi
    if [ "$quer" = "true" ]; then
      sed -i 's/^apagado=.*/apagado=1/' "$REDE/posts/$id.meta"
    else
      sed -i 's/^apagado=.*/apagado=0/' "$REDE/posts/$id.meta"
    fi
    responde 200 "$(jq -n \
      --argjson pv "$(post_json "$id" "$QUEM")" \
      '{post_view: $pv}')"
    ;;

  # ---- comentários: criar, ler, listar, votar, deletar -----------
  "POST /api/v3/comment")
    exige_quem
    texto=$(corpo_campo '.content // ""')
    post_alvo=$(id_da_rede "$(corpo_campo '.post_id // ""')")
    pai=$(corpo_campo '.parent_id // ""')
    [ -n "$pai" ] && pai=$(id_da_rede "$pai")
    if [ -z "$post_alvo" ] \
      || [ ! -f "$REDE/posts/$post_alvo.meta" ] \
      || [ -n "$(meta_post "$post_alvo" resposta_a)" ] \
      || ! post_vivo "$post_alvo"; then
      erro_json 404 couldnt_find_post "couldnt_find_post"
    fi
    if [ -n "$pai" ]; then
      if [ ! -f "$REDE/posts/$pai.meta" ] \
        || [ "$(meta_post "$pai" resposta_a)" \
          != "$(ref_de "$post_alvo")" ]; then
        erro_json 404 couldnt_find_comment \
          "couldnt_find_comment"
      fi
    fi
    corpus=$(inferir_corpus "$texto" || true)
    id=$(cat "$REDE/contador" 2>/dev/null || echo 100)
    printf '%s\n' $((id + 1)) >"$REDE/contador"
    {
      printf 'autor=%s\n' "$QUEM"
      printf 'corpus=%s\n' "$corpus"
      printf 'comunidade=%s\n' "$(meta_post "$post_alvo" comunidade)"
      printf 'resposta_a=%s\n' "$(ref_de "$post_alvo")"
      printf 'apagado=0\n'
      printf 'cw=\n'
      printf 'midia=\n'
      printf 'alt=\n'
      printf 'titulo=\n'
      printf 'pai=%s\n' "$pai"
      printf 'ref=https://%s/comment/%s\n' "$DOMINIO" "$id"
    } >"$REDE/posts/$id.meta"
    printf '%s' "$texto" >"$REDE/posts/$id.txt"
    responde 200 "$(jq -n \
      --argjson cv "$(comentario_json "$id" "$QUEM")" \
      '{comment_view: $cv, recipient_ids: []}')"
    ;;
  "GET /api/v3/comment")
    id=$(id_da_rede "$(param id)")
    if [ -z "$id" ] || [ ! -f "$REDE/posts/$id.meta" ] \
      || [ -z "$(meta_post "$id" resposta_a)" ]; then
      erro_json 404 couldnt_find_comment \
        "couldnt_find_comment"
    fi
    QUEM_OPC=$(quem || true)
    responde 200 "$(jq -n \
      --argjson cv "$(comentario_json "$id" "${QUEM_OPC:-}")" \
      '{comment_view: $cv, recipient_ids: []}')"
    ;;
  "GET /api/v3/comment/list")
    QUEM_OPC=$(quem || true)
    post_alvo=$(param post_id)
    [ -n "$post_alvo" ] \
      && post_alvo=$(id_da_rede "$post_alvo")
    comunidade_alvo=$(param community_id)
    limite=$(param limit)
    limite=${limite:-10}
    itens="[]"
    for meta_arq in "$REDE/posts"/*.meta; do
      [ -e "$meta_arq" ] || continue
      cid2=${meta_arq##*/}
      cid2=${cid2%.meta}
      resp=$(meta_post "$cid2" resposta_a)
      [ -n "$resp" ] || continue
      [ "$(meta_post "$cid2" apagado)" != "1" ] || continue
      if [ -n "$post_alvo" ]; then
        [ "$resp" = "$(ref_de "$post_alvo")" ] || continue
      fi
      if [ -n "$comunidade_alvo" ]; then
        [ "$(comunidade_do_item "$cid2")" \
          = "$(comunidade_campo name "")" ] || continue
      fi
      [ -n "$QUEM_OPC" ] \
        && bloqueado_por "$QUEM_OPC" "$(meta_post "$cid2" autor)" \
        && continue
      itens=$(jq -c \
        --argjson cv "$(comentario_json "$cid2" "${QUEM_OPC:-}")" \
        '. + [$cv]' <<<"$itens")
    done
    itens=$(jq -c \
      'sort_by(-.comment.id) | .[0:($ARGS.positional[0] | tonumber)]' \
      --args "$limite" <<<"$itens")
    responde 200 "$(jq -n --argjson c "$itens" '{comments: $c}')"
    ;;
  "POST /api/v3/comment/like")
    exige_quem
    id=$(id_da_rede "$(corpo_campo '.comment_id // ""')")
    placar=$(corpo_campo '.score // ""')
    if [ -z "$id" ] || [ ! -f "$REDE/posts/$id.meta" ] \
      || [ -z "$(meta_post "$id" resposta_a)" ] \
      || ! post_vivo "$id"; then
      erro_json 404 couldnt_find_comment \
        "couldnt_find_comment"
    fi
    mkdir -p "$REDE/curtidas/$id" "$REDE/votos-negativos/$id"
    case $placar in
      1)
        rm -f "$REDE/votos-negativos/$id/$QUEM"
        : >"$REDE/curtidas/$id/$QUEM"
        ;;
      -1)
        rm -f "$REDE/curtidas/$id/$QUEM"
        : >"$REDE/votos-negativos/$id/$QUEM"
        ;;
      0)
        rm -f "$REDE/curtidas/$id/$QUEM" \
          "$REDE/votos-negativos/$id/$QUEM"
        ;;
    esac
    responde 200 "$(jq -n \
      --argjson cv "$(comentario_json "$id" "$QUEM")" \
      '{comment_view: $cv, recipient_ids: []}')"
    ;;
  "POST /api/v3/comment/delete")
    exige_quem
    id=$(id_da_rede "$(corpo_campo '.comment_id // ""')")
    quer=$(corpo_campo 'if .deleted == null then "" else (.deleted | tostring) end')
    if [ -z "$id" ] || [ ! -f "$REDE/posts/$id.meta" ] \
      || [ -z "$(meta_post "$id" resposta_a)" ]; then
      erro_json 404 couldnt_find_comment \
        "couldnt_find_comment"
    fi
    if [ "$(meta_post "$id" autor)" != "$QUEM" ]; then
      erro_json 403 not_authorized "not_authorized"
    fi
    if [ "$quer" = "true" ]; then
      sed -i 's/^apagado=.*/apagado=1/' "$REDE/posts/$id.meta"
    else
      sed -i 's/^apagado=.*/apagado=0/' "$REDE/posts/$id.meta"
    fi
    responde 200 "$(jq -n \
      --argjson cv "$(comentario_json "$id" "$QUEM")" \
      '{comment_view: $cv, recipient_ids: []}')"
    ;;

  # ---- a resolução de objetos: a fronteira medida -----------------
  "GET /api/v3/resolve_object")
    # a tabela de rotas da tag registra esta rota
    # SÓ como GET, com o ResolveObject {q} lido da
    # query (medido na fonte e ao vivo: o POST é
    # 405 — tentativa 3, ticket #139); o q chega
    # codificado (@uri) e é decodificado aqui, na
    # forma das stubs irmãs
    q=$(param q)
    q=${q//\%3A/:}
    q=${q//\%2F//}
    q=${q//\%40/@}
    alvo=""
    case $q in
      https://*"/u/"*)
        nome_url=${q##*/}
        alvo="$nome_url@${q#https://}"
        alvo="${alvo%%/*}"
        ;;
      https://*"/users/"*)
        nome_url=${q##*/}
        alvo="$nome_url@${q#https://}"
        alvo="${alvo%%/*}"
        ;;
      "@"*)
        alvo=${q#@}
        ;;
      *.*)
        case $q in
          https://*) ;;
          *) alvo=$q ;;
        esac
        ;;
    esac
    if [ -n "$alvo" ]; then
      # resolver um ator REMOTO é fetch de federação
      # deste lado: sem o fetch assinado VIGENTE NA
      # PARTIDA (a terceira chave do R1, ticket
      # #141), ele sai sem assinatura e morre no
      # Authorized Fetch da contraparte — o produto
      # recebe o 401, tenta parsear o corpo como
      # objeto e a resolução responde
      # couldnt_find_object (a forma exata da
      # tentativa 4 da rodada viva). Ator LOCAL não
      # é fetch: mora no banco deste mundo e resolve
      # sem portão. Quem governa é a partida
      # (site-boot), não o estado cru: a chave
      # gravada sem restart não assina nada.
      if [ "${alvo##*@}" != "$DOMINIO" ] \
        && [ "$(site_boot_campo federation_signed_fetch false)" \
          != "true" ]; then
        erro_json 404 couldnt_find_object \
          "couldnt_find_object"
      fi
      conta_arquivo "$alvo" >/dev/null \
        || erro_json 404 couldnt_find_object \
          "couldnt_find_object"
      responde 200 "$(jq -n \
        --argjson pv "$(person_view_json "$alvo")" \
        '{person: $pv}')"
    fi
    case $q in
      https://*"/c/"*)
        nome_url=${q##*/}
        [ "$nome_url" = "$(comunidade_campo name "")" ] \
          || erro_json 404 couldnt_find_object \
            "couldnt_find_object"
        responde 200 "$(jq -n \
          --argjson cv "$(comunidade_view_json)" \
          '{community: $cv}')"
        ;;
    esac
    if pid_alvo=$(id_por_ref "$q"); then
      if [ -n "$(meta_post "$pid_alvo" resposta_a)" ]; then
        QUEM_OPC=$(quem || true)
        responde 200 "$(jq -n \
          --argjson cv "$(comentario_json "$pid_alvo" "${QUEM_OPC:-}")" \
          '{comment: $cv}')"
      fi
      # o post avulso de Person remota, sem
      # comunidade: NÃO é ingerido (a fronteira
      # medida do produto)
      if [ -z "$(meta_post "$pid_alvo" comunidade)" ] \
        && [ "$(conta_campo "$(meta_post "$pid_alvo" autor)" domain "")" \
          != "$DOMINIO" ]; then
        erro_json 404 couldnt_find_object \
          "couldnt_find_object"
      fi
      QUEM_OPC=$(quem || true)
      responde 200 "$(jq -n \
        --argjson pv "$(post_json "$pid_alvo" "${QUEM_OPC:-}")" \
        '{post: $pv}')"
    fi
    erro_json 404 couldnt_find_object "couldnt_find_object"
    ;;

  # ---- o upload de imagem (o proxy do pictrs) ---------------------
  "POST /api/v3/image/upload")
    exige_quem
    bruto=$(form_campo 'images[]')
    nome_orig=${bruto##*/}
    n=$(cat "$DIR/contador-arquivos" 2>/dev/null || echo 0)
    n=$((n + 1))
    printf '%s\n' "$n" >"$DIR/contador-arquivos"
    ext=${nome_orig##*.}
    fid="arquivo-$n.$ext"
    printf 'nome=%s\n' "$fid" >"$DIR/arquivos/$fid.meta"
    responde 200 "$(jq -cn --arg f "$fid" \
      '{files: [{file: $f, delete_token: ("del-" + $f)}],
        msg: "ok"}')"
    ;;

  # ---- WebFinger e os atores --------------------------------------
  "GET /.well-known/webfinger")
    recurso=$(param resource)
    handle=${recurso#acct:}
    username=${handle%%@*}
    if [ "${handle#*@}" != "$DOMINIO" ]; then
      erro_json 404 couldnt_find_person "couldnt_find_person"
    fi
    if [ "$username" = "$(comunidade_campo name "")" ]; then
      responde 200 "$(jq -cn \
        --arg s "acct:$handle" \
        --arg h "https://$DOMINIO/c/$username" \
        '{subject: $s,
          links: [{rel: "self",
            type: "application/activity+json",
            href: $h}]}')"
    fi
    conta_arquivo "$handle" >/dev/null \
      || erro_json 404 couldnt_find_person \
        "couldnt_find_person"
    responde 200 "$(jq -cn \
      --arg s "acct:$handle" \
      --arg h "https://$DOMINIO/u/$username" \
      '{subject: $s,
        links: [{rel: "self",
          type: "application/activity+json",
          href: $h}]}')"
    ;;
  "GET /u/"*)
    nome_url=${CAMINHO#/u/}
    case $nome_url in
      */outbox)
        nome_url=${nome_url%/outbox}
        conta_arquivo "$nome_url@$DOMINIO" >/dev/null \
          || erro_json 404 couldnt_find_person \
            "couldnt_find_person"
        responde 200 "$(jq -cn \
          --arg id "https://$DOMINIO/u/$nome_url/outbox" \
          '{id: $id, type: "OrderedCollection",
            totalItems: 0,
            first: ($id + "?page=true")}')"
        ;;
      */*)
        printf 'stub lemmy-curl: rota não modelada: GET %s\n' \
          "$CAMINHO" >&2
        exit 2
        ;;
      *)
        conta_arquivo "$nome_url@$DOMINIO" >/dev/null \
          || erro_json 404 couldnt_find_person \
            "couldnt_find_person"
        responde 200 "$(jq -n \
          --arg id "https://$DOMINIO/u/$nome_url" \
          --arg nome "$nome_url" \
          --arg inbox "https://$DOMINIO/inbox" \
          '{id: $id, type: "Person",
            preferredUsername: $nome,
            name: $nome,
            inbox: $inbox,
            outbox: ($id + "/outbox"),
            endpoints: {sharedInbox: $inbox},
            publicKey: {id: ($id + "#main-key"),
              owner: $id,
              publicKeyPem: "-----BEGIN PUBLIC KEY-----\nstub-lemmy\n-----END PUBLIC KEY-----"}}')"
        ;;
    esac
    ;;
  "GET /c/"*)
    nome_url=${CAMINHO#/c/}
    case $nome_url in
      */*)
        printf 'stub lemmy-curl: rota não modelada: GET %s\n' \
          "$CAMINHO" >&2
        exit 2
        ;;
      *)
        [ "$nome_url" = "$(comunidade_campo name "")" ] \
          || erro_json 404 couldnt_find_community \
            "couldnt_find_community"
        responde 200 "$(jq -n \
          --arg id "https://$DOMINIO/c/$nome_url" \
          --arg nome "$nome_url" \
          --arg titulo "$(comunidade_campo title "")" \
          '{id: $id, type: "Group",
            preferredUsername: $nome,
            name: $titulo,
            inbox: "https://$DOMINIO/inbox",
            outbox: ($id + "/outbox"),
            followers: ($id + "/followers"),
            publicKey: {id: ($id + "#main-key"),
              owner: $id,
              publicKeyPem: "-----BEGIN PUBLIC KEY-----\nstub-lemmy\n-----END PUBLIC KEY-----"}}')"
        ;;
    esac
    ;;

  *)
    # caminho MODELADO com o método errado: a rota
    # existe na tabela e o método não — o actix
    # responde 405 de corpo vazio, antes de qualquer
    # handler (medido ao vivo na tentativa 3: o POST
    # no resolve_object — ticket #139). Sem esta
    # camada, a presunção de método passava pela
    # suíte e morria só ao vivo.
    case $CAMINHO in
      / | /api/v3/site | /api/v3/user | \
        /api/v3/user/register | /api/v3/user/login | \
        /api/v3/user/block | /api/v3/community | \
        /api/v3/post | /api/v3/post/list | \
        /api/v3/post/like | /api/v3/post/delete | \
        /api/v3/comment | /api/v3/comment/list | \
        /api/v3/comment/like | /api/v3/comment/delete | \
        /api/v3/resolve_object | /api/v3/image/upload | \
        /.well-known/webfinger | /u/* | /c/*)
        responde 405 ''
        ;;
    esac
    printf 'stub lemmy-curl: chamada não modelada: %s %s\n' \
      "$METODO" "$CAMINHO" >&2
    exit 2
    ;;
esac
