#!/usr/bin/env bash
# mastodon-curl.sh — stub do curl que simula a API
# do Mastodon pros testes offline do driver
# (drivers/mastodon) e do provisionamento
# (servidores/mastodon). NÃO é o Mastodon: é um
# duplo da superfície dele, no mesmo padrão de prova
# dos stubs do GoToSocial e do archelon — a federação
# de verdade só a prova viva mede (docs/mastodon.md).
#
# O stub fala a forma de chamada que o driver e o
# provisionamento usam:
#
#   curl -sS -X <METODO> <URL> [-H 'Authorization: Bearer T']
#        [-H 'Content-Type: application/json' --data <json>]
#        [--data-urlencode <campo=valor>] [-F campo=valor]
#        [-F file=@<arq>] [-b/-c <jar>] [-D <arq>]
#        [-o <arq>] [-w '<formato com %{http_code}>']
#
# e responde como o curl: corpo no stdout (ou no -o),
# os cabeçalhos no -D quando ele é pedido, e o formato
# do -w expandido no stdout, depois do corpo.
#
# Mundo do stub: o diretório E2E_MASTODON_STUB_REDE,
# com EXATAMENTE o formato da rede do driver falso
# (posts/<id>.meta|.txt|.alt, seguidos/, curtidas/,
# reposts/, bloqueios/, contador) — é isso que deixa a
# suíte de contrato rodar pares mistos (falso ×
# mastodon): os dois lados enxergam a mesma rede. Por
# cima dela, o stub guarda o que é só desta API:
# contas/ (handle → registro, com o campo locked),
# tokens/ (token → handle), apps/, codigos/ e
# sessoes/ (do fluxo OAuth), senhas/ (a senha que o
# tootctl do stub do docker grava no create) e
# midias/ (o estado de processamento de cada mídia).
#
# Convenções do mundo simulado:
# - A referência canônica de um post é a da rede
#   falsa (https://falso.local/posts/<id>): é a
#   forma que o driver falso, do outro lado da
#   suíte, resolve — a suíte repassa referências
#   entre os lados sem traduzir.
# - O conteúdo sai renderizado como a API real
#   devolve: HTML em <p>, menção remota como link
#   com o domínio FORA do texto visível, hashtag
#   como link. É contra esta renderização que a
#   normalização do driver é testada.
# - Token vale pelo arquivo tokens/<token> com o
#   handle dentro; os testes semeiam os arquivos, a
#   dança OAuth os cria.
# - Conta nasce no primeiro uso autenticado do
#   handle (e pelo tootctl do stub do docker).
# - A superfície pública é a do Mastodon real:
#   WebFinger com o link `self` pro ator em
#   https://<domínio>/users/<usuária> (é o caminho
#   que o provisionamento segue, sem presumir), o
#   documento do ator com publicKey, inbox e
#   outbox, a outbox como OrderedCollection e
#   /api/v1/instance + /api/v2/instance.
#
# A semântica MEDIDA do mapa (e2e#7, comentário
# 25156) que este stub reproduz — é ela que as
# suítes provam, e a forma errada dela foi o que as
# rodadas vivas do archelon mediram caro:
# - RESOLUÇÃO DE CONTAS: o `accounts/lookup` NÃO
#   resolve handle remoto (a doc da biblioteca de
#   referência avisa: sem WebFinger) — só enxerga
#   conta já conhecida da instância. O stub separa
#   existir no mundo (`contas/`) de ser conhecida
#   (`conhecidas/<host>/`): lookup de remota
#   desconhecida é 404, sem resolução nem efeito.
#   Quem resolve é a busca com `resolve=true` e
#   handle exato: marca a conta conhecida e a
#   devolve; sem `resolve`, a busca só enxerga
#   conhecida. (A lição do #55, aqui documentada
#   rio acima.)
# - MÍDIA ASSÍNCRONA DE VERDADE — o anti-caso do
#   archelon (#64): o POST /api/v2/media devolve
#   200 com a `url` quando a mídia já nasce pronta
#   (a imagem pequena) e 202 com `url: null`
#   enquanto processa; a prontidão se lê em
#   GET /api/v1/media/<id> — 206 processando, 200
#   com `url` quando pronta. No mundo do stub, a
#   mídia nasce PROCESSANDO (o arquivo em midias/
#   sem a marca de pronta) e o primeiro GET da v1
#   a completa: 206 na leitura que ainda a acha
#   processando é a do POST 202 — a sequência que
#   a suíte afirma é POST (200 pronta | 202
#   processando) → GET v1 206 enquanto processa →
#   GET v1 200 com url. O knob
#   E2E_MASTODON_STUB_MIDIA_PROCESSA=0 faz a mídia
#   nascer pronta no POST (200 com url, o caso do
#   P3 pequeno); com =1 (o padrão), ela nasce
#   processando e o GET da v1 a completa na
#   segunda leitura (a primeira devolve 206).
#   Postar com mídia não pronta devolve 422, como
#   o real.
# - A DANÇA OAUTH, no molde provado do #29: os
#   parâmetros OAuth só são gravados na sessão
#   quando o /oauth/authorize ABRE o fluxo
#   (responde 302 pro sign_in, com set-cookie); o
#   sign_in com o cookie dessa sessão responde 302
#   (sem cookie, nasce uma sessão NOVA, sem os
#   parâmetros — e o POST do authorize sobre ela é
#   o erro nomeado); a página de consentimento traz
#   os campos ocultos do formulário real (o
#   authenticity_token e os parâmetros); o POST
#   dela, com o token, responde 302 com o código
#   no Location (/oauth/oob?code=...). Os campos
#   do sign_in são os do formulário real do
#   Mastodon (Devise): user[email] e user[password].
#   E os DOIS POSTs de formulário exigem o
#   authenticity_token amarrado à sessão — a
#   superfície medida na fonte da 5.0.4 (#73:
#   protect_from_forgery with: :exception na
#   aplicação inteira): a página de login e a de
#   consentimento o embutem como campo oculto, e
#   POST sem ele (ou com o de outra sessão) morre
#   em 422 ANTES de qualquer verificação — foi a
#   morte da tentativa 1 da rodada viva, em que a
#   dança presumida (herdada do GoToSocial, sem
#   CSRF de formulário) POSTava a senha direto.
#   E a camada que a tentativa 2 mediu (#75), nas
#   três peças da fonte: (1) o Devise RESETA o
#   token CSRF bruto na autenticação
#   (clean_up_csrf_token_on_authentication, padrão
#   true: reset_csrf_token a cada login) — o token
#   novo nasce preguiçosamente na próxima página
#   de formulário; no stub, a sessão guarda a
#   ÉPOCA csrf vigente (0 = nenhuma/resetada) e a
#   geração monotônica dela, e o sign_in de
#   sucesso zera a época. (2) A sessão é
#   cookie_store (session_store.rb da 5.0.4): a
#   sessão inteira viaja no cookie — no stub, a
#   época viaja no valor do cookie
#   (_mastodon_session=<sessao>:<epoca>), e um
#   POST cujo jar não guardou o cookie da resposta
#   que entregou a página apresenta a época velha:
#   422 com o token certo da página (a morte da
#   tentativa 2: a dança buscava a página de
#   consentimento sem -c e descartava a sessão que
#   validava o token dela). (3) Os tokens são POR
#   FORMULÁRIO (per_form_csrf_tokens, ligado pelo
#   load_defaults 8.1): a página de consentimento
#   real tem DOIS formulários pro mesmo
#   /oauth/authorize — aprovar (POST) e negar
#   (DELETE) — cada um com o seu token e os sete
#   campos ocultos (authenticity_token, client_id,
#   redirect_uri, code_challenge,
#   code_challenge_method, state, response_type,
#   scope); o token do stub deriva de
#   sessão+época+método+ação
#   (token-csrf-<sessao>-e<epoca>-<metodo>-<acao>):
#   o da negação no POST de aprovação é 422, como
#   o real. Amarrado como o real, sem segredo
#   nenhum.
# - A BIA NASCE ABERTA: o registro de conta nasce
#   com `locked=false` gravado (o tootctl do stub
#   do docker o grava no create, como o real, que
#   monta a conta sem tocar em locked — e no
#   Mastodon aprovação manual é opt-in). O
#   verify_credentials devolve o campo, e o
#   update_credentials com locked=false o afirma
#   (é a afirmação do #62, aqui sobre o anti-caso).
# - A TIMELINE HOME existe: GET
#   /api/v1/timelines/home devolve os posts das
#   contas que a dona do token segue (e os dela),
#   como ela os vê — é a superfície do `recebeu?`
#   do mapa.
# - A POSTURA DE FEDERAÇÃO (AUTHORIZED_FETCH), a
#   superfície que a tentativa 3 da rodada viva
#   mediu e o #77 registra: na 5.0 o valor
#   `actors` (PR #40283) é o PADRÃO — o documento
#   do ator só é servido a busca ASSINADA (com
#   cabeçalho Signature); sem assinatura, 401 sem
#   publicKey. Com `all` (o `true` histórico),
#   posts e coleções também exigem assinatura;
#   com `none`, os documentos públicos são
#   servidos sem assinatura — é a knob que o
#   harness declara. O WebFinger é isento em
#   qualquer postura. A postura do mundo é
#   E2E_MASTODON_STUB_AUTORIZADO (padrão:
#   `actors`, o medido); no provisionamento, quem
#   a entrega é o stub do docker, que a extrai do
#   compose do harness — a superfície sai do
#   mesmo arquivo que a pilha real roda, por
#   construção. O mapa do #7 desenhava o ator
#   servido sem assinatura (o comportamento
#   pré-5.0) e a primeira versão deste stub o
#   reproduzia: a divergência era invisível
#   offline, a família do #55 e do #64.

set -u

REDE=${E2E_MASTODON_STUB_REDE:?E2E_MASTODON_STUB_REDE é obrigatório}

# a postura de federação do mundo (a superfície
# medida do #77): o padrão é `actors`, o da 5.0.4
# sem a knob — documento do ator só pra busca
# assinada. `none` é a knob que o harness declara;
# `all` estende a exigência às coleções.
AUTORIZADO=${E2E_MASTODON_STUB_AUTORIZADO:-actors}

mkdir -p "$REDE/posts" "$REDE/seguidos" "$REDE/curtidas" \
  "$REDE/reposts" "$REDE/bloqueios" "$REDE/contas" \
  "$REDE/tokens" "$REDE/midias" "$REDE/conhecidas" \
  "$REDE/apps" "$REDE/codigos" "$REDE/sessoes" "$REDE/senhas"

# ----------------------------------------------------------------
# Argumentos (a forma de chamada documentada acima)
# ----------------------------------------------------------------

METODO=GET
URL=""
TOKEN=""
HDR_ACCEPT=""
HDR_ASSINATURA=""
DADOS=""
SAIDA=""
FORMATO=""
FORM_FILE=""
FORM_DESC=""
JAR_B=""
JAR_C=""
CABEC=""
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
        "Signature: "*) HDR_ASSINATURA=${2#Signature: } ;;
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
    -b)
      JAR_B=$2
      shift 2
      ;;
    -c)
      JAR_C=$2
      shift 2
      ;;
    -D)
      CABEC=$2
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

LOCATION=""
responde() {
  # responde <codigo> <corpo>: corpo no stdout (ou no
  # -o), cabeçalhos no -D quando pedido (com o
  # Location, quando há), e o formato do -w expandido
  # no stdout, depois do corpo — como o curl.
  if [ -n "$CABEC" ]; then
    {
      printf 'HTTP/1.1 %s\n' "$1"
      if [ -n "$LOCATION" ]; then
        printf 'Location: %s\n' "$LOCATION"
      fi
      printf '\n'
    } >"$CABEC"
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
  # erro_json <codigo> <mensagem>
  responde "$1" "$(jq -n --arg e "$2" '{error: $e}')"
  exit 0
}

# ----------------------------------------------------------------
# Contas e autenticação
# ----------------------------------------------------------------

registra_conta() {
  # registra_conta <handle>: cria o registro se não
  # existe — a conta do Mastodon nasce ABERTA
  # (locked=false gravado, como o tootctl grava).
  local handle=$1
  if [ ! -f "$REDE/contas/$handle" ]; then
    printf 'username=%s\ndomain=%s\nlocked=false\n' \
      "${handle%@*}" "${handle#*@}" \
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
# Conhecimento de contas por instância (existir no
# mundo ≠ ser conhecida desta instância — o lookup só
# enxerga a conhecida, o fato do mapa)
# ----------------------------------------------------------------

local_da_instancia() {
  [ "${1#*@}" = "$HOST" ]
}

conhecida_da_instancia() {
  local_da_instancia "$1" \
    || [ -f "$REDE/conhecidas/$HOST/$1" ]
}

marca_conhecida() {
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
  # conta_json <handle> <host-de-quem-ve>: o acct sai
  # sem domínio pra conta local de quem vê, completo
  # pra remota. O ator do Mastodon mora em
  # /users/<usuária> (o uri) e a página em
  # /@<usuária> (o url). O campo locked vem do
  # registro: é ele que a afirmação do
  # provisionamento lê.
  local handle=$1 host=$2 user=${1%@*} dom=${1#*@} acct
  local locked
  if [ "$host" = "$dom" ]; then acct=$user; else acct=$handle; fi
  locked=$(sed -n 's/^locked=//p' "$REDE/contas/$handle" \
    | head -n 1)
  [ -n "$locked" ] || locked=false
  jq -n \
    --arg id "acct-$handle" \
    --arg username "$user" \
    --arg acct "$acct" \
    --arg uri "https://$dom/users/$user" \
    --arg url "https://$dom/@$user" \
    --argjson locked "$locked" \
    '{id: $id, username: $username, acct: $acct, uri: $uri,
      url: $url, display_name: $username, note: "",
      locked: $locked, bot: false, discoverable: true,
      followers_count: 0, following_count: 0,
      statuses_count: 0}'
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
  # status_json <id> <host>: objeto de status da API,
  # ou nada (sai 1) se o post não existe ou apagado.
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
  # substituído) e devolve o corpus_id — é o que a
  # rede falsa grava na meta, pros dois lados
  # resolverem pelo mesmo nome.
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
# Sessões do fluxo OAuth (o estado é do SERVIDOR: o
# arquivo sessoes/<id> guarda `params` e `dono`; o jar
# só carrega o cookie _mastodon_session=<id>)
# ----------------------------------------------------------------

cookie_do_jar() {
  # cookie_do_jar: o valor cru do cookie de sessão
  # no jar (-b; sem -b, o -c) — vazio sem cookie.
  local jar=${JAR_B:-}
  [ -n "$jar" ] || jar=${JAR_C:-}
  [ -n "$jar" ] && [ -f "$jar" ] || return 0
  sed -n 's/^_mastodon_session=//p' "$jar" | head -n 1
}

sessao_do_jar() {
  # sessao_do_jar: o id de sessão do cookie — a
  # parte antes dos ':' (o valor inteiro é
  # <sessao>:<epoca>, a sessão no cookie do #75).
  local bruto
  bruto=$(cookie_do_jar)
  printf '%s' "${bruto%%:*}"
}

epoca_do_jar() {
  # epoca_do_jar: a época csrf que o cookie do jar
  # carrega (0 sem cookie ou sem época): é ela que
  # diz se o cliente guardou a sessão que a última
  # página entregou (cookie_store, #75).
  local bruto
  bruto=$(cookie_do_jar)
  case $bruto in
    *:*)
      printf '%s' "${bruto##*:}"
      ;;
    *)
      printf '0'
      ;;
  esac
}

grava_cookie() {
  # grava_cookie <id>: o set-cookie da resposta, no
  # jar (-c) — sem -c, o cookie se perde, como no
  # curl real. O valor carrega a época vigente da
  # sessão: a sessão viaja no cookie (cookie_store).
  [ -n "$JAR_C" ] || return 0
  printf '_mastodon_session=%s:%s\n' "$1" \
    "$(epoca_sessao "$1")" >"$JAR_C"
}

nova_sessao() {
  # nova_sessao: um id de sessão novo, sem gravar nada.
  local n=0
  [ -f "$REDE/sessoes-contador" ] && n=$(cat "$REDE/sessoes-contador")
  n=$((n + 1))
  printf '%s\n' "$n" >"$REDE/sessoes-contador"
  printf 'sessao-%s' "$n"
}

campo_sessao() {
  # campo_sessao <id> <campo>: o valor no arquivo da
  # sessão ("" sem sessão ou sem campo).
  [ -n "$1" ] && [ -f "$REDE/sessoes/$1" ] || return 0
  sed -n "s/^$2=//p" "$REDE/sessoes/$1" | head -n 1
}

epoca_sessao() {
  # epoca_sessao <sessao>: a época csrf vigente da
  # sessão (0 = nenhuma: nunca gerada ou resetada
  # pela autenticação — o reset do Devise, #75).
  local e
  e=$(campo_sessao "$1" epoca)
  printf '%s' "${e:-0}"
}

gera_epoca() {
  # gera_epoca <sessao>: nasce a época nova da
  # sessão (a geração é monotônica: época reciclada
  # não ressuscita token morto no reset) e a
  # devolve. É a geração preguiçosa do real: o
  # token bruto novo nasce na página de formulário
  # renderizada depois do reset.
  local geracao
  geracao=$(campo_sessao "$1" geracao)
  geracao=$((${geracao:-0} + 1))
  if grep -q '^geracao=' "$REDE/sessoes/$1"; then
    sed -i "s/^geracao=.*/geracao=$geracao/" \
      "$REDE/sessoes/$1"
    sed -i "s/^epoca=.*/epoca=$geracao/" \
      "$REDE/sessoes/$1"
  else
    printf 'geracao=%s\nepoca=%s\n' "$geracao" \
      "$geracao" >>"$REDE/sessoes/$1"
  fi
  printf '%s' "$geracao"
}

reseta_csrf() {
  # reseta_csrf <sessao>: a autenticação zera a
  # época vigente (reset_csrf_token do Devise):
  # todo token emitido antes do login morre, e a
  # época nova só nasce na próxima página.
  if grep -q '^epoca=' "$REDE/sessoes/$1" \
    2>/dev/null; then
    sed -i 's/^epoca=.*/epoca=0/' "$REDE/sessoes/$1"
  else
    printf 'epoca=0\n' >>"$REDE/sessoes/$1"
  fi
}

token_csrf() {
  # token_csrf <sessao> <epoca> <metodo> <acao>: o
  # authenticity_token que o formulário daquela
  # ação+método, naquela época da sessão, embute —
  # por formulário, como o real com
  # per_form_csrf_tokens (o valor em si não é
  # segredo: deriva dos quatro, como o real deriva
  # do segredo da sessão).
  printf 'token-csrf-%s-e%s-%s-%s' "$1" "$2" "$3" "$4"
}

campos_ocultos() {
  # campos_ocultos <sessao> <token>: os sete
  # campos ocultos de um formulário de
  # consentimento, na ordem do formulário real
  # (new.html.haml da 5.0.4): authenticity_token,
  # client_id, redirect_uri, code_challenge,
  # code_challenge_method, state, response_type,
  # scope — valores da sessão, como o @pre_auth
  # do real.
  printf '<input type="hidden" name="authenticity_token" value="%s"><input type="hidden" name="client_id" value="%s"><input type="hidden" name="redirect_uri" value="%s"><input type="hidden" name="code_challenge" value="%s"><input type="hidden" name="code_challenge_method" value="%s"><input type="hidden" name="state" value="%s"><input type="hidden" name="response_type" value="code"><input type="hidden" name="scope" value="%s">' \
    "$2" \
    "$(campo_sessao "$1" client_id)" \
    "$(campo_sessao "$1" redirect_uri)" \
    "$(campo_sessao "$1" code_challenge)" \
    "$(campo_sessao "$1" code_challenge_method)" \
    "$(campo_sessao "$1" state)" \
    "$(campo_sessao "$1" scope)"
}

campo_form() {
  # campo_form <nome>: o valor do campo no corpo
  # urlencoded em DADOS (o stub recebe o argumento
  # como ele foi passado, sem a codificação do curl
  # real — é o mesmo acordo do stub do GoToSocial).
  local par
  par=$(printf '%s' "$DADOS" | tr '&' '\n' \
    | grep -F "$1=" | head -n 1 || true)
  printf '%s' "${par#*=}"
}

# ----------------------------------------------------------------
# Superfície pública (sem token)
# ----------------------------------------------------------------

case $CAMINHO in
  /api/v1/instance | /api/v2/instance)
    responde 200 "$(jq -n \
      '{version: "5.0.4", title: "mastodon-stub",
        domain: "tested.local"}')"
    exit 0
    ;;
  /.well-known/webfinger)
    handle=${QUERY#*resource=acct:}
    handle=${handle%%&*}
    handle=${handle//\%40/@}
    if [ -f "$REDE/contas/$handle" ]; then
      user=${handle%@*}
      dom=${handle#*@}
      responde 200 "$(jq -n \
        --arg s "acct:$handle" \
        --arg href "https://$dom/users/$user" \
        '{subject: $s, links: [
          {rel: "self", type: "application/activity+json",
           href: $href}]}')"
    else
      erro_json 404 "Record not found"
    fi
    exit 0
    ;;
  /users/*/outbox)
    # sob `all` (o `true` histórico), a coleção
    # também é documento de federação assinada —
    # sob `actors`, só o ator é (a superfície
    # medida do #77)
    if { [ "$AUTORIZADO" = "all" ] \
      || [ "$AUTORIZADO" = "true" ]; } \
      && [ -z "$HDR_ASSINATURA" ]; then
      erro_json 401 "This action requires a signed request"
    fi
    user=${CAMINHO#/users/}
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
        --arg id "https://$dom/users/$user/outbox" \
        '{id: $id, type: "OrderedCollection",
          totalItems: 0}')"
    else
      erro_json 404 "Record not found"
    fi
    exit 0
    ;;
  /users/*)
    user=${CAMINHO#/users/}
    # o DOCUMENTO DO ATOR (o caminho exato, sem
    # sub-recurso): fora da postura `none`, ele só
    # é servido a busca assinada — sem o cabeçalho
    # Signature, 401 sem publicKey, como a 5.0.4
    # no padrão `actors` responde (a morte da
    # tentativa 3 da rodada viva, #77: a sonda da
    # bancada não tem chave e nunca o leria)
    case $user in
      */*) ;;
      *)
        if [ "$METODO" = "GET" ] \
          && [ "$AUTORIZADO" != "none" ] \
          && [ -z "$HDR_ASSINATURA" ]; then
          erro_json 401 "This action requires a signed request"
        fi
        ;;
    esac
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
        --arg id "https://$dom/users/$user" \
        --arg user "$user" \
        --arg pk "https://$dom/users/$user#main-key" \
        --arg inbox "https://$dom/users/$user/inbox" \
        --arg outbox "https://$dom/users/$user/outbox" \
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
# Apps e a dança OAuth (sem token de API; a sessão é
# o estado — o molde do #29)
# ----------------------------------------------------------------

case $CAMINHO in
  /api/v1/apps)
    nome=$(printf '%s' "$DADOS" | jq -r '.client_name // ""' \
      2>/dev/null || true)
    redir=$(printf '%s' "$DADOS" | jq -r '.redirect_uris // ""' \
      2>/dev/null || true)
    escopos=$(printf '%s' "$DADOS" | jq -r '.scopes // ""' \
      2>/dev/null || true)
    n=0
    [ -f "$REDE/apps-contador" ] && n=$(cat "$REDE/apps-contador")
    n=$((n + 1))
    printf '%s\n' "$n" >"$REDE/apps-contador"
    cid="app-$n"
    printf 'segredo-%s\n' "$n" >"$REDE/apps/$cid"
    responde 200 "$(jq -n \
      --arg id "$n" --arg nome "$nome" --arg cid "$cid" \
      --arg seg "segredo-$n" --arg redir "$redir" \
      '{id: $id, name: $nome, client_id: $cid,
        client_secret: $seg, redirect_uri: $redir,
        vapid_key: ""}')"
    exit 0
    ;;
  /oauth/authorize)
    sessao=$(sessao_do_jar)
    if [ "$METODO" = "GET" ]; then
      if [ -z "$sessao" ]; then
        # ABERTURA do fluxo: os parâmetros nascem na
        # sessão AQUI, e a resposta é o 302 pro
        # sign_in, com o set-cookie
        cid_q=$(printf '%s' "$QUERY" | tr '&' '\n' \
          | sed -n 's/^client_id=//p' | head -n 1)
        [ -n "$cid_q" ] && [ -f "$REDE/apps/$cid_q" ] \
          || erro_json 400 "invalid_client"
        sessao=$(nova_sessao)
        {
          printf 'client_id=%s\n' "$cid_q"
          printf 'redirect_uri=%s\n' "$(printf '%s' "$QUERY" \
            | tr '&' '\n' | sed -n 's/^redirect_uri=//p' \
            | head -n 1)"
          printf 'scope=%s\n' "$(printf '%s' "$QUERY" \
            | tr '&' '\n' | sed -n 's/^scope=//p' | head -n 1)"
          printf 'state=%s\n' "$(printf '%s' "$QUERY" \
            | tr '&' '\n' | sed -n 's/^state=//p' \
            | head -n 1)"
          printf 'code_challenge=%s\n' "$(printf '%s' "$QUERY" \
            | tr '&' '\n' \
            | sed -n 's/^code_challenge=//p' | head -n 1)"
          printf 'code_challenge_method=%s\n' \
            "$(printf '%s' "$QUERY" | tr '&' '\n' \
              | sed -n 's/^code_challenge_method=//p' \
              | head -n 1)"
          printf 'dono=\n'
          printf 'epoca=0\n'
          printf 'geracao=0\n'
        } >"$REDE/sessoes/$sessao"
        grava_cookie "$sessao"
        LOCATION=/auth/sign_in
        responde 302 ''
        exit 0
      fi
      dono=$(campo_sessao "$sessao" dono)
      if [ -z "$dono" ]; then
        # sessão viva mas sem login: de volta ao sign_in
        LOCATION=/auth/sign_in
        responde 302 ''
        exit 0
      fi
      # a página de consentimento: renderizá-la é o
      # que faz a época nova nascer, se a vigente
      # foi resetada no login (a geração preguiçosa
      # do real) — e a resposta a entrega no
      # cookie, que só pousa no jar de quem o guarda
      # (-c): a sessão no cookie do #75. A página é
      # a do formulário real: DOIS formulários pro
      # mesmo action — aprovar (POST) e negar
      # (DELETE) — cada um com o seu token por
      # formulário e os sete campos ocultos.
      epoca_p=$(epoca_sessao "$sessao")
      if [ "$epoca_p" = "0" ]; then
        epoca_p=$(gera_epoca "$sessao")
      fi
      grava_cookie "$sessao"
      responde 200 "$(printf '<html><body><form action="/oauth/authorize" method="POST">%s<p>Hi <b>%s</b>!</p><p>Application <b>bancada-e2e</b> would like to perform actions on your behalf.</p><button type="submit">Allow</button></form><form action="/oauth/authorize" method="POST"><input type="hidden" name="_method" value="delete">%s<button type="submit">Deny</button></form></body></html>' "$(campos_ocultos "$sessao" "$(token_csrf "$sessao" "$epoca_p" post authorize)")" "${dono%@*}" "$(campos_ocultos "$sessao" "$(token_csrf "$sessao" "$epoca_p" delete authorize)")")"
      exit 0
    fi
    # POST /oauth/authorize: a aprovação. Sem sessão
    # com parâmetros (a sessão nascida no sign_in, ou
    # sessão nenhuma), é o erro nomeado — a ordem é a
    # correção, não a tolerância.
    cid_s=$(campo_sessao "$sessao" client_id)
    if [ -z "$cid_s" ]; then
      # o erro é nomeado e em JSON, pra prova ler sem
      # raspar HTML: ERR_OAUTH_SESSAO
      erro_json 400 "ERR_OAUTH_SESSAO"
    fi
    dono=$(campo_sessao "$sessao" dono)
    if [ -z "$dono" ]; then
      LOCATION=/auth/sign_in
      responde 302 ''
      exit 0
    fi
    # o CSRF da aprovação, nas três camadas
    # medidas (#73 + #75): o token tem que ser o do
    # formulário de APROVAR (post, não o delete da
    # negação), o da época vigente da sessão, e a
    # época que o cookie do jar carrega tem que ser
    # a vigente — quem descartou o cookie da
    # resposta da página apresenta a época velha e
    # morre aqui com o token certo (a tentativa 2).
    # Como no real, a verificação é antes de
    # aprovar (a sessão sem parâmetros já morreu
    # acima no erro nomeado, a superfície própria
    # da bancada pra esse caso).
    epoca_p=$(epoca_sessao "$sessao")
    if [ "$epoca_p" = "0" ] \
      || [ "$(epoca_do_jar)" != "$epoca_p" ] \
      || [ "$(campo_form authenticity_token)" \
        != "$(token_csrf "$sessao" "$epoca_p" \
          post authorize)" ]; then
      responde 422 '<html><body><h1>422</h1><p>ActionController::InvalidAuthenticityToken</p></body></html>'
      exit 0
    fi
    n=0
    [ -f "$REDE/codigos-contador" ] \
      && n=$(cat "$REDE/codigos-contador")
    n=$((n + 1))
    printf '%s\n' "$n" >"$REDE/codigos-contador"
    codigo="codigo-$n"
    printf 'dono=%s\nclient_id=%s\n' "$dono" "$cid_s" \
      >"$REDE/codigos/$codigo"
    LOCATION="/oauth/oob?code=$codigo"
    responde 302 ''
    exit 0
    ;;
  /oauth/oob)
    codigo=${QUERY#*code=}
    codigo=${codigo%%&*}
    responde 200 "$(printf '<html><body><p>Authorization code: <code>%s</code></p></body></html>' "$codigo")"
    exit 0
    ;;
  /auth/sign_in)
    if [ "$METODO" = "GET" ]; then
      # a página de login: o formulário real embute o
      # authenticity_token da sessão como campo
      # oculto. Sem sessão no jar, nasce uma (e o
      # cookie vai no -c), como o Rails faz. A época
      # nasce aqui, se não há uma vigente (a geração
      # preguiçosa), e a resposta a entrega no
      # cookie — a sessão no cookie do #75.
      sessao=$(sessao_do_jar)
      if [ -z "$sessao" ]; then
        sessao=$(nova_sessao)
        {
          printf 'client_id=\n'
          printf 'redirect_uri=\n'
          printf 'scope=\n'
          printf 'state=\n'
          printf 'code_challenge=\n'
          printf 'code_challenge_method=\n'
          printf 'dono=\n'
          printf 'epoca=0\n'
          printf 'geracao=0\n'
        } >"$REDE/sessoes/$sessao"
      fi
      epoca_p=$(epoca_sessao "$sessao")
      if [ "$epoca_p" = "0" ]; then
        epoca_p=$(gera_epoca "$sessao")
      fi
      grava_cookie "$sessao"
      responde 200 "$(printf '<html><body><form method="post" action="/auth/sign_in"><input type="hidden" name="authenticity_token" value="%s"><input name="user[email]"><input name="user[password]" type="password"></form></body></html>' "$(token_csrf "$sessao" "$epoca_p" post sign-in)")"
      exit 0
    fi
    # POST: o login. Sem cookie, nasce uma sessão NOVA,
    # sem os parâmetros OAuth — é ela que torna a
    # dança fora de ordem visível no POST do authorize.
    sessao=$(sessao_do_jar)
    if [ -z "$sessao" ]; then
      sessao=$(nova_sessao)
      {
        printf 'client_id=\n'
        printf 'redirect_uri=\n'
        printf 'scope=\n'
        printf 'state=\n'
        printf 'code_challenge=\n'
        printf 'code_challenge_method=\n'
        printf 'dono=\n'
        printf 'epoca=0\n'
        printf 'geracao=0\n'
      } >"$REDE/sessoes/$sessao"
    fi
    # o CSRF vem PRIMEIRO, como no real: sem o
    # authenticity_token DESTE formulário (o de
    # sign_in, na época vigente, com a época do
    # cookie batendo), o POST morre em 422 antes de
    # a senha ser olhada — a morte medida do #73
    # (a senha certa sem token morre igual à errada
    # sem token)
    epoca_p=$(epoca_sessao "$sessao")
    if [ "$epoca_p" = "0" ] \
      || [ "$(epoca_do_jar)" != "$epoca_p" ] \
      || [ "$(campo_form authenticity_token)" \
        != "$(token_csrf "$sessao" "$epoca_p" \
          post sign-in)" ]; then
      responde 422 '<html><body><h1>422</h1><p>ActionController::InvalidAuthenticityToken</p></body></html>'
      exit 0
    fi
    email=$(campo_form 'user[email]')
    senha=$(campo_form 'user[password]')
    if [ -n "$email" ] && [ -f "$REDE/senhas/$email" ] \
      && [ "$(cat "$REDE/senhas/$email")" = "$senha" ]; then
      sed -i "s/^dono=.*/dono=$email/" "$REDE/sessoes/$sessao"
      # a autenticação RESETA o csrf (o Devise,
      # #75): a época vigente morre aqui, e o
      # cookie da resposta já sai sem época — a
      # próxima página de formulário gera a nova
      reseta_csrf "$sessao"
      grava_cookie "$sessao"
      LOCATION=/oauth/authorize
      responde 302 ''
    else
      responde 422 '<html><body><form method="post" action="/auth/sign_in"><p>Invalid email or password.</p></form></body></html>'
    fi
    exit 0
    ;;
  /oauth/token)
    grant=$(campo_form grant_type)
    codigo=$(campo_form code)
    cid=$(campo_form client_id)
    cseg=$(campo_form client_secret)
    if [ "$grant" = "authorization_code" ] \
      && [ -n "$codigo" ] && [ -f "$REDE/codigos/$codigo" ] \
      && [ -f "$REDE/apps/$cid" ] \
      && [ "$(cat "$REDE/apps/$cid")" = "$cseg" ]; then
      dono=$(sed -n 's/^dono=//p' "$REDE/codigos/$codigo" \
        | head -n 1)
      dono_app=$(sed -n 's/^client_id=//p' \
        "$REDE/codigos/$codigo" | head -n 1)
      if [ "$dono_app" = "$cid" ] && [ -n "$dono" ]; then
        n=0
        [ -f "$REDE/tokens-contador" ] \
          && n=$(cat "$REDE/tokens-contador")
        n=$((n + 1))
        printf '%s\n' "$n" >"$REDE/tokens-contador"
        token="token-mastodon-$n"
        printf '%s\n' "$dono" >"$REDE/tokens/$token"
        responde 200 "$(jq -n --arg t "$token" \
          '{access_token: $t, token_type: "Bearer",
            scope: "read write", created_at: 0}')"
        exit 0
      fi
    fi
    erro_json 400 "invalid_grant"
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
  /api/v1/accounts/update_credentials)
    # PATCH: o campo locked, quando vem, é gravado no
    # registro — é a superfície da afirmação (a bia
    # nasce aberta; o update existe pro contrato da
    # API, não por necessidade da bancada)
    novo_locked=$(printf '%s' "$DADOS" | jq -r \
      'if .locked == true then "true"
       elif .locked == false then "false" else "" end' \
      2>/dev/null || true)
    if [ -n "$novo_locked" ]; then
      sed -i "s/^locked=.*/locked=$novo_locked/" \
        "$REDE/contas/$QUEM"
    fi
    responde 200 "$(conta_json "$QUEM" "$HOST")"
    ;;
  /api/v1/accounts/lookup)
    handle=${QUERY#*acct=}
    handle=${handle%%&*}
    handle=${handle//\%40/@}
    # o lookup real NÃO resolve: só conta conhecida
    # desta instância (local ou já resolvida por ela);
    # a remota desconhecida é 404, sem WebFinger
    # nenhum — a divergência nomeada nº 1 do mapa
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
  /api/v1/timelines/home)
    # a timeline de quem a dona do token segue (e os
    # posts dela), como ela os vê — a superfície do
    # `recebeu?` do mapa
    lista='[]'
    for m in "$REDE/posts"/*.meta; do
      [ -e "$m" ] || continue
      id=${m##*/}
      id=${id%.meta}
      autor_m=$(meta "$id" autor)
      if [ "$autor_m" != "$QUEM" ] \
        && [ ! -f "$REDE/seguidos/$QUEM/$autor_m" ]; then
        continue
      fi
      [ "$(meta "$id" apagado)" = "1" ] && continue
      observavel_por "$id" "$QUEM" || continue
      sj=$(status_json "$id" "$HOST") || continue
      lista=$(printf '%s' "$lista" | jq --argjson s "$sj" '. + [$s]')
    done
    responde 200 "$lista"
    ;;
  /api/v1/statuses)
    # POST: publica como a usuária do token. Mídia
    # ainda processando é 422, como o real: a
    # prontidão é fato afirmado antes de postar.
    texto=$(printf '%s' "$DADOS" | jq -r '.status // ""')
    spoiler=$(printf '%s' "$DADOS" | jq -r '.spoiler_text // ""')
    resp_api=$(printf '%s' "$DADOS" | jq -r '.in_reply_to_id // ""')
    resp_ref=""
    if [ -n "$resp_api" ]; then
      resp_ref="https://falso.local/posts/$resp_api"
    fi
    midia=""
    alt=""
    tem_midia=$(printf '%s' "$DADOS" | jq -r \
      'if (.media_ids // []) | length > 0 then .media_ids[0] else "" end')
    if [ -n "$tem_midia" ]; then
      [ -f "$REDE/midias/$tem_midia" ] \
        || erro_json 404 "Record not found"
      if [ "$(cat "$REDE/midias/$tem_midia.estado" \
        2>/dev/null || true)" != "pronta" ]; then
        erro_json 422 "Validation failed: Text or media is still processing"
      fi
      alt=$(cat "$REDE/midias/$tem_midia")
    fi
    corpus=$(inferir_corpus "$texto" "$spoiler" || true)
    id=$(proximo_id)
    if [ -n "$tem_midia" ]; then
      # o nome da mídia na rede é o do corpus, como
      # nos outros stubs (é por ele que o outro lado
      # reconhece o anexo)
      midia=${corpus:-post}.png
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
    # POST: a mídia nasce PROCESSANDO por padrão
    # (202, url null) e o GET da v1 a completa; com
    # o knob =0 ela nasce pronta (200 com url) — os
    # dois casos da superfície real medida
    id="midia-$(proximo_id)"
    printf '%s\n' "$FORM_DESC" >"$REDE/midias/$id"
    printf '0\n' >"$REDE/midias/$id.leituras"
    if [ "${E2E_MASTODON_STUB_MIDIA_PROCESSA:-1}" = "0" ]; then
      printf 'pronta\n' >"$REDE/midias/$id.estado"
      responde 200 "$(jq -n --arg id "$id" \
        --arg url "https://$HOST/files/$id.png" \
        --arg desc "$FORM_DESC" \
        '{id: $id, type: "image", url: $url,
          preview_url: $url, description: $desc}')"
    else
      printf 'processando\n' >"$REDE/midias/$id.estado"
      responde 202 "$(jq -n --arg id "$id" \
        --arg desc "$FORM_DESC" \
        '{id: $id, type: "image", url: null,
          preview_url: null, description: $desc}')"
    fi
    ;;
  /api/v1/media/*)
    # GET: a prontidão da mídia — 206 enquanto
    # processa (a primeira leitura), 200 com a url
    # quando pronta (a segunda completa o
    # processamento, no mundo do stub)
    id=${CAMINHO#/api/v1/media/}
    if [ -f "$REDE/midias/$id" ]; then
      if [ "${E2E_MASTODON_STUB_MIDIA_NUNCA:-}" = "1" ]; then
        # o mundo em que o processamento nunca anda: a
        # leitura é 206 pra sempre — é contra ele que a
        # espera nomeada do driver morre nomeada
        responde 206 "$(jq -n --arg id "$id" \
          --arg desc "$(cat "$REDE/midias/$id")" \
          '{id: $id, type: "image", url: null,
            preview_url: null, description: $desc}')"
        exit 0
      fi
      estado_m=$(cat "$REDE/midias/$id.estado" 2>/dev/null || true)
      if [ "$estado_m" = "pronta" ]; then
        responde 200 "$(jq -n --arg id "$id" \
          --arg url "https://$HOST/files/$id.png" \
          --arg desc "$(cat "$REDE/midias/$id")" \
          '{id: $id, type: "image", url: $url,
            preview_url: $url, description: $desc}')"
      else
        leituras=$(cat "$REDE/midias/$id.leituras" 2>/dev/null || true)
        leituras=${leituras:-0}
        leituras=$((leituras + 1))
        printf '%s\n' "$leituras" >"$REDE/midias/$id.leituras"
        if [ "$leituras" -ge 2 ]; then
          printf 'pronta\n' >"$REDE/midias/$id.estado"
          responde 200 "$(jq -n --arg id "$id" \
            --arg url "https://$HOST/files/$id.png" \
            --arg desc "$(cat "$REDE/midias/$id")" \
            '{id: $id, type: "image", url: $url,
              preview_url: $url, description: $desc}')"
        else
          responde 206 "$(jq -n --arg id "$id" \
            --arg desc "$(cat "$REDE/midias/$id")" \
            '{id: $id, type: "image", url: null,
              preview_url: null, description: $desc}')"
        fi
      fi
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
        # resolve=true ela RESOLVE (WebFinger):
        # marca a conta conhecida desta instância e
        # a devolve. Sem resolve, só enxerga a que a
        # instância já conhece — a régua do mapa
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
