#!/usr/bin/env bash
# driver.sh — driver do Misskey: implementa o contrato
# de driver (SPEC-001, seção «Contrato de driver», ticket
# #4) contra a API do Misskey, sempre pela API, nunca
# por clique em UI. O Misskey é SUT desta bancada
# (tested server). O desenho da peça é docs/misskey.md
# (tickets #9/#112); o mapa da superfície real está no
# ticket #9 (comentário 27127), medido na fonte da tag
# 2026.12.0.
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
#   E2E_MISSKEY_URL    base da instância (https://tested.local
#                  como SUT, https://probe.local como
#                  contraparte). É saída do provisionamento
#                  e NÃO tem padrão: sem ela, toda operação
#                  que fala com o software é
#                  ERR_DRIVER_INTERFACE nomeado — presumir
#                  tested.local em silêncio esconderia a
#                  fiação errada justamente na rodada de
#                  papéis trocados.
#   E2E_MISSKEY_TOKEN  o token NATIVO da usuária padrão (o
#                  provisionamento o recebe na resposta do
#                  admin/accounts/create e grava no .env
#                  da rodada). A API do Misskey é POST
#                  JSON uniforme com o token NO CORPO
#                  (campo `i`) — sem header de
#                  autorização, sem dança OAuth. Sem ele,
#                  toda operação que fala com o software
#                  é ERR_DRIVER_INTERFACE: é erro de quem
#                  chamou, não do software.
#   E2E_MISSKEY_CURL   o comando HTTP (padrão curl). É a costura
#                  por onde os testes offline injetam o stub
#                  da API (tests/stubs/misskey-curl.sh).
#   E2E_MISSKEY_ESTADO diretório de estado local do driver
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
#   E2E_MISSKEY_TIMEOUT_HTTP segundos por chamada HTTP
#                  (padrão 30).
#
# JSON é lido com jq, ferramenta da camada shell; sem ele
# o driver erra ERR_DRIVER_INTERFACE na primeira chamada
# que precisa falar com o software — não improvisa parser.
#
# Precisões do software real (docs/misskey.md):
# - A DECLARAÇÃO É DAS 13 OPERAÇÕES: o mapa mediu
#   superfície real pra todas (post de topo em texto puro
#   é pleno — o anti-Pixelfed).
# - CURTIR É REAGIR: não há endpoint de like. `curtir` é
#   notes/reactions/create com a reação ❤️, e a contagem
#   de `curtidas` é a SOMA dos valores do mapa `reactions`
#   do note (notes/show) — o produto não tem contador de
#   like. A idempotência vem do `myReaction` do próprio
#   note: reagir de novo sobre a mesma reação é no-op
#   afirmado pela leitura, não erro presumido.
# - A RESOLUÇÃO REMOTA é pelo users/show com `host`: a
#   busca local não é a superfície de resolução desta
#   API. O erro de resolução do produto é nomeado —
#   FAILED_TO_RESOLVE_REMOTE_USER, em .error.code — e o
#   driver o carrega na mensagem do erro dele.
# - MÍDIA COM O ALT NO ARQUIVO: o upload é
#   drive/files/create (multipart: o token no campo `i`,
#   o arquivo no campo `file`) e o alt mora no campo
#   `comment` do arquivo — gravado no create e corrigido
#   por drive/files/update quando o create não o carrega.
#   O post referencia por `fileIds`. Pra este uso a
#   mídia é síncrona (o arquivo responde com URL no
#   create); espera nenhuma é presumida — se a rodada
#   viva medir assincronia, ela volta nomeada.
# - CW É CAMPO NATIVO: notes/create aceita `cw` junto do
#   `text` — sem truque de sensitive.
# - A referência de um post é o `uri` que a API devolve;
#   sem ele, a forma https://<domínio>/notes/<id> — a URL
#   que o próprio produto serve como endereço da nota.
# - `recebeu?` de um item do corpus é pela TIMELINE HOME
#   (notes/timeline): é ela que diz o que chegou a esta
#   conta (post de quem não se segue não está na home;
#   bloqueio corta nos dois sentidos), com o corte local
#   dos bloqueios que este driver fez. Por referência, a
#   resolução é pelo ap/show {uri} e o notes/show do id
#   resolvido.
# - `seguidoras`/`seguindo` são lidos DAS LISTAS
#   (users/followers, users/following), com os handles
#   montados de username + host (conta local, sem host,
#   ganha o domínio da própria instância).
# - Os erros leem o CÓDIGO NOMEADO do produto
#   (.error.code do corpo JSON) além do status HTTP: é
#   ele que distingue o NO_SUCH_NOTE do erro genérico e
#   o FAILED_TO_RESOLVE_REMOTE_USER da falha de rede.

set -u

RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
USUARIA=${E2E_USUARIA:-}
PAR=${E2E_PAR:-}
RUN_ID=${E2E_RUN_ID:-sem-run-id}
CORPUS_DIR=${E2E_CORPUS_DIR:-$RAIZ/corpus}
URL=${E2E_MISSKEY_URL:-}
URL=${URL%/}
TOKEN=${E2E_MISSKEY_TOKEN:-}
CURL=${E2E_MISSKEY_CURL:-curl}
ESTADO=${E2E_MISSKEY_ESTADO:-${TMPDIR:-/tmp}/e2e-misskey-$RUN_ID}
DOMINIO_PROPRIO=${URL#*://}
DOMINIO_PROPRIO=${DOMINIO_PROPRIO%%/*}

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
HTTP_CODIGO=""

http() {
  # http <endpoint> <corpo-json-sem-token>: POST JSON
  # uniforme da API, com o token nativo no corpo
  # (campo `i`) — a forma da API do produto, sem
  # header de autorização. Preenche HTTP_COD,
  # HTTP_CORPO e HTTP_CODIGO (o .error.code do
  # produto, "" sem erro). Transporte que falha é
  # ERR_DRIVER_SEM_RESPOSTA, aqui mesmo.
  local endpoint=$1 corpo=${2:-{\}}
  command -v jq >/dev/null 2>&1 \
    || erro ERR_DRIVER_INTERFACE "jq ausente: o driver lê JSON com jq (docs/misskey.md)"
  local com_token resp
  com_token=$(printf '%s' "$corpo" | jq -c \
    --arg i "$TOKEN" '. + {i: $i}') \
    || erro ERR_DRIVER_INTERFACE "corpo JSON inválido pra $endpoint"
  resp=$("$CURL" -sS --max-time "${E2E_MISSKEY_TIMEOUT_HTTP:-30}" \
    -X POST "$URL/api/$endpoint" \
    -H 'Content-Type: application/json' \
    --data "$com_token" -w '|HTTP:%{http_code}') \
    || erro ERR_DRIVER_SEM_RESPOSTA "transporte falhou em POST $endpoint"
  HTTP_COD=${resp##*|HTTP:}
  HTTP_CORPO=${resp%|HTTP:*}
  HTTP_CODIGO=$(printf '%s' "$HTTP_CORPO" \
    | jq -r '.error.code // ""' 2>/dev/null || true)
}

trata_cod() {
  # trata_cod: o código da última chamada tem que ser 2xx;
  # 401/403 é autenticação, o resto é estado — sempre com
  # o código nomeado do produto na mensagem, quando ele vem.
  case $HTTP_COD in
    2*) return 0 ;;
    401 | 403)
      erro ERR_DRIVER_AUTENTICACAO "credencial recusada (HTTP $HTTP_COD${HTTP_CODIGO:+, código do produto: $HTTP_CODIGO})"
      ;;
    *)
      erro ERR_DRIVER_ESTADO "HTTP $HTTP_COD${HTTP_CODIGO:+ (código do produto: $HTTP_CODIGO)}: $(printf '%s' "$HTTP_CORPO" | head -c 200)"
      ;;
  esac
}

jq_r() {
  # jq_r <filtro>: lê o filtro do HTTP_CORPO.
  printf '%s' "$HTTP_CORPO" | jq -r "$1" 2>/dev/null || true
}

exige_config() {
  if [ -z "$URL" ]; then
    erro ERR_DRIVER_INTERFACE "E2E_MISSKEY_URL não definida (rode pelo provisionamento)"
  fi
  if [ -z "$TOKEN" ]; then
    erro ERR_DRIVER_INTERFACE "configuração ausente: E2E_MISSKEY_TOKEN (ver env.example deste driver)"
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

handle_de_usuario() {
  # handle_de_usuario <user-json>: o handle completo —
  # username + host (host null, conta local, ganha o
  # domínio da própria instância).
  local username host
  username=$(printf '%s' "$1" | jq -r '.username // ""')
  host=$(printf '%s' "$1" | jq -r '.host // ""')
  if [ -z "$host" ] || [ "$host" = "null" ]; then
    host=$DOMINIO_PROPRIO
  fi
  printf '%s@%s\n' "$username" "$host"
}

MINHA_ID=""
minha_conta_id() {
  if [ -z "$MINHA_ID" ]; then
    http i '{}'
    trata_cod
    MINHA_ID=$(jq_r '.id // ""')
    if [ -z "$MINHA_ID" ]; then
      erro ERR_DRIVER_ESTADO "o /api/i não devolveu o id da conta"
    fi
  fi
  printf '%s\n' "$MINHA_ID"
}

CONTA_ID=""
CONTA_CODIGO=""
resolve_conta() {
  # resolve_conta <handle>: preenche CONTA_ID com o id da
  # conta; sai 1 sem conta correspondente, com CONTA_CODIGO
  # trazendo o código nomeado do produto. É o ÚNICO ponto
  # de resolução de conta por handle do driver — seguir e
  # bloquear passam por ele.
  #
  # A superfície é o users/show: sem `host` (ou com o
  # próprio) é leitura local (desconhecida é NO_SUCH_USER);
  # com `host` remoto é RESOLUÇÃO federada — quem dispara
  # a descoberta é ele, e a desconhecida responde o erro
  # nomeado do produto, FAILED_TO_RESOLVE_REMOTE_USER.
  # A busca local NÃO é superfície de resolução nesta API.
  local handle=$1 username dominio corpo
  username=${handle%%@*}
  dominio=${handle#*@}
  CONTA_ID=""
  CONTA_CODIGO=""
  if [ "$dominio" = "$DOMINIO_PROPRIO" ]; then
    corpo=$(jq -cn --arg u "$username" '{username: $u}')
  else
    corpo=$(jq -cn --arg u "$username" --arg h "$dominio" \
      '{username: $u, host: $h}')
  fi
  http users/show "$corpo"
  if [ "$HTTP_COD" != "200" ]; then
    CONTA_CODIGO=$HTTP_CODIGO
    return 1
  fi
  CONTA_ID=$(jq_r '.id // ""')
  if [ -z "$CONTA_ID" ]; then
    CONTA_CODIGO=$HTTP_CODIGO
    return 1
  fi
  return 0
}

acha_na_timeline() {
  # acha_na_timeline <corpus_id> <autor>: procura, na
  # TIMELINE HOME desta conta, o post DO AUTOR cujo
  # conteúdo normalizado é o do corpus (e o CW, quando o
  # item tem). É a observação do Misskey: a home é o que
  # chegou — quem não é seguido não aparece, bloqueio
  # corta. Imprime "<id><TAB><referência>"; sai 1 sem
  # post correspondente.
  local corpus=$1 autor=$2
  corpus_partes "$corpus"
  local esperado
  esperado=$(printf '%s' "$CORPUS_CORPO" | normaliza_texto)
  http notes/timeline "$(jq -cn '{limit: 100}')"
  trata_cod
  local linha id uri texto cw norm quem
  while IFS= read -r linha; do
    [ -n "$linha" ] || continue
    quem=$(handle_de_usuario "$(printf '%s' "$linha" \
      | jq -c '.user')")
    [ "$quem" = "$autor" ] || continue
    cw=$(printf '%s' "$linha" | jq -r '.cw // ""')
    if [ -n "$CORPUS_CW" ] && [ "$cw" != "$CORPUS_CW" ]; then
      continue
    fi
    texto=$(printf '%s' "$linha" | jq -r '.text // ""')
    norm=$(printf '%s' "$texto" | normaliza_texto)
    if [ "$norm" = "$esperado" ]; then
      id=$(printf '%s' "$linha" | jq -r '.id')
      uri=$(printf '%s' "$linha" | jq -r '.uri // ""')
      if [ -z "$uri" ] || [ "$uri" = "null" ]; then
        uri="https://$DOMINIO_PROPRIO/notes/$id"
      fi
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
  # aquele corpus — estado primeiro, timeline depois.
  # Sai 1 sem post correspondente.
  local linha id achado
  linha=$(estado_por_corpus "$USUARIA" "$1")
  if [ -n "$linha" ] && [ "$(estado_campo "$linha" 5)" != "1" ]; then
    estado_campo "$linha" 1
    return 0
  fi
  achado=$(acha_na_timeline "$1" "$USUARIA") || return 1
  id=${achado%%	*}
  estado_registra "$id" "${achado#*	}" "$1" "$USUARIA" 0
  printf '%s\n' "$id"
}

resolve_par() {
  # resolve_par <corpus>: o id do post do par com aquele
  # corpus, na visão desta instância (estado ou a
  # timeline home, que é onde o post do par chega).
  local linha id achado
  linha=$(estado_por_corpus "$PAR" "$1")
  if [ -n "$linha" ] && [ "$(estado_campo "$linha" 5)" != "1" ]; then
    estado_campo "$linha" 1
    return 0
  fi
  achado=$(acha_na_timeline "$1" "$PAR") || return 1
  id=${achado%%	*}
  estado_registra "$id" "${achado#*	}" "$1" "$PAR" 0
  printf '%s\n' "$id"
}

resolve_referencia() {
  # resolve_referencia <referência>: o id local do post da
  # referência — estado ou a resolução do objeto pelo
  # ap/show {uri} (a superfície de resolução de objeto
  # desta API). Sai 1 sem post correspondente.
  local ref=$1 linha id autor
  linha=$(estado_por_ref "$ref")
  if [ -n "$linha" ]; then
    estado_campo "$linha" 1
    return 0
  fi
  http ap/show "$(jq -cn --arg uri "$ref" '{uri: $uri}')"
  if [ "$HTTP_COD" != "200" ]; then
    return 1
  fi
  id=$(jq_r '.object.id // ""')
  if [ -z "$id" ] || [ "$id" = "null" ]; then
    return 1
  fi
  autor=$(handle_de_usuario "$(printf '%s' "$HTTP_CORPO" \
    | jq -c '.object.user')")
  estado_registra "$id" "$ref" "" "$autor" 0
  printf '%s\n' "$id"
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

obtem_note() {
  # obtem_note <id>: 0 com o note em HTTP_CORPO; 1 se o
  # post não responde mais (o NO_SUCH_NOTE nomeado do
  # produto, HTTP 404).
  http notes/show "$(jq -cn --arg id "$1" '{noteId: $id}')"
  if [ "$HTTP_COD" = "404" ]; then
    return 1
  fi
  trata_cod
  return 0
}

# ----------------------------------------------------------------
# Publicação
# ----------------------------------------------------------------

publica() {
  # publica <corpus_id> <reply_id|"">: publica o item
  # como a usuária padrão e imprime a referência.
  local corpus=$1 resposta=$2
  corpus_partes "$corpus"
  local arquivo_id=""
  if [ -f "$CORPUS_DIR/$corpus.png" ]; then
    local alt=""
    [ -f "$CORPUS_DIR/$corpus.alt.txt" ] \
      && alt=$(cat "$CORPUS_DIR/$corpus.alt.txt")
    # o upload multipart: o token no campo `i` de
    # formulário, o arquivo no campo `file`, e o alt no
    # campo `comment` DO ARQUIVO (a divergência de forma
    # do mapa: no Misskey o alt mora no arquivo, não no
    # post)
    local resp cod corpo_upload
    resp=$("$CURL" -sS --max-time "${E2E_MISSKEY_TIMEOUT_HTTP:-30}" \
      -X POST "$URL/api/drive/files/create" \
      -F "i=$TOKEN" \
      -F "name=$corpus.png" \
      -F "comment=$alt" \
      -F "file=@$CORPUS_DIR/$corpus.png" \
      -w '|HTTP:%{http_code}') \
      || erro ERR_DRIVER_SEM_RESPOSTA "transporte falhou no upload de mídia"
    cod=${resp##*|HTTP:}
    corpo_upload=${resp%|HTTP:*}
    case $cod in
      401 | 403)
        erro ERR_DRIVER_AUTENTICACAO "credencial recusada (HTTP $cod no upload de mídia)"
        ;;
      2*) ;;
      *)
        erro ERR_DRIVER_ESTADO "HTTP $cod no upload de mídia: $(printf '%s' "$corpo_upload" | head -c 200)"
        ;;
    esac
    arquivo_id=$(printf '%s' "$corpo_upload" | jq -r '.id // ""')
    if [ -z "$arquivo_id" ]; then
      erro ERR_DRIVER_ESTADO "upload de mídia sem id devolvido"
    fi
    # o alt AFIRMADO no arquivo: o que o create devolveu
    # no `comment` é o fato; divergiu do corpus, o
    # drive/files/update corrige — nunca presumir que o
    # create carregou
    local comentario
    comentario=$(printf '%s' "$corpo_upload" \
      | jq -r '.comment // ""')
    if [ "$comentario" != "$alt" ]; then
      http drive/files/update "$(jq -cn \
        --arg id "$arquivo_id" --arg c "$alt" \
        '{fileId: $id, comment: $c}')"
      trata_cod
    fi
  fi
  local corpo_json
  corpo_json=$(jq -cn \
    --arg texto "$CORPUS_CORPO" \
    --arg cw "$CORPUS_CW" \
    --arg resp "$resposta" \
    --arg arq "$arquivo_id" \
    '{text: $texto, visibility: "public"}
     + (if $cw != "" then {cw: $cw} else {} end)
     + (if $resp != "" then {replyId: $resp} else {} end)
     + (if $arq != "" then {fileIds: [$arq]} else {} end)')
  http notes/create "$corpo_json"
  trata_cod
  local id uri
  id=$(jq_r '.createdNote.id // ""')
  uri=$(jq_r '.createdNote.uri // ""')
  if [ -z "$id" ] || [ "$id" = "null" ]; then
    erro ERR_DRIVER_ESTADO "publicação sem id devolvido"
  fi
  if [ -z "$uri" ] || [ "$uri" = "null" ]; then
    uri="https://$DOMINIO_PROPRIO/notes/$id"
  fi
  estado_registra "$id" "$uri" "$corpus" "$USUARIA" 0
  printf '%s\n' "$uri"
}

# ----------------------------------------------------------------
# Operações
# ----------------------------------------------------------------

op_capacidades() {
  # as 13 operações — o mapa mediu superfície real pra
  # todas (docs/misskey.md)
  printf '%s\n' seguir postar responder curtir repostar \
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
    if ! resolve_conta "$1"; then
      if [ -n "$CONTA_CODIGO" ]; then
        erro ERR_DRIVER_ALVO "handle sem conta correspondente: $1 (código do produto: $CONTA_CODIGO)"
      fi
      erro ERR_DRIVER_ALVO "handle sem conta correspondente: $1"
    fi
    if [ "$OP" = "seguir" ]; then
      http following/create "$(jq -cn --arg id "$CONTA_ID" '{userId: $id}')"
      # seguir quem já segue é o estado final desejado:
      # o produto o nomeia, e o driver o trata como
      # sucesso — a ação repetida não é erro
      if [ "$HTTP_CODIGO" != "ALREADY_FOLLOWING" ]; then
        trata_cod
      fi
    else
      http blocking/create "$(jq -cn --arg id "$CONTA_ID" '{userId: $id}')"
      if [ "$HTTP_CODIGO" != "ALREADY_BLOCKING" ]; then
        trata_cod
      fi
      grep -qxF "$1" "$BLOQUEIOS_TXT" \
        || printf '%s\n' "$1" >>"$BLOQUEIOS_TXT"
    fi
    ;;
  postar)
    exige_args "$#" 1 "$OP"
    corpus_formado "$1" \
      || erro ERR_DRIVER_INTERFACE "corpus_id malformado: $1"
    corpus_arquivo "$1" >/dev/null \
      || erro ERR_DRIVER_CORPUS "corpus_id sem item no corpus: $1"
    exige_config
    publica "$1" ""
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
  curtir)
    exige_args "$#" 1 "$OP"
    exige_config
    ALVO_ID=$(resolve_alvo "$1" par) || exit $?
    # curtir é reagir ❤️ — e a idempotência é AFIRMADA
    # pelo myReaction do próprio note: já reagido com a
    # mesma reação é no-op, não segunda chamada
    obtem_note "$ALVO_ID" \
      || erro ERR_DRIVER_ALVO "post sem resposta (curtir o inexistente não é no-op): $1"
    if [ "$(jq_r '.myReaction // ""')" = "❤️" ]; then
      exit 0
    fi
    http notes/reactions/create "$(jq -cn \
      --arg id "$ALVO_ID" --arg reacao '❤️' \
      '{noteId: $id, reaction: $reacao}')"
    if [ "$HTTP_COD" = "404" ]; then
      erro ERR_DRIVER_ALVO "post sem resposta (HTTP 404, código do produto: ${HTTP_CODIGO:-NO_SUCH_NOTE})"
    fi
    trata_cod
    ;;
  repostar)
    exige_args "$#" 1 "$OP"
    exige_config
    ALVO_ID=$(resolve_alvo "$1" par) || exit $?
    # repostar é um note novo com renoteId — o renote puro
    http notes/create "$(jq -cn --arg id "$ALVO_ID" '{renoteId: $id}')"
    if [ "$HTTP_COD" = "404" ]; then
      erro ERR_DRIVER_ALVO "post sem resposta (HTTP 404, código do produto: ${HTTP_CODIGO:-NO_SUCH_NOTE})"
    fi
    trata_cod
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
        if obtem_note "$ALVO_ID"; then
          AUTOR=$(handle_de_usuario "$(printf '%s' "$HTTP_CORPO" | jq -c '.user')")
          if [ "$AUTOR" != "$USUARIA" ]; then
            erro ERR_DRIVER_ALVO "deletar é de post próprio; a referência é do par: $1"
          fi
        fi
      fi
    fi
    http notes/delete "$(jq -cn --arg id "$ALVO_ID" '{noteId: $id}')"
    case $HTTP_COD in
      2*) ;;
      404)
        # o NO_SUCH_NOTE nomeado: já não responde — o
        # estado final desejado é este
        ;;
      401 | 403)
        erro ERR_DRIVER_AUTENTICACAO "credencial recusada (HTTP $HTTP_COD)"
        ;;
      *)
        erro ERR_DRIVER_ESTADO "HTTP $HTTP_COD ao deletar${HTTP_CODIGO:+ (código do produto: $HTTP_CODIGO)}"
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
      # a observação do Misskey é a TIMELINE HOME: o post
      # do par que está na home chegou; o que não está,
      # não chegou (ou quem posta não é seguido, ou o
      # bloqueio cortou — o stub e o servidor aplicam o
      # mesmo corte na home)
      ACHADO=$(acha_na_timeline "$1" "$PAR") || exit 1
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
      if obtem_note "$ID_ACHADO"; then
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
    if obtem_note "$ID_ACHADO"; then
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
      if obtem_note "$ID_ACHADO"; then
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
      if obtem_note "$ID_ACHADO"; then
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
      http users/followers "$(jq -cn --arg id "$MINHA" '{userId: $id, limit: 100}')"
      CAMPO=follower
    else
      http users/following "$(jq -cn --arg id "$MINHA" '{userId: $id, limit: 100}')"
      CAMPO=followee
    fi
    trata_cod
    printf '%s' "$HTTP_CORPO" | jq -c ".[].$CAMPO" \
      | while IFS= read -r usuario; do
        [ -n "$usuario" ] || continue
        handle_de_usuario "$usuario"
      done
    ;;
  curtidas | reposts)
    exige_args "$#" 1 "$OP"
    exige_config
    ALVO_ID=$(resolve_alvo "$1" proprio) || exit $?
    obtem_note "$ALVO_ID" \
      || erro ERR_DRIVER_ALVO "post sem resposta (contagem de inexistente não é 0): $1"
    if [ "$OP" = "curtidas" ]; then
      # a contagem é a SOMA do mapa de reações: o produto
      # não tem contador de like, há o mapa (docs/misskey.md)
      jq_r '[.reactions[]] | add // 0'
    else
      jq_r '.renoteCount // 0'
    fi
    ;;
  *)
    erro ERR_DRIVER_INTERFACE "operação desconhecida: $OP"
    ;;
esac
