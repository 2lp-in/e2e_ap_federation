#!/usr/bin/env bash
# Suíte do provisionamento do Pixelfed (ticket #82):
# roda servidores/pixelfed/provisionar.sh contra os
# stubs de docker e de curl (o mundo é o do stub da
# API do Pixelfed), sem docker de verdade — como as
# suítes de provisionamento dos outros harnesses.
# Prova o que o mapa do #8 manda:
#
#   - a ORDEM estrutural: segredos no host antes do
#     up, o Caddy e a CA antes da composição, as
#     migrações AFIRMADAS (migrate:status) depois do
#     boot, os one-offs oficiais (instance:actor,
#     passport:keys, passport:client) antes da conta,
#     a conta (user:create) antes da dança, e a dança
#     OAuth na ordem apps → authorize → login →
#     token — lida das linhas `seq` do stub do docker
#     e do log de chamadas do stub da API.
#   - os PREFLIGHTS nomeados, todos antes de qualquer
#     contêiner: pino malformado (versão e digests),
#     compose sem o pino do .env, rede divergente no
#     compose, rede da bancada ausente e harness
#     copiado sem a âncora da árvore. (Sem preflight
#     de knob de rede: o Pixelfed NÃO tem knob pra
#     rede selada — a barreira é a decisão do #84, e
#     o que não existe não se confere.)
#   - o PINO COMO DADO: o compose carrega os pinos
#     literais (versão + digest das três imagens) e
#     o env.example documenta os mesmos valores.
#   - os TETOS da classe pesada como dado afirmado:
#     a soma de memória dos cinco serviços do
#     produto é o teto da rodada (3072 MiB) e a de
#     CPU cabe em 2 — e a pilha NÃO cabe no envelope
#     antigo (é maior que 1 GiB).
#   - a CONTA que nasce aberta é AFIRMADA, não
#     presumida (a lição do #62): com a bia TRANCADA
#     no mundo e um token válido semeado, o
#     provisionamento morre ERR_PROVISIONAMENTO_TRANCADA
#     na afirmação — a dança nem entra em cena.
#   - a SENHA da bia não pousa em arquivo nenhum: o
#     .env ganha APP_KEY, as senhas do banco e o
#     token — nunca a senha da conta.
#   - a IDEMPOTÊNCIA: a segunda corrida reaproveita
#     segredos e token, sem user:create novo nem
#     dança nova.
#   - os PINOS DA DANÇA Laravel/Passport, diretos no
#     stub: o 419 sem o `_token`, a sessão regenerada
#     no login (o cookie velho morre — a lição do
#     #75 na forma Laravel), o formulário de negar
#     que não aprova e o auth_token do Passport.
#   - o WRAPPER da sonda em paridade de forma com o
#     dos outros harnesses, e a função garante_modo
#     idêntica à do harness do archelon (a régua do
#     ticket #24 é uma só).
#   - a FORMA NÃO INTERATIVA dos one-offs (#93): o
#     passport:client é chamado com --provider=users
#     explícito (a pergunta que a fonte do Passport
#     faz sem ele foi a morte da tentativa 3 da
#     rodada viva), todo one-off carrega o cinto
#     --no-interaction e roda sem pseudo-TTY — e o
#     stub modela o comando real: sem a flag e sem o
#     cinto, ele imprime a pergunta do provider e
#     morre em segundos com o stdin em EOF, nunca
#     pendura a suíte.
#   - a SUPERFÍCIE DE SAÚDE MEDIDA (#91): o stub
#     responde 404 ao /up (a rota que a tag não tem),
#     200 ao /api/service/health-check (a dedicada do
#     produto) e 200 ao /api/v1/instance — e a sonda
#     de boot do provisionamento e o HEALTHCHECK_PATH
#     do compose apontam pra MESMA rota medida
#     (/api/v1/instance): a coerência é afirmada, e a
#     corrida feliz só passa com a sonda certa (com a
#     sonda na rota morta, o boot nunca confirma).
#   - a DANÇA COMO A PÁGINA A ENTREGA (#95): os
#     actions que o stub serve são os ABSOLUTOS que
#     a tag renderiza (foi o casamento literal do
#     action relativo que matou a tentativa 4 da
#     rodada viva), a página de consentimento é a
#     view própria do produto com o formulário de
#     NEGAR primeiro e o de APROVAR segundo — e a
#     corrida feliz só passa se a dança extrair o
#     action renderizado e selecionar o formulário
#     de aprovar pelo discriminador medido (o que
#     NÃO carrega _method). A fonte do
#     provisionamento é guardada contra o casamento
#     literal de action presumido. Mutação manual
#     nos pontos críticos: 5/5 mortos (o casamento
#     exato de volta, a submissão sem o
#     discriminador, o stub de volta aos actions
#     relativos, o stub com o aprovar primeiro, o
#     grep literal de volta ao passo do
#     consentimento); controle verde.
#   - a RESPOSTA DA APROVAÇÃO OOB MEDIDA (#97): o
#     approve é o controlador próprio do produto
#     (OobAuthorizationController), e pro
#     redirect_uri OOB que a dança fixa ele responde
#     **200 com o código em JSON no corpo** — não o
#     302 com o código no Location do Passport
#     padrão, que foi a presunção que matou a
#     tentativa 5 da rodada viva. O stub responde a
#     forma medida, o pino direto a afirma, e a
#     corrida feliz só passa com a dança lendo o
#     código do corpo. A guarda: com o stub servindo
#     a DERIVA presumida (o knob
#     E2E_PIXELFED_STUB_APROVA_REDIRECT=1: 302 com o
#     código no Location), o provisionamento morre
#     ERR_PROVISIONAMENTO_OAUTH nomeado — a forma
#     tolerada é a medida, não as duas. Mutação
#     manual nos pontos críticos: 5/5 mortos (a
#     dança de volta a esperar 302, a dança extraindo
#     o state em vez do code, o stub servindo a
#     deriva por padrão, o stub devolvendo o JSON
#     sem o code, o corpo descartado na submissão);
#     controle verde.
#   - a CA PELO INI E A FEDERAÇÃO AFIRMADA (#101):
#     a busca v2 com resolve=true da tentativa 7
#     devolveu a lista vazia sem nenhum WebFinger
#     sair — o fetch morreu no handshake TLS, porque
#     a âncora de confiança do consumidor
#     PHP/Guzzle dependia só do SSL_CERT_FILE, o
#     canal do ambiente que esse processo nunca
#     tinha exercido. O harness entrega a CA também
#     pelo ini da bancada (php-bancada.ini montado
#     no conf.d dos três processos PHP, com
#     curl.cainfo e openssl.cafile pro mesmo bundle)
#     — pinado aqui no compose e no arquivo — e o
#     provisionamento AFIRMA a federação de saída,
#     só no contexto conjunto (a CA extra presente),
#     pelo diagnóstico oficial do produto
#     (app:federation --remote=@alice@probe.local
#     --only=remote --json), julgando pelo JSON o
#     check do WebFinger da alice com status ok. O
#     stub do docker serve a forma medida do
#     diagnóstico ({results: [{group, status,
#     label, detail, hint}], summary, healthy}) e,
#     com o knob E2E_PIXELFED_STUB_FEDERACAO_FALHA=1,
#     serve o check em fail e sai 1 — e o
#     provisionamento morre
#     ERR_PROVISIONAMENTO_FEDERACAO nomeado. Sem a
#     CA extra (fora do contexto conjunto), a
#     afirmação NÃO roda e o provisionamento segue
#     verde: SUT sozinho não federa com ninguém.
#     Mutação manual nos pontos críticos: 6/6
#     mortos (a montagem do ini fora de um
#     processo; o caminho do curl.cainfo errado; a
#     afirmação sem a guarda da CA extra; o rótulo
#     do check trocado no jq; o stub servindo ok
#     com a deriva ligada; a chamada sem o
#     --only=remote); controle verde.
#   - a COLHEITA CONJUNTA ANTES DA AFIRMAÇÃO
#     (#106): a tentativa 8 provou o #101 e morreu
#     na busca do ator (401 nas duas formas); a
#     discriminação do #103, capturada na tentativa
#     9 pelo pacote parcial do #104, mostrou a busca
#     da chave pública morrendo na verificação TLS
#     — a loja do GtS só tinha a raiz dele quando a
#     afirmação rodou, porque a colheita do runner
#     (anexar a raiz do SUT + restart + espera do
#     boot) só acontece DEPOIS do provisionamento, e
#     a afirmação a consome DURANTE. A correção é a
#     colheita análoga no ponto do consumo: no
#     contexto conjunto, antes de afirmar, o
#     provisionamento anexa a própria raiz ao
#     arquivo de confiança do par (a CA extra É esse
#     arquivo, na posição canônica que o runner
#     passa), reinicia o daemon dele e espera o
#     boot conjunto pela sonda dele. Esta suíte
#     entrega a CA extra NA FORMA MEDIDA — um
#     harness do GtS de mentira, com a raiz em
#     .bancada/ca-raiz.crt, o compose e o wrapper da
#     sonda despachando pro stub da API do GtS — e
#     afirma: a raiz do SUT consta do arquivo do par
#     ao fim da corrida feliz, o restart da colheita
#     PRECEDE o app:federation na sequência, e a
#     segunda corrida não reinicia de novo (a
#     presença pula a colheita). Dois mundos de
#     deriva: o par MUDO (o wrapper do GtS nunca
#     devolve 200 na sonda do boot) morre
#     ERR_PROVISIONAMENTO_CONFIANCA com o
#     diagnóstico sem rodar — e a raiz JÁ anexada no
#     arquivo dele, que é o que discrimina a morte
#     como da espera, não do append; e a FORMA NÃO
#     CANÔNICA (a CA extra como arquivo plano solto,
#     a presunção que esta suíte mesma usava) morre
#     ERR_PROVISIONAMENTO_CONFIANCA nomeado antes do
#     diagnóstico, SEM append no arquivo plano e SEM
#     restart: fora da posição canônica, a fiação do
#     par não é derivável — e a guarda é a recusa,
#     não o improviso sobre caminho derivado de
#     forma errada. Mutação manual nos pontos
#     críticos: 5/5 mortos (o append removido; o
#     restart removido; a espera do boot removida; a
#     guarda de presença invertida; a guarda de
#     forma removida — esta última só morre pelas
#     asserções de ausência de efeito colateral do
#     mundo da forma: sem a guarda, a morte segue
#     nomeada pelo boot, mas o append no arquivo
#     plano e o restart já aconteceram); controle
#     verde.
#   - o PARSER DA AFIRMAÇÃO LÊ O OBJETO, NÃO O
#     STDOUT CRU (#108): a tentativa 10 provou a
#     federação VERDE ao vivo (healthy: true, 5
#     checks ok, o ator assinado em 200) e a rodada
#     abortou no parser do harness: a afirmação
#     entregava o stdout inteiro do compose run ao
#     jq, mas o run nasce um contêiner novo do app
#     e o entrypoint da imagem (AUTORUN_ENABLED=
#     true) imprime o banner e as etapas de
#     inicialização (Runtime, storage:link,
#     config:clear, migrate, optimize) ANTES do
#     objeto JSON do diagnóstico — o jq morria no
#     texto pré-JSON e a morte saía com o status
#     'ausente', o diagnóstico verde impresso logo
#     acima. O stub servia o JSON puro: a presunção
#     que escondia o defeito, a classe dos
#     #95/#97/#101. A correção é o extrator: o
#     objeto é o último bloco da saída iniciado por
#     uma linha '{', validado pelo jq contra a
#     forma do diagnóstico — e o stub passa a
#     servir a saída REAL medida (o ruído do
#     entrypoint antes do objeto, nos mundos feliz
#     e de falha). As guardas: a corrida feliz lê o
#     diagnóstico verde COM o ruído pré-JSON (e o
#     mundo da falha pina a forma medida: o ruído
#     consta da saída que a morte imprime); e os
#     mundos SEM JSON válido — o knob
#     E2E_PIXELFED_STUB_FEDERACAO_SEM_JSON=1 (só o
#     ruído, objeto nenhum) e =2 (um bloco '{' que
#     não é JSON, com um fragmento de status ok
#     dentro: quem lê por grep tolerante lê verde)
#     — morrem ERR_PROVISIONAMENTO_FEDERACAO
#     nomeados: extrair nunca é tolerar. A forma
#     recusada (registrada no #108): suprimir o
#     ruído na origem — entrypoint trocado é
#     superfície não medida, e desligar só o
#     AUTORUN deixa o banner e a saída mista.
#     Mutação manual nos pontos críticos: 5/5
#     mortos (o jq de volta ao stdout cru — a
#     corrida feliz morre como na tentativa 10; o
#     status vazio virando ok — os mundos sem-JSON
#     leem verde; a leitura por grep tolerante na
#     saída crua — o mundo da falha e o SEM_JSON=2
#     leem verde; o stub de volta ao JSON puro —
#     as guardas de forma perdem o ruído pinado; o
#     rótulo do check trocado no jq — o mundo da
#     falha lê o DNS ok como verde); controle
#     verde.
#
# Uso: tests/provisionar-pixelfed.sh (exit 0 = ok).
set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
PROV=$RAIZ/servidores/pixelfed/provisionar.sh
COMPOSE=$RAIZ/servidores/pixelfed/compose.yaml
ENV_EX=$RAIZ/servidores/pixelfed/env.example
STUB_DOCKER=$RAIZ/tests/stubs/docker.sh
STUB_CURL=$RAIZ/tests/stubs/pixelfed-curl.sh

FALHAS=0
ok() { printf 'ok %s\n' "$1"; }
falha() {
  printf 'FALHA %s\n' "$1" >&2
  FALHAS=$((FALHAS + 1))
}

DIGEST_PIX=e95f23f061d48b5c1d1df57fe7516d05a763679822445ef4b0623f3d9d92447e
# o banco é a linha 8.4 (LTS), não a 9 do compose
# oficial: a migration do Pulse usa MD5() em generated
# column e o MySQL 9.6+ o removeu do binário — a
# medição e a escolha estão no ticket #89 e em
# docs/pixelfed.md ("O banco")
DIGEST_MYSQL=40cbe63f35f4ebcf8261d4bf3eceabce8a7d0043fef38b36315206a0c91a60ea
DIGEST_REDIS=7c001f908c1ff6b7cb87fabf75dce17abea4de0f4a4a1e26d94a43a7c2a4ddb2

TMP=$(mktemp -d "${TMPDIR:-/tmp}/e2e-prov-pixelfed.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/mk" "$TMP/rede"
ln -s "$STUB_DOCKER" "$TMP/bin/docker"
ln -s "$STUB_CURL" "$TMP/bin/curl"
# a CA extra da fiação conjunta como arquivo plano
# solto: é a forma que esta suíte usava até o #106 —
# e é a presunção que escondia o elo da colheita
# (dela não se deriva harness nenhum do par). Fica
# como o mundo da deriva de forma, abaixo.
{
  printf -- '-----BEGIN CERTIFICATE-----\n'
  printf 'CAEXTRA\n'
  printf -- '-----END CERTIFICATE-----\n'
} >"$TMP/ca-extra.crt"

# o harness do par (o GoToSocial) de mentira, na
# forma canônica que o runner entrega (#106): a CA
# extra É o arquivo de confiança do daemon, na
# posição dele — <harness>/.bancada/ca-raiz.crt —,
# com o compose e o wrapper da sonda ao lado. É
# dessa posição que a colheita conjunta do
# provisionamento deriva o par (o compose do
# restart e o wrapper da espera do boot). O wrapper
# de mentira tem o contrato do real — curl com a CA
# do par — despachando pro stub da API do GtS.
GTS_FALSO=$TMP/gts
mkdir -p "$GTS_FALSO/.bancada"
{
  printf -- '-----BEGIN CERTIFICATE-----\n'
  printf 'raiz-de-ca-de-mentira-da-bancada-gts\n'
  printf -- '-----END CERTIFICATE-----\n'
} >"$GTS_FALSO/.bancada/ca-raiz.crt"
printf '# compose de mentira do harness do par (o stub do docker só registra a invocação)\nname: bancada-gotosocial\n' \
  >"$GTS_FALSO/compose.yaml"
cat >"$GTS_FALSO/.bancada/curl-bancada.sh" <<EOF
#!/usr/bin/env bash
# o wrapper da sonda do par, de mentira: o contrato
# do real (o curl com a CA dele primeiro) despachando
# pro stub da API do GoToSocial
exec bash "$RAIZ/tests/stubs/gotosocial-curl.sh" --cacert /ca/ca-raiz.crt "\$@"
EOF
chmod +x "$GTS_FALSO/.bancada/curl-bancada.sh"
CA_EXTRA_T=$GTS_FALSO/.bancada/ca-raiz.crt

# a rede selada existe porque o dono (o harness do
# GoToSocial) já subiu: a marca é o arquivo que o
# stub do docker lê no network inspect
touch "$TMP/rede/rede-bancada"

# a cópia do harness (o provisionamento escreve
# .env e .bancada nela, nunca na árvore)
mkdir -p "$TMP/harness"
cp -r "$RAIZ/servidores/pixelfed/." "$TMP/harness/"
{
  printf 'E2E_PIXELFED_VERSAO=0.15.2\n'
  printf 'E2E_PIXELFED_DIGEST=%s\n' "$DIGEST_PIX"
  printf 'E2E_PIXELFED_DIGEST_MYSQL=%s\n' "$DIGEST_MYSQL"
  printf 'E2E_PIXELFED_DIGEST_REDIS=%s\n' "$DIGEST_REDIS"
  printf 'E2E_PIXELFED_TOKEN=\n'
} >"$TMP/harness/.env"

roda_prov() {
  # roda_prov [env extra...]: o provisionamento
  # sobre a cópia, com os stubs no PATH
  env PATH="$TMP/bin:$PATH" \
    TMPDIR="$TMP/mk" \
    E2E_PIXELFED_DIRETORIO="$TMP/harness" \
    E2E_PIXELFED_STUB_DIR="$TMP/harness" \
    E2E_PIXELFED_STUB_CURL="$STUB_CURL" \
    E2E_PIXELFED_STUB_REDE="$TMP/rede" \
    E2E_PIXELFED_DRIVER="$RAIZ/drivers/pixelfed/driver.sh" \
    E2E_GTS_STUB_REDE="$TMP/rede" \
    E2E_BANCADA_CA_EXTRA="$CA_EXTRA_T" \
    E2E_RUN_ID=prov-pixelfed \
    E2E_ESPERA_INTERVALO=0.2 \
    E2E_TIMEOUT_BOOT=30 E2E_TIMEOUT_PROPAGACAO=30 \
    "$@" bash "$PROV"
}

# ================================================================
# A corrida feliz e a ordem estrutural
# ================================================================

OUT=$(roda_prov 2>"$TMP/prov.err") && RC=0 || RC=$?
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT" | grep -q 'PROVISIONAMENTO PIXELFED: VERDE' \
  && printf '%s' "$OUT" \
  | grep -q 'federação de saída afirmada pelo app:federation'; then
  ok "provisionamento verde sobre os stubs, com a federação afirmada pelo objeto extraído da saída mista (#108)"
else
  falha "provisionamento (rc=$RC): $OUT / $(cat "$TMP/prov.err")"
fi

linha() {
  # linha <padrão>: a primeira linha do docker.log
  # que casa o padrão (0 se nenhuma)
  grep -n "$1" "$TMP/rede/docker.log" 2>/dev/null \
    | head -n 1 | cut -d: -f1 | grep . || printf '0'
}
N_UP=$(linha '^seq up$')
N_CP=$(linha '^cp destino=')
N_MIG=$(linha '^seq run app php artisan migrate:status$')
N_ATOR=$(linha '^seq run app php artisan instance:actor$')
N_KEYS=$(linha '^seq run app php artisan passport:keys$')
N_CLI=$(linha '^seq run app php artisan passport:client$')
N_USER=$(linha '^seq run app php artisan user:create$')
if [ "$N_UP" -gt 0 ] && [ "$N_CP" -gt 0 ] \
  && [ "$N_MIG" -gt 0 ] && [ "$N_ATOR" -gt 0 ] \
  && [ "$N_KEYS" -gt 0 ] && [ "$N_CLI" -gt 0 ] \
  && [ "$N_USER" -gt 0 ] \
  && [ "$N_UP" -lt "$N_CP" ] \
  && [ "$N_CP" -lt "$N_MIG" ] \
  && [ "$N_MIG" -lt "$N_ATOR" ] \
  && [ "$N_ATOR" -lt "$N_KEYS" ] \
  && [ "$N_KEYS" -lt "$N_CLI" ] \
  && [ "$N_CLI" -lt "$N_USER" ]; then
  ok "ordem: up do Caddy → CA → boot → migrate:status → one-offs → user:create"
else
  falha "ordem estrutural: up=$N_UP cp=$N_CP mig=$N_MIG ator=$N_ATOR keys=$N_KEYS client=$N_CLI user=$N_USER"
fi

# a forma não interativa dos one-offs (#93): os
# argumentos registrados pelo stub — o client com o
# provider explícito, e o cinto em todos os one-offs
if grep -q '^run comando=php artisan passport:client --personal --name bancada-e2e --provider=users --no-interaction$' \
  "$TMP/rede/docker.log" \
  && grep -q '^run comando=php artisan migrate:status --no-interaction$' \
    "$TMP/rede/docker.log" \
  && grep -q '^run comando=php artisan instance:actor --no-interaction$' \
    "$TMP/rede/docker.log" \
  && grep -q '^run comando=php artisan passport:keys --no-interaction$' \
    "$TMP/rede/docker.log" \
  && grep -q '^run comando=php artisan user:create .* --no-interaction$' \
    "$TMP/rede/docker.log"; then
  ok "one-offs na forma não interativa: passport:client com --provider=users e --no-interaction em todos"
else
  falha "forma dos one-offs: $(grep '^run comando=php artisan' "$TMP/rede/docker.log")"
fi

# e sem pseudo-TTY: nenhum one-off do app rodou com
# o TTY presente
if grep -q '^run tty=ausente$' "$TMP/rede/docker.log" \
  && ! grep -q '^run tty=presente$' "$TMP/rede/docker.log"; then
  ok "one-offs sem pseudo-TTY (compose run -T)"
else
  falha "tty dos one-offs: $(grep '^run tty=' "$TMP/rede/docker.log")"
fi

# o cinto inteiro, na fonte do oneoff: o stdin em
# /dev/null é o elemento que o comportamento do stub
# não observa (no mundo do stub, quem lê o stdin é a
# pergunta modelada) — ele fica pinado na forma da
# função, como a régua do garante_modo
extrai_oneoff() {
  sed -n '/^oneoff()/,/^}/p' "$1"
}
if extrai_oneoff "$PROV" \
  | grep -q 'compose run --rm -T app php artisan' \
  && extrai_oneoff "$PROV" | grep -q -- '--no-interaction' \
  && extrai_oneoff "$PROV" | grep -q '</dev/null'; then
  ok "oneoff com o cinto inteiro na fonte (-T, --no-interaction, stdin em /dev/null)"
else
  falha "oneoff sem o cinto inteiro: $(extrai_oneoff "$PROV")"
fi

# a afirmação da federação de saída (#101): no
# contexto conjunto (a corrida feliz roda com a CA
# extra), o diagnóstico oficial do produto roda
# DEPOIS da conta existir — de dentro do processo
# PHP, na forma não interativa, com o alvo e o
# grupo medidos
N_FED=$(linha '^seq run app php artisan app:federation$')
if [ "$N_FED" -gt 0 ] && [ "$N_FED" -gt "$N_USER" ] \
  && grep -q '^run comando=php artisan app:federation --remote=@alice@probe.local --only=remote --json --no-interaction$' \
    "$TMP/rede/docker.log"; then
  ok "afirmação da federação depois da conta: app:federation --remote=@alice@probe.local --only=remote --json, não interativo"
else
  falha "afirmação da federação: seq=$N_FED user=$N_USER comandos=$(grep '^run comando=php artisan app:federation' "$TMP/rede/docker.log" 2>/dev/null)"
fi

# a colheita conjunta ANTES da afirmação (#106): a
# raiz DESTE harness foi entregue à loja do par —
# ela consta do arquivo de confiança dele ao fim da
# corrida — e o restart do daemon precede o
# app:federation na sequência (nesta suíte não há
# outro restart do gotosocial: o único é o da
# colheita). Sem a entrega, a afirmação exercita a
# desreferência GtS→Pixelfed contra uma loja que só
# tem a raiz do próprio par — a morte da tentativa 9
N_COL=$(linha '^seq restart gotosocial$')
LINHA_RAIZ_SUT=$(sed -n '2p' "$TMP/harness/.bancada/ca-raiz.crt")
if [ "$N_COL" -gt 0 ] && [ "$N_COL" -lt "$N_FED" ] \
  && grep -qF "$LINHA_RAIZ_SUT" "$CA_EXTRA_T"; then
  ok "colheita conjunta antes da afirmação: a raiz do SUT anexada à loja do par e o restart precede o app:federation"
else
  falha "colheita conjunta: restart=$N_COL federacao=$N_FED raiz_no_par=$(grep -cF "$LINHA_RAIZ_SUT" "$CA_EXTRA_T" 2>/dev/null)"
fi

# a dança OAuth na ordem, no log de chamadas da API
clinha() {
  grep -n "$1" "$TMP/rede/chamadas.log" 2>/dev/null \
    | head -n 1 | cut -d: -f1 | grep . || printf '0'
}
C_APPS=$(clinha 'url https://tested.local/api/v1/apps')
C_AUTH=$(clinha 'url https://tested.local/oauth/authorize')
C_LOGIN=$(clinha 'url https://tested.local/login')
C_TOK=$(clinha 'url https://tested.local/oauth/token')
if [ "$C_APPS" -gt 0 ] && [ "$C_AUTH" -gt 0 ] \
  && [ "$C_LOGIN" -gt 0 ] && [ "$C_TOK" -gt 0 ] \
  && [ "$C_APPS" -lt "$C_AUTH" ] \
  && [ "$C_AUTH" -lt "$C_LOGIN" ] \
  && [ "$C_LOGIN" -lt "$C_TOK" ]; then
  ok "dança OAuth na ordem: apps → authorize → login → token"
else
  falha "dança: apps=$C_APPS authorize=$C_AUTH login=$C_LOGIN token=$C_TOK"
fi

# o .env: modo 600, APP_KEY no formato do Laravel,
# senhas do banco, token gravado, senha da bia NUNCA
MODO_ENV=$(stat -c %a "$TMP/harness/.env")
SENHA_BIA=$(cat "$TMP/rede/senhas/bia@tested.local" 2>/dev/null)
if [ "$MODO_ENV" = "600" ] \
  && grep -q '^E2E_PIXELFED_APP_KEY=base64:.\{40,\}' \
    "$TMP/harness/.env" \
  && grep -q '^E2E_PIXELFED_DB_SENHA=.\+' "$TMP/harness/.env" \
  && grep -q '^E2E_PIXELFED_DB_SENHA_ROOT=.\+' \
    "$TMP/harness/.env" \
  && grep -q '^E2E_PIXELFED_TOKEN=token-pixelfed-1$' \
    "$TMP/harness/.env" \
  && [ -n "$SENHA_BIA" ] \
  && ! grep -q "$SENHA_BIA" "$TMP/harness/.env"; then
  ok ".env 600 com APP_KEY, senhas do banco e o token — e sem a senha da bia"
else
  falha ".env: modo=$MODO_ENV senha_presente=$(grep -c "$SENHA_BIA" "$TMP/harness/.env" 2>/dev/null)"
fi

# a CA e o bundle da fiação conjunta
N_CERT=$(grep -c 'BEGIN CERTIFICATE' \
  "$TMP/harness/.bancada/ca-bundle.crt" 2>/dev/null || true)
MODO_CA=$(stat -c %a "$TMP/harness/.bancada/ca-raiz.crt" 2>/dev/null)
MODO_BANCADA=$(stat -c %a "$TMP/harness/.bancada" 2>/dev/null)
if [ "$N_CERT" = "2" ] && [ "$MODO_CA" = "644" ] \
  && [ "$MODO_BANCADA" = "755" ]; then
  ok "bundle com as duas raízes (a deste harness + a extra), modos da régua"
else
  falha "bundle: certs=$N_CERT ca=$MODO_CA dir=$MODO_BANCADA"
fi

# o wrapper da sonda, na forma dos outros harnesses
WRAPPER_T=$TMP/harness/.bancada/curl-bancada.sh
if [ -x "$WRAPPER_T" ] \
  && grep -q -- '--profile sonda' "$WRAPPER_T" \
  && grep -q -- '--no-deps' "$WRAPPER_T" \
  && grep -q -- '-T' "$WRAPPER_T" \
  && grep -q -- '--cacert /ca/ca-bundle.crt' "$WRAPPER_T" \
  && grep -q "$TMP/harness/.bancada:/ca:ro" "$WRAPPER_T"; then
  ok "wrapper da sonda na forma canônica (--profile sonda, -T, --no-deps, bundle em /ca)"
else
  falha "wrapper: $(cat "$WRAPPER_T" 2>/dev/null)"
fi

# a régua de permissões é UMA: garante_modo idêntica
# à do harness do archelon
extrai_garante() {
  sed -n '/^garante_modo()/,/^}/p' "$1"
}
if diff <(extrai_garante "$PROV") \
  <(extrai_garante "$RAIZ/servidores/archelon/provisionar.sh") \
  >/dev/null; then
  ok "garante_modo em paridade com o harness do archelon"
else
  falha "garante_modo divergiu do molde do archelon"
fi

# ================================================================
# Idempotência: segredos e token reaproveitados
# ================================================================

N_USER_ANTES=$(grep -c '^seq run app php artisan user:create$' \
  "$TMP/rede/docker.log")
N_DANCA_ANTES=$(grep -c 'url https://tested.local/oauth/token' \
  "$TMP/rede/chamadas.log")
N_COL_ANTES=$(grep -c '^seq restart gotosocial$' \
  "$TMP/rede/docker.log" || true)
APP_KEY_ANTES=$(sed -n 's/^E2E_PIXELFED_APP_KEY=//p' \
  "$TMP/harness/.env")
OUT=$(roda_prov 2>"$TMP/prov2.err") && RC=0 || RC=$?
N_USER_DEPOIS=$(grep -c '^seq run app php artisan user:create$' \
  "$TMP/rede/docker.log")
N_DANCA_DEPOIS=$(grep -c 'url https://tested.local/oauth/token' \
  "$TMP/rede/chamadas.log")
N_COL_DEPOIS=$(grep -c '^seq restart gotosocial$' \
  "$TMP/rede/docker.log" || true)
APP_KEY_DEPOIS=$(sed -n 's/^E2E_PIXELFED_APP_KEY=//p' \
  "$TMP/harness/.env")
if [ "$RC" -eq 0 ] \
  && [ "$N_USER_ANTES" = "$N_USER_DEPOIS" ] \
  && [ "$N_DANCA_ANTES" = "$N_DANCA_DEPOIS" ] \
  && [ "$N_COL_ANTES" = "$N_COL_DEPOIS" ] \
  && [ "$APP_KEY_ANTES" = "$APP_KEY_DEPOIS" ] \
  && grep -q '^E2E_PIXELFED_TOKEN=token-pixelfed-1$' \
    "$TMP/harness/.env"; then
  ok "segunda corrida reaproveita segredos e token (sem user:create nem dança novos) e não reinicia o par de novo (a presença pula a colheita)"
else
  falha "idempotência (rc=$RC): user:create $N_USER_ANTES→$N_USER_DEPOIS, danças $N_DANCA_ANTES→$N_DANCA_DEPOIS, restarts do par $N_COL_ANTES→$N_COL_DEPOIS"
fi

# ================================================================
# A conta trancada: afirmação, não presunção (#62)
# ================================================================

mkdir -p "$TMP/rede-trancada/contas" \
  "$TMP/rede-trancada/senhas" "$TMP/rede-trancada/tokens"
printf 'username=bia\ndomain=tested.local\nlocked=true\n' \
  >"$TMP/rede-trancada/contas/bia@tested.local"
printf 'bia@tested.local\n' \
  >"$TMP/rede-trancada/tokens/token-semeado"
touch "$TMP/rede-trancada/rede-bancada"
mkdir -p "$TMP/harness-trancada"
cp -r "$RAIZ/servidores/pixelfed/." "$TMP/harness-trancada/"
cp "$TMP/harness/.env" "$TMP/harness-trancada/.env"
# o token semeado é o válido deste mundo: a afirmação
# do locked é quem julga — a dança nem entra em cena
sed -i 's|^E2E_PIXELFED_TOKEN=.*|E2E_PIXELFED_TOKEN=token-semeado|' \
  "$TMP/harness-trancada/.env"
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_PIXELFED_DIRETORIO="$TMP/harness-trancada" \
  E2E_PIXELFED_STUB_DIR="$TMP/harness-trancada" \
  E2E_PIXELFED_STUB_CURL="$STUB_CURL" \
  E2E_PIXELFED_STUB_REDE="$TMP/rede-trancada" \
  E2E_PIXELFED_DRIVER="$RAIZ/drivers/pixelfed/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede-trancada" \
  E2E_BANCADA_CA_EXTRA="$CA_EXTRA_T" \
  E2E_RUN_ID=prov-pixelfed-trancada \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=30 E2E_TIMEOUT_PROPAGACAO=30 \
  bash "$PROV" 2>"$TMP/prov-trancada.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_TRANCADA' \
    "$TMP/prov-trancada.err"; then
  ok "bia trancada morre ERR_PROVISIONAMENTO_TRANCADA (na afirmação, com token válido)"
else
  falha "conta trancada (rc=$RC): $(cat "$TMP/prov-trancada.err")"
fi

# ================================================================
# Os preflights nomeados
# ================================================================

conta_seq() {
  local n
  n=$(grep -c '^seq ' "$1" 2>/dev/null || true)
  printf '%s' "${n:-0}"
}

# digest malformado: morre no preflight, sem nenhuma
# chamada ao docker
SEQ_ANTES=$(conta_seq "$TMP/rede/docker.log")
OUT=$(roda_prov E2E_PIXELFED_DIGEST=abc123 \
  2>"$TMP/prov-pino.err") && RC=0 || RC=$?
SEQ_DEPOIS=$(conta_seq "$TMP/rede/docker.log")
if [ "$RC" -eq 2 ] && [ "$SEQ_ANTES" = "$SEQ_DEPOIS" ] \
  && grep -q 'ERR_PROVISIONAMENTO_PINO' "$TMP/prov-pino.err"; then
  ok "digest malformado é ERR_PROVISIONAMENTO_PINO antes de qualquer contêiner"
else
  falha "digest malformado (rc=$RC, seq $SEQ_ANTES→$SEQ_DEPOIS): $(cat "$TMP/prov-pino.err")"
fi

# versão malformada: idem
OUT=$(roda_prov E2E_PIXELFED_VERSAO=0.15 \
  2>"$TMP/prov-versao.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_PINO' "$TMP/prov-versao.err"; then
  ok "versão malformada é ERR_PROVISIONAMENTO_PINO no preflight"
else
  falha "versão malformada (rc=$RC): $(cat "$TMP/prov-versao.err")"
fi

# compose sem o pino do .env (o digest trocado na
# cópia): o pino é dado conferido, não texto solto
mkdir -p "$TMP/harness-pino"
cp -r "$RAIZ/servidores/pixelfed/." "$TMP/harness-pino/"
cp "$TMP/harness/.env" "$TMP/harness-pino/.env"
sed -i "s|@sha256:$DIGEST_PIX|@sha256:0000000000000000000000000000000000000000000000000000000000000000|" \
  "$TMP/harness-pino/compose.yaml"
SEQ_ANTES=$(conta_seq "$TMP/rede/docker.log")
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_PIXELFED_DIRETORIO="$TMP/harness-pino" \
  E2E_PIXELFED_STUB_DIR="$TMP/harness-pino" \
  E2E_PIXELFED_STUB_CURL="$STUB_CURL" \
  E2E_PIXELFED_STUB_REDE="$TMP/rede" \
  E2E_PIXELFED_DRIVER="$RAIZ/drivers/pixelfed/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede" \
  E2E_RUN_ID=prov-pixelfed-pino \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  bash "$PROV" 2>"$TMP/prov-pino2.err") && RC=0 || RC=$?
SEQ_DEPOIS=$(conta_seq "$TMP/rede/docker.log")
if [ "$RC" -eq 2 ] && [ "$SEQ_ANTES" = "$SEQ_DEPOIS" ] \
  && grep -q 'ERR_PROVISIONAMENTO_PINO' "$TMP/prov-pino2.err"; then
  ok "compose com digest divergente do .env é ERR_PROVISIONAMENTO_PINO no preflight"
else
  falha "compose sem o pino (rc=$RC, seq $SEQ_ANTES→$SEQ_DEPOIS): $(cat "$TMP/prov-pino2.err")"
fi

# rede divergente no compose DESTE harness
mkdir -p "$TMP/harness-div"
cp -r "$RAIZ/servidores/pixelfed/." "$TMP/harness-div/"
cp "$TMP/harness/.env" "$TMP/harness-div/.env"
sed -i 's|name: .*_bancada|name: bancada-errada_bancada|' \
  "$TMP/harness-div/compose.yaml"
NUPS=$(grep -c '^seq up$' "$TMP/rede/docker.log" || true)
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_PIXELFED_DIRETORIO="$TMP/harness-div" \
  E2E_PIXELFED_STUB_DIR="$TMP/harness-div" \
  E2E_PIXELFED_STUB_CURL="$STUB_CURL" \
  E2E_PIXELFED_STUB_REDE="$TMP/rede" \
  E2E_PIXELFED_DRIVER="$RAIZ/drivers/pixelfed/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede" \
  E2E_RUN_ID=prov-pixelfed-div \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  bash "$PROV" 2>"$TMP/prov-div.err") && RC=0 || RC=$?
NUPS2=$(grep -c '^seq up$' "$TMP/rede/docker.log" || true)
if [ "$RC" -eq 2 ] && [ "$NUPS2" = "$NUPS" ] \
  && grep -q 'ERR_PROVISIONAMENTO_REDE' "$TMP/prov-div.err"; then
  ok "rede divergente no compose é ERR_PROVISIONAMENTO_REDE antes do up"
else
  falha "rede divergente (rc=$RC, ups $NUPS→$NUPS2): $(cat "$TMP/prov-div.err")"
fi

# rede ausente (o dono não subiu): morre nomeada
mkdir -p "$TMP/rede-semrede" "$TMP/harness-semrede"
cp -r "$RAIZ/servidores/pixelfed/." "$TMP/harness-semrede/"
cp "$TMP/harness/.env" "$TMP/harness-semrede/.env"
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_PIXELFED_DIRETORIO="$TMP/harness-semrede" \
  E2E_PIXELFED_STUB_DIR="$TMP/harness-semrede" \
  E2E_PIXELFED_STUB_CURL="$STUB_CURL" \
  E2E_PIXELFED_STUB_REDE="$TMP/rede-semrede" \
  E2E_PIXELFED_DRIVER="$RAIZ/drivers/pixelfed/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede-semrede" \
  E2E_RUN_ID=prov-pixelfed-semrede \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  bash "$PROV" 2>"$TMP/prov-semrede.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_REDE' "$TMP/prov-semrede.err"; then
  ok "rede da bancada ausente é ERR_PROVISIONAMENTO_REDE nomeado"
else
  falha "rede ausente (rc=$RC): $(cat "$TMP/prov-semrede.err")"
fi

# harness copiado pra fora da árvore, sem a âncora
mkdir -p "$TMP/fora"
cp "$PROV" "$TMP/fora/provisionar.sh"
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_PIXELFED_DIRETORIO="$TMP/harness" \
  E2E_PIXELFED_STUB_DIR="$TMP/harness" \
  E2E_PIXELFED_STUB_CURL="$STUB_CURL" \
  E2E_PIXELFED_STUB_REDE="$TMP/rede" \
  E2E_GTS_STUB_REDE="$TMP/rede" \
  E2E_RUN_ID=prov-pixelfed-fora \
  bash "$TMP/fora/provisionar.sh" \
  2>"$TMP/prov-fora.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_ARVORE' "$TMP/prov-fora.err"; then
  ok "harness fora da árvore sem âncora é ERR_PROVISIONAMENTO_ARVORE"
else
  falha "árvore (rc=$RC): $(cat "$TMP/prov-fora.err")"
fi

# ================================================================
# O pino como dado e os tetos da classe pesada
# ================================================================

# o compose carrega os pinos literais das três
# imagens, e o env.example documenta os mesmos
if grep -q "ghcr.io/pixelfed/pixelfed:v0.15.2@sha256:$DIGEST_PIX" \
  "$COMPOSE" \
  && grep -q "mysql:8.4@sha256:$DIGEST_MYSQL" "$COMPOSE" \
  && grep -q "redis:8-alpine@sha256:$DIGEST_REDIS" "$COMPOSE" \
  && grep -q "^E2E_PIXELFED_DIGEST=$DIGEST_PIX\$" "$ENV_EX" \
  && grep -q "^E2E_PIXELFED_DIGEST_MYSQL=$DIGEST_MYSQL\$" "$ENV_EX" \
  && grep -q "^E2E_PIXELFED_DIGEST_REDIS=$DIGEST_REDIS\$" "$ENV_EX"; then
  ok "pinos literais coerentes (compose × env.example), conferidos no registro"
else
  falha "pinos divergentes entre compose e env.example"
fi

# os tetos: soma por serviço lida do compose
# versionado — os cinco do produto somam o teto da
# classe pesada (3072 MiB), CPU ≤ 2
awk '
  /^  [a-z][a-z-]*:$/ { svc = $1; sub(/:$/, "", svc) }
  /mem_limit:/ {
    v = $2; sub(/"$/, "", v); sub(/^"/, "", v)
    if (v ~ /g$/) { n = substr(v, 1, length(v) - 1) * 1024 }
    else if (v ~ /m$/) { n = substr(v, 1, length(v) - 1) }
    else { n = v }
    mem[svc] = n
  }
  /cpus:/ {
    v = $2; sub(/"$/, "", v); sub(/^"/, "", v)
    cpu[svc] = v
  }
  END {
    m5 = mem["app"] + mem["horizon"] + mem["scheduler"] \
      + mem["db"] + mem["redis"]
    c5 = cpu["app"] + cpu["horizon"] + cpu["scheduler"] \
      + cpu["db"] + cpu["redis"]
    mt = m5 + mem["caddy"] + mem["sonda"]
    printf "%d %.2f %d\n", m5, c5, mt
  }' "$COMPOSE" >"$TMP/tetos.txt"
read -r MEM5 CPU5 MEMT <"$TMP/tetos.txt"
if [ "$MEM5" -gt 1024 ] && [ "$MEM5" -le 3072 ] \
  && awk -v c="$CPU5" 'BEGIN { exit !(c <= 2.0) }' \
  && [ "$MEMT" -le 3264 ]; then
  ok "tetos da classe pesada: os cinco somam ${MEM5} MiB/${CPU5} CPU (≤3072 MiB/2 CPU; total ${MEMT} MiB)"
else
  falha "tetos: cinco=${MEM5} MiB/${CPU5} CPU, total=${MEMT} MiB"
fi

# a rede interna própria existe e db/redis NÃO estão
# na selada (a composição oficial do mapa)
if grep -q 'pixelfed-interna' "$COMPOSE" \
  && grep -q 'internal: true' "$COMPOSE"; then
  ok "compose declara a rede interna própria (internal: true)"
else
  falha "compose sem a rede interna própria"
fi

# a CA da bancada entra nos TRÊS processos PHP (é o
# horizon que federa: processo sem a CA não fala com
# o par) — três SSL_CERT_FILE no compose
N_CA=$(grep -c 'SSL_CERT_FILE: /ca/ca-bundle.crt' "$COMPOSE")
if [ "$N_CA" -eq 3 ]; then
  ok "SSL_CERT_FILE nos três processos PHP (app, horizon, scheduler)"
else
  falha "SSL_CERT_FILE: $N_CA ocorrências (esperado 3)"
fi

# e TAMBÉM pelo ini do PHP (#101): o ini da bancada
# montado no conf.d dos três processos (o mesmo
# conf.d onde a imagem grava o ini dela), com as
# duas âncoras apontando pro mesmo bundle — o canal
# do ambiente sozinho não se provou no consumidor
# PHP/Guzzle, e o curl.cainfo é o canal que o PHP
# garante na criação de cada handle
N_INI=$(grep -c 'php-bancada.ini:/usr/local/etc/php/conf.d/99-bancada.ini:ro' \
  "$COMPOSE")
INI=$RAIZ/servidores/pixelfed/php-bancada.ini
if [ "$N_INI" -eq 3 ] \
  && grep -q '^curl\.cainfo = "/ca/ca-bundle\.crt"$' "$INI" \
  && grep -q '^openssl\.cafile = "/ca/ca-bundle\.crt"$' "$INI"; then
  ok "ini da bancada no conf.d dos três processos PHP (curl.cainfo e openssl.cafile pro mesmo bundle)"
else
  falha "ini da bancada: montagens=$N_INI (esperado 3); ini: $(cat "$INI" 2>/dev/null)"
fi

# ================================================================
# Os pinos da dança, diretos no stub da API
# ================================================================

mkdir -p "$TMP/rede-danca/contas" "$TMP/rede-danca/senhas" \
  "$TMP/rede-danca/tokens" "$TMP/rede-danca/apps"
printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
  >"$TMP/rede-danca/contas/bia@tested.local"
printf 'senha-certa\n' >"$TMP/rede-danca/senhas/bia@tested.local"
printf 'segredo-x\n' >"$TMP/rede-danca/apps/app-x"
AUTH_URL='https://tested.local/oauth/authorize?client_id=app-x&redirect_uri=urn%3Aietf%3Awg%3Aoauth%3A2.0%3Aoob&response_type=code&scope=read+write+follow'

# POST no authorize sem sessão nenhuma: 400 nomeado
saida=$(E2E_PIXELFED_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -X POST \
  --data-urlencode 'client_id=app-x' \
  --data-urlencode 'redirect_uri=urn:ietf:wg:oauth:2.0:oob' \
  --data-urlencode 'response_type=code' \
  -o "$TMP/danca.json" -w '%{http_code}' \
  https://tested.local/oauth/authorize)
erro_d=$(jq -r '.error' "$TMP/danca.json")
if [ "$saida" = "400" ] \
  && [ "$erro_d" = "ERR_OAUTH_SESSAO" ]; then
  ok "authorize sem sessão é 400 ERR_OAUTH_SESSAO"
else
  falha "authorize sem sessão: http=$saida erro=$erro_d"
fi

# a página de login carrega o `_token` da sessão
E2E_PIXELFED_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -c "$TMP/cookies.txt" \
  "$AUTH_URL" >/dev/null 2>&1
pagina_login=$(E2E_PIXELFED_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -b "$TMP/cookies.txt" \
  -c "$TMP/cookies.txt" \
  https://tested.local/login)
if printf '%s' "$pagina_login" | grep -q 'name="_token"'; then
  ok "a página de login carrega o _token do Laravel"
else
  falha "página de login sem _token: $pagina_login"
fi
# o action da página de login é o ABSOLUTO que o
# route('login') da tag renderiza (medido, #95) —
# nunca o relativo presumido que matou a tentativa 4
if printf '%s' "$pagina_login" \
  | grep -q 'action="https://tested.local/login"'; then
  ok "a página de login traz o action absoluto da tag (https://tested.local/login)"
else
  falha "action da página de login não é o absoluto medido: $pagina_login"
fi

# o login com a senha CERTA mas SEM o `_token` morre
# em 419 (a página de expiração do Laravel) — antes
# de a senha ser verificada
saida=$(E2E_PIXELFED_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -X POST -b "$TMP/cookies.txt" \
  --data-urlencode 'email=bia@tested.local' \
  --data-urlencode 'password=senha-certa' \
  -o /dev/null -w '%{http_code}' \
  https://tested.local/login)
if [ "$saida" = "419" ]; then
  ok "login com a senha certa e SEM _token é 419 (o CSRF do Laravel)"
else
  falha "login sem _token: http=$saida (esperado 419)"
fi

# o login com a senha ERRADA (e o _token certo) é o
# redirect com erros do Laravel: 302 de volta — e a
# página seguinte NÃO é a de consentimento
tok_login=$(printf '%s' "$pagina_login" \
  | sed -n 's/.*name="_token" value="\([^"]*\)".*/\1/p' \
  | head -n 1)
saida=$(E2E_PIXELFED_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -X POST -b "$TMP/cookies.txt" \
  -c "$TMP/cookies.txt" \
  --data-urlencode "_token=$tok_login" \
  --data-urlencode 'email=bia@tested.local' \
  --data-urlencode 'password=senha-errada' \
  -D "$TMP/cab-errada.txt" -o /dev/null -w '%{http_code}' \
  https://tested.local/login)
loc_errada=$(sed -n 's/^Location: //p' "$TMP/cab-errada.txt" \
  | tr -d '\r')
if [ "$saida" = "302" ] && [ "$loc_errada" = "/login" ]; then
  ok "login com senha errada é 302 de volta pro /login (redirect com erros)"
else
  falha "login senha errada: http=$saida location=$loc_errada"
fi

# o login CERTO regenera a sessão: o cookie velho
# MORRE (a sessão dele não existe mais no servidor)
# e o novo é o que abre a página de consentimento —
# a lição do #75 na forma Laravel dela
cp "$TMP/cookies.txt" "$TMP/cookies-velho.txt"
saida=$(E2E_PIXELFED_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -X POST -b "$TMP/cookies.txt" \
  -c "$TMP/cookies.txt" \
  --data-urlencode "_token=$tok_login" \
  --data-urlencode 'email=bia@tested.local' \
  --data-urlencode 'password=senha-certa' \
  -o /dev/null -w '%{http_code}' \
  https://tested.local/login)
velho=$(cat "$TMP/cookies-velho.txt")
novo=$(cat "$TMP/cookies.txt")
if [ "$saida" = "302" ] && [ "$velho" != "$novo" ]; then
  ok "login regenera o id da sessão (o cookie muda)"
else
  falha "regeneração: http=$saida velho=[$velho] novo=[$novo]"
fi
# com o cookie VELHO, o authorize não tem sessão: o
# POST da aprovação é o erro nomeado de sessão
saida=$(E2E_PIXELFED_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -X POST -b "$TMP/cookies-velho.txt" \
  --data-urlencode "_token=$tok_login" \
  --data-urlencode 'auth_token=qualquer' \
  --data-urlencode 'client_id=app-x' \
  -o "$TMP/danca.json" -w '%{http_code}' \
  https://tested.local/oauth/authorize)
erro_d=$(jq -r '.error' "$TMP/danca.json")
if [ "$saida" = "400" ] \
  && [ "$erro_d" = "ERR_OAUTH_SESSAO" ]; then
  ok "aprovar com o cookie pré-login (sessão regenerada descartada) é ERR_OAUTH_SESSAO"
else
  falha "cookie velho: http=$saida erro=$erro_d"
fi
# com o cookie NOVO, a página de consentimento abre
# — a view própria do produto, como a tag a entrega
# (medida, #95): os DOIS formulários com o action
# ABSOLUTO, o de NEGAR primeiro e o de APROVAR
# segundo, e o formulário de logout depois
pagina=$(E2E_PIXELFED_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -b "$TMP/cookies.txt" \
  -c "$TMP/cookies.txt" \
  "$AUTH_URL")
n_forms=$(printf '%s' "$pagina" \
  | grep -o 'action="https://tested.local/oauth/authorize"' \
  | wc -l)
pos_metodo=$(printf '%s' "$pagina" \
  | grep -bo 'name="_method"' | head -n 1 | cut -d: -f1)
pos_aprovar=$(printf '%s' "$pagina" \
  | grep -bo '>Authorize<' | head -n 1 | cut -d: -f1)
if [ "$n_forms" -eq 2 ] \
  && printf '%s' "$pagina" | grep -q 'name="auth_token"' \
  && printf '%s' "$pagina" \
  | grep -q 'action="https://tested.local/logout"' \
  && [ -n "$pos_metodo" ] && [ -n "$pos_aprovar" ] \
  && [ "$pos_metodo" -lt "$pos_aprovar" ]; then
  ok "a página de consentimento é a medida da tag: actions absolutos, negar (com _method) antes do aprovar, logout presente"
else
  falha "consentimento: formulários=$n_forms metodo=$pos_metodo aprovar=$pos_aprovar pagina=$pagina"
fi
# o formulário de NEGAR não aprova: 302 com
# error=access_denied no Location, sem código
saida=$(E2E_PIXELFED_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -X POST -b "$TMP/cookies.txt" \
  -c "$TMP/cookies.txt" \
  --data-urlencode "_token=$tok_login" \
  --data-urlencode '_method=DELETE' \
  --data-urlencode 'state=' \
  --data-urlencode 'client_id=app-x' \
  --data-urlencode 'auth_token=auth-sessao-1' \
  -D "$TMP/cab-negar.txt" -o /dev/null -w '%{http_code}' \
  https://tested.local/oauth/authorize)
loc_negar=$(sed -n 's/^Location: //p' "$TMP/cab-negar.txt" \
  | tr -d '\r')
if [ "$saida" = "302" ] \
  && [ "$loc_negar" = "urn:ietf:wg:oauth:2.0:oob?error=access_denied" ]; then
  ok "o formulário de negar responde access_denied, sem código"
else
  falha "negar: http=$saida location=$loc_negar"
fi
# aprovar com o auth_token ERRADO não aprova: o
# erro nomeado do Passport no stub
auth_certo=$(printf '%s' "$pagina" \
  | sed -n 's/.*name="auth_token" value="\([^"]*\)".*/\1/p' \
  | head -n 1)
saida=$(E2E_PIXELFED_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -X POST -b "$TMP/cookies.txt" \
  --data-urlencode "_token=$tok_login" \
  --data-urlencode 'state=' \
  --data-urlencode 'client_id=app-x' \
  --data-urlencode 'auth_token=auth-errado' \
  -o "$TMP/danca.json" -w '%{http_code}' \
  https://tested.local/oauth/authorize)
erro_d=$(jq -r '.error' "$TMP/danca.json")
if [ "$saida" = "400" ] \
  && [ "$erro_d" = "ERR_OAUTH_AUTH_TOKEN" ]; then
  ok "aprovar com auth_token errado é ERR_OAUTH_AUTH_TOKEN"
else
  falha "auth_token errado: http=$saida erro=$erro_d"
fi
# aprovar como a página entregou: a forma MEDIDA
# da tag (#97) — o controlador próprio do produto
# responde a aprovação OOB com 200 e o código em
# JSON no corpo ({code, state}), sem redirect; o
# 302 com o código no Location é a forma do
# Passport padrão, que esse controlador sobrescreve
saida=$(E2E_PIXELFED_STUB_REDE="$TMP/rede-danca" \
  bash "$STUB_CURL" -sS -X POST -b "$TMP/cookies.txt" \
  --data-urlencode "_token=$tok_login" \
  --data-urlencode 'state=' \
  --data-urlencode 'client_id=app-x' \
  --data-urlencode "auth_token=$auth_certo" \
  -o "$TMP/aprova.json" -w '%{http_code}' \
  https://tested.local/oauth/authorize)
cod_ok=$(jq -r '.code // ""' "$TMP/aprova.json" 2>/dev/null)
if [ "$saida" = "200" ] && [ "$cod_ok" = "codigo-1" ] \
  && jq -e 'has("state")' "$TMP/aprova.json" >/dev/null \
  && [ -f "$TMP/rede-danca/codigos/codigo-1" ]; then
  ok "aprovar como entregue é 200 com o código em JSON no corpo (a forma OOB medida, #97)"
else
  falha "aprovar: http=$saida corpo=$(cat "$TMP/aprova.json" 2>/dev/null)"
fi

# ================================================================
# A guarda da dança: nada de action presumido (#95)
# ================================================================

# a fonte do provisionamento não casa action por
# literal presumido — nem o grep da página de
# consentimento, nem o casamento exato da colheita —
# e a extração do action renderizado é a forma da
# dança (acao_formulario definida; a corrida feliz
# sobre o stub de actions absolutos e negar-primeiro
# é a prova comportamental dela)
if ! grep -qF 'action="/oauth/authorize"' "$PROV" \
  && ! grep -qF 'action="/login"' "$PROV" \
  && ! grep -qF '"action=\"" act' "$PROV" \
  && grep -q '^acao_formulario()' "$PROV"; then
  ok "a dança não casa action por literal: extrai o action renderizado da página (guarda #95)"
else
  falha "a dança voltou a presumir action na fonte do provisionamento"
fi

# ================================================================
# A guarda da aprovação OOB: a deriva presumida
# morre nomeada (#97)
# ================================================================

# mundo fresco (a dança precisa rodar inteira) com
# o stub servindo a DERIVA: o aprovar responde o
# 302 com o código no Location do Passport padrão.
# A forma tolerada pela dança é a MEDIDA (200 com o
# código em JSON no corpo) — diante da deriva, o
# provisionamento morre ERR_PROVISIONAMENTO_OAUTH
mkdir -p "$TMP/rede-deriva"
touch "$TMP/rede-deriva/rede-bancada"
mkdir -p "$TMP/harness-deriva"
cp -r "$RAIZ/servidores/pixelfed/." "$TMP/harness-deriva/"
{
  printf 'E2E_PIXELFED_VERSAO=0.15.2\n'
  printf 'E2E_PIXELFED_DIGEST=%s\n' "$DIGEST_PIX"
  printf 'E2E_PIXELFED_DIGEST_MYSQL=%s\n' "$DIGEST_MYSQL"
  printf 'E2E_PIXELFED_DIGEST_REDIS=%s\n' "$DIGEST_REDIS"
  printf 'E2E_PIXELFED_TOKEN=\n'
} >"$TMP/harness-deriva/.env"
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_PIXELFED_DIRETORIO="$TMP/harness-deriva" \
  E2E_PIXELFED_STUB_DIR="$TMP/harness-deriva" \
  E2E_PIXELFED_STUB_CURL="$STUB_CURL" \
  E2E_PIXELFED_STUB_REDE="$TMP/rede-deriva" \
  E2E_PIXELFED_STUB_APROVA_REDIRECT=1 \
  E2E_PIXELFED_DRIVER="$RAIZ/drivers/pixelfed/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede-deriva" \
  E2E_BANCADA_CA_EXTRA="$CA_EXTRA_T" \
  E2E_RUN_ID=prov-pixelfed-deriva \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=30 E2E_TIMEOUT_PROPAGACAO=30 \
  bash "$PROV" 2>"$TMP/prov-deriva.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_OAUTH' \
    "$TMP/prov-deriva.err"; then
  ok "aprovação na deriva presumida (302 com o código no Location) morre ERR_PROVISIONAMENTO_OAUTH — a forma tolerada é a medida (#97)"
else
  falha "deriva da aprovação (rc=$RC): $OUT / $(cat "$TMP/prov-deriva.err")"
fi

# ================================================================
# A superfície de saúde medida (#91)
# ================================================================

# os pinos diretos no stub: a superfície como a tag
# a tem — o /up 404 (a declaração morta do
# bootstrap), a rota dedicada do produto 200 'OK',
# o instance 200
mkdir -p "$TMP/rede-saude"
cod_up=$(E2E_PIXELFED_STUB_REDE="$TMP/rede-saude" \
  bash "$STUB_CURL" -sS -o /dev/null -w '%{http_code}' \
  https://tested.local/up)
cod_hc=$(E2E_PIXELFED_STUB_REDE="$TMP/rede-saude" \
  bash "$STUB_CURL" -sS -o "$TMP/hc.txt" \
  -w '%{http_code}' \
  https://tested.local/api/service/health-check)
cod_inst=$(E2E_PIXELFED_STUB_REDE="$TMP/rede-saude" \
  bash "$STUB_CURL" -sS -o /dev/null -w '%{http_code}' \
  https://tested.local/api/v1/instance)
if [ "$cod_up" = "404" ] && [ "$cod_hc" = "200" ] \
  && [ "$(cat "$TMP/hc.txt")" = "OK" ] \
  && [ "$cod_inst" = "200" ]; then
  ok "superfície de saúde do stub é a medida da tag: /up 404, /api/service/health-check 200 'OK', /api/v1/instance 200"
else
  falha "superfície de saúde: /up=$cod_up health-check=$cod_hc corpo=[$(cat "$TMP/hc.txt" 2>/dev/null)] instance=$cod_inst"
fi

# a coerência dos dois consumidores da superfície:
# a sonda de boot do provisionamento e o
# HEALTHCHECK_PATH do compose apontam pra mesma
# rota — e ela é a medida (/api/v1/instance), nunca
# a morta (/up)
CAMINHO_HC=$(sed -n 's/.*HEALTHCHECK_PATH: *"\(.*\)".*/\1/p' \
  "$COMPOSE" | head -n 1)
CAMINHO_BOOT=$(sed -n '/^sonda_boot()/,/^}/p' "$PROV" \
  | grep -o 'https://tested\.local[^")]*' | head -n 1)
CAMINHO_BOOT=${CAMINHO_BOOT#https://tested.local}
if [ "$CAMINHO_HC" = "/api/v1/instance" ] \
  && [ "$CAMINHO_BOOT" = "/api/v1/instance" ]; then
  ok "sonda de boot e HEALTHCHECK_PATH na mesma rota medida (/api/v1/instance)"
else
  falha "superfície de boot divergente: sonda_boot=$CAMINHO_BOOT healthcheck=$CAMINHO_HC (esperado /api/v1/instance nos dois)"
fi

# ================================================================
# A guarda anti-prompt, direta no stub (#93)
# ================================================================

# o mundo isolado dos testes diretos: rede própria, e
# o harness já copiado (o stub despacha o serviço app
# pelo diretório do compose)
mkdir -p "$TMP/rede-prompt"
INICIO=$(date +%s)
SAIDA_PROMPT=$(E2E_GTS_STUB_REDE="$TMP/rede-prompt" \
  E2E_PIXELFED_STUB_DIR="$TMP/harness" \
  timeout 15 bash "$STUB_DOCKER" compose \
  --project-directory "$TMP/harness" \
  -f "$TMP/harness/compose.yaml" \
  run --rm app php artisan passport:client \
  --personal --name bancada-e2e </dev/null 2>&1) \
  && RC=0 || RC=$?
FIM=$(date +%s)
if [ "$RC" -ne 0 ] && [ "$RC" -ne 124 ] \
  && [ $((FIM - INICIO)) -lt 10 ] \
  && printf '%s' "$SAIDA_PROMPT" \
  | grep -q 'Which user provider should this client use to retrieve users?'; then
  ok "passport:client sem --provider pergunta e morre em segundos com o stdin em EOF (não pendura)"
else
  falha "prompt do passport:client (rc=$RC, $((FIM - INICIO))s): $SAIDA_PROMPT"
fi

# com o cinto sozinho (--no-interaction, sem a flag):
# o Symfony devolve o padrão da pergunta e o comando
# PASSA — é o comportamento medido que recusa o cinto
# como correção: quem pina a forma é a asserção dos
# argumentos da corrida feliz, acima
SAIDA_CINTO=$(E2E_GTS_STUB_REDE="$TMP/rede-prompt" \
  E2E_PIXELFED_STUB_DIR="$TMP/harness" \
  timeout 15 bash "$STUB_DOCKER" compose \
  --project-directory "$TMP/harness" \
  -f "$TMP/harness/compose.yaml" \
  run --rm app php artisan passport:client \
  --personal --name bancada-e2e --no-interaction \
  </dev/null 2>&1) && RC=0 || RC=$?
if [ "$RC" -eq 0 ]; then
  ok "sem --provider mas com --no-interaction, o comando passa pelo padrão (o cinto sozinho bastaria — e é por isso que a flag é pinada)"
else
  falha "cinto sozinho (rc=$RC): $SAIDA_CINTO"
fi

# ================================================================
# A guarda da federação afirmada: o diagnóstico
# falhando morre nomeado (#101)
# ================================================================

# mundo fresco com o stub servindo a DERIVA do
# diagnóstico: o check do WebFinger da alice vem
# fail (o erro de TLS medido) e o comando sai 1. A
# afirmação julga o check no JSON — fora da forma
# ok, o provisionamento morre
# ERR_PROVISIONAMENTO_FEDERACAO, com a saída do
# diagnóstico no log (é ela que o pacote carrega)
mkdir -p "$TMP/rede-fedfalha"
touch "$TMP/rede-fedfalha/rede-bancada"
mkdir -p "$TMP/harness-fedfalha"
cp -r "$RAIZ/servidores/pixelfed/." "$TMP/harness-fedfalha/"
{
  printf 'E2E_PIXELFED_VERSAO=0.15.2\n'
  printf 'E2E_PIXELFED_DIGEST=%s\n' "$DIGEST_PIX"
  printf 'E2E_PIXELFED_DIGEST_MYSQL=%s\n' "$DIGEST_MYSQL"
  printf 'E2E_PIXELFED_DIGEST_REDIS=%s\n' "$DIGEST_REDIS"
  printf 'E2E_PIXELFED_TOKEN=\n'
} >"$TMP/harness-fedfalha/.env"
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_PIXELFED_DIRETORIO="$TMP/harness-fedfalha" \
  E2E_PIXELFED_STUB_DIR="$TMP/harness-fedfalha" \
  E2E_PIXELFED_STUB_CURL="$STUB_CURL" \
  E2E_PIXELFED_STUB_REDE="$TMP/rede-fedfalha" \
  E2E_PIXELFED_STUB_FEDERACAO_FALHA=1 \
  E2E_PIXELFED_DRIVER="$RAIZ/drivers/pixelfed/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede-fedfalha" \
  E2E_BANCADA_CA_EXTRA="$CA_EXTRA_T" \
  E2E_RUN_ID=prov-pixelfed-fedfalha \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=30 E2E_TIMEOUT_PROPAGACAO=30 \
  bash "$PROV" 2>"$TMP/prov-fedfalha.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_FEDERACAO' \
    "$TMP/prov-fedfalha.err" \
  && grep -q 'storage:link' "$TMP/prov-fedfalha.err" \
  && grep -q '"healthy":false' "$TMP/prov-fedfalha.err"; then
  ok "diagnóstico com o WebFinger em fail morre ERR_PROVISIONAMENTO_FEDERACAO nomeado, com a saída medida inteira no log — o ruído do entrypoint e o objeto (a guarda do #101 sobre a forma do #108)"
else
  falha "guarda da federação (rc=$RC): $OUT / $(cat "$TMP/prov-fedfalha.err")"
fi

# ================================================================
# A guarda do extrator: a saída sem JSON válido
# morre nomeada — extrair nunca é tolerar (#108)
# ================================================================

# dois mundos frescos com o stub servindo a saída
# do diagnóstico SEM o objeto válido: =1 é só o
# ruído do entrypoint (o artisan morreu antes de
# imprimir o diagnóstico); =2 é o ruído e um bloco
# iniciado por '{' que não é JSON, com um fragmento
# de status ok dentro (o diagnóstico truncado no
# meio — quem lê por grep tolerante lê verde dos
# dois). Nos dois, a afirmação não tem objeto pra
# julgar: a morte é ERR_PROVISIONAMENTO_FEDERACAO
# nomeada, com a saída inteira impressa — o mesmo
# desfecho de pacote do #101.
for SEM_JSON in 1 2; do
  mkdir -p "$TMP/rede-semjson$SEM_JSON"
  touch "$TMP/rede-semjson$SEM_JSON/rede-bancada"
  mkdir -p "$TMP/harness-semjson$SEM_JSON"
  cp -r "$RAIZ/servidores/pixelfed/." \
    "$TMP/harness-semjson$SEM_JSON/"
  {
    printf 'E2E_PIXELFED_VERSAO=0.15.2\n'
    printf 'E2E_PIXELFED_DIGEST=%s\n' "$DIGEST_PIX"
    printf 'E2E_PIXELFED_DIGEST_MYSQL=%s\n' "$DIGEST_MYSQL"
    printf 'E2E_PIXELFED_DIGEST_REDIS=%s\n' "$DIGEST_REDIS"
    printf 'E2E_PIXELFED_TOKEN=\n'
  } >"$TMP/harness-semjson$SEM_JSON/.env"
  OUT=$(env PATH="$TMP/bin:$PATH" \
    TMPDIR="$TMP/mk" \
    E2E_PIXELFED_DIRETORIO="$TMP/harness-semjson$SEM_JSON" \
    E2E_PIXELFED_STUB_DIR="$TMP/harness-semjson$SEM_JSON" \
    E2E_PIXELFED_STUB_CURL="$STUB_CURL" \
    E2E_PIXELFED_STUB_REDE="$TMP/rede-semjson$SEM_JSON" \
    E2E_PIXELFED_STUB_FEDERACAO_SEM_JSON="$SEM_JSON" \
    E2E_PIXELFED_DRIVER="$RAIZ/drivers/pixelfed/driver.sh" \
    E2E_GTS_STUB_REDE="$TMP/rede-semjson$SEM_JSON" \
    E2E_BANCADA_CA_EXTRA="$CA_EXTRA_T" \
    E2E_RUN_ID="prov-pixelfed-semjson$SEM_JSON" \
    E2E_ESPERA_INTERVALO=0.2 \
    E2E_TIMEOUT_BOOT=30 E2E_TIMEOUT_PROPAGACAO=30 \
    bash "$PROV" 2>"$TMP/prov-semjson$SEM_JSON.err") \
    && RC=0 || RC=$?
  if [ "$RC" -eq 2 ] \
    && grep -q 'ERR_PROVISIONAMENTO_FEDERACAO' \
      "$TMP/prov-semjson$SEM_JSON.err" \
    && grep -q 'storage:link' \
      "$TMP/prov-semjson$SEM_JSON.err"; then
    ok "diagnóstico sem JSON válido (SEM_JSON=$SEM_JSON: a saída medida sem o objeto íntegro) morre ERR_PROVISIONAMENTO_FEDERACAO nomeado, com a saída impressa — extrair nunca é tolerar (#108)"
  else
    falha "guarda do extrator SEM_JSON=$SEM_JSON (rc=$RC): $OUT / $(cat "$TMP/prov-semjson$SEM_JSON.err")"
  fi
done

# ================================================================
# A guarda da colheita: o par mudo morre nomeado
# antes do diagnóstico (#106)
# ================================================================

# mundo fresco com um par cujo wrapper da sonda
# nunca devolve 200: a colheita anexa a raiz e
# reinicia, mas o boot conjunto não volta — o
# provisionamento morre ERR_PROVISIONAMENTO_CONFIANCA
# e o diagnóstico NÃO roda (afirmar contra um par
# cuja confiança não se provou é a tentativa 9). A
# raiz JÁ anexada no arquivo do par é o que
# discrimina a morte: ela é da espera do boot, não
# do append.
mkdir -p "$TMP/rede-mudo" "$TMP/gts-mudo/.bancada" \
  "$TMP/harness-mudo"
touch "$TMP/rede-mudo/rede-bancada"
{
  printf -- '-----BEGIN CERTIFICATE-----\n'
  printf 'raiz-de-ca-de-mentira-da-bancada-gts\n'
  printf -- '-----END CERTIFICATE-----\n'
} >"$TMP/gts-mudo/.bancada/ca-raiz.crt"
printf '# compose de mentira do harness do par mudo\nname: bancada-gotosocial\n' \
  >"$TMP/gts-mudo/compose.yaml"
cat >"$TMP/gts-mudo/.bancada/curl-bancada.sh" <<'EOF'
#!/usr/bin/env bash
# o par mudo: a sonda do boot conjunto nunca vê 200
printf '503'
EOF
chmod +x "$TMP/gts-mudo/.bancada/curl-bancada.sh"
cp -r "$RAIZ/servidores/pixelfed/." "$TMP/harness-mudo/"
{
  printf 'E2E_PIXELFED_VERSAO=0.15.2\n'
  printf 'E2E_PIXELFED_DIGEST=%s\n' "$DIGEST_PIX"
  printf 'E2E_PIXELFED_DIGEST_MYSQL=%s\n' "$DIGEST_MYSQL"
  printf 'E2E_PIXELFED_DIGEST_REDIS=%s\n' "$DIGEST_REDIS"
  printf 'E2E_PIXELFED_TOKEN=\n'
} >"$TMP/harness-mudo/.env"
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_PIXELFED_DIRETORIO="$TMP/harness-mudo" \
  E2E_PIXELFED_STUB_DIR="$TMP/harness-mudo" \
  E2E_PIXELFED_STUB_CURL="$STUB_CURL" \
  E2E_PIXELFED_STUB_REDE="$TMP/rede-mudo" \
  E2E_PIXELFED_DRIVER="$RAIZ/drivers/pixelfed/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede-mudo" \
  E2E_BANCADA_CA_EXTRA="$TMP/gts-mudo/.bancada/ca-raiz.crt" \
  E2E_RUN_ID=prov-pixelfed-mudo \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=30 \
  bash "$PROV" 2>"$TMP/prov-mudo.err") && RC=0 || RC=$?
LINHA_RAIZ_MUDO=$(sed -n '2p' \
  "$TMP/harness-mudo/.bancada/ca-raiz.crt" 2>/dev/null)
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_CONFIANCA' \
    "$TMP/prov-mudo.err" \
  && ! grep -q 'app:federation' \
    "$TMP/rede-mudo/docker.log" \
  && [ -n "$LINHA_RAIZ_MUDO" ] \
  && grep -qF "$LINHA_RAIZ_MUDO" \
    "$TMP/gts-mudo/.bancada/ca-raiz.crt"; then
  ok "par mudo (o boot conjunto não volta) morre ERR_PROVISIONAMENTO_CONFIANCA antes do diagnóstico, com a raiz já anexada (a morte é da espera, não do append)"
else
  falha "par mudo (rc=$RC): $OUT / $(cat "$TMP/prov-mudo.err")"
fi

# ================================================================
# A guarda da forma: a CA extra fora da posição
# canônica morre nomeada (#106)
# ================================================================

# mundo fresco com a CA extra na forma PLANA (o
# arquivo solto que esta suíte usava até aqui): dela
# não se deriva o harness do par — nem o compose do
# restart, nem o wrapper da espera —, então a
# colheita não tem como acontecer e a morte é
# ERR_PROVISIONAMENTO_CONFIANCA nomeada, antes do
# diagnóstico. Tolerar a forma em silêncio foi o que
# escondeu o elo inteiro.
mkdir -p "$TMP/rede-forma"
touch "$TMP/rede-forma/rede-bancada"
mkdir -p "$TMP/harness-forma"
cp -r "$RAIZ/servidores/pixelfed/." "$TMP/harness-forma/"
{
  printf 'E2E_PIXELFED_VERSAO=0.15.2\n'
  printf 'E2E_PIXELFED_DIGEST=%s\n' "$DIGEST_PIX"
  printf 'E2E_PIXELFED_DIGEST_MYSQL=%s\n' "$DIGEST_MYSQL"
  printf 'E2E_PIXELFED_DIGEST_REDIS=%s\n' "$DIGEST_REDIS"
  printf 'E2E_PIXELFED_TOKEN=\n'
} >"$TMP/harness-forma/.env"
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_PIXELFED_DIRETORIO="$TMP/harness-forma" \
  E2E_PIXELFED_STUB_DIR="$TMP/harness-forma" \
  E2E_PIXELFED_STUB_CURL="$STUB_CURL" \
  E2E_PIXELFED_STUB_REDE="$TMP/rede-forma" \
  E2E_PIXELFED_DRIVER="$RAIZ/drivers/pixelfed/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede-forma" \
  E2E_BANCADA_CA_EXTRA="$TMP/ca-extra.crt" \
  E2E_RUN_ID=prov-pixelfed-forma \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=30 E2E_TIMEOUT_PROPAGACAO=30 \
  bash "$PROV" 2>"$TMP/prov-forma.err") && RC=0 || RC=$?
LINHA_RAIZ_FORMA=$(sed -n '2p' \
  "$TMP/harness-forma/.bancada/ca-raiz.crt" 2>/dev/null)
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_CONFIANCA' \
    "$TMP/prov-forma.err" \
  && ! grep -q 'app:federation' \
    "$TMP/rede-forma/docker.log" \
  && ! grep -q '^seq restart gotosocial$' \
    "$TMP/rede-forma/docker.log" \
  && [ -n "$LINHA_RAIZ_FORMA" ] \
  && ! grep -qF "$LINHA_RAIZ_FORMA" "$TMP/ca-extra.crt"; then
  ok "CA extra fora da posição canônica (arquivo plano) morre ERR_PROVISIONAMENTO_CONFIANCA antes do diagnóstico, sem append e sem restart — a fiação do par não é derivável da forma presumida"
else
  falha "forma da CA extra (rc=$RC): $OUT / $(cat "$TMP/prov-forma.err")"
fi

# ================================================================
# Fora do contexto conjunto, a afirmação não roda
# (#101)
# ================================================================

# mundo fresco SEM a CA extra: o SUT sozinho não
# federa com ninguém — a afirmação é do contexto
# conjunto, e sem ela o provisionamento segue verde
# sem chamar o diagnóstico
mkdir -p "$TMP/rede-semca"
touch "$TMP/rede-semca/rede-bancada"
mkdir -p "$TMP/harness-semca"
cp -r "$RAIZ/servidores/pixelfed/." "$TMP/harness-semca/"
{
  printf 'E2E_PIXELFED_VERSAO=0.15.2\n'
  printf 'E2E_PIXELFED_DIGEST=%s\n' "$DIGEST_PIX"
  printf 'E2E_PIXELFED_DIGEST_MYSQL=%s\n' "$DIGEST_MYSQL"
  printf 'E2E_PIXELFED_DIGEST_REDIS=%s\n' "$DIGEST_REDIS"
  printf 'E2E_PIXELFED_TOKEN=\n'
} >"$TMP/harness-semca/.env"
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_PIXELFED_DIRETORIO="$TMP/harness-semca" \
  E2E_PIXELFED_STUB_DIR="$TMP/harness-semca" \
  E2E_PIXELFED_STUB_CURL="$STUB_CURL" \
  E2E_PIXELFED_STUB_REDE="$TMP/rede-semca" \
  E2E_PIXELFED_DRIVER="$RAIZ/drivers/pixelfed/driver.sh" \
  E2E_GTS_STUB_REDE="$TMP/rede-semca" \
  E2E_BANCADA_CA_EXTRA= \
  E2E_RUN_ID=prov-pixelfed-semca \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=30 E2E_TIMEOUT_PROPAGACAO=30 \
  bash "$PROV" 2>"$TMP/prov-semca.err") && RC=0 || RC=$?
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT" \
  | grep -q 'PROVISIONAMENTO PIXELFED: VERDE' \
  && ! grep -q 'app:federation' \
    "$TMP/rede-semca/docker.log"; then
  ok "sem a CA extra (fora do conjunto), a afirmação da federação não roda e o provisionamento é verde"
else
  falha "mundo sem CA extra (rc=$RC): $OUT / $(cat "$TMP/prov-semca.err")"
fi

if [ "$FALHAS" -gt 0 ]; then
  printf 'provisionar-pixelfed: %d falha(s)\n' "$FALHAS" >&2
  exit 1
fi
printf 'provisionar-pixelfed: tudo certo\n'
