#!/usr/bin/env bash
# pixelfed-curl.sh — stub do curl que simula a API
# do Pixelfed pros testes offline do driver
# (drivers/pixelfed) e do provisionamento
# (servidores/pixelfed). NÃO é o Pixelfed: é um
# duplo da superfície dele, no mesmo padrão de prova
# dos stubs do GoToSocial, do archelon e do
# Mastodon — a federação de verdade só a prova viva
# mede (docs/pixelfed.md), e ela espera a decisão
# do ticket #84.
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
# e responde como o curl: corpo no stdout (ou no
# -o), os cabeçalhos no -D quando ele é pedido, e o
# formato do -w expandido no stdout, depois do
# corpo.
#
# Mundo do stub: o diretório E2E_PIXELFED_STUB_REDE,
# com EXATAMENTE o formato da rede do driver falso
# (posts/<id>.meta|.txt|.alt, seguidos/, curtidas/,
# reposts/, bloqueios/, contador) — é isso que
# deixa a suíte de contrato rodar pares mistos
# (falso × pixelfed): os dois lados enxergam a
# mesma rede. Por cima dela, o stub guarda o que é
# só desta API: contas/ (handle → registro, com o
# campo locked), tokens/ (token → handle), apps/,
# codigos/ e sessoes/ (do fluxo OAuth), senhas/ (a
# senha que o user:create do stub do docker grava)
# e midias/ (o estado de processamento de cada
# mídia).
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
#   handle (e pelo user:create do stub do docker).
# - A superfície pública é a do Pixelfed real:
#   WebFinger com o link `self` pro ator em
#   https://<domínio>/users/<usuária>, o documento
#   do ator com publicKey, inbox e outbox, a outbox
#   como OrderedCollection, /api/v1/instance (a
#   superfície de saúde da bancada) e a rota de
#   saúde dedicada do produto,
#   /api/service/health-check — e o /up que a tag
#   NÃO tem (404: a medição do #91, no bloco da
#   superfície de saúde abaixo). Sem postura de busca
#   assinada: o AUTHORIZED_FETCH do produto é
#   `false` por padrão e a bancada não o liga (o
#   mapa do #8) — os documentos públicos são
#   servidos sem assinatura.
#
# A semântica MEDIDA do mapa (e2e#8, comentário
# 25637: a leitura da fonte da tag v0.15.2) que
# este stub reproduz — é ela que as suítes provam:
# - O POST DE TOPO SEM MÍDIA É RECUSADO: o
#   storeStatus da API v1 aborta 403 com
#   'Empty statuses are not allowed' quando o post
#   não tem media_ids NEM in_reply_to_id. É a
#   divergência central do mapa (a nº 1): P1, P2 e
#   P4 como post de topo não têm superfície; P3
#   (foto) é pleno e REPLY EM TEXTO É PLENO — o
#   reply sem mídia passa, porque tem
#   in_reply_to_id. O stub recusa com o mesmo 403
#   e a mesma mensagem.
# - O CW SÓ COLA COM sensitive=true: o spoiler_text
#   sem o sensitive junto é descartado pelo
#   produto (o status nasce sem spoiler) — o stub
#   grava cw vazio nesse caso, como o real, e a
#   suíte do driver pina os dois lados.
# - RESOLUÇÃO DE CONTAS: o `accounts/lookup` NÃO
#   resolve handle remoto — só enxerga conta já
#   conhecida da instância. O stub separa existir
#   no mundo (`contas/`) de ser conhecida
#   (`conhecidas/<host>/`): lookup de remota
#   desconhecida é **400 {"error":"Record not found"}**,
#   sem resolução nem efeito — a forma medida no
#   #99 na fonte da tag v0.15.2
#   (`accountLookupById`: todos os ramos de
#   "não achou" do método são esse 400; o 404 que
#   o stub servia era a presunção dos outros
#   produtos, e foi ela que matou a tentativa 6
#   da rodada viva). Quem resolve é a busca v2
#   com `resolve=true` e handle exato: marca a
#   conta conhecida e a devolve; sem `resolve`, a
#   busca só enxerga conhecida. (A divergência
#   nº 2 do mapa; a lição do #55, aqui documentada
#   rio acima.) O knob
#   E2E_PIXELFED_STUB_LOOKUP_400_DERIVA=1 faz o
#   lookup responder 400 com OUTRO corpo
#   ({"error":"Invalid request"}) — um 400 que
#   NÃO é a forma medida de desconhecida; é
#   contra ele que a guarda do driver prova que
#   400 genérico não cai pro fallback.
# - OS CONTADORES DO PERFIL NÃO SÃO A VERDADE: a
#   idiossincrasia registrada desde a bancada de
#   setembro (a divergência nº 3 do mapa: o
#   recálculo de contadores ignorava o alvo
#   remoto). O stub devolve followers_count e
#   following_count zerados no objeto da conta,
#   como em setembro — quem lê seguidoras/seguindo
#   DAS LISTAS é imune; a divergência fica nomeada
#   pra re-medição na rodada viva.
# - MÍDIA ASSÍNCRONA (a federação e o
#   processamento são fila do Horizon): o POST
#   /api/v2/media devolve 200 com a `url` quando a
#   mídia já nasce pronta e 202 com `url: null`
#   enquanto processa; a prontidão se lê em GET
#   /api/v1/media/<id> — 206 processando, 200 com
#   `url` quando pronta. No mundo do stub, a mídia
#   nasce PROCESSANDO e o primeiro GET da v1 a
#   completa na segunda leitura. O knob
#   E2E_PIXELFED_STUB_MIDIA_PROCESSA=0 faz a mídia
#   nascer pronta no POST (200 com url); o knob
#   E2E_PIXELFED_STUB_MIDIA_NUNCA=1 faz o
#   processamento nunca andar (206 pra sempre —
#   é contra ele que a espera nomeada do driver
#   morre nomeada). Postar com mídia não pronta
#   devolve 422, como o real.
# - A DANÇA OAUTH É LARAVEL + PASSPORT, e a forma
#   dela é outra que a do Mastodon (Rails):
#   (1) A sessão é SERVER-SIDE (o exemplo oficial
#   do produto usa SESSION_DRIVER=database): o
#   arquivo sessoes/<id> guarda os parâmetros
#   OAuth, o dono, o `_token` CSRF e o
#   `auth_token` do Passport; o cookie
#   pixelfed_session carrega SÓ o id da sessão.
#   (2) O CSRF é o `_token` POR SESSÃO do Laravel
#   (não há token por formulário): as páginas de
#   formulário o embutem como campo oculto, e POST
#   de formulário sem ele (ou com o de outra
#   sessão) morre em **419** — a página de expiração
#   do Laravel — ANTES de qualquer verificação.
#   (3) O login REGENERA o id da sessão (a proteção
#   de fixação do Laravel): os dados migram pra
#   sessão nova (os parâmetros OAuth e o `_token`
#   sobrevivem — o regenerate carrega os
#   atributos) e o id VELHO MORRE: apresentar o
#   cookie velho depois do login é apresentar
#   sessão inexistente, que nasce convidada, sem
#   parâmetros e com `_token` novo — o POST
#   seguinte morre 419. É a lição do #75 na forma
#   Laravel dela: a disciplina é guardar o cookie
#   de TODAS as respostas (-b e -c), porque é ele
#   que carrega o id regenerado.
#   (4) A página de consentimento é a view PRÓPRIA
#   do produto (auth/oauth/authorize, pelo
#   Passport::authorizationView dela — medida na
#   tag, #95): DOIS formulários pro mesmo action
#   ABSOLUTO (https://tested.local/oauth/authorize,
#   o route() renderizado) — NEGAR primeiro (POST
#   com _method=DELETE) e APROVAR segundo — e um
#   terceiro formulário depois, o de logout. Os
#   campos ocultos são os da view medida (_token,
#   state, client_id, auth_token; o de negar com
#   o _method antes). O `auth_token` é o token
#   anti-CSRF próprio do Passport, POR PEDIDO de
#   autorização, guardado na sessão quando o
#   authorize abre: aprovar sem ele (ou com outro)
#   não aprova — no stub, é o erro nomeado
#   ERR_OAUTH_AUTH_TOKEN em JSON, pra prova ler sem
#   raspar HTML (a convenção do ERR_OAUTH_SESSAO do
#   stub do Mastodon); no produto real é a exceção
#   do Passport. Submeter o formulário de NEGAR
#   responde 302 pro redirect_uri com
#   error=access_denied, como o Passport faz. Os
#   actions das páginas são ABSOLUTOS, como a tag
#   renderiza (o da página de login idem) — foi a
#   presunção do action relativo que matou a
#   tentativa 4 da rodada viva (#95).
#   (5) Os campos do login são os do Laravel:
#   email e password (não os user[...] do Devise).
#   Senha errada com o _token certo é 302 de volta
#   pro /login (o redirect com erros do Laravel) —
#   a dança descobre na página seguinte, que não é
#   a de consentimento.
#   (6) A RESPOSTA DA APROVAÇÃO NÃO É A DO PASSPORT
#   (#97): o POST /oauth/authorize é do controlador
#   PRÓPRIO do produto (OobAuthorizationController),
#   e pro redirect_uri OOB — a URN que a dança
#   registra e pede — ele responde **200 com o
#   código em JSON no corpo** ({code, state}), SEM
#   redirect; o 302 com o código no Location é a
#   forma do Passport padrão, que esse controlador
#   sobrescreve (medido na tag v0.15.2; foi a
#   presunção do 302 que matou a tentativa 5 da
#   rodada viva). O stub responde a forma medida.
#   O knob E2E_PIXELFED_STUB_APROVA_REDIRECT=1 faz
#   o aprovar responder a DERIVA presumida (302 com
#   o código no Location) — é contra ele que a
#   guarda da dança morre nomeada.
# - A BIA NASCE ABERTA: o registro de conta nasce
#   com `locked=false` gravado (o user:create do
#   stub do docker o grava, como o real com
#   --confirm_email=1: conta confirmada, sem
#   aprovação manual por padrão). O
#   verify_credentials devolve o campo — é ele que
#   a afirmação do provisionamento lê (a lição do
#   #62).
# - A SUPERFÍCIE DE SAÚDE É A MEDIDA DA TAG (#91):
#   o `/up` NÃO EXISTE na 0.15.2 — o
#   bootstrap/app.php declara `health: '/up'`, mas
#   registra as rotas por um callback `using:`
#   próprio, e no framework do composer.lock
#   (laravel/framework v13.38.0) o withRouting só
#   registra a rota de saúde quando `using` é null:
#   declaração morta, 404 medido na rodada viva
#   (tentativa 2, com o app de pé). O stub responde
#   404 ao /up, como a tag. A saúde que a tag TEM:
#   /api/service/health-check (a rota dedicada do
#   produto — HealthCheckController@get — 200 'OK'
#   sem tocar banco nem cache) e /api/v1/instance
#   (200; é ela a superfície de boot da bancada, o
#   molde do GtS e do Mastodon — a escolha e a
#   recusa medidas estão no #91 e em
#   docs/pixelfed.md).

set -u

REDE=${E2E_PIXELFED_STUB_REDE:?E2E_PIXELFED_STUB_REDE é obrigatório}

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
  # existe — a conta do Pixelfed nasce ABERTA
  # (locked=false gravado, como o user:create grava).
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
  # pra remota. O ator do Pixelfed mora em
  # /users/<usuária> (o uri) e a página em
  # /@<usuária> (o url). O campo locked vem do
  # registro: é ele que a afirmação do
  # provisionamento lê. Os CONTADORES saem zerados
  # de propósito (a divergência nº 3 do mapa: em
  # setembro o recálculo ignorava o alvo remoto) —
  # a verdade das relações mora nas listas.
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
# arquivo sessoes/<id> guarda os parâmetros OAuth, o
# dono, o `_token` CSRF da sessão e o `auth_token`
# do Passport; o jar só carrega o cookie
# pixelfed_session=<id> — a sessão server-side do
# Laravel, não o cookie_store do Mastodon)
# ----------------------------------------------------------------

cookie_do_jar() {
  # cookie_do_jar: o valor cru do cookie de sessão
  # no jar (-b; sem -b, o -c) — vazio sem cookie.
  local jar=${JAR_B:-}
  [ -n "$jar" ] || jar=${JAR_C:-}
  [ -n "$jar" ] && [ -f "$jar" ] || return 0
  sed -n 's/^pixelfed_session=//p' "$jar" | head -n 1
}

grava_cookie() {
  # grava_cookie <id>: o set-cookie da resposta, no
  # jar (-c) — sem -c, o cookie se perde, como no
  # curl real. O valor é SÓ o id: a sessão mora no
  # servidor.
  [ -n "$JAR_C" ] || return 0
  printf 'pixelfed_session=%s\n' "$1" >"$JAR_C"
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

sessao_viva() {
  # sessao_viva <id>: 0 se a sessão existe no
  # servidor (id regenerado no login MATA o velho:
  # ele não está mais aqui).
  [ -n "$1" ] && [ -f "$REDE/sessoes/$1" ]
}

token_csrf_sessao() {
  # token_csrf_sessao <sessao>: o `_token` da
  # sessão, gerado preguiçosamente na primeira
  # página de formulário (o Laravel o cria ao
  # renderizar) — o valor deriva da sessão, sem
  # segredo nenhum.
  local atual
  atual=$(campo_sessao "$1" token_csrf)
  if [ -z "$atual" ]; then
    atual="token-laravel-$1"
    printf 'token_csrf=%s\n' "$atual" >>"$REDE/sessoes/$1"
  fi
  printf '%s' "$atual"
}

grava_params_oauth() {
  # grava_params_oauth <sessao>: os parâmetros do
  # pedido de autorização da QUERY na sessão, mais
  # o auth_token do Passport que nasce com o pedido
  # (deriva da sessão, sem segredo). O redirect_uri
  # é DECODIFICADO da query (o servidor real o lê
  # decodificado: é ele que volta no Location da
  # aprovação).
  local redir_q
  redir_q=$(printf '%s' "$QUERY" \
    | tr '&' '\n' | sed -n 's/^redirect_uri=//p' \
    | head -n 1)
  redir_q=${redir_q//\%3A/:}
  redir_q=${redir_q//\%2F//}
  {
    printf 'client_id=%s\n' "$(printf '%s' "$QUERY" \
      | tr '&' '\n' | sed -n 's/^client_id=//p' | head -n 1)"
    printf 'redirect_uri=%s\n' "$redir_q"
    printf 'scope=%s\n' "$(printf '%s' "$QUERY" \
      | tr '&' '\n' | sed -n 's/^scope=//p' | head -n 1)"
    printf 'state=%s\n' "$(printf '%s' "$QUERY" \
      | tr '&' '\n' | sed -n 's/^state=//p' | head -n 1)"
    printf 'auth_token=auth-%s\n' "$1"
  } >>"$REDE/sessoes/$1"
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
  /up)
    # o /up NÃO EXISTE na 0.15.2 (a medição do #91
    # no cabeçalho): a declaração health: do
    # bootstrap é morta com o using: próprio — 404,
    # como a tag respondeu na rodada viva
    responde 404 'Not Found'
    exit 0
    ;;
  /api/service/health-check)
    # a rota de saúde DEDICADA do produto
    # (routes/api.php → HealthCheckController@get):
    # 200 'OK' em texto puro, sem tocar banco nem
    # cache — o stub a serve como a tag a tem; a
    # sonda de boot da bancada é o /api/v1/instance
    # (a escolha medida do #91)
    responde 200 'OK'
    exit 0
    ;;
  /api/v1/instance)
    responde 200 "$(jq -n \
      '{version: "0.15.2", title: "pixelfed-stub",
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
    # o DOCUMENTO DO ATOR: servido sem assinatura —
    # o AUTHORIZED_FETCH do produto é false por
    # padrão e a bancada não o liga (o mapa do #8)
    user=${CAMINHO#/users/}
    case $user in
      */*) ;;
      *)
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
        ;;
    esac
    exit 0
    ;;
esac

# ----------------------------------------------------------------
# Apps e a dança OAuth (sem token de API; a sessão é
# o estado — Laravel + Passport, docs/pixelfed.md)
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
        client_secret: $seg, redirect_uri: $redir}')"
    exit 0
    ;;
  /oauth/authorize)
    sessao=$(cookie_do_jar)
    if [ "$METODO" = "GET" ]; then
      if ! sessao_viva "$sessao" \
        || [ -z "$(campo_sessao "$sessao" client_id)" ]; then
        # ABERTURA do fluxo: os parâmetros nascem na
        # sessão AQUI (a sessão do jar, se viva; uma
        # nova, se não), e a resposta é o 302 pro
        # login, com o set-cookie
        cid_q=$(printf '%s' "$QUERY" | tr '&' '\n' \
          | sed -n 's/^client_id=//p' | head -n 1)
        [ -n "$cid_q" ] && [ -f "$REDE/apps/$cid_q" ] \
          || erro_json 400 "invalid_client"
        if ! sessao_viva "$sessao"; then
          sessao=$(nova_sessao)
          printf 'dono=\n' >"$REDE/sessoes/$sessao"
        fi
        grava_params_oauth "$sessao"
        grava_cookie "$sessao"
        if [ -n "$(campo_sessao "$sessao" dono)" ]; then
          LOCATION=/oauth/authorize
        else
          LOCATION=/login
        fi
        responde 302 ''
        exit 0
      fi
      dono=$(campo_sessao "$sessao" dono)
      if [ -z "$dono" ]; then
        # sessão viva com parâmetros mas sem login:
        # de volta ao login
        LOCATION=/login
        responde 302 ''
        exit 0
      fi
      # a página de consentimento como a view real
      # a entrega (medida na tag, #95): o formulário
      # de NEGAR primeiro e o de APROVAR segundo, os
      # dois com o action ABSOLUTO, e o formulário
      # de logout depois — com os campos ocultos da
      # view medida (_token, state, client_id,
      # auth_token; o de negar com _method=DELETE)
      tok_p=$(token_csrf_sessao "$sessao")
      ocultos_negar=$(printf '<input type="hidden" name="_token" value="%s"><input type="hidden" name="_method" value="DELETE"><input type="hidden" name="state" value="%s"><input type="hidden" name="client_id" value="%s"><input type="hidden" name="auth_token" value="%s">' \
        "$tok_p" \
        "$(campo_sessao "$sessao" state)" \
        "$(campo_sessao "$sessao" client_id)" \
        "$(campo_sessao "$sessao" auth_token)")
      ocultos_aprovar=$(printf '<input type="hidden" name="_token" value="%s"><input type="hidden" name="state" value="%s"><input type="hidden" name="client_id" value="%s"><input type="hidden" name="auth_token" value="%s">' \
        "$tok_p" \
        "$(campo_sessao "$sessao" state)" \
        "$(campo_sessao "$sessao" client_id)" \
        "$(campo_sessao "$sessao" auth_token)")
      responde 200 "$(printf '<html><body><form method="post" action="https://tested.local/oauth/authorize">%s<p>Hi <b>%s</b>!</p><p><b>bancada-e2e</b> is requesting permission to access your account.</p><button type="submit">Cancel</button></form><form method="post" action="https://tested.local/oauth/authorize">%s<button type="submit">Authorize</button></form><form id="logout_auth" action="https://tested.local/logout" method="POST"><input type="hidden" name="_token" value="%s"></form></body></html>' "$ocultos_negar" "${dono%@*}" "$ocultos_aprovar" "$tok_p")"
      exit 0
    fi
    # POST /oauth/authorize: a aprovação (ou a
    # negação). Sem sessão com parâmetros (a sessão
    # nascida fora do fluxo, ou sessão nenhuma), é
    # o erro nomeado — a ordem é a correção, não a
    # tolerância.
    if ! sessao_viva "$sessao" \
      || [ -z "$(campo_sessao "$sessao" client_id)" ]; then
      erro_json 400 "ERR_OAUTH_SESSAO"
    fi
    dono=$(campo_sessao "$sessao" dono)
    if [ -z "$dono" ]; then
      LOCATION=/login
      responde 302 ''
      exit 0
    fi
    # o CSRF do Laravel vem PRIMEIRO, como no real:
    # sem o `_token` DESTA sessão, o POST morre em
    # 419 antes de qualquer outra verificação
    if [ "$(campo_form _token)" \
      != "$(campo_sessao "$sessao" token_csrf)" ] \
      || [ -z "$(campo_sessao "$sessao" token_csrf)" ]; then
      responde 419 '<html><body><h1>419</h1><p>Page Expired</p></body></html>'
      exit 0
    fi
    if [ "$(campo_form _method)" = "DELETE" ]; then
      # o formulário de NEGAR: o Passport
      # redireciona pro redirect_uri com o erro
      LOCATION="$(campo_sessao "$sessao" redirect_uri)?error=access_denied"
      responde 302 ''
      exit 0
    fi
    # o auth_token do Passport: o token do PEDIDO,
    # guardado na sessão na abertura. Sem ele (ou
    # com outro), o Passport não aprova — no stub é
    # o erro nomeado, em JSON, pra prova ler sem
    # raspar HTML
    if [ "$(campo_form auth_token)" \
      != "$(campo_sessao "$sessao" auth_token)" ]; then
      erro_json 400 "ERR_OAUTH_AUTH_TOKEN"
    fi
    n=0
    [ -f "$REDE/codigos-contador" ] \
      && n=$(cat "$REDE/codigos-contador")
    n=$((n + 1))
    printf '%s\n' "$n" >"$REDE/codigos-contador"
    codigo="codigo-$n"
    printf 'dono=%s\nclient_id=%s\n' "$dono" \
      "$(campo_sessao "$sessao" client_id)" \
      >"$REDE/codigos/$codigo"
    if [ "${E2E_PIXELFED_STUB_APROVA_REDIRECT:-}" = "1" ]; then
      # a DERIVA presumida (a guarda do #97): a forma
      # do Passport padrão, 302 com o código no
      # Location — NÃO é a superfície da tag; existe
      # pra suíte provar que a dança morre nomeada
      # diante dela
      LOCATION="$(campo_sessao "$sessao" redirect_uri)?code=$codigo"
      responde 302 ''
      exit 0
    fi
    # a forma MEDIDA da tag (#97): o controlador
    # próprio do produto (OobAuthorizationController)
    # responde a aprovação OOB com 200 e o código em
    # JSON no corpo — sem redirect nenhum
    responde 200 "$(jq -n \
      --arg c "$codigo" \
      --arg s "$(campo_sessao "$sessao" state)" \
      '{code: $c, state: $s}')"
    exit 0
    ;;
  /login)
    if [ "$METODO" = "GET" ]; then
      # a página de login: o formulário do Laravel
      # embute o `_token` da sessão como campo
      # oculto. Sem sessão viva no jar, nasce uma
      # (e o cookie vai no -c), como o Laravel faz.
      sessao=$(cookie_do_jar)
      if ! sessao_viva "$sessao"; then
        sessao=$(nova_sessao)
        printf 'dono=\n' >"$REDE/sessoes/$sessao"
      fi
      tok_p=$(token_csrf_sessao "$sessao")
      grava_cookie "$sessao"
      # o action é o ABSOLUTO que o route('login')
      # da tag renderiza (medido, #95) — nunca o
      # relativo presumido
      responde 200 "$(printf '<html><body><form method="POST" action="https://tested.local/login"><input type="hidden" name="_token" value="%s"><input name="email" type="email"><input name="password" type="password"><button type="submit">Log in</button></form></body></html>' "$tok_p")"
      exit 0
    fi
    # POST: o login. Sem sessão viva (o cookie velho
    # de uma sessão regenerada, ou cookie nenhum), o
    # `_token` do formulário não casa com sessão
    # nenhuma: 419, como o Laravel responde.
    sessao=$(cookie_do_jar)
    if ! sessao_viva "$sessao" \
      || [ -z "$(campo_sessao "$sessao" token_csrf)" ] \
      || [ "$(campo_form _token)" \
        != "$(campo_sessao "$sessao" token_csrf)" ]; then
      responde 419 '<html><body><h1>419</h1><p>Page Expired</p></body></html>'
      exit 0
    fi
    email=$(campo_form email)
    senha=$(campo_form password)
    if [ -n "$email" ] && [ -f "$REDE/senhas/$email" ] \
      && [ "$(cat "$REDE/senhas/$email")" = "$senha" ]; then
      # o Laravel REGENERA o id da sessão na
      # autenticação (proteção de fixação): os dados
      # migram pra sessão nova — parâmetros OAuth,
      # dono e o `_token`, que SOBREVIVE (o
      # regenerate carrega os atributos) — e o id
      # velho MORRE aqui: quem descartar o cookie
      # desta resposta fica com uma sessão
      # inexistente na mão (a morte da dança fora
      # da disciplina -b/-c, a lição do #75 na
      # forma Laravel)
      nova=$(nova_sessao)
      sed "s/^dono=.*/dono=$email/" \
        "$REDE/sessoes/$sessao" >"$REDE/sessoes/$nova"
      rm -f "$REDE/sessoes/$sessao"
      grava_cookie "$nova"
      LOCATION=/oauth/authorize
      responde 302 ''
    else
      # senha errada: o redirect com erros do
      # Laravel, de volta pro /login (302) — a
      # dança descobre na página seguinte
      LOCATION=/login
      responde 302 ''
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
        token="token-pixelfed-$n"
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
    # a remota desconhecida é 400 "Record not found",
    # sem WebFinger nenhum — a forma medida no #99
    # (a divergência nº 2 do mapa); o knob de deriva
    # troca o corpo por outro 400, que NÃO é a forma
    # de desconhecida
    if [ -f "$REDE/contas/$handle" ] \
      && conhecida_da_instancia "$handle"; then
      responde 200 "$(conta_json "$handle" "$HOST")"
    elif [ "${E2E_PIXELFED_STUB_LOOKUP_400_DERIVA:-}" = "1" ]; then
      erro_json 400 "Invalid request"
    else
      erro_json 400 "Record not found"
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
    # POST: publica como a usuária do token, com os
    # DOIS pinos medidos do storeStatus:
    # (a) mídia ainda processando é 422, como nos
    #     outros SUTs de mídia assíncrona;
    # (b) post de TOPO sem mídia é 403 'Empty
    #     statuses are not allowed' — sem media_ids
    #     E sem in_reply_to_id, o produto aborta
    #     (a divergência nº 1 do mapa). Reply em
    #     texto passa: tem in_reply_to_id.
    # E o CW: o spoiler_text só cola com
    # sensitive=true junto; sem ele, o status nasce
    # SEM spoiler (o cw gravado é vazio).
    texto=$(printf '%s' "$DADOS" | jq -r '.status // ""')
    spoiler=$(printf '%s' "$DADOS" | jq -r '.spoiler_text // ""')
    sensivel=$(printf '%s' "$DADOS" | jq -r \
      'if .sensitive == true then "true" else "" end')
    if [ -n "$spoiler" ] && [ "$sensivel" != "true" ]; then
      spoiler=""
    fi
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
    if [ -z "$tem_midia" ] && [ -z "$resp_api" ]; then
      erro_json 403 "Empty statuses are not allowed"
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
    if [ "${E2E_PIXELFED_STUB_MIDIA_PROCESSA:-1}" = "0" ]; then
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
      if [ "${E2E_PIXELFED_STUB_MIDIA_NUNCA:-}" = "1" ]; then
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
