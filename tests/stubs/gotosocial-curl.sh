#!/usr/bin/env bash
# gotosocial-curl.sh — stub do curl que simula a API do
# GoToSocial pros testes offline do driver (drivers/gotosocial)
# e do provisionamento (servidores/gotosocial). NÃO é o
# GoToSocial: é um duplo da superfície da API, no mesmo
# padrão de prova do driver falso (ticket #4) — a federação
# de verdade só a prova viva mede (docs/gotosocial.md).
#
# O stub fala a forma de chamada que o driver e o
# provisionamento usam:
#
#   curl -sS -X <METODO> <URL> [-H 'Authorization: Bearer T']
#        [-H 'Content-Type: application/json' --data <json>]
#        [-F campo=valor | -F file=@<arq>] [-o <arq>]
#        [-w '<formato com %{http_code}>'] [-b/-c <jar>]
#
# e responde como o curl: corpo no stdout (ou no -o) e o
# formato do -w expandido no stdout, depois do corpo. Com
# -D <arq>, despeja os cabeçalhos da resposta no arquivo
# (linha de status e `location:`, quando há redirect) —
# é por ele que o provisionamento lê o código out-of-band.
#
# Mundo do stub: o diretório E2E_GTS_STUB_REDE, com EXATAMENTE
# o formato da rede do driver falso (posts/<id>.meta|.txt|.alt,
# seguidos/, curtidas/, reposts/, bloqueios/, contador) — é
# isso que deixa a suíte de contrato rodar pares mistos
# (falso × gotosocial): os dois lados enxergam a mesma rede.
# Por cima dela, o stub guarda o que é só da API: contas/
# (handle → registro), senhas/ (pro login web do
# provisionamento), apps/, codigos/ e tokens/ (do fluxo
# OAuth), midias/, sessoes/ (o estado de sessão do fluxo
# web/OAuth, do lado do servidor simulado).
#
# Convenções do mundo simulado:
# - A referência canônica de um post é a da rede falsa
#   (https://falso.local/posts/<id>): é a forma que o driver
#   falso, do outro lado da suíte, resolve — a suíte repassa
#   referências entre os lados sem traduzir.
# - O conteúdo sai renderizado como a API real devolve:
#   HTML em <p>, menção remota como link com o domínio FORA
#   do texto visível (@bia, não @bia@tested.local), hashtag
#   como link. É contra esta renderização que a normalização
#   do driver é testada.
# - Token vale pelo arquivo tokens/<token> com o handle
#   dentro; os testes semeiam os arquivos, o fluxo OAuth do
#   provisionamento os cria.
# - Conta nasce no primeiro uso autenticado do handle (e
#   pelo admin account create do stub do docker).
# - A VISTA DO DAEMON (ticket #27): conta criada pela CLI
#   com o daemon de pé está no "banco" (contas/) mas fora
#   da vista dele — o stub do docker marca a sujeira em
#   cache-sujo no create, e WebFinger e ator respondem
#   404 enquanto a marca existir (o restart, ou um up
#   fresco, a limpa no stub do docker). É a causa raiz da
#   4ª rodada do tulipa-infra#303: sem a marca, este stub
#   enxergava a conta na hora e a ordem errada do
#   provisionamento passava invisível.
# - A SESSÃO DO FLUXO OAUTH (ticket #29): o estado da
#   sessão web mora do lado do servidor (sessoes/<id>/,
#   com `params` e `dono`), como no GtS real — o jar só
#   carrega o cookie (gotosocial-probe.local=<id>). Os
#   parâmetros OAuth (redirect_uri e cia.) só são gravados
#   na sessão quando o /oauth/authorize ABRE o fluxo
#   (responde 303 pro sign_in, com set-cookie); o sign_in
#   cria sessão SEM parâmetros, e um authorize sobre
#   sessão sem parâmetros responde o 500 real do 0.22.6
#   ("key redirect_uri not found in session"). Login
#   válido responde 302 (não 200), a página de
#   consentimento não tem input nomeado nenhum (só o
#   botão Allow, como o HTML real sondado) e o POST do
#   consentimento responde 302 com o código no Location
#   (/oauth/oob?code=...). É a sondagem ao vivo da 5ª
#   rodada do tulipa-infra#303: sem esta simulação, o
#   stub aceitava a dança fora de ordem e com códigos
#   errados que o servidor real recusa.
# - O AUTHORIZED FETCH (ticket #31): o GET do documento
#   do ator (/users/<usuária>) exige HTTP Signature, como
#   o 0.22.6 real impõe pelo middleware
#   AuthenticateFederatedRequest — sem assinatura, ou com
#   assinatura que não verifica, responde 401 com o corpo
#   exato do servidor ("http request wasn't signed or
#   http signature was invalid: (verifier)"); nem o
#   Bearer da API muda isso. A assinatura aceita é a da
#   identidade-sonda da bancada: keyId
#   https://sonda.local/users/sonda#main-key, lista de
#   cabeçalhos "(request-target) host date", e a
#   verificação é CRIPTOGRÁFICA de verdade (openssl
#   contra a chave pública versionada em
#   servidores/gotosocial/sonda/chaves/sonda.pub.pem,
#   sobre a string reconstruída do pedido que chegou).
#   É a causa raiz da 6ª rodada do tulipa-infra#303: sem
#   esta simulação, o stub entregava o ator pra sonda
#   anônima e a busca sem assinatura passava invisível.
# - O LOCKED POR DESENHO (ticket #62, do mecanismo
#   identificado no #59): conta criada nasce
#   `locked=true` — no GtS 0.22.6 real, o `admin account
#   create` monta a conta sem o campo `Locked` e o modelo
#   o declara com `default:true` (a suíte do próprio GtS
#   o afirma); registro sem o campo `locked=` vale pelo
#   mesmo default medido: true. O destrave é o
#   `update_credentials` com `locked=false`, que grava o
#   campo no registro da dona do token, e o
#   `verify_credentials` devolve o campo como a API real
#   devolve. Sem esta simulação, o stub nascia com a
#   alice destravada por omissão e o provisionamento sem
#   o passo do destrave passava invisível — a rodada viva
#   pagava o Follow estacionado como FollowRequest. O
#   knob E2E_GTS_STUB_SEM_DESTRAVE=1 faz o
#   update_credentials IGNORAR o campo (o destrave que
#   não pega): é o cenário da morte nomeada da afirmação.
# - A JANELA DE BOOT (ticket #45): restart de daemon não
#   é instantâneo no mundo real — o stub do docker arma
#   boot-falhas-restantes (knob E2E_STUB_BOOT_FALHA_ATE)
#   a cada restart do gotosocial, e enquanto a marca
#   existir TODA a API responde 503; só a sonda de boot
#   (/api/v1/instance) consome a janela, uma falha por
#   sonda, e a sonda seguinte ao esgotamento confirma o
#   boot e limpa a marca. É a causa raiz do placar da
#   rodada inaugural na main 29887a7 (2 passam, 9
#   falham): sem a simulação, o stub respondia 200 na
#   primeira chamada pós-restart e o runner sem espera
#   de boot passava invisível.

set -u

REDE=${E2E_GTS_STUB_REDE:?E2E_GTS_STUB_REDE é obrigatório}
mkdir -p "$REDE/posts" "$REDE/seguidos" "$REDE/curtidas" \
  "$REDE/reposts" "$REDE/bloqueios" "$REDE/contas" \
  "$REDE/senhas" "$REDE/apps" "$REDE/codigos" "$REDE/tokens" \
  "$REDE/midias" "$REDE/sessoes"

# ----------------------------------------------------------------
# Argumentos (a forma de chamada documentada acima)
# ----------------------------------------------------------------

METODO=GET
URL=""
TOKEN=""
HDR_DATE=""
HDR_SIGNATURE=""
HDR_ACCEPT=""
DADOS=""
SAIDA=""
FORMATO=""
JAR_B=""
JAR_C=""
CABECALHOS=""
LOCATION=""
FORM_FILE=""
FORM_DESC=""
FORM_LOCKED=""
while [ $# -gt 0 ]; do
  case $1 in
    -X)
      METODO=$2
      shift 2
      ;;
    -H)
      case $2 in
        "Authorization: Bearer "*) TOKEN=${2#Authorization: Bearer } ;;
        "Date: "*) HDR_DATE=${2#Date: } ;;
        "Signature: "*) HDR_SIGNATURE=${2#Signature: } ;;
        "Accept: "*) HDR_ACCEPT=${2#Accept: } ;;
      esac
      shift 2
      ;;
    --data | --data-urlencode | -d)
      # chamadas repetidas acumulam como campos de formulário
      DADOS=${DADOS:+$DADOS&}$2
      shift 2
      ;;
    -F)
      case $2 in
        file=@*) FORM_FILE=${2#file=@} ;;
        description=*) FORM_DESC=${2#description=} ;;
        locked=*) FORM_LOCKED=${2#locked=} ;;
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
    -b)
      JAR_B=$2
      shift 2
      ;;
    -c)
      JAR_C=$2
      shift 2
      ;;
    -D)
      CABECALHOS=$2
      shift 2
      ;;
    --max-time | --connect-timeout)
      shift 2
      ;;
    --resolve | --cacert)
      # o wrapper do provisionamento (ticket #20) injeta
      # estes dois; o stub os registra pra prova conferir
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

# a URL de cada chamada também vai pro registro: é ela
# que prova a derivação da URL a partir da porta (#20)
printf 'url %s\n' "$URL" >>"$REDE/chamadas.log"
# e o Accept da chamada (ticket #43): é ele que a
# suíte confere pra saber que a busca do ator
# declarou application/activity+json
printf 'accept %s\n' "${HDR_ACCEPT:--}" >>"$REDE/chamadas.log"
# e a assinatura, quando a chamada a carrega (ticket
# #31): o keyId declarado vai pro registro — é ele que a
# prova confere pra saber que a busca do ator foi
# assinada, e com qual identidade
if [ -n "$HDR_SIGNATURE" ]; then
  printf 'assinatura keyId=%s\n' \
    "$(printf '%s' "$HDR_SIGNATURE" \
      | sed -n 's/.*keyId="\([^"]*\)".*/\1/p' | head -n 1)" \
    >>"$REDE/chamadas.log"
fi

HOST=${URL#*://}
HOST=${HOST%%/*}
CAMINHO=/${URL#*://*/}
CAMINHO=${CAMINHO%%\?*}
QUERY=""
case $URL in
  *\?*) QUERY=${URL#*\?} ;;
esac

responde() {
  # responde <codigo> <corpo>: com -D, despeja antes os
  # cabeçalhos (status e o location de $LOCATION, quando
  # o handler o fixou) — é o que o curl real faz.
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
  # erro_json <codigo> <mensagem>
  responde "$1" "$(jq -n --arg e "$2" '{error: $e}')"
  exit 0
}

# ----------------------------------------------------------------
# Authorized Fetch (ticket #31): a assinatura que o
# documento do ator exige. A identidade-sonda da bancada
# é a única signatária aceita, e a verificação é
# criptográfica de verdade — keyId, lista de cabeçalhos
# e a string de assinatura reconstruída DESTE pedido,
# conferidos com openssl contra a chave pública
# versionada da sonda. Assinatura ausente, de outra
# identidade ou que não verifica: inválida.
# ----------------------------------------------------------------

SONDA_PUB=$(cd "$(dirname "$0")/../.." && pwd)/servidores/gotosocial/sonda/chaves/sonda.pub.pem
SONDA_KEY_ID="https://sonda.local/users/sonda#main-key"

assinatura_valida() {
  [ -n "$HDR_SIGNATURE" ] && [ -n "$HDR_DATE" ] || return 1
  local keyid hdrs sig tmp rc
  keyid=$(printf '%s' "$HDR_SIGNATURE" \
    | sed -n 's/.*keyId="\([^"]*\)".*/\1/p' | head -n 1)
  hdrs=$(printf '%s' "$HDR_SIGNATURE" \
    | sed -n 's/.*headers="\([^"]*\)".*/\1/p' | head -n 1)
  sig=$(printf '%s' "$HDR_SIGNATURE" \
    | sed -n 's/.*signature="\([^"]*\)".*/\1/p' | head -n 1)
  [ "$keyid" = "$SONDA_KEY_ID" ] || return 1
  [ "$hdrs" = "(request-target) host date" ] || return 1
  [ -n "$sig" ] || return 1
  if [ ! -f "$SONDA_PUB" ]; then
    printf 'stub: chave pública da sonda não encontrada em %s\n' \
      "$SONDA_PUB" >&2
    return 1
  fi
  if ! command -v openssl >/dev/null 2>&1; then
    printf 'stub: openssl ausente — a simulação do Authorized Fetch não verifica assinatura\n' >&2
    return 1
  fi
  tmp=$(mktemp -d) || return 1
  printf '(request-target): %s %s\nhost: %s\ndate: %s' \
    "$(printf '%s' "$METODO" | tr 'A-Z' 'a-z')" \
    "$CAMINHO" "$HOST" "$HDR_DATE" >"$tmp/string"
  if ! printf '%s' "$sig" \
    | openssl base64 -d -A >"$tmp/sig.bin" 2>/dev/null; then
    rm -rf "$tmp"
    return 1
  fi
  openssl dgst -sha256 -verify "$SONDA_PUB" \
    -signature "$tmp/sig.bin" "$tmp/string" >/dev/null 2>&1
  rc=$?
  rm -rf "$tmp"
  return $rc
}

erro_assinatura() {
  # o 401 real do 0.22.6 sob Authorized Fetch, com o
  # corpo exato que a 6ª rodada do tulipa-infra#303
  # registrou (é ele que a sonda_ator antiga encarava
  # por 120s sem achar publicKey nenhuma)
  erro_json 401 "Unauthorized: http request wasn't signed or http signature was invalid: (verifier)"
}

# ----------------------------------------------------------------
# Contas e autenticação
# ----------------------------------------------------------------

registra_conta() {
  # registra_conta <handle>: cria o registro se não existe.
  # A conta nasce locked=true: é o default MEDIDO do
  # servidor real (ticket #62, mecanismo do #59).
  local handle=$1
  if [ ! -f "$REDE/contas/$handle" ]; then
    printf 'username=%s\ndomain=%s\nlocked=true\n' \
      "${handle%@*}" "${handle#*@}" \
      >"$REDE/contas/$handle"
  fi
}

conta_locked() {
  # conta_locked <handle>: o valor do campo no registro;
  # registro sem o campo (semeado à mão, ou anterior ao
  # modelo) vale pelo default medido do GtS real: true —
  # é o TestPutAccountWithBunDefaultFields deles, aqui.
  local v
  v=$(sed -n 's/^locked=//p' "$REDE/contas/$1" 2>/dev/null \
    | head -n 1)
  printf '%s' "${v:-true}"
}

handle_do_token() {
  if [ -n "$TOKEN" ] && [ -f "$REDE/tokens/$TOKEN" ]; then
    cat "$REDE/tokens/$TOKEN"
    return 0
  fi
  return 1
}

# Autentica a chamada de API: sai com o handle em QUEM.
QUEM=""
autentica() {
  QUEM=$(handle_do_token) \
    || erro_json 401 "The access token is invalid."
  registra_conta "$QUEM"
}

# ----------------------------------------------------------------
# Sessões do fluxo web/OAuth (ticket #29): o estado mora
# do lado do servidor simulado, em sessoes/<id>/ — `params`
# (a query da abertura, gravada só pelo authorize que abre
# o fluxo) e `dono` (o handle autenticado pelo sign_in).
# O jar só transporta o cookie, como no navegador.
# ----------------------------------------------------------------

sessao_do_jar() {
  # sessao_do_jar: o id de sessão nomeado no cookie do
  # jar (-b; sem -b, o -c) — vazio quando não há cookie.
  local jar=${JAR_B:-}
  [ -n "$jar" ] || jar=${JAR_C:-}
  [ -n "$jar" ] && [ -f "$jar" ] || return 0
  sed -n 's/.*gotosocial-probe\.local=\([^[:space:]]*\).*/\1/p' \
    "$jar" | head -n 1
}

nova_sessao() {
  local id="sessao-$(proximo_id)"
  mkdir -p "$REDE/sessoes/$id"
  printf '%s' "$id"
}

grava_cookie() {
  # grava_cookie <id>: o set-cookie da resposta, no jar
  # (-c) — sem -c, o cookie se perde, como no curl real.
  [ -n "$JAR_C" ] || return 0
  printf '# stub\n\tsessao\tgotosocial-probe.local=%s\n' "$1" \
    >"$JAR_C"
}

sessao_valida() {
  [ -n "$1" ] && [ -d "$REDE/sessoes/$1" ]
}

sessao_tem_params() {
  [ -f "$REDE/sessoes/$1/params" ]
}

sessao_dono() {
  cat "$REDE/sessoes/$1/dono" 2>/dev/null || true
}

erro_sessao_sem_params() {
  # o 500 real do 0.22.6 quando o authorize é chamado
  # sobre uma sessão que não nasceu na abertura dele
  erro_json 500 "Internal Server Error: key redirect_uri not found in session: If you arrived at this error during a sign in/oauth flow, please try clearing your session cookies and signing in again; if problems persist, make sure you're using the correct credentials"
}

conta_json() {
  # conta_json <handle> <host-de-quem-ve>: o acct sai sem
  # domínio pra conta local de quem vê, completo pra remota.
  local handle=$1 host=$2 user=${1%@*} dom=${1#*@} acct
  if [ "$host" = "$dom" ]; then acct=$user; else acct=$handle; fi
  jq -n \
    --arg id "acct-$handle" \
    --arg username "$user" \
    --arg acct "$acct" \
    --arg uri "https://$dom/users/$user" \
    --arg url "https://$dom/@$user" \
    --argjson locked "$(conta_locked "$handle")" \
    '{id: $id, username: $username, acct: $acct, uri: $uri,
      url: $url, display_name: $username, note: "",
      locked: $locked,
      followers_count: 0, following_count: 0, statuses_count: 0}'
}

# ----------------------------------------------------------------
# Posts (a rede compartilhada com o driver falso)
# ----------------------------------------------------------------

meta() {
  sed -n "s/^$2=//p" "$REDE/posts/$1.meta" | head -n 1
}

renderiza() {
  # renderiza <texto>: o HTML que a API devolveria — escapa,
  # linka menção (domínio fora do texto) e hashtag, paragrupa.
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
  # observavel_por <id> <handle>: o corte de bloqueio dos
  # dois sentidos, como na rede falsa.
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
  # inferir_corpus <texto> <spoiler>: casa o texto publicado
  # com o corpus da rodada (marcador já substituído) e
  # devolve o corpus_id — é o que a rede falsa grava na
  # meta, pra os dois lados resolverem pelo mesmo nome.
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
# A janela de boot pós-restart (ticket #45): o stub do
# docker arma boot-falhas-restantes=N a cada restart do
# gotosocial com o knob E2E_STUB_BOOT_FALHA_ATE — e
# daemon reiniciando não responde: TODA chamada leva
# 503 enquanto a janela durar. Quem consome a janela é
# a sonda de boot (GET /api/v1/instance): as N primeiras
# falham (e decrementam); a seguinte limpa a marca e cai
# no atendimento normal, com a API de volta. Sem sonda
# de boot, a janela nunca fecha — foi o passo 1 da
# rodada inaugural na main 29887a7: o runner voltou do
# restart conjunto sem esperar e o postar bateu no 503.
# ----------------------------------------------------------------

if [ -f "$REDE/boot-falhas-restantes" ]; then
  if [ "$CAMINHO" = "/api/v1/instance" ]; then
    restantes=$(cat "$REDE/boot-falhas-restantes")
    if [ "$restantes" -gt 0 ]; then
      printf '%s' $((restantes - 1)) \
        >"$REDE/boot-falhas-restantes"
      erro_json 503 "o daemon ainda está subindo (stub do boot)"
    fi
    rm -f "$REDE/boot-falhas-restantes"
  else
    erro_json 503 "o daemon ainda está subindo (stub do boot)"
  fi
fi

# ----------------------------------------------------------------
# Superfície pública (sem token)
# ----------------------------------------------------------------

case $CAMINHO in
  /api/v1/instance)
    responde 200 '{}'
    exit 0
    ;;
  /.well-known/webfinger)
    handle=${QUERY#*resource=acct:}
    handle=${handle%%&*}
    # decodifica o %40 do acct, se veio codificado
    handle=${handle//\%40/@}
    # com o cache do daemon sujo (conta criada pela CLI
    # por fora dele, ticket #27), nem a conta que está no
    # banco aparece: é o 404 da rodada real
    if [ -f "$REDE/contas/$handle" ] \
      && [ ! -f "$REDE/cache-sujo" ]; then
      responde 200 "$(jq -n --arg s "acct:$handle" \
        '{subject: $s, links: []}')"
    else
      erro_json 404 "Record not found"
    fi
    exit 0
    ;;
  /users/*)
    user=${CAMINHO#/users/}
    # acha a conta pelo username em qualquer domínio do mundo
    achou=""
    for c in "$REDE/contas"/*; do
      [ -f "$c" ] || continue
      h=$(basename "$c")
      if [ "${h%@*}" = "$user" ]; then
        achou=$h
        break
      fi
    done
    # a mesma vista do daemon do WebFinger (ticket #27):
    # cache sujo, ator invisível
    [ -f "$REDE/cache-sujo" ] && achou=""
    if [ -n "$achou" ]; then
      # Authorized Fetch (ticket #31): com a conta
      # visível, o documento do ator só sai pra busca
      # ASSINADA e verificada — sem assinatura válida, o
      # 401 real do 0.22.6, como na 6ª rodada
      assinatura_valida || erro_assinatura
      dom=${achou#*@}
      responde 200 "$(jq -n \
        --arg id "https://$dom/users/$user" \
        --arg user "$user" \
        --arg pk "https://$dom/users/$user#main-key" \
        '{id: $id, type: "Person", preferredUsername: $user,
          publicKey: {id: $pk, type: "Key",
            publicKeyPem: "-----BEGIN PUBLIC KEY-----\nSTUB\n-----END PUBLIC KEY-----"}}')"
    else
      erro_json 404 "Record not found"
    fi
    exit 0
    ;;
  /api/v1/apps)
    if [ "$METODO" = "POST" ]; then
      n=$(proximo_id)
      cid="app-$n"
      printf 'segredo\n' >"$REDE/apps/$cid"
      responde 200 "$(jq -n --arg id "$n" --arg cid "$cid" \
        '{id: $id, name: "bancada-e2e", client_id: $cid,
          client_secret: "segredo", redirect_uri: "urn:ietf:wg:oauth:2.0:oob",
          vapid_key: ""}')"
      exit 0
    fi
    ;;
  /auth/sign_in)
    if [ "$METODO" = "GET" ]; then
      responde 200 '<html><body><form method="post" action="/auth/sign_in"><input name="username"><input name="password" type="password"></form></body></html>'
      exit 0
    fi
    # POST: username é o email, que nesta bancada é o handle
    email=$(printf '%s' "$DADOS" | tr '&' '\n' | sed -n 's/^username=//p')
    senha=$(printf '%s' "$DADOS" | tr '&' '\n' | sed -n 's/^password=//p')
    if [ -f "$REDE/senhas/$email" ] \
      && [ "$(cat "$REDE/senhas/$email")" = "$senha" ]; then
      # login válido responde 302 pro authorize, como o
      # 0.22.6 real (ticket #29) — e autentica a sessão do
      # cookie; sem cookie, nasce uma sessão NOVA, sem os
      # parâmetros OAuth: é a sessão que faz o authorize
      # tardio devolver 500
      sessao=$(sessao_do_jar)
      if ! sessao_valida "$sessao"; then
        sessao=$(nova_sessao)
      fi
      printf '%s\n' "$email" >"$REDE/sessoes/$sessao/dono"
      grava_cookie "$sessao"
      LOCATION=/oauth/authorize
      responde 302 ''
    else
      responde 401 '<html><body>credencial recusada</body></html>'
    fi
    exit 0
    ;;
  /oauth/authorize)
    sessao=$(sessao_do_jar)
    if [ "$METODO" = "GET" ]; then
      case $QUERY in
        *client_id=*)
          # chamada com parâmetros: é a ABERTURA do fluxo
          # só quando ainda não há sessão — quem grava os
          # parâmetros na sessão é ela (responde 303 pro
          # sign_in, com o set-cookie). Com sessão viva, o
          # servidor lê os parâmetros DELA, não da URL:
          # cair aqui com a sessão nascida no sign_in é o
          # 500 da rodada real (ticket #29)
          if ! sessao_valida "$sessao"; then
            sessao=$(nova_sessao)
            printf '%s\n' "$QUERY" >"$REDE/sessoes/$sessao/params"
            grava_cookie "$sessao"
            LOCATION=/auth/sign_in
            responde 303 ''
            exit 0
          fi
          ;;
      esac
      # leitura do consentimento: quem manda é a sessão
      if ! sessao_valida "$sessao"; then
        LOCATION=/auth/sign_in
        responde 303 ''
        exit 0
      fi
      sessao_tem_params "$sessao" || erro_sessao_sem_params
      dono=$(sessao_dono "$sessao")
      if [ -z "$dono" ]; then
        LOCATION=/auth/sign_in
        responde 303 ''
        exit 0
      fi
      # a página real do 0.22.6: só o botão de aprovação,
      # NENHUM input nomeado (HTML sondado ao vivo na 5ª
      # rodada do tulipa-infra#303)
      responde 200 "$(printf '<html><body><form action="/oauth/authorize" method="POST"><p>Hi <b>%s</b>!</p><p>Application <b>bancada-e2e</b> would like to perform actions on your behalf, with scope <em>read write</em>.</p><p>To continue, the application will redirect to: <code>urn:ietf:wg:oauth:2.0:oob</code></p><button type="submit" class="btn btn-success">Allow</button></form></body></html>' "${dono%@*}")"
      exit 0
    fi
    # POST do consentimento (corpo vazio): emite o código
    # e responde 302 com ele no Location — o corpo vai
    # vazio, como o servidor real (ticket #29)
    if ! sessao_valida "$sessao"; then
      LOCATION=/auth/sign_in
      responde 303 ''
      exit 0
    fi
    sessao_tem_params "$sessao" || erro_sessao_sem_params
    dono=$(sessao_dono "$sessao")
    if [ -z "$dono" ]; then
      LOCATION=/auth/sign_in
      responde 303 ''
      exit 0
    fi
    codigo="codigo-$(proximo_id)"
    printf '%s\n' "$dono" >"$REDE/codigos/$codigo"
    LOCATION="/oauth/oob?code=$codigo"
    responde 302 ''
    exit 0
    ;;
  /oauth/oob)
    # a página humana do redirect do consentimento:
    # mostra o código a quem segue o Location
    codigo=$(printf '%s' "$QUERY" | tr '&' '\n' | sed -n 's/^code=//p')
    if [ -n "$codigo" ] && [ -f "$REDE/codigos/$codigo" ]; then
      responde 200 "$(printf '<html><body><p>Here is your out-of-band token</p><code>%s</code></body></html>' "$codigo")"
    else
      erro_json 400 "invalid code"
    fi
    exit 0
    ;;
  /oauth/token)
    codigo=$(printf '%s' "$DADOS" | tr '&' '\n' | sed -n 's/^code=//p')
    if [ -n "$codigo" ] && [ -f "$REDE/codigos/$codigo" ]; then
      dono=$(cat "$REDE/codigos/$codigo")
      token="token-$(proximo_id)"
      printf '%s\n' "$dono" >"$REDE/tokens/$token"
      responde 200 "$(jq -n --arg t "$token" \
        '{access_token: $t, token_type: "Bearer",
          scope: "read write", created_at: 0}')"
    else
      erro_json 400 "invalid_grant"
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
    if [ -f "$REDE/contas/$handle" ]; then
      responde 200 "$(conta_json "$handle" "$HOST")"
    else
      erro_json 404 "Record not found"
    fi
    ;;
  /api/v1/accounts/update_credentials)
    if [ -n "$FORM_LOCKED" ]; then
      # o destrave (ou o trave) chega como campo do
      # formulário e grava no registro da dona do token —
      # salvo sob o knob do cenário em que ele não pega
      # (ticket #62): aí o campo é ignorado em silêncio,
      # como um destrave que o servidor não aplicou
      printf 'update_credentials locked=%s\n' "$FORM_LOCKED" \
        >>"$REDE/chamadas.log"
      if [ "${E2E_GTS_STUB_SEM_DESTRAVE:-}" != "1" ]; then
        registra_conta "$QUEM"
        if grep -q '^locked=' "$REDE/contas/$QUEM"; then
          sed -i "s/^locked=.*/locked=$FORM_LOCKED/" \
            "$REDE/contas/$QUEM"
        else
          printf 'locked=%s\n' "$FORM_LOCKED" \
            >>"$REDE/contas/$QUEM"
        fi
      fi
    fi
    responde 200 "$(conta_json "$QUEM" "$HOST")"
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
      # o inReplyTo do protocolo é a referência
      # CANÔNICA do alvo: a que a meta dele
      # carrega, quando carrega (o objeto de fora
      # nasce com a referência da instância dele);
      # sem ela, a forma desta rede. Gravar uma
      # URL sintetizada aqui penduraria a resposta
      # num endereço que não é o do post
      # respondido (medido na trilha de grupo do
      # Lemmy, ticket #132)
      resp_ref=$(meta "$resp_api" ref)
      [ -n "$resp_ref" ] \
        || resp_ref="https://falso.local/posts/$resp_api"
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
    id="midia-$(proximo_id)"
    printf '%s\n' "$FORM_DESC" >"$REDE/midias/$id"
    responde 200 "$(jq -n --arg id "$id" \
      --arg url "https://$HOST/files/$id.png" \
      --arg desc "$FORM_DESC" \
      '{id: $id, type: "image", url: $url, description: $desc}')"
    ;;
  /api/v1/media/*)
    id=${CAMINHO#/api/v1/media/}
    if [ -f "$REDE/midias/$id" ]; then
      responde 200 "$(jq -n --arg id "$id" \
        --arg url "https://$HOST/files/$id.png" \
        --arg desc "$(cat "$REDE/midias/$id")" \
        '{id: $id, type: "image", url: $url, description: $desc}')"
    else
      erro_json 404 "Record not found"
    fi
    ;;
  /api/v2/search)
    q=$(printf '%s' "$QUERY" | tr '&' '\n' | sed -n 's/^q=//p')
    q=${q//\%3A/:}
    q=${q//\%2F//}
    achou='[]'
    # a busca com resolução acha o objeto pela
    # referência CANÔNICA dele: a forma da rede
    # falsa pros itens sem referência própria
    # gravada, e a referência da instância de
    # origem pros que nasceram com ela (o resolve
    # do produto busca o objeto pelo id canônico,
    # qualquer que seja a forma — medido na trilha
    # de grupo do Lemmy, ticket #132, cuja
    # referência de comentário é a do produto,
    # https://tested.local/comment/<id>)
    for meta_arq in "$REDE/posts"/*.meta; do
      [ -e "$meta_arq" ] || continue
      id=${meta_arq##*/}
      id=${id%.meta}
      ref_item=$(meta "$id" ref)
      [ -n "$ref_item" ] \
        || ref_item="https://falso.local/posts/$id"
      [ "$ref_item" = "$q" ] || continue
      if observavel_por "$id" "$QUEM" \
        && sj=$(status_json "$id" "$HOST"); then
        achou=$(jq -n --argjson s "$sj" '[$s]')
      fi
      break
    done
    responde 200 "$(jq -n --argjson st "$achou" \
      '{accounts: [], statuses: $st, hashtags: []}')"
    ;;
  *)
    erro_json 404 "Record not found"
    ;;
esac
exit 0
