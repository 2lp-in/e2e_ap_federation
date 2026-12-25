#!/usr/bin/env bash
# driver.sh — driver do Pixelfed: implementa o contrato
# de driver (SPEC-001, seção «Contrato de driver», ticket
# #4) contra a API do Pixelfed, sempre pela API, nunca
# por clique em UI. O Pixelfed é SUT desta bancada
# (tested server). O desenho da peça é
# docs/pixelfed.md (tickets #8/#82); o mapa da
# superfície real está no ticket #8 (comentário
# 25637), medido na fonte da tag v0.15.2.
#
# Contexto do contrato (garantido por quem chama — o runner,
# ou a suíte via as funções de lado):
#   E2E_RUN_ID    id da rodada; substitui o marcador
#                 {{run_id}} do corpus na publicação.
#   E2E_USUARIA   handle da usuária padrão deste lado.
#   E2E_PAR       handle da usuária padrão do outro lado.
#   E2E_CORPUS_DIR caminho do corpus versionado; sem ele,
#                 vale o corpus/ deste repo.
#
# Configuração própria deste driver (do chamador, nunca
# valor em arquivo versionado — ver env.example ao lado):
#   E2E_PIXELFED_URL    base da instância (https://tested.local
#                  como SUT, https://probe.local como
#                  contraparte). É saída do provisionamento
#                  e NÃO tem padrão: sem ela, toda operação
#                  que fala com o software é
#                  ERR_DRIVER_INTERFACE nomeado — presumir
#                  tested.local em silêncio esconderia a
#                  fiação errada justamente na rodada de
#                  papéis trocados.
#   E2E_PIXELFED_TOKEN  access token da usuária padrão (o
#                  provisionamento o obtém pela dança
#                  app + authorization code e grava no .env
#                  da rodada). Sem ele, toda operação que
#                  fala com o software é
#                  ERR_DRIVER_INTERFACE: é erro de quem
#                  chamou, não do software.
#   E2E_PIXELFED_CURL   o comando HTTP (padrão curl). É a costura
#                  por onde os testes offline injetam o stub
#                  da API (tests/stubs/pixelfed-curl.sh).
#   E2E_PIXELFED_ESTADO diretório de estado local do driver
#                  (padrão: um por rodada em
#                  ${TMPDIR:-/tmp}, nomeado pelo
#                  E2E_RUN_ID). Guarda os posts que este
#                  lado publicou ou recebeu (id, referência,
#                  corpus, autor, apagado) e os bloqueios
#                  que fez: é a memória que `deletar`
#                  idempotente e `sumiu?` sobre post
#                  conhecido exigem — quem confirma o fato
#                  é sempre a API, o estado só diz quais
#                  posts são conhecidos.
#   E2E_PIXELFED_TIMEOUT_HTTP segundos por chamada HTTP
#                  (padrão 30).
#
# JSON é lido com jq, ferramenta da camada shell; sem ele
# o driver erra ERR_DRIVER_INTERFACE na primeira chamada
# que precisa falar com o software — não improvisa parser.
#
# Precisões do software real (docs/pixelfed.md):
# - A DECLARAÇÃO É DE 12 OPERAÇÕES: `postar` NÃO é
#   declarado (a divergência nº 1 do mapa do #8,
#   julgada no ticket #82, comentário 25665): o
#   storeStatus da API v1 recusa post de topo sem
#   mídia com 403 'Empty statuses are not allowed'
#   — P1, P2 e P4 como post de topo não têm
#   superfície, e declarar a operação pelo P3 (o
#   item que passa) seria declarar pelo item, que o
#   contrato não conhece. Fora da declaração, o
#   driver responde `postar` com
#   ERR_DRIVER_NAO_SUPORTADO nomeado. A publicação
#   deste driver é o `responder`: reply em texto é
#   superfície plena, e é nele que a mídia mora.
# - O CW só cola com `sensitive=true` junto do
#   `spoiler_text` (medido no mapa): sem o
#   sensitive, o produto descarta o spoiler. A
#   publicação manda os dois sempre que o item tem
#   CW.
# - A referência de um post é o `uri` da API, não o
#   `url` de leitura. (A divergência nº 4 do mapa:
#   em setembro a `uri` AP vinha sobrescrita pela
#   URL web — o driver trabalha com os ids da API e
#   nunca parseia a `uri`; a re-medição é da rodada
#   viva.)
# - Conteúdo volta como HTML: a comparação com o corpus
#   normaliza os dois lados (sem tags, entidades
#   desescapadas, domínio das menções fora — a renderização
#   da API apresenta menção remota como @usuária, sem o
#   domínio; o objeto AP carrega a menção inteira).
# - `acct` de conta local vem sem domínio; as observações
#   imprimem o handle completo, com o domínio da usuária.
# - O `accounts/lookup` NÃO resolve handle remoto (a
#   divergência nº 2 do mapa do #8, o mesmo fato do
#   archelon no #55): só enxerga conta já conhecida
#   desta instância. Quem resolve é a busca v2 com
#   resolve=true (o WebFinger mora nela) —
#   `conta_id_de` tenta o lookup e, na desconhecida,
#   resolve pela busca, casando o handle completo.
#   A forma da desconhecida neste produto é a medida
#   no #99 (fonte da tag, `accountLookupById`):
#   **400 com {"error":"Record not found"}** — não o
#   404 dos outros produtos, que o driver presumia
#   até a tentativa 6 da rodada viva morrer nisso.
#   Os 404 do método pressupõem perfil existente;
#   400 com outro corpo é erro nomeado, sem fallback.
# - `seguidoras`/`seguindo` são lidos DAS LISTAS
#   (followers/following), nunca dos contadores do
#   perfil: a divergência nº 3 do mapa (o recálculo
#   de contadores ignorava o alvo remoto, registro
#   de setembro) não contamina a leitura.
# - A mídia é ASSÍNCRONA (o processamento é fila do
#   Horizon): o upload pela v2 nasce processando
#   (202, `url: null`) e a prontidão aparece em
#   GET /api/v1/media/<id> — 206 enquanto processa,
#   200 com `url` quando pronta. Arquivo pequeno pode
#   nascer pronto (200 com `url` já no upload): aí não
#   há espera nenhuma. A espera é a nomeada
#   PIXELFED_MIDIA, sobre a rota que existe; postar
#   com mídia em processamento é recusado pelo
#   servidor (422), então o driver nunca posta antes
#   da prontidão afirmada — e a espera que estoura
#   morre ERR_ESPERA_PIXELFED_MIDIA, sem postar.
# - O `recebeu?` de um item do corpus é pela TIMELINE
#   HOME: é ela que diz o que chegou a esta conta
#   (post de quem não se segue não está na home;
#   bloqueio corta nos dois sentidos). A resolução de
#   alvos (responder, curtir, repostar) é outra coisa:
#   estado local, as postagens da conta do par (as
#   cópias que esta instância guarda) e, pras
#   referências, a busca com resolve pela URL.
# - O formato da URI de post próprio NÃO é presumido:
#   referência desconhecida resolve pelo estado local
#   ou pela busca com resolve, nunca por recorte de
#   caminho.

set -u

RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
USUARIA=${E2E_USUARIA:-}
PAR=${E2E_PAR:-}
RUN_ID=${E2E_RUN_ID:-sem-run-id}
CORPUS_DIR=${E2E_CORPUS_DIR:-$RAIZ/corpus}
URL=${E2E_PIXELFED_URL:-}
URL=${URL%/}
TOKEN=${E2E_PIXELFED_TOKEN:-}
CURL=${E2E_PIXELFED_CURL:-curl}
ESTADO=${E2E_PIXELFED_ESTADO:-${TMPDIR:-/tmp}/e2e-pixelfed-$RUN_ID}
DOMINIO_PROPRIO=${USUARIA#*@}

erro() {
  printf '%s: %s\n' "$1" "$2" >&2
  exit 2
}

if [ -z "$USUARIA" ] || [ -z "$PAR" ]; then
  erro ERR_DRIVER_INTERFACE "contexto ausente: E2E_USUARIA e E2E_PAR são garantidos por quem chama"
fi

mkdir -p "$ESTADO"
POSTS_TSV=$ESTADO/posts.tsv
BLOQUEIOS_TXT=$ESTADO/bloqueios.txt
touch "$POSTS_TSV" "$BLOQUEIOS_TXT"

# A régua de comparação de conteúdo e as esperas
# nomeadas são da lib do instrumento (uma só, pra
# driver e provisionamento não divergirem).
# shellcheck source=../../lib/texto.sh
. "$RAIZ/lib/texto.sh"
# shellcheck source=../../lib/esperar.sh
. "$RAIZ/lib/esperar.sh"

# ----------------------------------------------------------------
# HTTP e JSON
# ----------------------------------------------------------------

HTTP_COD=""
HTTP_CORPO=""

http() {
  # http <metodo> <caminho> [corpo-json]: preenche
  # HTTP_COD e HTTP_CORPO. Transporte que falha é
  # ERR_DRIVER_SEM_RESPOSTA, aqui mesmo.
  local metodo=$1 caminho=$2 corpo=${3:-}
  command -v jq >/dev/null 2>&1 \
    || erro ERR_DRIVER_INTERFACE "jq ausente: o driver lê JSON com jq (docs/pixelfed.md)"
  local args=(-sS --max-time "${E2E_PIXELFED_TIMEOUT_HTTP:-30}"
    -X "$metodo" "$URL$caminho" -w $'\n%{http_code}')
  if [ -n "$TOKEN" ]; then
    args+=(-H "Authorization: Bearer $TOKEN")
  fi
  if [ -n "$corpo" ]; then
    args+=(-H 'Content-Type: application/json' --data "$corpo")
  fi
  local resp
  resp=$("$CURL" "${args[@]}") \
    || erro ERR_DRIVER_SEM_RESPOSTA "transporte falhou em $metodo $caminho"
  HTTP_COD=${resp##*$'\n'}
  HTTP_CORPO=${resp%$'\n'*}
}

trata_cod() {
  # trata_cod: o código da última chamada tem que ser 2xx;
  # 401/403 é autenticação, o resto é estado.
  case $HTTP_COD in
    2*) return 0 ;;
    401 | 403)
      erro ERR_DRIVER_AUTENTICACAO "credencial recusada (HTTP $HTTP_COD)"
      ;;
    *)
      erro ERR_DRIVER_ESTADO "HTTP $HTTP_COD: $(printf '%s' "$HTTP_CORPO" | head -c 200)"
      ;;
  esac
}

trata_cod_alvo() {
  # trata_cod_alvo: como trata_cod, mas 404 é alvo sem post
  # correspondente — é a resolução que chama.
  case $HTTP_COD in
    2*) return 0 ;;
    404)
      erro ERR_DRIVER_ALVO "sem post correspondente (HTTP 404)"
      ;;
    401 | 403)
      erro ERR_DRIVER_AUTENTICACAO "credencial recusada (HTTP $HTTP_COD)"
      ;;
    *)
      erro ERR_DRIVER_ESTADO "HTTP $HTTP_COD: $(printf '%s' "$HTTP_CORPO" | head -c 200)"
      ;;
  esac
}

jq_r() {
  # jq_r <filtro>: lê o filtro do HTTP_CORPO.
  printf '%s' "$HTTP_CORPO" | jq -r "$1" 2>/dev/null || true
}

exige_config() {
  if [ -z "$URL" ]; then
    erro ERR_DRIVER_INTERFACE "E2E_PIXELFED_URL não definida (rode pelo provisionamento)"
  fi
  if [ -z "$TOKEN" ]; then
    erro ERR_DRIVER_INTERFACE "configuração ausente: E2E_PIXELFED_TOKEN (ver env.example deste driver)"
  fi
}

# ----------------------------------------------------------------
# Estado local do driver
# ----------------------------------------------------------------
# posts.tsv: id <TAB> referência <TAB> corpus <TAB> autor
# <TAB> apagado(0|1), uma linha por post conhecido.

estado_registra() {
  # estado_registra <id> <ref> <corpus> <autor> <apagado>
  local id=$1
  awk -F '\t' -v id="$id" '$1 != id' "$POSTS_TSV" >"$POSTS_TSV.tmp"
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" \
    >>"$POSTS_TSV.tmp"
  mv "$POSTS_TSV.tmp" "$POSTS_TSV"
}

estado_por_id() {
  awk -F '\t' -v id="$1" '$1 == id {linha = $0} END {print linha}' \
    "$POSTS_TSV"
}

estado_por_ref() {
  awk -F '\t' -v ref="$1" '$2 == ref {linha = $0} END {print linha}' \
    "$POSTS_TSV"
}

estado_por_corpus() {
  # estado_por_corpus <autor> <corpus>: o post conhecido
  # mais recente daquele autor com aquele corpus.
  awk -F '\t' -v a="$1" -v c="$2" \
    '$4 == a && $3 == c {linha = $0} END {print linha}' "$POSTS_TSV"
}

estado_campo() {
  # estado_campo <linha> <n>: o campo n da linha de estado.
  printf '%s' "$1" | cut -f "$2"
}

bloqueado_por_nos() {
  grep -qxF "$1" "$BLOQUEIOS_TXT"
}

# ----------------------------------------------------------------
# Corpus
# ----------------------------------------------------------------

corpus_formado() {
  case $1 in
    P[0-9]*)
      case ${1#P} in
        *[!0-9]*) return 1 ;;
        *) return 0 ;;
      esac
      ;;
    *) return 1 ;;
  esac
}

corpus_arquivo() {
  local arq=$CORPUS_DIR/$1.txt
  if [ -f "$arq" ] && [ -r "$arq" ]; then
    printf '%s\n' "$arq"
    return 0
  fi
  return 1
}

CORPUS_CW=""
CORPUS_CORPO=""
corpus_partes() {
  # corpus_partes <id>: separa o item em CORPUS_CW (o aviso
  # do P4, "" nos demais) e CORPUS_CORPO (o texto publicável,
  # com o marcador da rodada já substituído) — a mesma
  # leitura que o driver falso faz.
  local arquivo primeira
  arquivo=$(corpus_arquivo "$1") \
    || erro ERR_DRIVER_CORPUS "item $1 ilegível em $CORPUS_DIR"
  primeira=$(head -n 1 "$arquivo")
  CORPUS_CW=""
  case $primeira in
    "CW: "*)
      CORPUS_CW=${primeira#CW: }
      if [ -z "$(sed -n '2p' "$arquivo")" ]; then
        CORPUS_CORPO=$(tail -n +3 "$arquivo")
      else
        CORPUS_CORPO=$(tail -n +2 "$arquivo")
      fi
      ;;
    *)
      CORPUS_CORPO=$(cat "$arquivo")
      ;;
  esac
  CORPUS_CORPO=${CORPUS_CORPO//\{\{run_id\}\}/$RUN_ID}
}

# ----------------------------------------------------------------
# Contas e resolução de posts
# ----------------------------------------------------------------

CONTA_ID=""
minha_conta_id() {
  if [ -z "$CONTA_ID" ]; then
    http GET /api/v1/accounts/verify_credentials
    trata_cod
    CONTA_ID=$(jq_r '.id // ""')
    if [ -z "$CONTA_ID" ]; then
      erro ERR_DRIVER_ESTADO "verify_credentials sem id"
    fi
  fi
  printf '%s\n' "$CONTA_ID"
}

conta_id_de() {
  # conta_id_de <handle>: imprime o id da conta; sai 1 se a
  # conta não existe nesta instância. É o ÚNICO ponto de
  # resolução de conta por handle do driver — seguir,
  # bloquear e a resolução do par pras observações e
  # reações passam por ele.
  #
  # O lookup da API só enxerga conta já CONHECIDA (fato
  # do mapa do #8, a divergência nº 2 — o mesmo do
  # archelon no #55: o handler é busca no banco local,
  # sem WebFinger). Quem resolve
  # o handle remoto é a BUSCA com resolve=true (com
  # resolve e handle exato, ela resolve por WebFinger e
  # devolve a conta resolvida). Então: lookup primeiro
  # (a conhecida, barato); na desconhecida, a busca
  # resolve — e a conta que volta tem que casar pelo
  # handle completo, nunca a primeira da lista.
  #
  # A desconhecida, neste produto, é a forma medida
  # no #99: HTTP 400 com {"error":"Record not found"}
  # (todos os ramos de "não achou" do
  # accountLookupById; os 404 do método pressupõem o
  # perfil existente, e a validação do acct é 422).
  # Só código+corpo nessa forma caem pra busca:
  # qualquer outro código/corpo é o erro nomeado do
  # trata_cod — 400 genérico não é desconhecida.
  local enc id linha acct dom
  enc=$(jq -rn --arg v "$1" '$v | @uri')
  http GET "/api/v1/accounts/lookup?acct=$enc"
  if [ "$HTTP_COD" = "400" ] \
    && [ "$(jq_r '.error // ""')" = "Record not found" ]; then
    : # a desconhecida, na forma medida: cai pra busca
  else
    trata_cod
    id=$(jq_r '.id // ""')
    if [ -n "$id" ]; then
      printf '%s\n' "$id"
      return 0
    fi
  fi
  http GET "/api/v2/search?q=$enc&type=accounts&resolve=true"
  trata_cod
  while IFS= read -r linha; do
    [ -n "$linha" ] || continue
    acct=$(printf '%s' "$linha" | jq -r '.acct // ""')
    case $acct in
      *@*) ;;
      *)
        dom=$(printf '%s' "$linha" | jq -r '.uri // ""')
        dom=${dom#*://}
        dom=${dom%%/*}
        acct="$acct@$dom"
        ;;
    esac
    if [ "$acct" = "$1" ]; then
      id=$(printf '%s' "$linha" | jq -r '.id // ""')
      if [ -n "$id" ]; then
        printf '%s\n' "$id"
        return 0
      fi
    fi
  done <<EOF
$(printf '%s' "$HTTP_CORPO" | jq -c '.accounts[]' 2>/dev/null)
EOF
  return 1
}

handle_de_status() {
  # handle_de_status: o handle completo do autor do status
  # em HTTP_CORPO (acct local ganha o domínio da URI).
  local acct dom
  acct=$(jq_r '.account.acct // ""')
  case $acct in
    *@*) printf '%s\n' "$acct" ;;
    *)
      dom=$(jq_r '.account.uri // ""')
      dom=${dom#*://}
      dom=${dom%%/*}
      printf '%s@%s\n' "$acct" "$dom"
      ;;
  esac
}

handle_de_linha() {
  # handle_de_linha <status-json>: como handle_de_status,
  # mas sobre uma linha de status solta (a da home e a
  # das postagens da conta).
  local acct dom
  acct=$(printf '%s' "$1" | jq -r '.account.acct // ""')
  case $acct in
    *@*) printf '%s\n' "$acct" ;;
    *)
      dom=$(printf '%s' "$1" | jq -r '.account.uri // ""')
      dom=${dom#*://}
      dom=${dom%%/*}
      printf '%s@%s\n' "$acct" "$dom"
      ;;
  esac
}

acha_por_conteudo() {
  # acha_por_conteudo <conta_id> <corpus_id>: procura, nas
  # postagens da conta, o post cujo conteúdo normalizado é
  # o do corpus (e o CW, quando o item tem). Imprime
  # "<id><TAB><referência>"; sai 1 sem post correspondente.
  local conta=$1 corpus=$2
  corpus_partes "$corpus"
  local esperado
  esperado=$(printf '%s' "$CORPUS_CORPO" | normaliza_texto)
  http GET "/api/v1/accounts/$conta/statuses?limit=40"
  if [ "$HTTP_COD" = "404" ]; then
    return 1
  fi
  trata_cod
  local linha id uri conteudo spoiler norm
  while IFS= read -r linha; do
    [ -n "$linha" ] || continue
    conteudo=$(printf '%s' "$linha" | jq -r '.content // ""')
    spoiler=$(printf '%s' "$linha" | jq -r '.spoiler_text // ""')
    if [ -n "$CORPUS_CW" ] && [ "$spoiler" != "$CORPUS_CW" ]; then
      continue
    fi
    norm=$(printf '%s' "$conteudo" | normaliza_texto)
    if [ "$norm" = "$esperado" ]; then
      id=$(printf '%s' "$linha" | jq -r '.id')
      uri=$(printf '%s' "$linha" | jq -r '.uri // .url // ""')
      printf '%s\t%s\n' "$id" "$uri"
      return 0
    fi
  done <<EOF
$(printf '%s' "$HTTP_CORPO" | jq -c '.[]' 2>/dev/null)
EOF
  return 1
}

acha_na_home() {
  # acha_na_home <corpus_id>: procura, na TIMELINE HOME
  # desta conta, o post DO PAR cujo conteúdo normalizado
  # é o do corpus (e o CW, quando o item tem). É a
  # observação do Pixelfed: a home é o que chegou —
  # quem não é seguido não aparece, bloqueio corta.
  # Imprime "<id><TAB><referência>"; sai 1 sem post
  # correspondente.
  local corpus=$1
  corpus_partes "$corpus"
  local esperado
  esperado=$(printf '%s' "$CORPUS_CORPO" | normaliza_texto)
  http GET "/api/v1/timelines/home?limit=40"
  trata_cod
  local linha id uri conteudo spoiler norm autor
  while IFS= read -r linha; do
    [ -n "$linha" ] || continue
    autor=$(handle_de_linha "$linha")
    [ "$autor" = "$PAR" ] || continue
    conteudo=$(printf '%s' "$linha" | jq -r '.content // ""')
    spoiler=$(printf '%s' "$linha" | jq -r '.spoiler_text // ""')
    if [ -n "$CORPUS_CW" ] && [ "$spoiler" != "$CORPUS_CW" ]; then
      continue
    fi
    norm=$(printf '%s' "$conteudo" | normaliza_texto)
    if [ "$norm" = "$esperado" ]; then
      id=$(printf '%s' "$linha" | jq -r '.id')
      uri=$(printf '%s' "$linha" | jq -r '.uri // .url // ""')
      printf '%s\t%s\n' "$id" "$uri"
      return 0
    fi
  done <<EOF
$(printf '%s' "$HTTP_CORPO" | jq -c '.[]' 2>/dev/null)
EOF
  return 1
}

resolve_proprio() {
  # resolve_proprio <corpus>: o id do post próprio com
  # aquele corpus — estado primeiro, postagens depois.
  # Sai 1 sem post correspondente.
  local linha id achado conta
  linha=$(estado_por_corpus "$USUARIA" "$1")
  if [ -n "$linha" ] && [ "$(estado_campo "$linha" 5)" != "1" ]; then
    estado_campo "$linha" 1
    return 0
  fi
  conta=$(minha_conta_id)
  achado=$(acha_por_conteudo "$conta" "$1") || return 1
  id=${achado%%	*}
  estado_registra "$id" "${achado#*	}" "$1" "$USUARIA" 0
  printf '%s\n' "$id"
}

resolve_par() {
  # resolve_par <corpus>: o id do post do par com aquele
  # corpus, na visão desta instância.
  local linha id achado conta
  linha=$(estado_por_corpus "$PAR" "$1")
  if [ -n "$linha" ] && [ "$(estado_campo "$linha" 5)" != "1" ]; then
    estado_campo "$linha" 1
    return 0
  fi
  conta=$(conta_id_de "$PAR") || return 1
  achado=$(acha_por_conteudo "$conta" "$1") || return 1
  id=${achado%%	*}
  estado_registra "$id" "${achado#*	}" "$1" "$PAR" 0
  printf '%s\n' "$id"
}

resolve_referencia() {
  # resolve_referencia <referência>: o id local do post da
  # referência — estado ou busca com resolução pela URL
  # (a receita do mapa: é a busca que resolve a URL
  # remota pro id local). Sai 1 sem post correspondente.
  local ref=$1 linha id enc achado autor
  linha=$(estado_por_ref "$ref")
  if [ -n "$linha" ]; then
    estado_campo "$linha" 1
    return 0
  fi
  enc=$(jq -rn --arg v "$ref" '$v | @uri')
  http GET "/api/v2/search?q=$enc&type=statuses&resolve=true"
  trata_cod
  achado=$(jq_r '.statuses[0].id // ""')
  if [ -z "$achado" ] || [ "$achado" = "null" ]; then
    return 1
  fi
  autor=$(jq_r '.statuses[0].account.acct // ""')
  case $autor in
    *@*) ;;
    *)
      local dom
      dom=$(jq_r '.statuses[0].account.uri // ""')
      dom=${dom#*://}
      dom=${dom%%/*}
      autor="$autor@$dom"
      ;;
  esac
  estado_registra "$achado" "$ref" "" "$autor" 0
  printf '%s\n' "$achado"
}

resolve_alvo() {
  # resolve_alvo <alvo> <par|proprio>: imprime o id do post
  # alvo de uma ação ou contagem; alvo sem post
  # correspondente é ERR_DRIVER_ALVO, alvo malformado é
  # ERR_DRIVER_INTERFACE — como no driver falso.
  local alvo=$1 modo=$2 id=""
  if corpus_formado "$alvo"; then
    corpus_arquivo "$alvo" >/dev/null \
      || erro ERR_DRIVER_CORPUS "corpus_id sem item no corpus: $alvo"
    if [ "$modo" = "par" ]; then
      id=$(resolve_par "$alvo") || true
    else
      id=$(resolve_proprio "$alvo") || true
    fi
    if [ -z "$id" ]; then
      erro ERR_DRIVER_ALVO "corpus $alvo sem post correspondente observável"
    fi
    printf '%s\n' "$id"
    return 0
  fi
  case $alvo in
    *://*)
      id=$(resolve_referencia "$alvo") || true
      if [ -z "$id" ]; then
        erro ERR_DRIVER_ALVO "referência sem post correspondente: $alvo"
      fi
      printf '%s\n' "$id"
      return 0
      ;;
  esac
  erro ERR_DRIVER_INTERFACE "alvo malformado (nem corpus_id nem referência): $alvo"
}

obtem_status() {
  # obtem_status <id>: 0 com o status em HTTP_CORPO;
  # 1 se o post não responde mais (404).
  http GET "/api/v1/statuses/$1"
  if [ "$HTTP_COD" = "404" ]; then
    return 1
  fi
  trata_cod
  return 0
}

# ----------------------------------------------------------------
# Publicação
# ----------------------------------------------------------------

midia_pronta() {
  # midia_pronta <id>: a sonda da espera PIXELFED_MIDIA.
  # 0 = pronta (200 com url); 1 = ainda processando
  # (206, ou 200 ainda sem url); erro de credencial é
  # morte nomeada aqui dentro (a espera a propaga).
  http GET "/api/v1/media/$1"
  case $HTTP_COD in
    200)
      local u
      u=$(jq_r '.url // ""')
      if [ -n "$u" ] && [ "$u" != "null" ]; then
        return 0
      fi
      return 1
      ;;
    206) return 1 ;;
    401 | 403)
      erro ERR_DRIVER_AUTENTICACAO "credencial recusada (HTTP $HTTP_COD)"
      ;;
    *)
      erro ERR_DRIVER_ESTADO "HTTP $HTTP_COD na leitura da mídia $1"
      ;;
  esac
}

publica() {
  # publica <corpus_id> <in_reply_to_id|"">: publica o item
  # como a usuária padrão e imprime a referência.
  local corpus=$1 resposta=$2
  corpus_partes "$corpus"
  local media_id=""
  if [ -f "$CORPUS_DIR/$corpus.png" ]; then
    local alt=""
    [ -f "$CORPUS_DIR/$corpus.alt.txt" ] \
      && alt=$(cat "$CORPUS_DIR/$corpus.alt.txt")
    local resp cod
    resp=$("$CURL" -sS --max-time "${E2E_PIXELFED_TIMEOUT_HTTP:-30}" \
      -X POST "$URL/api/v2/media" \
      -H "Authorization: Bearer $TOKEN" \
      -F "file=@$CORPUS_DIR/$corpus.png" \
      -F "description=$alt" \
      -w $'\n%{http_code}') \
      || erro ERR_DRIVER_SEM_RESPOSTA "transporte falhou no upload de mídia"
    cod=${resp##*$'\n'}
    case $cod in
      401 | 403)
        erro ERR_DRIVER_AUTENTICACAO "credencial recusada (HTTP $cod)"
        ;;
      2*) ;;
      *)
        erro ERR_DRIVER_ESTADO "HTTP $cod no upload de mídia"
        ;;
    esac
    local corpo_upload=${resp%$'\n'*}
    media_id=$(printf '%s' "$corpo_upload" | jq -r '.id // ""')
    if [ -z "$media_id" ]; then
      erro ERR_DRIVER_ESTADO "upload de mídia sem id devolvido"
    fi
    # a prontidão da mídia ASSÍNCRONA (o anti-caso do
    # archelon, #64): nasceu pronta (200 com url no
    # upload) → nada a esperar; processando (202, url
    # null) → a espera nomeada sobre GET
    # /api/v1/media/<id>, a rota que existe. A espera
    # que estoura morre ERR_ESPERA_PIXELFED_MIDIA e
    # NENHUM post nasce: postar com mídia em
    # processamento é 422 no servidor.
    local media_url
    media_url=$(printf '%s' "$corpo_upload" | jq -r '.url // ""')
    if [ -z "$media_url" ] || [ "$media_url" = "null" ]; then
      esperar PIXELFED_MIDIA "midia_pronta $media_id" \
        "$ESPERA_TIMEOUT_PROPAGACAO" >/dev/null \
        || exit 2
    fi
  fi
  local corpo_json
  corpo_json=$(jq -n \
    --arg status "$CORPUS_CORPO" \
    --arg spoiler "$CORPUS_CW" \
    --arg resp "$resposta" \
    --arg midia "$media_id" \
    '{status: $status, visibility: "public"}
     + (if $spoiler != "" then {spoiler_text: $spoiler, sensitive: true} else {} end)
     + (if $resp != "" then {in_reply_to_id: $resp} else {} end)
     + (if $midia != "" then {media_ids: [$midia]} else {} end)')
  http POST /api/v1/statuses "$corpo_json"
  trata_cod
  local id uri
  id=$(jq_r '.id // ""')
  uri=$(jq_r '.uri // .url // ""')
  if [ -z "$id" ] || [ -z "$uri" ]; then
    erro ERR_DRIVER_ESTADO "publicação sem referência devolvida"
  fi
  estado_registra "$id" "$uri" "$corpus" "$USUARIA" 0
  printf '%s\n' "$uri"
}

# ----------------------------------------------------------------
# Operações
# ----------------------------------------------------------------

op_capacidades() {
  # as 12 operações declaradas — `postar` FORA, pela
  # divergência nº 1 (o julgamento no ticket #82)
  printf '%s\n' seguir responder curtir repostar \
    bloquear deletar "recebeu?" seguidoras seguindo curtidas \
    reposts "sumiu?"
}

exige_args() {
  if [ "$1" -ne "$2" ]; then
    erro ERR_DRIVER_INTERFACE "operação $3 espera $2 argumento(s), vieram $1"
  fi
}

exige_handle() {
  case $1 in
    *@*) ;;
    *) erro ERR_DRIVER_INTERFACE "handle malformado (esperado usuária@domínio): $1" ;;
  esac
}

OP=${1:-}
if [ -z "$OP" ]; then
  erro ERR_DRIVER_INTERFACE "operação ausente"
fi
shift

case $OP in
  capacidades)
    exige_args "$#" 0 "$OP"
    op_capacidades
    ;;
  seguir | bloquear)
    exige_args "$#" 1 "$OP"
    exige_handle "$1"
    exige_config
    ID=$(conta_id_de "$1") \
      || erro ERR_DRIVER_ALVO "handle sem conta correspondente: $1"
    if [ "$OP" = "seguir" ]; then
      http POST "/api/v1/accounts/$ID/follow"
    else
      http POST "/api/v1/accounts/$ID/block"
    fi
    trata_cod_alvo
    if [ "$OP" = "bloquear" ]; then
      grep -qxF "$1" "$BLOQUEIOS_TXT" \
        || printf '%s\n' "$1" >>"$BLOQUEIOS_TXT"
    fi
    ;;
  postar)
    # a operação NÃO declarada (a divergência nº 1
    # do mapa do #8, julgada no ticket #82): a forma
    # da chamada é validada primeiro (uso errado e
    # corpus desconhecido morrem com os erros
    # próprios, como nas outras operações), e a
    # resposta é o não-suportado NOMEADO — o produto
    # recusa post de topo sem mídia com 403, P1/P2/P4
    # não têm superfície de topo, e a publicação
    # deste driver é o `responder`
    exige_args "$#" 1 "$OP"
    corpus_formado "$1" \
      || erro ERR_DRIVER_INTERFACE "corpus_id malformado: $1"
    corpus_arquivo "$1" >/dev/null \
      || erro ERR_DRIVER_CORPUS "corpus_id sem item no corpus: $1"
    erro ERR_DRIVER_NAO_SUPORTADO "postar: o Pixelfed 0.15.2 recusa post de topo sem mídia (HTTP 403 'Empty statuses are not allowed' no storeStatus da API v1): P1/P2/P4 não têm superfície de topo e a operação não é declarada — a publicação é pelo responder (divergência nº 1 do mapa do #8)"
    ;;
  responder)
    exige_args "$#" 2 "$OP"
    corpus_formado "$2" \
      || erro ERR_DRIVER_INTERFACE "corpus_id malformado: $2"
    corpus_arquivo "$2" >/dev/null \
      || erro ERR_DRIVER_CORPUS "corpus_id sem item no corpus: $2"
    exige_config
    ALVO_ID=$(resolve_alvo "$1" par) || exit $?
    publica "$2" "$ALVO_ID"
    ;;
  curtir | repostar)
    exige_args "$#" 1 "$OP"
    exige_config
    ALVO_ID=$(resolve_alvo "$1" par) || exit $?
    if [ "$OP" = "curtir" ]; then
      http POST "/api/v1/statuses/$ALVO_ID/favourite"
    else
      http POST "/api/v1/statuses/$ALVO_ID/reblog"
    fi
    trata_cod_alvo
    ;;
  deletar)
    exige_args "$#" 1 "$OP"
    exige_config
    if corpus_formado "$1"; then
      corpus_arquivo "$1" >/dev/null \
        || erro ERR_DRIVER_CORPUS "corpus_id sem item no corpus: $1"
      LINHA=$(estado_por_corpus "$USUARIA" "$1")
      if [ -n "$LINHA" ] \
        && [ "$(estado_campo "$LINHA" 5)" = "1" ]; then
        # deletar o já deletado é sucesso (estado final)
        exit 0
      fi
      ALVO_ID=$(resolve_proprio "$1") \
        || erro ERR_DRIVER_ALVO "corpus $1 sem post próprio correspondente"
    else
      case $1 in
        *://*) ;;
        *)
          erro ERR_DRIVER_INTERFACE "alvo malformado (nem corpus_id nem referência): $1"
          ;;
      esac
      LINHA=$(estado_por_ref "$1")
      if [ -n "$LINHA" ]; then
        if [ "$(estado_campo "$LINHA" 4)" != "$USUARIA" ]; then
          erro ERR_DRIVER_ALVO "deletar é de post próprio; a referência é do par: $1"
        fi
        if [ "$(estado_campo "$LINHA" 5)" = "1" ]; then
          exit 0
        fi
        ALVO_ID=$(estado_campo "$LINHA" 1)
      else
        ALVO_ID=$(resolve_referencia "$1") \
          || erro ERR_DRIVER_ALVO "referência sem post correspondente: $1"
        if obtem_status "$ALVO_ID"; then
          AUTOR=$(handle_de_status)
          if [ "$AUTOR" != "$USUARIA" ]; then
            erro ERR_DRIVER_ALVO "deletar é de post próprio; a referência é do par: $1"
          fi
        fi
      fi
    fi
    http DELETE "/api/v1/statuses/$ALVO_ID"
    case $HTTP_COD in
      2*) ;;
      404)
        # já não responde: o estado final desejado é este
        ;;
      401 | 403)
        erro ERR_DRIVER_AUTENTICACAO "credencial recusada (HTTP $HTTP_COD)"
        ;;
      *)
        erro ERR_DRIVER_ESTADO "HTTP $HTTP_COD ao deletar"
        ;;
    esac
    LINHA=$(estado_por_id "$ALVO_ID")
    if [ -n "$LINHA" ]; then
      estado_registra \
        "$(estado_campo "$LINHA" 1)" "$(estado_campo "$LINHA" 2)" \
        "$(estado_campo "$LINHA" 3)" "$(estado_campo "$LINHA" 4)" 1
    fi
    ;;
  "recebeu?")
    exige_args "$#" 1 "$OP"
    exige_config
    if corpus_formado "$1"; then
      corpus_arquivo "$1" >/dev/null \
        || erro ERR_DRIVER_CORPUS "corpus_id sem item no corpus: $1"
      if bloqueado_por_nos "$PAR"; then
        exit 1
      fi
      # a observação do Pixelfed é a TIMELINE HOME:
      # o post do par que está na home chegou; o que
      # não está, não chegou (ou quem posta não é
      # seguido, ou o bloqueio cortou — o stub e o
      # servidor aplicam o mesmo corte na home)
      ACHADO=$(acha_na_home "$1") || exit 1
      ID_ACHADO=${ACHADO%%	*}
      estado_registra "$ID_ACHADO" "${ACHADO#*	}" "$1" "$PAR" 0
      printf '%s\n' "${ACHADO#*	}"
      exit 0
    fi
    case $1 in
      *://*) ;;
      *)
        erro ERR_DRIVER_INTERFACE "alvo malformado (nem corpus_id nem referência): $1"
        ;;
    esac
    LINHA=$(estado_por_ref "$1")
    if [ -n "$LINHA" ]; then
      if bloqueado_por_nos "$(estado_campo "$LINHA" 4)"; then
        exit 1
      fi
      if [ "$(estado_campo "$LINHA" 5)" = "1" ]; then
        exit 1
      fi
      ID_ACHADO=$(estado_campo "$LINHA" 1)
      if obtem_status "$ID_ACHADO"; then
        printf '%s\n' "$1"
        exit 0
      fi
      # era conhecido e não responde mais: não é observável
      estado_registra "$ID_ACHADO" "$1" \
        "$(estado_campo "$LINHA" 3)" "$(estado_campo "$LINHA" 4)" 1
      exit 1
    fi
    ID_ACHADO=$(resolve_referencia "$1") \
      || erro ERR_DRIVER_ALVO "referência sem post correspondente: $1"
    LINHA=$(estado_por_ref "$1")
    if [ -n "$LINHA" ] \
      && bloqueado_por_nos "$(estado_campo "$LINHA" 4)"; then
      exit 1
    fi
    if obtem_status "$ID_ACHADO"; then
      printf '%s\n' "$1"
      exit 0
    fi
    exit 1
    ;;
  "sumiu?")
    exige_args "$#" 1 "$OP"
    exige_config
    if corpus_formado "$1"; then
      corpus_arquivo "$1" >/dev/null \
        || erro ERR_DRIVER_CORPUS "corpus_id sem item no corpus: $1"
      LINHA=$(estado_por_corpus "$PAR" "$1")
      [ -z "$LINHA" ] && LINHA=$(estado_por_corpus "$USUARIA" "$1")
      if [ -z "$LINHA" ]; then
        # nunca visto pelo estado: descobre antes de julgar
        if ID_ACHADO=$(resolve_par "$1"); then
          exit 1
        fi
        if ID_ACHADO=$(resolve_proprio "$1"); then
          exit 1
        fi
        erro ERR_DRIVER_ALVO "corpus $1 sem post conhecido (nem do par, nem próprio)"
      fi
      ID_ACHADO=$(estado_campo "$LINHA" 1)
      if [ "$(estado_campo "$LINHA" 5)" = "1" ]; then
        exit 0
      fi
      if obtem_status "$ID_ACHADO"; then
        exit 1
      fi
      estado_registra "$ID_ACHADO" "$(estado_campo "$LINHA" 2)" \
        "$(estado_campo "$LINHA" 3)" "$(estado_campo "$LINHA" 4)" 1
      exit 0
    fi
    case $1 in
      *://*) ;;
      *)
        erro ERR_DRIVER_INTERFACE "alvo malformado (nem corpus_id nem referência): $1"
        ;;
    esac
    LINHA=$(estado_por_ref "$1")
    if [ -n "$LINHA" ]; then
      ID_ACHADO=$(estado_campo "$LINHA" 1)
      if [ "$(estado_campo "$LINHA" 5)" = "1" ]; then
        exit 0
      fi
      if obtem_status "$ID_ACHADO"; then
        exit 1
      fi
      estado_registra "$ID_ACHADO" "$1" \
        "$(estado_campo "$LINHA" 3)" "$(estado_campo "$LINHA" 4)" 1
      exit 0
    fi
    if ID_ACHADO=$(resolve_referencia "$1"); then
      # existe e é observável: não sumiu
      exit 1
    fi
    erro ERR_DRIVER_ALVO "referência sem post correspondente: $1"
    ;;
  seguidoras | seguindo)
    exige_args "$#" 0 "$OP"
    exige_config
    MINHA=$(minha_conta_id)
    if [ "$OP" = "seguidoras" ]; then
      http GET "/api/v1/accounts/$MINHA/followers?limit=80"
    else
      http GET "/api/v1/accounts/$MINHA/following?limit=80"
    fi
    trata_cod
    printf '%s' "$HTTP_CORPO" | jq -r '.[].acct' \
      | while IFS= read -r acct; do
        case $acct in
          *@*) printf '%s\n' "$acct" ;;
          *) printf '%s@%s\n' "$acct" "$DOMINIO_PROPRIO" ;;
        esac
      done
    ;;
  curtidas | reposts)
    exige_args "$#" 1 "$OP"
    exige_config
    ALVO_ID=$(resolve_alvo "$1" proprio) || exit $?
    obtem_status "$ALVO_ID" \
      || erro ERR_DRIVER_ALVO "post sem resposta (contagem de inexistente não é 0): $1"
    if [ "$OP" = "curtidas" ]; then
      jq_r '.favourites_count // 0'
    else
      jq_r '.reblogs_count // 0'
    fi
    ;;
  *)
    erro ERR_DRIVER_INTERFACE "operação desconhecida: $OP"
    ;;
esac
