#!/usr/bin/env bash
# runner/rodada.sh — o executor da coreografia padrão
# (SPEC-001) da bancada de federação: provisiona os
# dois lados, roda os passos 0–10 falando SÓ com os
# drivers (contrato do ticket #4), gera o pacote de
# auditoria e acrescenta a linha da rodada à tabela de
# interoperabilidade. Desenho em docs/trama.md (a
# rodada inaugural) e na SPEC-001.
#
# Um SUT por vez, sobe-roda-derruba — também em caso
# de falha: a derrubada é ESTRUTURAL (correção do
# ticket #39; no desenho original ela morava no passo
# 10, que só executa se a rodada chegar a ele — com o
# provisionamento falhando, o runner saía nomeado
# antes do passo 10 e o lado que subiu ficava de pé na
# área, o resíduo da rodada inaugural redespachada do
# tulipa-infra#378). Quando a subida começa, o runner
# arma um trap de saída: qualquer saída — sucesso,
# falha de provisionamento, falha de passo, sinal —
# executa down -v nos dois projetos, preservando o
# pacote já gravado e o código de saída original; o
# passo 10 segue registrando o veredito da derrubada
# no caminho normal, pela mesma função, uma vez só.
# Pré-checagens nomeadas antes de subir qualquer
# contêiner: projeto da bancada ainda de pé é
# ERR_BANCADA_OCUPADA; RAM livre abaixo do teto do
# conjunto + 1 GiB de reserva é ERR_BANCADA_SEM_JANELA.
#
# O pacote não carrega segredo (correção do ticket #37;
# a primeira versão gravava os tokens dos dois drivers
# em texto plano nos wrappers bin/drv-a e drv-b — e o
# pacote é o artefato que se anexa a ticket e se
# referencia em commit). Duas trancas: por construção,
# os wrappers que o runner monta NÃO trazem o valor do
# token — resolvem na invocação, lendo o .env do
# harness, que mora fora do pacote; e por varredura, o
# fechamento procura os valores dos tokens e das
# senhas dos dois .env em todos os arquivos do pacote
# depois de todas as escritas e ANTES da linha da
# tabela — achou, a rodada morre ERR_PACOTE_SEGREDO
# listando os arquivos ofensores, nunca os valores. A
# varredura lê os .env nos dois modos do runner (com e
# sem provisionamento): vazamento de driver na
# transcrição também é pacote sujo.
#
# Três garantias do caminho da rodada (correção do
# ticket #45, da rodada inaugural na main 29887a7 —
# a primeira com os dois provisionamentos verdes e a
# coreografia executada; placar 2 passam, 9 falham,
# todos do instrumento): (1) quem reinicia um daemon
# na fiação conjunta paga a espera do boot — depois
# de anexar a CA do Trama ao bundle, o provisiona
# reinicia o GoToSocial e espera o GTS_REINICIO_
# CONJUNTO (GET /api/v1/instance pelo wrapper da
# sonda) antes de qualquer passo; sem ela, o passo 1
# batia no daemon ainda subindo (HTTP 503) e a
# coreografia inteira caía como dependente. (2) O
# pacote coleta os logs ANTES de derrubar: a coleta
# é do passo 10 (coleta_logs), anterior à derrubada —
# coletar no fechamento, depois do down -v, era
# coletar de contêiner removido (os logs do pacote
# saíram com 0 bytes). (3) A causa da falha de driver
# viaja pelo arquivo transcricao/.<lado>.err e é a
# linha nomeada (ERR_*): a ação roda em subshell e a
# variável de último erro não persistia no pai — o
# passos.jsonl registrava "ação saiu 2: " sem causa;
# e a leitura é pela linha nomeada (ou a última
# significativa), nunca pela primeira cega, que no
# stderr de driver é ruído de compose.
#
# E o pacote parcial do abort (correção do ticket
# #104, da investigação do #103): até aqui, quem
# morria no provisionamento saía pelo trap só com a
# derrubada — o pacote ficava com o log do
# provisionamento e um passos.jsonl vazio, e os logs
# dos dois contêineres morriam com o down -v. Foi
# assim que a tentativa 8 da rodada do Pixelfed
# perdeu a linha de erro da autenticação federada no
# log do GtS (a evidência que discrimina a causa do
# 401 do fetch assinado: um texto por passo possível
# da cadeia). Agora o trap de saída é o encerra:
# antes de derrubar, e só se o fechamento não foi
# tentado, ele colhe o abort — os logs dos dois
# lados, os passos sem veredito como "não
# executado", o corpus e um rodada.json parcial com
# a marca da abortada e o erro nomeado, passado pela
# mesma varredura de segredos do fechamento
# (ofensor removido e registrado, nunca o valor). A
# colheita nunca mascara o erro original: cada
# parte é guardada, e o abort segue com o erro e o
# código de saída dele. A tabela não ganha linha de
# rodada abortada: ela resume quem rodou a
# coreografia — a rodada morta é registrada pelo
# pacote e pelos tickets.
#
# Configuração (ambiente):
#   E2E_RUN_ID          obrigatório, o id da rodada
#   E2E_SAIDA_DIR       onde os pacotes nascem
#                       (padrão: <repo>/rodadas)
#   E2E_TABELA          a tabela (padrão:
#                       docs/INTEROPERABILIDADE.md)
#   E2E_SUT             o tested server da rodada:
#                       trama (o padrão — sem a
#                       variável, o comportamento é o
#                       da rodada inaugural),
#                       archelon (ticket #50),
#                       mastodon (ticket #69),
#                       pixelfed (ticket #83),
#                       misskey (ticket #113) ou
#                       lemmy (ticket #131); outro
#                       valor é ERR_BANCADA_CONFIG
#   E2E_COREOGRAFIA     a coreografia da rodada:
#                       padrao (a omissão — a linha
#                       da SPEC-001 como cada frente
#                       a instancia) ou grupo (a
#                       trilha do Lemmy, ticket #132:
#                       a comunidade como
#                       distribuidora, só com
#                       E2E_SUT=lemmy); outro valor,
#                       ou grupo com outro SUT, é
#                       ERR_BANCADA_CONFIG
#   E2E_GTS_DIRETORIO / E2E_TRAMA_DIRETORIO /
#   E2E_ARCHELON_DIRETORIO / E2E_MASTODON_DIRETORIO /
#   E2E_PIXELFED_DIRETORIO / E2E_MISSKEY_DIRETORIO /
#   E2E_LEMMY_DIRETORIO
#                       os harnesses (padrão: os do repo)
#   E2E_DRV_A / E2E_DRV_B
#                       os drivers prontos (padrão: o
#                       runner monta os wrappers a
#                       partir dos .env dos harnesses)
#   E2E_PULAR_PROVISIONAMENTO=1
#                       não provisiona nem monta
#                       wrappers (os testes offline e
#                       uma rodada retomada à mão)
#   E2E_SONDA_EGRESS    o comando da tentativa de
#                       egress do passo 0 (padrão: a
#                       sonda do harness do GoToSocial
#                       contra um endereço de fora)
#   E2E_TETO_CONJUNTO_MB / E2E_MEM_LIVRE_MB
#                       o teto do conjunto (padrão
#                       por SUT: 1024 pros leves — a
#                       linha do GoToSocial na tabela
#                       da SPEC — e 3072 pros pesados:
#                       o Mastodon, pelo teto da
#                       rodada da decisão do ticket
#                       #70, sob o qual a soma dos
#                       cinco serviços dele, 2944 MiB,
#                       cabe; e o Pixelfed, cuja soma
#                       dos cinco serviços é o próprio
#                       teto, 3072 MiB — ticket #83; e o
#                       Misskey, cuja soma dos três
#                       serviços, 2816 MiB, cabe nele —
#                       ticket #113; e o Lemmy, cuja
#                       soma dos três serviços, 1792
#                       MiB, cabe nele — ticket #131) e
#                       a RAM livre medida
#                       (o padrão lê o /proc/meminfo;
#                       o override é dos testes)
#   E2E_TIMEOUT_PROPAGACAO / _CONTAGEM / _NEGATIVO /
#   _BOOT               os timeouts nomeados das
#                       esperas (padrão: os da
#                       lib/esperar.sh e 30 pro negativo)
#
# Saída: 0 sem nenhum passo falho ("não suportado" não
# reprova a rodada: é veredito com nota); 1 com algum
# passo falho; 2 nas pré-checagens nomeadas.

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)

RUN_ID=${E2E_RUN_ID:-}
[ -n "$RUN_ID" ] || {
  printf 'ERR_BANCADA_CONFIG: E2E_RUN_ID é obrigatório\n' >&2
  exit 2
}
SAIDA=${E2E_SAIDA_DIR:-$RAIZ/rodadas}
PACOTE=$SAIDA/rodada-$RUN_ID
TABELA=${E2E_TABELA:-$RAIZ/docs/INTEROPERABILIDADE.md}
GTS_DIR=${E2E_GTS_DIRETORIO:-$RAIZ/servidores/gotosocial}
TRAMA_DIR=${E2E_TRAMA_DIRETORIO:-$RAIZ/servidores/trama}
CORPUS_DIR=${E2E_CORPUS_DIR:-$RAIZ/corpus}

# o SUT selecionado (tickets #50, #69, #83,
# #113 e #131): tudo que é do SUT — diretório,
# nome padrão, driver, segredos, log, teto do
# conjunto — deriva daqui; o resto do executor é
# o mesmo pros seis. Sem
# E2E_SUT, o SUT é o Trama e o caminho é o da
# rodada inaugural, sem desvio.
SUT=${E2E_SUT:-trama}
case $SUT in
  trama)
    SUT_DIR=$TRAMA_DIR
    SUT_NOME_PADRAO=Trama
    TETO_PADRAO_MB=1024
    ;;
  archelon)
    SUT_DIR=${E2E_ARCHELON_DIRETORIO:-$RAIZ/servidores/archelon}
    SUT_NOME_PADRAO=Archelon
    TETO_PADRAO_MB=1024
    ;;
  mastodon)
    SUT_DIR=${E2E_MASTODON_DIRETORIO:-$RAIZ/servidores/mastodon}
    SUT_NOME_PADRAO=Mastodon
    # o teto da rodada da decisão do ticket #70:
    # a pilha do Mastodon não cabe no envelope dos
    # SUTs leves (a soma dos cinco serviços é 2944
    # MiB — docs/mastodon.md); o teto novo é o que
    # a pré-checagem afirma pra esta configuração
    TETO_PADRAO_MB=3072
    ;;
  pixelfed)
    SUT_DIR=${E2E_PIXELFED_DIRETORIO:-$RAIZ/servidores/pixelfed}
    SUT_NOME_PADRAO=Pixelfed
    # a classe pesada, como o Mastodon: a pilha do
    # Pixelfed não cabe no envelope dos SUTs leves
    # (a soma dos cinco serviços do produto é o
    # próprio teto, 3072 MiB — docs/pixelfed.md);
    # o teto é o que a pré-checagem afirma pra
    # esta configuração
    TETO_PADRAO_MB=3072
    ;;
  misskey)
    SUT_DIR=${E2E_MISSKEY_DIRETORIO:-$RAIZ/servidores/misskey}
    SUT_NOME_PADRAO=Misskey
    # a classe pesada, como o Mastodon e o
    # Pixelfed: a pilha do Misskey não cabe no
    # envelope dos SUTs leves (a soma dos três
    # serviços do produto é 2816 MiB —
    # docs/misskey.md); o teto é o que a
    # pré-checagem afirma pra esta configuração
    TETO_PADRAO_MB=3072
    ;;
  lemmy)
    SUT_DIR=${E2E_LEMMY_DIRETORIO:-$RAIZ/servidores/lemmy}
    SUT_NOME_PADRAO=Lemmy
    # a classe pesada, como o Mastodon, o Pixelfed
    # e o Misskey: a pilha do Lemmy não cabe no
    # envelope dos SUTs leves (a soma dos três
    # serviços do produto é 1792 MiB —
    # docs/lemmy.md); o teto é o que a
    # pré-checagem afirma pra esta configuração
    TETO_PADRAO_MB=3072
    ;;
  *)
    printf 'ERR_BANCADA_CONFIG: E2E_SUT desconhecido: %s (esperado trama, archelon, mastodon, pixelfed, misskey ou lemmy)\n' \
      "$SUT" >&2
    exit 2
    ;;
esac

# a coreografia selecionada (ticket #132): padrao
# (a omissão — a linha da SPEC-001 como cada
# frente a instancia) ou grupo (a trilha do
# Lemmy: a comunidade como distribuidora —
# docs/lemmy.md, seção «A coreografia do Lemmy»).
# A trilha de grupo é do Lemmy: com outro SUT, ou
# um valor desconhecido, é erro de configuração
# nomeado antes de qualquer passo — a seleção
# errada não roda a linha errada em silêncio.
COREOGRAFIA=${E2E_COREOGRAFIA:-padrao}
case $COREOGRAFIA in
  padrao) ;;
  grupo)
    [ "$SUT" = "lemmy" ] || {
      printf 'ERR_BANCADA_CONFIG: E2E_COREOGRAFIA=grupo é a trilha do Lemmy (E2E_SUT=lemmy); o SUT selecionado é %s\n' \
        "$SUT" >&2
      exit 2
    }
    ;;
  *)
    printf 'ERR_BANCADA_CONFIG: E2E_COREOGRAFIA desconhecida: %s (esperado padrao ou grupo)\n' \
      "$COREOGRAFIA" >&2
    exit 2
    ;;
esac

T_PROP=${E2E_TIMEOUT_PROPAGACAO:-120}
T_CONT=${E2E_TIMEOUT_CONTAGEM:-60}
T_NEG=${E2E_TIMEOUT_NEGATIVO:-30}
T_BOOT=${E2E_TIMEOUT_BOOT:-180}
export E2E_ESPERA_INTERVALO=${E2E_ESPERA_INTERVALO:-2}

HANDLE_A=alice@probe.local
HANDLE_B=bia@tested.local

# o handle da comunidade fixa do SUT, na linha do
# Lemmy (ticket #131): é nela que o vínculo
# adaptado do passo 3 nasce — o nome é a
# configuração do harness (E2E_LEMMY_COMUNIDADE, a
# mesma do driver), o domínio é o do SUT
HANDLE_COMUNIDADE=${E2E_LEMMY_COMUNIDADE:-bancada}@${HANDLE_B#*@}

# shellcheck source=../lib/esperar.sh
. "$RAIZ/lib/esperar.sh"

# o erro nomeado que abortou a rodada, quando houve
# um (ticket #104): é ele que a colheita do abort
# grava no pacote parcial — no passos.jsonl como
# evidência dos passos não executados, no rodada.json
# e no registro do abort. Sem erro nomeado (saída
# por sinal, por exemplo), fica vazio e a colheita
# registra a saída pelo código.
ERRO_ABORTO=""
erro() {
  ERRO_ABORTO="$1: $2"
  printf '%s: %s\n' "$1" "$2" >&2
  exit 2
}

# ----------------------------------------------------------------
# Pré-checagens nomeadas (antes de qualquer contêiner)
# ----------------------------------------------------------------

projeto_de_pe() {
  # projeto_de_pe <arquivo-compose>: 0 se há contêiner
  local lista
  lista=$(docker compose -f "$1" ps -q 2>/dev/null || true)
  [ -n "$lista" ]
}

pre_checagens() {
  if projeto_de_pe "$GTS_DIR/compose.yaml" \
    || projeto_de_pe "$SUT_DIR/compose.yaml"; then
    erro ERR_BANCADA_OCUPADA \
      "há contêiner da bancada de pé: derrube a rodada anterior (down -v) antes de outra"
  fi
  local livre teto
  teto=${E2E_TETO_CONJUNTO_MB:-$TETO_PADRAO_MB}
  if [ -n "${E2E_MEM_LIVRE_MB:-}" ]; then
    livre=$E2E_MEM_LIVRE_MB
  else
    livre=$(awk '/^MemAvailable:/ { print int($2 / 1024) }' \
      /proc/meminfo)
  fi
  if [ "${livre:-0}" -lt $((teto + 1024)) ]; then
    erro ERR_BANCADA_SEM_JANELA \
      "RAM livre de ${livre:-0} MiB é menos que o teto do conjunto ($teto MiB) + 1 GiB de reserva pro host de produção"
  fi
  [ ! -e "$PACOTE" ] \
    || erro ERR_BANCADA_OCUPADA \
      "já existe pacote pra rodada $RUN_ID em $PACOTE"
}

# ----------------------------------------------------------------
# Provisionamento e drivers
# ----------------------------------------------------------------

le_env() {
  # le_env <arquivo> <nome>
  sed -n "s/^$2=//p" "$1" 2>/dev/null | tail -n 1
}

sonda_boot_conjunto() {
  # a sonda do boot do GoToSocial depois do restart
  # conjunto: GET /api/v1/instance → 200, pelo wrapper
  # da sonda do harness (o transporte da rede selada)
  # — é a sonda_boot do provisionamento do GtS, pelo
  # mesmo wrapper que o passo 0 usa
  [ "$("$GTS_DIR/.bancada/curl-bancada.sh" -s -o /dev/null \
    -w '%{http_code}' --max-time 10 \
    https://probe.local/api/v1/instance)" = "200" ]
}

provisiona() {
  printf '== provisionando o test server (GoToSocial) ==\n'
  E2E_GTS_DIRETORIO=$GTS_DIR \
    bash "$GTS_DIR/provisionar.sh" \
    >>"$PACOTE/logs/provisionamento.log" 2>&1 \
    || erro ERR_BANCADA_PROVISIONAMENTO \
      "o provisionamento do GoToSocial falhou (log no pacote)"
  printf '== provisionando o SUT (%s) ==\n' "$SUT_NOME_PADRAO"
  # o SUT valida o test server pelo bundle que já nasce
  # com a CA do outro harness (E2E_BANCADA_CA_EXTRA);
  # a âncora do driver é o que o provisionamento do
  # SUT usa pra achar a árvore quando o harness é
  # copiado pra área da rodada (a lição do #41)
  case $SUT in
    trama)
      E2E_TRAMA_DIRETORIO=$SUT_DIR \
        E2E_TRAMA_DRIVER=$RAIZ/drivers/trama/driver.sh \
        E2E_BANCADA_CA_EXTRA=$GTS_DIR/.bancada/ca-raiz.crt \
        bash "$SUT_DIR/provisionar.sh" \
        >>"$PACOTE/logs/provisionamento.log" 2>&1 \
        || erro ERR_BANCADA_PROVISIONAMENTO \
          "o provisionamento do Trama falhou (log no pacote)"
      ;;
    archelon)
      E2E_ARCHELON_DIRETORIO=$SUT_DIR \
        E2E_ARCHELON_DRIVER=$RAIZ/drivers/archelon/driver.sh \
        E2E_BANCADA_CA_EXTRA=$GTS_DIR/.bancada/ca-raiz.crt \
        bash "$SUT_DIR/provisionar.sh" \
        >>"$PACOTE/logs/provisionamento.log" 2>&1 \
        || erro ERR_BANCADA_PROVISIONAMENTO \
          "o provisionamento do archelon falhou (log no pacote)"
      ;;
    mastodon)
      E2E_MASTODON_DIRETORIO=$SUT_DIR \
        E2E_MASTODON_DRIVER=$RAIZ/drivers/mastodon/driver.sh \
        E2E_BANCADA_CA_EXTRA=$GTS_DIR/.bancada/ca-raiz.crt \
        bash "$SUT_DIR/provisionar.sh" \
        >>"$PACOTE/logs/provisionamento.log" 2>&1 \
        || erro ERR_BANCADA_PROVISIONAMENTO \
          "o provisionamento do Mastodon falhou (log no pacote)"
      ;;
    pixelfed)
      E2E_PIXELFED_DIRETORIO=$SUT_DIR \
        E2E_PIXELFED_DRIVER=$RAIZ/drivers/pixelfed/driver.sh \
        E2E_BANCADA_CA_EXTRA=$GTS_DIR/.bancada/ca-raiz.crt \
        bash "$SUT_DIR/provisionar.sh" \
        >>"$PACOTE/logs/provisionamento.log" 2>&1 \
        || erro ERR_BANCADA_PROVISIONAMENTO \
          "o provisionamento do Pixelfed falhou (log no pacote)"
      ;;
    misskey)
      # a fiação conjunta tem a forma deste SUT: a
      # entrega da confiança ao par acontece DENTRO
      # deste provisionamento, antes da afirmação
      # de federação dele (a entrega_confianca_ao_par
      # do filho A, molde do #106 — a raiz deste
      # harness anexada à loja do GoToSocial, que é
      # o E2E_BANCADA_CA_EXTRA, com o restart e a
      # espera do boot pagos por quem reinicia); a
      # colheita do runner, abaixo, encontra a raiz
      # já no bundle e é no-op pra este SUT, como
      # pro Pixelfed
      E2E_MISSKEY_DIRETORIO=$SUT_DIR \
        E2E_MISSKEY_DRIVER=$RAIZ/drivers/misskey/driver.sh \
        E2E_BANCADA_CA_EXTRA=$GTS_DIR/.bancada/ca-raiz.crt \
        bash "$SUT_DIR/provisionar.sh" \
        >>"$PACOTE/logs/provisionamento.log" 2>&1 \
        || erro ERR_BANCADA_PROVISIONAMENTO \
          "o provisionamento do Misskey falhou (log no pacote)"
      ;;
    lemmy)
      # a fiação conjunta tem a forma deste SUT: a
      # entrega da confiança ao par acontece DENTRO
      # deste provisionamento, antes da afirmação
      # de federação dele (a entrega_confianca_ao_par
      # do filho A, molde do #106 — a raiz deste
      # harness anexada à loja do GoToSocial, que é
      # o E2E_BANCADA_CA_EXTRA, com o restart e a
      # espera do boot pagos por quem reinicia); a
      # colheita do runner, abaixo, encontra a raiz
      # já no bundle e é no-op pra este SUT, como
      # pro Pixelfed e pro Misskey
      E2E_LEMMY_DIRETORIO=$SUT_DIR \
        E2E_LEMMY_DRIVER=$RAIZ/drivers/lemmy/driver.sh \
        E2E_BANCADA_CA_EXTRA=$GTS_DIR/.bancada/ca-raiz.crt \
        bash "$SUT_DIR/provisionar.sh" \
        >>"$PACOTE/logs/provisionamento.log" 2>&1 \
        || erro ERR_BANCADA_PROVISIONAMENTO \
          "o provisionamento do Lemmy falhou (log no pacote)"
      ;;
  esac
  # e o test server valida o SUT: a CA do SUT entra
  # no arquivo de confiança do daemon do GoToSocial,
  # com restart (a fiação conjunta é do runner:
  # docs/trama.md e docs/archelon.md)
  if [ -f "$SUT_DIR/.bancada/ca-raiz.crt" ] \
    && ! grep -qF "$(sed -n '2p' "$SUT_DIR/.bancada/ca-raiz.crt")" \
      "$GTS_DIR/.bancada/ca-raiz.crt" 2>/dev/null; then
    cat "$SUT_DIR/.bancada/ca-raiz.crt" \
      >>"$GTS_DIR/.bancada/ca-raiz.crt"
    docker compose -f "$GTS_DIR/compose.yaml" \
      restart gotosocial >>"$PACOTE/logs/provisionamento.log" 2>&1 \
      || erro ERR_BANCADA_PROVISIONAMENTO \
        "o restart do GoToSocial sobre o bundle conjunto falhou"
    # quem reinicia paga a espera do boot (ticket #45):
    # o restart retorna no Started e o daemon leva
    # segundos pra responder (14s na rodada inaugural
    # na main 29887a7) — sem a espera, o passo 0
    # resolve em ~1s e o passo 1 bate no Caddy com o
    # GtS ainda subindo (HTTP 503), e a coreografia
    # inteira cai como dependente do passo 1. A espera
    # é a do boot, com gatilho nomeado próprio, e o
    # provisiona só retorna com o daemon respondendo
    esperar GTS_REINICIO_CONJUNTO sonda_boot_conjunto "$T_BOOT" \
      >>"$PACOTE/logs/provisionamento.log" 2>&1 \
      || erro ERR_BANCADA_PROVISIONAMENTO \
        "o GoToSocial não voltou do restart conjunto em ${T_BOOT}s (log no pacote)"
  fi
}

monta_drivers() {
  mkdir -p "$PACOTE/bin"
  # os wrappers NÃO trazem o valor do token (ticket
  # #37): eles o resolvem na invocação, lendo o .env do
  # harness — que mora fora do pacote. O mesmo arquivo
  # é o wrapper vivo da rodada e o modelo que o pacote
  # guarda: nenhum valor de segredo é escrito no pacote
  # por construção (a varredura do fechamento é a
  # segunda tranca, pras vias que não são esta)
  cat >"$PACOTE/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_GTS_URL=https://probe.local
export E2E_GTS_TOKEN=\$(sed -n 's/^E2E_GTS_TOKEN=//p' "$GTS_DIR/.env" | tail -n 1)
export E2E_GTS_ESTADO=$PACOTE/estado-a
export E2E_GTS_CURL=$GTS_DIR/.bancada/curl-bancada.sh
exec $RAIZ/drivers/gotosocial/driver.sh "\$@"
EOF
  case $SUT in
    trama)
      cat >"$PACOTE/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_TRAMA_URL=https://tested.local
export E2E_TRAMA_TOKEN=\$(sed -n 's/^E2E_TRAMA_TOKEN=//p' "$SUT_DIR/.env" | tail -n 1)
export E2E_TRAMA_ESTADO=$PACOTE/estado-b
export E2E_TRAMA_CURL=$SUT_DIR/.bancada/curl-bancada.sh
export E2E_TRAMA_PAR_URL=https://probe.local
exec $RAIZ/drivers/trama/driver.sh "\$@"
EOF
      ;;
    archelon)
      cat >"$PACOTE/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_ARCHELON_URL=https://tested.local
export E2E_ARCHELON_TOKEN=\$(sed -n 's/^E2E_ARCHELON_TOKEN=//p' "$SUT_DIR/.env" | tail -n 1)
export E2E_ARCHELON_ESTADO=$PACOTE/estado-b
export E2E_ARCHELON_CURL=$SUT_DIR/.bancada/curl-bancada.sh
exec $RAIZ/drivers/archelon/driver.sh "\$@"
EOF
      ;;
    mastodon)
      cat >"$PACOTE/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_MASTODON_URL=https://tested.local
export E2E_MASTODON_TOKEN=\$(sed -n 's/^E2E_MASTODON_TOKEN=//p' "$SUT_DIR/.env" | tail -n 1)
export E2E_MASTODON_ESTADO=$PACOTE/estado-b
export E2E_MASTODON_CURL=$SUT_DIR/.bancada/curl-bancada.sh
exec $RAIZ/drivers/mastodon/driver.sh "\$@"
EOF
      ;;
    pixelfed)
      cat >"$PACOTE/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_PIXELFED_URL=https://tested.local
export E2E_PIXELFED_TOKEN=\$(sed -n 's/^E2E_PIXELFED_TOKEN=//p' "$SUT_DIR/.env" | tail -n 1)
export E2E_PIXELFED_ESTADO=$PACOTE/estado-b
export E2E_PIXELFED_CURL=$SUT_DIR/.bancada/curl-bancada.sh
exec $RAIZ/drivers/pixelfed/driver.sh "\$@"
EOF
      ;;
    misskey)
      cat >"$PACOTE/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_MISSKEY_URL=https://tested.local
export E2E_MISSKEY_TOKEN=\$(sed -n 's/^E2E_MISSKEY_TOKEN=//p' "$SUT_DIR/.env" | tail -n 1)
export E2E_MISSKEY_ESTADO=$PACOTE/estado-b
export E2E_MISSKEY_CURL=$SUT_DIR/.bancada/curl-bancada.sh
exec $RAIZ/drivers/misskey/driver.sh "\$@"
EOF
      ;;
    lemmy)
      cat >"$PACOTE/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_LEMMY_URL=https://tested.local
export E2E_LEMMY_TOKEN=\$(sed -n 's/^E2E_LEMMY_TOKEN=//p' "$SUT_DIR/.env" | tail -n 1)
export E2E_LEMMY_ESTADO=$PACOTE/estado-b
export E2E_LEMMY_CURL=$SUT_DIR/.bancada/curl-bancada.sh
exec $RAIZ/drivers/lemmy/driver.sh "\$@"
EOF
      ;;
  esac
  chmod +x "$PACOTE/bin/drv-a" "$PACOTE/bin/drv-b"
  DRV_A=$PACOTE/bin/drv-a
  DRV_B=$PACOTE/bin/drv-b
}

pacote_ofensores() {
  # pacote_ofensores: a busca da segunda tranca do
  # pacote sem segredo (ticket #37) — procura os
  # valores dos tokens e das senhas da rodada, lidos
  # dos .env dos dois harnesses, em TODOS os arquivos
  # do pacote (logs, transcrição, corpus, rodada.json,
  # wrappers, estado) e imprime os arquivos
  # ofensores, um por linha, ordenados e sem
  # repetir; vazio = pacote limpo. Lê os .env nos
  # dois modos do runner: com
  # E2E_PULAR_PROVISIONAMENTO o runner não monta
  # wrapper nenhum, mas a transcrição de um driver
  # que vaze continua sendo pacote, e o .env continua
  # existindo. A busca é uma só pros dois usos: o
  # fechamento (varre_pacote, abaixo) morre nomeado
  # com a lista; a colheita do abort (colhe_aborto,
  # ticket #104) remove os arquivos da lista e
  # registra a remoção.
  local ofensores="" chave valor achados
  for chave in E2E_GTS_TOKEN E2E_GTS_SENHA_ALICE; do
    valor=$(le_env "$GTS_DIR/.env" "$chave")
    [ -n "$valor" ] || continue
    achados=$(grep -rF -l -e "$valor" "$PACOTE" 2>/dev/null || true)
    [ -n "$achados" ] && ofensores="$ofensores$achados
"
  done
  # as chaves de segredo do SUT selecionado: o Trama
  # tem token e senha; o archelon, só o token (a
  # automação dele é token de CLI, sem senha —
  # docs/archelon.md); o Mastodon, o token e os
  # segredos da instância que o provisionamento
  # gera no .env da rodada (os de sessão e
  # cifragem, a chave privada VAPID e a senha do
  # banco interno — a senha da bia nunca pousa em
  # arquivo, então não há o que varrer dela:
  # docs/mastodon.md); o Pixelfed, o token e os
  # segredos da instância que o provisionamento
  # gera no host pro .env (o APP_KEY do Laravel e
  # as senhas do MySQL, do banco e do root — a
  # senha da bia também nunca pousa em arquivo:
  # docs/pixelfed.md); o Misskey, o token da bia,
  # o token da raiz e os segredos da instância que
  # o provisionamento gera no .env (a senha do
  # Postgres e o setupPassword — as senhas das
  # contas nunca pousam em arquivo:
  # docs/misskey.md); o Lemmy, o token da bia e os
  # segredos da instância que o provisionamento
  # gera no .env (a senha do Postgres, a senha do
  # admin do bloco setup e a chave do pictrs — a
  # senha da bia nunca pousa em arquivo:
  # docs/lemmy.md)
  local chaves_sut
  case $SUT in
    trama) chaves_sut="E2E_TRAMA_TOKEN E2E_TRAMA_SENHA_BIA" ;;
    archelon) chaves_sut="E2E_ARCHELON_TOKEN" ;;
    mastodon) chaves_sut="E2E_MASTODON_TOKEN E2E_MASTODON_SECRET_KEY_BASE E2E_MASTODON_OTP_SECRET E2E_MASTODON_VAPID_PRIVATE_KEY E2E_MASTODON_DB_SENHA E2E_MASTODON_ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY E2E_MASTODON_ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY E2E_MASTODON_ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT" ;;
    pixelfed) chaves_sut="E2E_PIXELFED_TOKEN E2E_PIXELFED_APP_KEY E2E_PIXELFED_DB_SENHA E2E_PIXELFED_DB_SENHA_ROOT" ;;
    misskey) chaves_sut="E2E_MISSKEY_TOKEN E2E_MISSKEY_TOKEN_RAIZ E2E_MISSKEY_DB_SENHA E2E_MISSKEY_SETUP_PASSWORD" ;;
    lemmy) chaves_sut="E2E_LEMMY_TOKEN E2E_LEMMY_DB_SENHA E2E_LEMMY_ADMIN_SENHA E2E_LEMMY_PICTRS_CHAVE" ;;
  esac
  for chave in $chaves_sut; do
    valor=$(le_env "$SUT_DIR/.env" "$chave")
    [ -n "$valor" ] || continue
    achados=$(grep -rF -l -e "$valor" "$PACOTE" 2>/dev/null || true)
    [ -n "$achados" ] && ofensores="$ofensores$achados
"
  done
  # a lista dos ofensores, uma vez cada, sem os
  # valores: um por linha, ordenada
  if [ -n "$ofensores" ]; then
    printf '%s' "$ofensores" | sort -u
  fi
}

varre_pacote() {
  # varre_pacote: a segunda tranca no fechamento
  # (ticket #37) — roda depois de todas as escritas
  # do pacote e antes da linha da tabela; a busca é
  # a do pacote_ofensores, e achou qualquer valor:
  # morre ERR_PACOTE_SEGREDO listando os arquivos
  # ofensores — os valores, nunca.
  local lista
  lista=$(pacote_ofensores | tr '\n' ' ')
  if [ -n "$lista" ]; then
    erro ERR_PACOTE_SEGREDO \
      "o pacote da rodada $RUN_ID contém valor de token/senha da rodada nos arquivos: $lista— pacote com segredo não se anexa nem se referencia: o fechamento foi recusado antes da linha da tabela"
  fi
}

# _drv <lado> <driver> <op...>: invoca o driver no
# contexto do contrato e registra a chamada na
# transcrição do pacote (stdout volta pro chamador; o
# stderr fica em transcricao/<lado>.err — e é DESSE
# arquivo que o ultimo_erro lê a causa da falha, ver
# abaixo).
_drv() {
  local lado=$1 drv=$2
  shift 2
  local out rc errf=$PACOTE/transcricao/.$lado.err
  out=$(E2E_RUN_ID=$RUN_ID \
    E2E_USUARIA=$([ "$lado" = a ] && echo "$HANDLE_A" || echo "$HANDLE_B") \
    E2E_PAR=$([ "$lado" = a ] && echo "$HANDLE_B" || echo "$HANDLE_A") \
    E2E_CORPUS_DIR=$CORPUS_DIR \
    "$drv" "$@" 2>"$errf") && rc=0 || rc=$?
  {
    printf '$ %s %s\n' "$drv" "$*"
    printf '%s\n' "$out"
    printf '[rc=%d]\n' "$rc"
    cat "$errf"
  } >>"$PACOTE/transcricao/$lado.log"
  printf '%s' "$out"
  return $rc
}
drv_a() { _drv a "$DRV_A" "$@"; }
drv_b() { _drv b "$DRV_B" "$@"; }
ultimo_erro() {
  # ultimo_erro <lado>: a causa da última chamada do
  # driver daquele lado, lida do arquivo de stderr
  # que o _drv grava a cada invocação
  # (transcricao/.<lado>.err) — nunca de variável: a
  # ação roda em subshell (a substituição de comando
  # da acao) e variável gravada lá dentro não persiste
  # no pai, então o passos.jsonl registrava
  # "ação saiu 2: " SEM a causa (ticket #45). A causa
  # é a linha do erro nomeado (ERR_*); sem linha
  # nomeada, a última linha significativa — nunca a
  # primeira cega: o stderr de driver carrega ruído
  # (o Creating do compose) antes do erro.
  local errf=$PACOTE/transcricao/.$1.err
  [ -f "$errf" ] || return 0
  local nomeado
  nomeado=$(grep -m 1 'ERR_' "$errf" || true)
  if [ -n "$nomeado" ]; then
    printf '%s' "$nomeado"
  else
    grep -v '^[[:space:]]*$' "$errf" | tail -n 1
  fi
}

# ----------------------------------------------------------------
# A máquina de passos (o mesmo modelo da suíte do #4)
# ----------------------------------------------------------------

CAP_A=""
CAP_B=""
declara() {
  local caps
  if [ "$1" = a ]; then caps=$CAP_A; else caps=$CAP_B; fi
  printf '%s\n' "$caps" | grep -qxF "$2"
}

BLOQUEIO=""
BLOQUEIO_CAUSA=""
declare -a VEREDITOS=()
declare -a NOTAS=()

registra() {
  # registra <passo> <ação> <sonda> <espera_s> <veredito> <evidência>
  jq -nc \
    --argjson passo "$1" --arg acao "$2" --arg sonda "$3" \
    --argjson espera_s "$4" --arg veredito "$5" \
    --arg evidencia "$6" \
    '{passo: $passo, acao: $acao, sonda: $sonda,
      espera_s: $espera_s, veredito: $veredito,
      evidencia: $evidencia}' >>"$PACOTE/passos.jsonl"
  VEREDITOS[$1]=$5
  NOTAS[$1]=$6
  printf 'passo %s: %s — %s\n' "$1" "$5" "$6"
}

veredito_bloqueado() {
  # veredito_bloqueado <passo> <ação>: registra o passo
  # dependente do bloqueio corrente; 0 se não há.
  local n=$1 acao=$2
  if [ "$BLOQUEIO" = "falha" ]; then
    registra "$n" "$acao" "" 0 "falha" \
      "depende de: $BLOQUEIO_CAUSA"
    return 0
  fi
  if [ "$BLOQUEIO" = "suporte" ]; then
    registra "$n" "$acao" "" 0 "não suportado" \
      "depende de: $BLOQUEIO_CAUSA"
    return 0
  fi
  return 1
}

portao() {
  # portao <passo> <ação> <lado:op>...: 0 = o passo
  # roda; 1 = já registrado como dependente ou como
  # não suportado por capacidade.
  local n=$1 acao=$2
  shift 2
  if veredito_bloqueado "$n" "$acao"; then
    return 1
  fi
  local par lado op
  for par in "$@"; do
    lado=${par%%:*}
    op=${par#*:}
    if ! declara "$lado" "$op"; then
      BLOQUEIO="suporte"
      BLOQUEIO_CAUSA="operação $op não declarada pelo lado $lado (passo $n)"
      registra "$n" "$acao" "" 0 "não suportado" "$BLOQUEIO_CAUSA"
      return 1
    fi
  done
  return 0
}

bloqueia_falha() {
  BLOQUEIO="falha"
  BLOQUEIO_CAUSA=$1
}

OUT=""
RC=0
acao() {
  # acao <passo> <lado> <comando...>: ação de driver
  # tem que sair 0; devolve a saída em OUT.
  local n=$1 lado=$2
  shift 2
  OUT=$("$@") && RC=0 || RC=$?
  if [ "$RC" -ne 0 ]; then
    registra "$n" "$*" "" 0 "falha" \
      "ação saiu $RC: $(ultimo_erro "$lado")"
    bloqueia_falha "passo $n"
    return 1
  fi
  return 0
}

confirma() {
  # confirma <passo> <nome> <timeout> <sonda>: o wait
  # trigger do passo; registra com o tempo decorrido.
  local n=$1 nome=$2 timeout=$3 sonda=$4
  local ini=$SECONDS saida rc
  saida=$(esperar "$nome" "$sonda" "$timeout" 2>&1) && rc=0 || rc=$?
  if [ "$rc" -ne 0 ]; then
    registra "$n" "" "$nome" $((SECONDS - ini)) "falha" \
      "confirmação $nome: $(printf '%s\n' "$saida" | head -n 1)"
    bloqueia_falha "passo $n (confirmação $nome)"
    return 1
  fi
  ESPERA_ULTIMA=$((SECONDS - ini))
  return 0
}

# sondas nomeadas das contagens e das listas
sonda_contem() {
  local drv=$1 op=$2 handle=$3 lista
  lista=$("$drv" "$op") || return $?
  printf '%s\n' "$lista" | grep -qx "$handle"
}
# sonda_vivo <drv> <alvo>: o post existe e está vivo
# pro próprio lado (sumiu? sai 1) — é a forma, pela
# interface do contrato, da confirmação do passo 1 da
# SPEC ("P1 no outbox do test server").
sonda_vivo() {
  local drv=$1 alvo=$2
  "$drv" "sumiu?" "$alvo"
  [ $? -eq 1 ]
}

sonda_contagem() {
  local drv=$1 op=$2 alvo=$3 esperado=$4 n
  n=$("$drv" "$op" "$alvo") || return $?
  [ "$n" = "$esperado" ]
}

ESPERA_ULTIMA=0
REF_B_P1=""
REF_B_R=""
# as referências da trilha de grupo (ticket #132):
# a resposta da alice no fio da comunidade e o
# post de mídia da bia nela
REF_A_R=""
REF_B_P3=""

# ----------------------------------------------------------------
# Os passos 0–10 (a coreografia da SPEC-001)
# ----------------------------------------------------------------

passo0() {
  # a prova negativa de vazamento: tentar alcançar
  # fora da rede selada a partir da sonda TEM que
  # falhar; alcançar é o vazamento.
  local sonda=${E2E_SONDA_EGRESS:-}
  if [ -z "$sonda" ]; then
    sonda="$GTS_DIR/.bancada/curl-bancada.sh -sS --max-time 10 https://example.com/"
  fi
  if $sonda >/dev/null 2>&1; then
    registra 0 "sonda tenta alcançar fora da rede selada" \
      "egress" 0 "falha" \
      "a sonda ALCANÇOU fora da rede: a bancada não está selada"
    bloqueia_falha "passo 0"
  else
    registra 0 "sonda tenta alcançar fora da rede selada" \
      "egress" 0 "passa" \
      "a tentativa de egress falhou: rede selada"
  fi
}

passo1() {
  portao 1 "test server posta P1" a:postar "a:recebeu?" || return
  acao 1 a drv_a postar P1 || return
  confirma 1 PASSO1_OUTBOX "$T_PROP" "sonda_vivo drv_a P1" || return
  registra 1 "test server posta P1" "PASSO1_OUTBOX" \
    "$ESPERA_ULTIMA" "passa" "P1 observável no test server"
}

passo2() {
  if [ "$SUT" = "lemmy" ] && ! declara b seguir; then
    # a forma desta linha (docs/lemmy.md, seção
    # «Executor»): o veredito sai da declaração — a
    # usuária do Lemmy não assina Person — e NÃO
    # arma o bloqueio de suporte da máquina
    # genérica: o vínculo desta linha não nasce
    # aqui, nasce no passo 3, na forma adaptada (a
    # alice assina a comunidade), e é dele que os
    # passos seguintes dependem
    registra 2 "SUT segue o test server" "" 0 \
      "não suportado" \
      "operação seguir não declarada pelo lado b (passo 2) — a bia não assina Person; o vínculo desta linha nasce no passo 3, na forma adaptada (a alice assina a comunidade)"
    return
  fi
  portao 2 "SUT segue o test server" b:seguir a:seguidoras || return
  acao 2 b drv_b seguir "$HANDLE_A" || return
  confirma 2 PASSO2_SEGUIDORAS "$T_PROP" \
    "sonda_contem drv_a seguidoras $HANDLE_B" || return
  registra 2 "SUT segue o test server" "PASSO2_SEGUIDORAS" \
    "$ESPERA_ULTIMA" "passa" "bia consta das seguidoras da alice"
}

passo3() {
  if [ "$SUT" = "lemmy" ]; then
    # a forma adaptada (a adaptação-mãe do mapa do
    # #126): quem assina é a alice, e o alvo é a
    # COMUNIDADE — é dela que o conteúdo da bia
    # distribui. A confirmação é o Accept
    # observável no lado do test server: a
    # comunidade consta do seguindo da alice (a
    # lista só carrega follows aceitos, e a
    # comunidade aceita automaticamente, por
    # desenho do produto). A contagem de
    # assinantes no lado do SUT não é superfície
    # do contrato (seguidoras fala da Person):
    # o mesmo fato se confirma pelo lado do par,
    # e a distribuição em si se prova no passo 4
    portao 3 "test server assina a comunidade do SUT" \
      a:seguir || return
    acao 3 a drv_a seguir "$HANDLE_COMUNIDADE" || return
    confirma 3 PASSO3_SEGUINDO_COMUNIDADE "$T_PROP" \
      "sonda_contem drv_a seguindo $HANDLE_COMUNIDADE" \
      || return
    registra 3 "test server assina a comunidade do SUT" \
      "PASSO3_SEGUINDO_COMUNIDADE" "$ESPERA_ULTIMA" \
      "passa" \
      "a alice assina a comunidade $HANDLE_COMUNIDADE: o Accept consta do seguindo dela"
    return
  fi
  portao 3 "test server segue o SUT de volta" a:seguir b:seguidoras || return
  acao 3 a drv_a seguir "$HANDLE_B" || return
  confirma 3 PASSO3_SEGUIDORAS "$T_PROP" \
    "sonda_contem drv_b seguidoras $HANDLE_A" || return
  registra 3 "test server segue o SUT de volta" "PASSO3_SEGUIDORAS" \
    "$ESPERA_ULTIMA" "passa" "alice consta das seguidoras da bia"
}

passo4() {
  portao 4 "SUT posta P1" b:postar "a:recebeu?" || return
  acao 4 b drv_b postar P1 || return
  REF_B_P1=$OUT
  confirma 4 PASSO4_RECEBEU "$T_PROP" 'drv_a "recebeu?" P1' || return
  registra 4 "SUT posta P1" "PASSO4_RECEBEU" \
    "$ESPERA_ULTIMA" "passa" "o Create do P1 da bia chegou ao test server"
}

passo5() {
  portao 5 "test server curte o P1 do SUT e posta P2" \
    a:curtir b:curtidas a:postar "b:recebeu?" || return
  acao 5 a drv_a curtir P1 || return
  confirma 5 PASSO5_CURTIDAS "$T_CONT" \
    "sonda_contagem drv_b curtidas P1 1" || return
  acao 5 a drv_a postar P2 || return
  confirma 5 PASSO5_RECEBEU "$T_PROP" 'drv_b "recebeu?" P2' || return
  registra 5 "test server curte o P1 do SUT e posta P2" \
    "PASSO5_RECEBEU" "$ESPERA_ULTIMA" "passa" \
    "a curtida conta 1 no SUT e o P2 é observável pela bia"
}

passo6() {
  portao 6 "SUT curte o P2 e responde" \
    b:curtir a:curtidas b:responder "a:recebeu?" || return
  acao 6 b drv_b curtir P2 || return
  confirma 6 PASSO6_CURTIDAS "$T_CONT" \
    "sonda_contagem drv_a curtidas P2 1" || return
  acao 6 b drv_b responder P2 P4 || return
  REF_B_R=$OUT
  confirma 6 PASSO6_RECEBEU "$T_PROP" \
    "drv_a \"recebeu?\" $REF_B_R" || return
  registra 6 "SUT curte o P2 e responde" "PASSO6_RECEBEU" \
    "$ESPERA_ULTIMA" "passa" \
    "o Like conta 1 e a reply da bia chegou ao test server"
}

passo7() {
  if [ "$SUT" = "lemmy" ] && ! declara b reposts; then
    # o veredito deste passo, nesta linha, é da
    # DECLARAÇÃO, não da cascata (docs/lemmy.md):
    # repostar/reposts não têm superfície em
    # nenhum estado da rodada — a usuária não
    # anuncia e não há contagem de anúncios; o
    # Announce é ato da comunidade. Com o bloqueio
    # armado nos passos 3/4 (a rodada morta no
    # vínculo ou no conteúdo), o dependente herda
    # nomeado; armado no passo 5, o passo continua
    # não suportado (ele também dependeria do 6,
    # e a nota o diz)
    case ${BLOQUEIO:+$BLOQUEIO_CAUSA} in
      "" | "passo 5"*) ;;
      *)
        veredito_bloqueado 7 \
          "test server reposta a reply do SUT"
        return
        ;;
    esac
    registra 7 "test server reposta a reply do SUT" \
      "" 0 "não suportado" \
      "operação reposts não declarada pelo lado b (passo 7) — a usuária do Lemmy não anuncia e não há contagem de anúncios: o Announce é ato da comunidade (o passo também dependeria do 6 nesta linha)"
    return
  fi
  portao 7 "test server reposta a reply do SUT" \
    a:repostar b:reposts || return
  acao 7 a drv_a repostar "$REF_B_R" || return
  confirma 7 PASSO7_REPOSTS "$T_CONT" \
    "sonda_contagem drv_b reposts $REF_B_R 1" || return
  registra 7 "test server reposta a reply do SUT" \
    "PASSO7_REPOSTS" "$ESPERA_ULTIMA" "passa" \
    "o Announce conta 1 na reply da bia"
}

# libera_falha_p5_lemmy: na linha do Lemmy, a
# falha do passo 5 (o P2 avulso que o produto não
# ingere) só tem um dependente — o passo 6, que já
# a herdou quando esta função roda. Os passos 8 e
# 9 dependem do vínculo (passo 3) e do P1 (passo
# 4), não do P2: com a causa armada no passo 5, ela
# se libera; armada nos passos 3/4, ela fica e os
# dependentes herdam nomeado. Fora da linha do
# Lemmy, é no-op.
libera_falha_p5_lemmy() {
  [ "$SUT" = "lemmy" ] || return 0
  [ "$BLOQUEIO" = "falha" ] || return 0
  case $BLOQUEIO_CAUSA in
    "passo 5"*)
      BLOQUEIO=""
      BLOQUEIO_CAUSA=""
      ;;
  esac
}

passo8() {
  libera_falha_p5_lemmy
  portao 8 "SUT deleta o P1" b:deletar "a:sumiu?" "b:sumiu?" || return
  acao 8 b drv_b deletar P1 || return
  confirma 8 PASSO8_SUMIU_PAR "$T_PROP" 'drv_a "sumiu?" P1' || return
  confirma 8 PASSO8_SUMIU_PROPRIO "$T_PROP" \
    "drv_b \"sumiu?\" $REF_B_P1" || return
  registra 8 "SUT deleta o P1" "PASSO8_SUMIU_PAR" \
    "$ESPERA_ULTIMA" "passa" \
    "o P1 da bia sumiu dos dois lados"
}

passo9() {
  libera_falha_p5_lemmy
  portao 9 "test server bloqueia o SUT; SUT posta P3" \
    a:bloquear b:postar "a:recebeu?" || return
  acao 9 a drv_a bloquear "$HANDLE_B" || return
  acao 9 b drv_b postar P3 || return
  local ini=$SECONDS saida rc
  saida=$(esperar RECEBEU_P3 'drv_a "recebeu?" P3' "$T_NEG" 2>&1) \
    && rc=0 || rc=$?
  if [ "$rc" -eq 1 ] \
    && printf '%s' "$saida" | grep -q 'ERR_ESPERA_RECEBEU_P3'; then
    registra 9 "test server bloqueia o SUT; SUT posta P3" \
      "RECEBEU_P3" $((SECONDS - ini)) "passa" \
      "o P3 não chegou dentro do timeout curto: o bloqueio vale"
  elif [ "$rc" -eq 0 ]; then
    registra 9 "test server bloqueia o SUT; SUT posta P3" \
      "RECEBEU_P3" $((SECONDS - ini)) "falha" \
      "o P3 chegou apesar do bloqueio"
    bloqueia_falha "passo 9"
  else
    registra 9 "test server bloqueia o SUT; SUT posta P3" \
      "RECEBEU_P3" $((SECONDS - ini)) "falha" \
      "confirmação negativa inconclusiva (rc=$rc)"
    bloqueia_falha "passo 9"
  fi
}

# ----------------------------------------------------------------
# A trilha de grupo (ticket #132): a coreografia
# do Lemmy — a comunidade como distribuidora
# ----------------------------------------------------------------
# A segunda linha da decisão do #126: ao lado da
# linha padrão (que não se dobra e mede a
# divergência), a trilha escrita nos termos do
# produto — o conteúdo mora na comunidade, a
# comunidade distribui pros assinantes, e o fio
# de comentários, os votos e a deleção atravessam
# a federação (docs/lemmy.md, seção «A
# coreografia do Lemmy»). A régua declarada é
# passar em todas. Os passos 0, 1 e 10 são os da
# linha padrão, sem mudança; os passos 2–9 são os
# desta seção. Toda ação e toda observação usam
# só operações declaradas pelo driver do filho A
# (8 das 13): a trilha passa no portão de
# declaração por construção. O P4 não entra,
# nomeado no desenho: o driver o recusa por item
# (o produto não tem o aviso na superfície
# declarada) — as duas falas do fio usam o P2.

passo2_grupo() {
  # o vínculo da trilha é o Follow do ator Group:
  # a alice assina a comunidade. A confirmação é
  # o Accept observável no lado do test server —
  # a lista do seguindo só carrega follows
  # aceitos, e a comunidade aceita
  # automaticamente, por desenho do produto
  portao 2 "test server assina a comunidade do SUT" \
    a:seguir || return
  acao 2 a drv_a seguir "$HANDLE_COMUNIDADE" || return
  confirma 2 GRUPO2_SEGUINDO_COMUNIDADE "$T_PROP" \
    "sonda_contem drv_a seguindo $HANDLE_COMUNIDADE" \
    || return
  registra 2 "test server assina a comunidade do SUT" \
    "GRUPO2_SEGUINDO_COMUNIDADE" "$ESPERA_ULTIMA" \
    "passa" \
    "a alice assina a comunidade $HANDLE_COMUNIDADE: o Accept consta do seguindo dela"
}

passo3_grupo() {
  # a bia posta o P1 NA COMUNIDADE — é dela que
  # ele distribui pros assinantes
  portao 3 "SUT posta P1 na comunidade" \
    b:postar "a:recebeu?" || return
  acao 3 b drv_b postar P1 || return
  REF_B_P1=$OUT
  confirma 3 GRUPO3_RECEBEU "$T_PROP" \
    'drv_a "recebeu?" P1' || return
  registra 3 "SUT posta P1 na comunidade" \
    "GRUPO3_RECEBEU" "$ESPERA_ULTIMA" "passa" \
    "o P1 da bia, postado na comunidade, chegou à assinante pelo Announce dela"
}

passo4_grupo() {
  # o voto é o Like sobre o post da comunidade; a
  # contagem lê os upvotes no SUT (nunca o score)
  portao 4 "test server vota no P1 do SUT" \
    a:curtir b:curtidas || return
  acao 4 a drv_a curtir P1 || return
  confirma 4 GRUPO4_CURTIDAS "$T_CONT" \
    "sonda_contagem drv_b curtidas P1 1" || return
  registra 4 "test server vota no P1 do SUT" \
    "GRUPO4_CURTIDAS" "$ESPERA_ULTIMA" "passa" \
    "o voto da alice conta 1 nos upvotes do P1 da bia"
}

passo5_grupo() {
  # o comentário remoto sobre post conhecido: a
  # ingestão que o Lemmy faz de resposta de fora
  # (a alternativa registrada no mapa do #126,
  # adotada nesta trilha). A confirmação é por
  # referência, pelo resolve_object do SUT
  portao 5 "test server responde ao P1 do SUT" \
    a:responder "b:recebeu?" || return
  acao 5 a drv_a responder P1 P2 || return
  REF_A_R=$OUT
  confirma 5 GRUPO5_RECEBEU "$T_PROP" \
    "drv_b \"recebeu?\" $REF_A_R" || return
  registra 5 "test server responde ao P1 do SUT" \
    "GRUPO5_RECEBEU" "$ESPERA_ULTIMA" "passa" \
    "o comentário remoto da alice foi ingerido e é observável pela bia"
}

passo6_grupo() {
  # o SUT vota na resposta da alice e responde a
  # ela no mesmo fio: o voto se confirma na
  # contagem do test server (o item próprio da
  # alice com o corpus do fio), e a resposta da
  # bia se confirma por referência no test server
  portao 6 "SUT vota na resposta e responde" \
    b:curtir a:curtidas b:responder "a:recebeu?" \
    || return
  acao 6 b drv_b curtir P2 || return
  confirma 6 GRUPO6_CURTIDAS "$T_CONT" \
    "sonda_contagem drv_a curtidas P2 1" || return
  acao 6 b drv_b responder P2 P2 || return
  REF_B_R=$OUT
  confirma 6 GRUPO6_RECEBEU "$T_PROP" \
    "drv_a \"recebeu?\" $REF_B_R" || return
  registra 6 "SUT vota na resposta e responde" \
    "GRUPO6_CURTIDAS" "$ESPERA_ULTIMA" "passa" \
    "o voto da bia conta 1 na resposta da alice e a resposta da bia chegou ao test server"
}

passo7_grupo() {
  # a foto com texto alternativo também mora na
  # comunidade e distribui igual (a superfície
  # plena do postar: upload + url + alt_text)
  portao 7 "SUT posta P3 na comunidade" \
    b:postar "a:recebeu?" || return
  acao 7 b drv_b postar P3 || return
  REF_B_P3=$OUT
  confirma 7 GRUPO7_RECEBEU "$T_PROP" \
    'drv_a "recebeu?" P3' || return
  registra 7 "SUT posta P3 na comunidade" \
    "GRUPO7_RECEBEU" "$ESPERA_ULTIMA" "passa" \
    "o P3 da bia, postado na comunidade, chegou à assinante"
}

passo8_grupo() {
  # a moderação nos termos declarados do driver:
  # o bloqueio LOCAL da bia sobre a alice, com o
  # corte de observação como critério (o molde do
  # bloqueio em todos os drivers). O ban de
  # moderação federado não é superfície
  # declarada do driver do filho A — nomeado no
  # desenho, fora desta trilha. A confirmação é
  # negativa, na forma do passo 9 da SPEC: a
  # resposta da alice tem que SUMIR da observação
  # da bia dentro do timeout curto
  portao 8 "SUT bloqueia o test server (local)" \
    b:bloquear "b:recebeu?" || return
  acao 8 b drv_b bloquear "$HANDLE_A" || return
  local ini=$SECONDS saida rc
  saida=$(esperar GRUPO8_CORTE \
    "drv_b \"recebeu?\" $REF_A_R" "$T_NEG" 2>&1) \
    && rc=0 || rc=$?
  if [ "$rc" -eq 1 ] \
    && printf '%s' "$saida" | grep -q 'ERR_ESPERA_GRUPO8_CORTE'; then
    registra 8 "SUT bloqueia o test server (local)" \
      "GRUPO8_CORTE" $((SECONDS - ini)) "passa" \
      "o conteúdo da alice deixou de ser observável pela bia dentro do timeout curto: o corte do bloqueio vale"
  elif [ "$rc" -eq 0 ]; then
    registra 8 "SUT bloqueia o test server (local)" \
      "GRUPO8_CORTE" $((SECONDS - ini)) "falha" \
      "o conteúdo da alice seguiu observável pela bia apesar do bloqueio"
    bloqueia_falha "passo 8"
  else
    registra 8 "SUT bloqueia o test server (local)" \
      "GRUPO8_CORTE" $((SECONDS - ini)) "falha" \
      "confirmação negativa inconclusiva (rc=$rc)"
    bloqueia_falha "passo 8"
  fi
}

passo9_grupo() {
  # a deleção do post da comunidade: o Delete
  # anunciado tem que sumir com o post dos dois
  # lados — no test server (a assinante) e no
  # próprio SUT
  portao 9 "SUT deleta o P1" \
    b:deletar "a:sumiu?" "b:sumiu?" || return
  acao 9 b drv_b deletar P1 || return
  confirma 9 GRUPO9_SUMIU_PAR "$T_PROP" \
    'drv_a "sumiu?" P1' || return
  confirma 9 GRUPO9_SUMIU_PROPRIO "$T_PROP" \
    "drv_b \"sumiu?\" $REF_B_P1" || return
  registra 9 "SUT deleta o P1" "GRUPO9_SUMIU_PAR" \
    "$ESPERA_ULTIMA" "passa" \
    "o P1 da bia sumiu dos dois lados"
}

# ----------------------------------------------------------------
# A derrubada estrutural (ticket #39)
# ----------------------------------------------------------------
# Quem derruba não é o passo 10: é esta função, e ela
# é obrigação de qualquer saída depois que a subida
# começa. O trap de saída (armado na seção de execução,
# ao começar a subida, com INT/TERM traduzidos pra
# saída) chama derruba preservando o pacote já gravado
# e o código de saída original da rodada — o trap
# limpa, nunca julga: nenhum comando aqui pode falhar
# a saída, e a função devolve sempre 0. O passo 10
# chama a mesma função e registra o veredito dele no
# caminho normal; a marca DERRUBADO garante uma
# execução só (trap depois do passo 10 é no-op, e
# rodada que morre antes dele derruba sem veredito de
# passo 10 — quem morreu foi a rodada, não a limpeza).
SUBIU=0
DERRUBADO=0
# FECHANDO: o fechamento do pacote foi tentado
# (fecha_pacote entrou) — é a marca que separa o
# caminho normal do caminho do abort no trap de
# saída (encerra, ticket #104): quem entrou em
# fecha_pacote fecha (ou morre nomeado) por ele, e
# a colheita do abort não reescreve pacote fechado
# nem pacote recusado pela varredura.
FECHANDO=0
# LOGS_COLETADOS: os logs dos dois lados já foram
# coletados (coleta_logs) — a colheita do abort não
# coleta duas vezes: depois da derrubada do passo
# 10, recoletar escreveria o erro do compose por
# cima do log bom.
LOGS_COLETADOS=0
derruba() {
  [ "$SUBIU" = "1" ] || return 0
  [ "$DERRUBADO" = "0" ] || return 0
  DERRUBADO=1
  # a ordem importa (ticket #41): o SUT desce
  # ANTES do GoToSocial. A rede selada é externa
  # pro SUT e própria do GtS: com os contêineres
  # do SUT ainda ligados a ela, o down do dono
  # não a remove, e o down do SUT não remove rede
  # external: true — na ordem original, a rede
  # ficava órfã na área (rodada inaugural na main
  # 909c472, tulipa-infra#378). Quem usa a rede
  # externa sai antes de quem a possui.
  docker compose -f "$SUT_DIR/compose.yaml" down -v \
    >>"$PACOTE/logs/derrubada.log" 2>&1 || true
  docker compose -f "$GTS_DIR/compose.yaml" down -v \
    >>"$PACOTE/logs/derrubada.log" 2>&1 || true
  return 0
}

coleta_logs() {
  # coleta_logs: os logs dos dois serviços pro pacote
  # — ANTES da derrubada (ticket #45): a coleta morava
  # no fechamento do pacote, que roda depois do passo
  # 10, e o passo 10 derruba; contêiner removido não
  # tem log, e os logs do pacote da rodada inaugural
  # na main 29887a7 saíram com 0 bytes. A ordem
  # estrutural é coletar → derrubar.
  LOGS_COLETADOS=1
  docker compose -f "$GTS_DIR/compose.yaml" logs \
    >"$PACOTE/logs/gotosocial.log" 2>&1 || true
  docker compose -f "$SUT_DIR/compose.yaml" logs \
    >"$PACOTE/logs/${SUT}.log" 2>&1 || true
}

passo10() {
  # a derrubada em si é estrutural (derruba, acima —
  # chamada também pelo trap de saída, ticket #39);
  # o passo 10 é quem registra o veredito dela no
  # caminho normal: roda também com a rodada bloqueada
  # ou falha (SPEC-001). Antes de derrubar, a coleta
  # dos logs (coleta_logs, ticket #45): derrubado o
  # projeto, não há mais log pra coletar.
  coleta_logs
  derruba
  if projeto_de_pe "$GTS_DIR/compose.yaml" \
    || projeto_de_pe "$SUT_DIR/compose.yaml"; then
    registra 10 "derrubada (down -v nos dois projetos)" \
      "" 0 "falha" "restou contêiner da bancada de pé"
  else
    registra 10 "derrubada (down -v nos dois projetos)" \
      "" 0 "passa" "rede e volumes limpos"
  fi
}

# ----------------------------------------------------------------
# A colheita do abort (ticket #104)
# ----------------------------------------------------------------
# Quem morre antes do fechamento — o caso medido é o
# abort do provisionamento — não passava pelo passo
# 10 nem pelo fecha_pacote: o pacote ficava com o log
# do provisionamento e um passos.jsonl vazio, e os
# logs dos dois contêineres morriam com o down -v do
# trap. A colheita monta o pacote parcial ANTES da
# derrubada, com o que houver: os logs dos dois
# lados, os passos sem veredito como "não
# executado", o corpus renderizado e um rodada.json
# parcial com a marca da abortada e o erro nomeado —
# no mesmo formato e no mesmo lugar dos pacotes
# normais. E passa pela mesma varredura de segredos
# do fechamento (pacote parcial também se anexa a
# ticket): ofensor é removido e a remoção
# registrada. A colheita NUNCA mascara o erro
# original: cada parte é guardada (|| true) e a
# função devolve sempre 0 — se ela falhar, o abort
# segue com o erro e o código de saída dele, e a
# falha fica no pacote (o log que o compose não
# serviu carrega o erro dele no lugar do conteúdo).
colhe_aborto() {
  local rc=$1
  local erro_txt=${ERRO_ABORTO:-"saída prematura (código $rc) sem erro nomeado"}
  # (1) os logs dos dois lados, antes da derrubada —
  # e uma vez só: quem o passo 10 já coletou não é
  # coletado de novo (o projeto já desceu, e a
  # recoleta escreveria o erro do compose por cima
  # do log bom)
  if [ "$LOGS_COLETADOS" != "1" ]; then
    coleta_logs || true
  fi
  # (2) os passos sem veredito: não executados, com
  # a evidência nomeando o erro que abortou — o
  # passo 10 inclusive: a derrubada estrutural do
  # trap não é o passo 10 executado, e é o veredito
  # nomeado que guarda a distinção
  local i
  for i in 0 1 2 3 4 5 6 7 8 9 10; do
    if [ -z "${VEREDITOS[$i]:-}" ]; then
      registra "$i" "" "" 0 "não executado" \
        "a rodada abortou antes deste passo: $erro_txt" \
        || true
    fi
  done
  # (3) o corpus, na mesma renderização do
  # fechamento
  local arq nome
  for arq in "$CORPUS_DIR"/P*.txt; do
    nome=$(basename "$arq")
    sed "s/{{run_id}}/$RUN_ID/g" "$arq" \
      >"$PACOTE/corpus/$nome" || true
  done
  # (4) o rodada.json parcial: os campos do formato
  # do fechamento, mais a marca da abortada, o erro
  # nomeado e a contagem de não executados
  local passa=0 falha=0 ns=0 nex=0 v
  for v in "${VEREDITOS[@]}"; do
    case $v in
      passa) passa=$((passa + 1)) ;;
      falha) falha=$((falha + 1)) ;;
      "não executado") nex=$((nex + 1)) ;;
      *) ns=$((ns + 1)) ;;
    esac
  done
  jq -n \
    --arg run_id "$RUN_ID" \
    --arg inicio "$INICIO" --arg fim "$(date -Iseconds)" \
    --arg ts_nome "${E2E_TEST_SERVER_NOME:-GoToSocial}" \
    --arg ts_versao "${E2E_TEST_SERVER_VERSAO:-$(versao_gts)}" \
    --arg sut_nome "${E2E_SUT_NOME:-$SUT_NOME_PADRAO}" \
    --arg sut_versao "${E2E_SUT_VERSAO:-$(versao_sut)}" \
    --arg coreografia "$COREOGRAFIA" \
    --arg erro "$erro_txt" \
    --argjson passa "$passa" --argjson falha "$falha" \
    --argjson nao_suportado "$ns" \
    --argjson nao_executado "$nex" \
    '{run_id: $run_id, inicio: $inicio, fim: $fim,
      estagio: "R",
      test_server: {software: $ts_nome, versao: $ts_versao},
      sut: {software: $sut_nome, versao: $sut_versao},
      coreografia: $coreografia,
      abortada: true, erro: $erro,
      passos: {passa: $passa, falha: $falha,
        nao_suportado: $nao_suportado,
        nao_executado: $nao_executado}}' \
    >"$PACOTE/rodada.json" || true
  # (5) a varredura do pacote parcial: ofensor é
  # removido e a remoção registrada — os valores,
  # nunca
  local ofensores nota="" ofensor
  ofensores=$(pacote_ofensores || true)
  if [ -n "$ofensores" ]; then
    printf '%s\n' "$ofensores" | while IFS= read -r ofensor; do
      [ -n "$ofensor" ] && rm -f "$ofensor" || true
    done
    nota=$(printf '%s' "$ofensores" | tr '\n' ' ')
  fi
  # (6) o registro do abort, por último: o erro
  # nomeado e a nota da varredura. Ele nasce DEPOIS
  # da varredura e não é varrido — por construção,
  # como os wrappers do ticket #37: o conteúdo é o
  # erro nomeado e nomes de arquivo, nunca valores
  {
    printf 'rodada %s abortada: %s\n' "$RUN_ID" "$erro_txt"
    if [ -n "$nota" ]; then
      printf 'varredura do pacote parcial: arquivos removidos por conter valor de token/senha da rodada: %s\n' \
        "$nota"
    fi
  } >"$PACOTE/logs/aborto.log" || true
  return 0
}

encerra() {
  # encerra: o trap de saída da rodada com subida —
  # a colheita do abort (colhe_aborto, ticket #104)
  # ANTES da derrubada estrutural (derruba, ticket
  # #39), e só quando o fechamento não foi tentado:
  # quem entrou em fecha_pacote fecha (ou morre
  # nomeado) por ele, e a colheita não reescreve
  # pacote fechado nem pacote recusado pela
  # varredura. Como a derruba, o encerra limpa e
  # colhe — nunca julga: devolve sempre 0, e o
  # código de saída original da rodada é o que vale.
  local rc=$?
  if [ "$SUBIU" = "1" ] && [ "$FECHANDO" != "1" ]; then
    colhe_aborto "$rc" || true
  fi
  derruba
  return 0
}

# ----------------------------------------------------------------
# O pacote e a tabela
# ----------------------------------------------------------------

fecha_pacote() {
  # o fechamento foi tentado: desta linha em diante,
  # o pacote é dele — a colheita do abort (encerra,
  # ticket #104) não roda mais nesta saída
  FECHANDO=1
  local fim=$1
  # os logs do pacote NÃO são coletados aqui: a
  # coleta é do passo 10, antes da derrubada
  # (coleta_logs, ticket #45) — neste ponto os
  # contêineres já desceram e não haveria log nenhum
  local arq
  for arq in "$CORPUS_DIR"/P*.txt; do
    local nome
    nome=$(basename "$arq")
    sed "s/{{run_id}}/$RUN_ID/g" "$arq" >"$PACOTE/corpus/$nome"
  done
  local passa=0 falha=0 ns=0 v
  for v in "${VEREDITOS[@]}"; do
    case $v in
      passa) passa=$((passa + 1)) ;;
      falha) falha=$((falha + 1)) ;;
      *) ns=$((ns + 1)) ;;
    esac
  done
  jq -n \
    --arg run_id "$RUN_ID" \
    --arg inicio "$INICIO" --arg fim "$fim" \
    --arg ts_nome "${E2E_TEST_SERVER_NOME:-GoToSocial}" \
    --arg ts_versao "${E2E_TEST_SERVER_VERSAO:-$(versao_gts)}" \
    --arg sut_nome "${E2E_SUT_NOME:-$SUT_NOME_PADRAO}" \
    --arg sut_versao "${E2E_SUT_VERSAO:-$(versao_sut)}" \
    --arg coreografia "$COREOGRAFIA" \
    --argjson passa "$passa" --argjson falha "$falha" \
    --argjson nao_suportado "$ns" \
    '{run_id: $run_id, inicio: $inicio, fim: $fim,
      estagio: "R",
      test_server: {software: $ts_nome, versao: $ts_versao},
      sut: {software: $sut_nome, versao: $sut_versao},
      coreografia: $coreografia,
      passos: {passa: $passa, falha: $falha,
        nao_suportado: $nao_suportado}}' \
    >"$PACOTE/rodada.json"
  # a varredura do pacote (ticket #37): depois de TODAS
  # as escritas do pacote (logs, corpus, rodada.json) e
  # ANTES da linha da tabela — pacote sujo não ganha
  # linha nem se declara pronto
  varre_pacote
  # a linha da tabela: acrescenta, nunca reescreve
  local notas="" i
  for i in 0 1 2 3 4 5 6 7 8 9 10; do
    case ${VEREDITOS[$i]:-} in
      "não suportado") notas="$notas passo $i: ${NOTAS[$i]:-}; " ;;
      falha) notas="$notas passo $i FALHA: ${NOTAS[$i]:-}; " ;;
    esac
  done
  [ -n "$notas" ] || notas="sem notas"
  # a linha de uma trilha nomeia a trilha: as
  # colunas são os passos 0–10 DO ROTEIRO QUE
  # RODOU, e é a nota que diz qual foi (ticket
  # #132)
  if [ "$COREOGRAFIA" = "grupo" ]; then
    notas="coreografia: grupo (trilha T-GRUPO); $notas"
  fi
  {
    printf '| %s | R | %s %s | %s %s |' \
      "$(date +%F)" \
      "${E2E_TEST_SERVER_NOME:-GoToSocial}" "${E2E_TEST_SERVER_VERSAO:-$(versao_gts)}" \
      "${E2E_SUT_NOME:-$SUT_NOME_PADRAO}" "${E2E_SUT_VERSAO:-$(versao_sut)}"
    for i in 0 1 2 3 4 5 6 7 8 9 10; do
      printf ' %s |' "${VEREDITOS[$i]:-falha}"
    done
    printf ' %s |\n' "$notas"
  } >>"$TABELA"
}

versao_gts() {
  grep -oE 'gotosocial:[0-9]+\.[0-9]+\.[0-9]+' \
    "$GTS_DIR/compose.yaml" 2>/dev/null \
    | head -n 1 | cut -d: -f2 || printf '?'
}
versao_trama() {
  local pino
  pino=$(le_env "$TRAMA_DIR/.env" E2E_TRAMA_COMMIT)
  [ -n "$pino" ] || pino=${E2E_TRAMA_COMMIT:-?}
  printf '%s' "${pino:0:7}"
}

versao_sut() {
  # versao_sut: a versão do SUT selecionado, como o
  # pacote e a tabela a registram — o Trama é o
  # commit curto do pino; o archelon, a versão da
  # release do .env do harness (com o env.example
  # como repouso, que é onde o pino mora antes da
  # primeira rodada); o Mastodon, a linha pinada
  # do .env do harness, na mesma forma (o pino é
  # parâmetro: a linha da rodada é a que o .env
  # declara — 5.0.4 ou 4.7.10, ticket #70); o
  # Pixelfed, a linha pinada do .env do harness,
  # na mesma forma (0.15.2, ticket #83); o
  # Misskey, a linha pinada do .env do harness,
  # na mesma forma (a versão de calendário do
  # produto, 2026.12.0, ticket #113)
  case $SUT in
    trama) versao_trama ;;
    archelon)
      local v
      v=$(le_env "$SUT_DIR/.env" E2E_ARCHELON_VERSAO)
      [ -n "$v" ] || v=$(le_env "$SUT_DIR/env.example" E2E_ARCHELON_VERSAO)
      [ -n "$v" ] || v=${E2E_ARCHELON_VERSAO:-?}
      printf '%s' "$v"
      ;;
    mastodon)
      local v
      v=$(le_env "$SUT_DIR/.env" E2E_MASTODON_VERSAO)
      [ -n "$v" ] || v=$(le_env "$SUT_DIR/env.example" E2E_MASTODON_VERSAO)
      [ -n "$v" ] || v=${E2E_MASTODON_VERSAO:-?}
      printf '%s' "$v"
      ;;
    pixelfed)
      local v
      v=$(le_env "$SUT_DIR/.env" E2E_PIXELFED_VERSAO)
      [ -n "$v" ] || v=$(le_env "$SUT_DIR/env.example" E2E_PIXELFED_VERSAO)
      [ -n "$v" ] || v=${E2E_PIXELFED_VERSAO:-?}
      printf '%s' "$v"
      ;;
    misskey)
      local v
      v=$(le_env "$SUT_DIR/.env" E2E_MISSKEY_VERSAO)
      [ -n "$v" ] || v=$(le_env "$SUT_DIR/env.example" E2E_MISSKEY_VERSAO)
      [ -n "$v" ] || v=${E2E_MISSKEY_VERSAO:-?}
      printf '%s' "$v"
      ;;
    lemmy)
      local v
      v=$(le_env "$SUT_DIR/.env" E2E_LEMMY_VERSAO)
      [ -n "$v" ] || v=$(le_env "$SUT_DIR/env.example" E2E_LEMMY_VERSAO)
      [ -n "$v" ] || v=${E2E_LEMMY_VERSAO:-?}
      printf '%s' "$v"
      ;;
  esac
}

# ----------------------------------------------------------------
# Execução
# ----------------------------------------------------------------

INICIO=$(date -Iseconds)
pre_checagens
mkdir -p "$PACOTE/transcricao" "$PACOTE/logs" "$PACOTE/corpus"
: >"$PACOTE/passos.jsonl"

if [ "${E2E_PULAR_PROVISIONAMENTO:-}" = "1" ]; then
  DRV_A=${E2E_DRV_A:?E2E_DRV_A é obrigatório com E2E_PULAR_PROVISIONAMENTO=1}
  DRV_B=${E2E_DRV_B:?E2E_DRV_B é obrigatório com E2E_PULAR_PROVISIONAMENTO=1}
else
  # a subida vai começar: a derrubada vira obrigação
  # estrutural desta saída em diante (ticket #39) —
  # trap de saída, com INT/TERM traduzidos pra saída
  # pra o trap valer também pra sinal. O trap é o
  # encerra: a colheita do abort (ticket #104) antes
  # da derrubada, quando o fechamento não foi
  # tentado. No modo E2E_PULAR_PROVISIONAMENTO o
  # runner não sobe nada, então não arma trap nenhum.
  SUBIU=1
  trap encerra EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  provisiona
  monta_drivers
fi

CAP_A=$(drv_a capacidades)
CAP_B=$(drv_b capacidades)

# o roteiro da rodada é o da coreografia
# selecionada: a linha padrão (os passos da
# SPEC-001 como cada frente os instancia) ou a
# trilha de grupo do Lemmy (os passos 0, 1 e 10
# são os mesmos; os 2–9 são os da trilha)
if [ "$COREOGRAFIA" = "grupo" ]; then
  passo0
  passo1
  passo2_grupo
  passo3_grupo
  passo4_grupo
  passo5_grupo
  passo6_grupo
  passo7_grupo
  passo8_grupo
  passo9_grupo
  passo10
else
  passo0
  passo1
  passo2
  passo3
  passo4
  passo5
  passo6
  passo7
  passo8
  passo9
  passo10
fi

fecha_pacote "$(date -Iseconds)"

printf 'rodada %s: pacote em %s\n' "$RUN_ID" "$PACOTE"
FALHAS=0
for v in "${VEREDITOS[@]}"; do
  [ "$v" = "falha" ] && FALHAS=$((FALHAS + 1))
done
if [ "$FALHAS" -eq 0 ]; then
  printf 'RODADA: SEM FALHAS\n'
  exit 0
fi
printf 'RODADA: %d PASSO(S) FALHARAM\n' "$FALHAS"
exit 1
