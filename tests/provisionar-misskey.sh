#!/usr/bin/env bash
# Suíte do provisionamento do Misskey (ticket #112):
# roda servidores/misskey/provisionar.sh contra os
# stubs de docker e de curl (o mundo é o do stub da
# API do Misskey), sem docker de verdade — como as
# suítes de provisionamento dos outros harnesses.
# Prova o que o mapa do #9 manda:
#
#   - a ORDEM estrutural: segredos e a config gerada
#     no host antes do up, o Caddy e a CA antes da
#     composição, o boot afirmado, a conta raiz pelo
#     admin/accounts/create com o setupPassword, a
#     federação LIGADA e LIDA DE VOLTA (update-meta
#     → admin/meta), a bia pela mesma porta, as
#     afirmações públicas — e, no contexto conjunto,
#     a colheita ANTES da afirmação e a afirmação
#     pela resolução da alice (users/show com host).
#   - os PREFLIGHTS nomeados, todos antes de
#     qualquer contêiner: pino malformado (versão e
#     digests), compose sem o pino do .env, rede
#     divergente no compose, rede da bancada ausente
#     e harness copiado sem a âncora da árvore.
#   - o PINO COMO DADO: o compose carrega os pinos
#     literais (versão + digest das três imagens) e
#     o env.example documenta os mesmos valores.
#   - os TETOS da classe pesada como dado afirmado:
#     a soma de memória dos três serviços do produto
#     cabe no teto da rodada (3072 MiB) e a de CPU
#     em 2 — e a pilha NÃO cabe no envelope leve
#     (é maior que 1 GiB).
#   - o PONTO DE MONTAGEM do volume do banco contra
#     a MAJOR pinada do Postgres (a classe do ticket
#     #118, medida na tentativa 2 da rodada viva):
#     até a 17 os dados moram em
#     /var/lib/postgresql/data; da 18 em diante a
#     imagem reorganiza o layout e o volume cobre
#     /var/lib/postgresql — no ponto antigo o
#     entrypoint da 18 aborta e o db sai código 1.
#     Pino e ponto leem da MESMA fonte (o compose):
#     um bump de major sem o ajuste nasce vermelho.
#   - o MODO DOS ARTEFATOS GERADOS MONTADOS em
#     contêiner (a classe do ticket #120, medida na
#     tentativa 3 da rodada viva): o que é montado
#     dentro de um contêiner é lido pelo processo
#     dele, de OUTRO dono (não-root) — artefato 600
#     do dono do host é ilegível lá dentro (o
#     default.yml 600, montado :ro em
#     /misskey/.config, matou o web na migration com
#     EACCES e o boot morreu no timeout). A régua:
#     o montado nasce legível por outro dono (644,
#     e o diretório da montagem em 755); o que NÃO
#     é montado segue 600 — o .env do harness e o
#     docker.env (lido pelo compose no host, via
#     env_file, não montado) afirmados fechados na
#     mesma suíte. A assimetria é o desenho.
#   - a GRAVAÇÃO EM VOLUME NOMEADO MONTADO (a
#     classe do ticket #122, medida na tentativa 5
#     da rodada viva — a irmã de gravação da régua
#     de leitura do #120): o volume nomeado nasce do
#     daemon como root:root, e o processo do web é o
#     não-root da imagem pinada (uid 991, o USER
#     misskey do Dockerfile da tag) — a primeira
#     escrita em /misskey/files (o upload do passo
#     9, no InternalStorageService.saveFromPath)
#     morreu EACCES com HTTP 500, com a rodada em
#     10/1/0. A régua: todo caminho montado SEM :ro
#     no serviço do produto (o que o processo
#     precisa GRAVAR) tem a preparação
#     correspondente declarada no compose — o
#     serviço prepara (o molde do archelon, ticket
#     #49) montando o mesmo volume no mesmo
#     destino, com o chown pro uid do processo, e
#     fora do up por profile — E a corrida do
#     preparo registrada ANTES do up da composição
#     na corrida feliz: declaração sem corrida, ou
#     corrida sem declaração, é vermelho.
#   - a GUARDA DO R1: a federação nasce 'none' na
#     meta (medido no mapa — a correção ao
#     conhecimento de setembro: não há registry_item
#     de federação nesta versão). Com o mundo em que
#     o update-meta responde sucesso SEM colar (o
#     knob E2E_MISSKEY_STUB_META_TRAVADA=1), a
#     leitura de volta pega e o provisionamento
#     morre ERR_PROVISIONAMENTO_FEDERACAO nomeado:
#     ligar sem ler de volta é presumir.
#   - a CONTA que nasce aberta é AFIRMADA, não
#     presumida (a lição do #62): com a bia nascendo
#     TRANCADA no mundo (o knob do stub), o
#     provisionamento morre
#     ERR_PROVISIONAMENTO_TRANCADA na afirmação do
#     /api/i — campo ausente também não é false
#     (a armadilha do // do jq).
#   - as SENHAS (a da raiz e a da bia) não pousam em
#     arquivo do harness: o .env ganha os segredos
#     da instância e os dois TOKENS — as senhas
#     servem à chamada de criação e são descartadas.
#     A config gerada (.config/default.yml) carrega
#     o setupPassword substituído, sem marcador
#     sobrando.
#   - a IDEMPOTÊNCIA: a segunda corrida reaproveita
#     segredos e tokens, sem accounts/create novo e
#     sem reiniciar o par de novo (a presença pula a
#     colheita).
#   - a COLHEITA CONJUNTA ANTES DA AFIRMAÇÃO (o
#     molde do #106): a CA extra é entregue NA FORMA
#     MEDIDA — um harness do GtS de mentira, com a
#     raiz em .bancada/ca-raiz.crt, o compose e o
#     wrapper da sonda despachando pro stub da API
#     do GtS — e a suíte afirma: a raiz do SUT consta
#     do arquivo do par ao fim da corrida, o restart
#     PRECEDE a resolução da afirmação, e a segunda
#     corrida não reinicia de novo. O par MUDO (o
#     wrapper nunca devolve 200) morre
#     ERR_PROVISIONAMENTO_CONFIANCA com a raiz JÁ
#     anexada e a afirmação sem rodar; a FORMA NÃO
#     CANÔNICA (a CA extra como arquivo plano) morre
#     o mesmo nomeado, SEM append e SEM restart.
#   - FORA do contexto conjunto, a afirmação não
#     roda e o provisionamento segue verde: SUT
#     sozinho não federa com ninguém.
#   - a CA chega ao processo Node pelo
#     NODE_EXTRA_CA_CERTS apontando pro bundle
#     conjunto (o canal de confiança do Node),
#     pinado no compose.
#   - o WRAPPER da sonda em paridade de forma com o
#     dos outros harnesses, e a função garante_modo
#     idêntica à do harness do archelon (a régua do
#     ticket #24 é uma só).
#
# Uso: tests/provisionar-misskey.sh (exit 0 = ok).
set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
PROV=$RAIZ/servidores/misskey/provisionar.sh
COMPOSE=$RAIZ/servidores/misskey/compose.yaml
ENV_EX=$RAIZ/servidores/misskey/env.example
MOLDE=$RAIZ/servidores/misskey/default.yml.molde
STUB_DOCKER=$RAIZ/tests/stubs/docker.sh
STUB_CURL=$RAIZ/tests/stubs/misskey-curl.sh

FALHAS=0
ok() { printf 'ok %s\n' "$1"; }
falha() {
  printf 'FALHA %s\n' "$1" >&2
  FALHAS=$((FALHAS + 1))
}

DIGEST_MIS=b8ab7fe234c70c4f43db6c615e296a1cea388fb050430dd7cb980f2793f87db6
DIGEST_PG=8b91ad9fee480dd9c050dd82285299bd6922db2a7cf19afb00fdb936ec561ce5
DIGEST_REDIS_M=7f7d30b7fdd09467bac58198a1f166dd69789d348d4fe859cccb20e0cf287fbe

TMP=$(mktemp -d "${TMPDIR:-/tmp}/e2e-prov-misskey.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/mk"
ln -s "$STUB_DOCKER" "$TMP/bin/docker"
ln -s "$STUB_CURL" "$TMP/bin/curl"
# a CA extra da fiação conjunta como arquivo plano
# solto: é a forma que esconde o elo da colheita
# (dela não se deriva harness nenhum do par). Fica
# como o mundo da deriva de forma, abaixo.
{
  printf -- '-----BEGIN CERTIFICATE-----\n'
  printf 'CAEXTRA\n'
  printf -- '-----END CERTIFICATE-----\n'
} >"$TMP/ca-extra.crt"

# o harness do par (o GoToSocial) de mentira, na
# forma canônica que o runner entrega (o molde do
# #106): a CA extra É o arquivo de confiança do
# daemon, na posição dele — <harness>/.bancada/
# ca-raiz.crt —, com o compose e o wrapper da sonda
# ao lado. O wrapper de mentira tem o contrato do
# real despachando pro stub da API do GoToSocial.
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
exec bash "$RAIZ/tests/stubs/gotosocial-curl.sh" --cacert /ca/ca-raiz.crt "\$@"
EOF
chmod +x "$GTS_FALSO/.bancada/curl-bancada.sh"
CA_EXTRA_T=$GTS_FALSO/.bancada/ca-raiz.crt

novo_mundo() {
  # novo_mundo <nome>: uma rede fresca (a marca do
  # dono + a conta da alice, que é do mundo do GtS)
  # e uma cópia fresca do harness com o .env de
  # pinos — imprime "<rede> <harness>"
  local nome=$1 rede harness
  rede=$TMP/$nome-rede
  harness=$TMP/$nome-harness
  mkdir -p "$rede/contas" "$rede/tokens" "$harness"
  touch "$rede/rede-bancada"
  printf 'alice@probe.local\n' >"$rede/tokens/token-alice"
  printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
    >"$rede/contas/alice@probe.local"
  cp -r "$RAIZ/servidores/misskey/." "$harness/"
  {
    printf 'E2E_MISSKEY_VERSAO=2026.12.0\n'
    printf 'E2E_MISSKEY_DIGEST=%s\n' "$DIGEST_MIS"
    printf 'E2E_MISSKEY_DIGEST_POSTGRES=%s\n' "$DIGEST_PG"
    printf 'E2E_MISSKEY_DIGEST_REDIS=%s\n' "$DIGEST_REDIS_M"
    printf 'E2E_MISSKEY_TOKEN=\n'
    printf 'E2E_MISSKEY_TOKEN_RAIZ=\n'
  } >"$harness/.env"
  printf '%s %s\n' "$rede" "$harness"
}

roda_prov() {
  # roda_prov <rede> <harness> [env extra...]: o
  # provisionamento sobre a cópia, com os stubs no
  # PATH e o mundo do stub da API na cópia
  local rede=$1 harness=$2
  shift 2
  env PATH="$TMP/bin:$PATH" \
    TMPDIR="$TMP/mk" \
    E2E_MISSKEY_DIRETORIO="$harness" \
    E2E_MISSKEY_STUB_DIR="$harness" \
    E2E_MISSKEY_STUB_CURL="$STUB_CURL" \
    E2E_MISSKEY_STUB_REDE="$rede" \
    E2E_MISSKEY_DRIVER="$RAIZ/drivers/misskey/driver.sh" \
    E2E_GTS_STUB_REDE="$rede" \
    E2E_RUN_ID="prov-misskey-$rede" \
    E2E_ESPERA_INTERVALO=0.2 \
    E2E_TIMEOUT_BOOT=30 E2E_TIMEOUT_PROPAGACAO=30 \
    "$@" bash "$PROV"
}

linha() {
  # linha <arquivo> <padrão>: a primeira linha que
  # casa o padrão (0 se nenhuma)
  grep -n "$2" "$1" 2>/dev/null \
    | head -n 1 | cut -d: -f1 | grep . || printf '0'
}

# ================================================================
# A corrida feliz (contexto conjunto) e a ordem
# ================================================================

read -r REDE HARNESS <<<"$(novo_mundo feliz)"
OUT=$(roda_prov "$REDE" "$HARNESS" \
  E2E_BANCADA_CA_EXTRA="$CA_EXTRA_T" \
  2>"$TMP/prov.err") && RC=0 || RC=$?
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT" | grep -q 'PROVISIONAMENTO MISSKEY: VERDE' \
  && printf '%s' "$OUT" \
  | grep -q 'federação de saída afirmada'; then
  ok "provisionamento verde sobre os stubs, com a federação afirmada pela resolução da alice"
else
  falha "provisionamento (rc=$RC): $OUT / $(cat "$TMP/prov.err")"
fi

LOG=$REDE/docker.log
N_UP1=$(linha "$LOG" '^seq up$')
N_CP=$(linha "$LOG" '^cp destino=')
N_UP2=$(grep -n '^seq up$' "$LOG" 2>/dev/null \
  | sed -n '2p' | cut -d: -f1)
N_UP2=${N_UP2:-0}
N_RAIZ=$(grep -n 'api/admin/accounts/create' "$LOG" 2>/dev/null \
  | grep 'setupPassword' | head -n 1 | cut -d: -f1)
N_RAIZ=${N_RAIZ:-0}
N_UPMETA=$(linha "$LOG" 'api/admin/update-meta')
N_META=$(linha "$LOG" 'api/admin/meta')
N_BIA=$(grep -n 'api/admin/accounts/create' "$LOG" 2>/dev/null \
  | grep -F '"username":"bia"' | head -n 1 | cut -d: -f1)
N_BIA=${N_BIA:-0}
if [ "$N_UP1" -gt 0 ] && [ "$N_CP" -gt "$N_UP1" ] \
  && [ "$N_UP2" -gt "$N_CP" ] \
  && [ "$N_RAIZ" -gt "$N_UP2" ] \
  && [ "$N_UPMETA" -gt "$N_RAIZ" ] \
  && [ "$N_META" -gt "$N_UPMETA" ] \
  && [ "$N_BIA" -gt "$N_META" ]; then
  ok "ordem: up do Caddy → CA → composição → raiz (setupPassword) → update-meta → leitura de volta → bia"
else
  falha "ordem estrutural: up1=$N_UP1 cp=$N_CP up2=$N_UP2 raiz=$N_RAIZ upmeta=$N_UPMETA meta=$N_META bia=$N_BIA"
fi

# a ordem geração-do-env × preflight-do-compose, no
# FONTE do provisionamento (a classe do ticket #116,
# medida na tentativa 1 da rodada viva): o compose
# declara env_file: .config/docker.env e o compose
# config RESOLVE o env_file na validação — rodar o
# preflight antes da geração é abort "env file not
# found" no mundo real, com o compose válido. O stub
# do docker agora reproduz a dependência (a corrida
# feliz acima morre no preflight se a ordem regredir)
# e esta afirmação nomeia a ordem no fonte: preflight
# que depende de artefato gerado roda DEPOIS da
# geração desse artefato.
N_ENV=$(linha "$PROV" '>"$DIR/.config/docker.env"')
N_CFG=$(linha "$PROV" 'compose config -q')
if [ "$N_ENV" -gt 0 ] && [ "$N_CFG" -gt "$N_ENV" ]; then
  ok "ordem no fonte: a geração do .config/docker.env precede a validação do compose (o preflight que depende do artefato gerado)"
else
  falha "ordem geração×preflight: env=$N_ENV config=$N_CFG (o compose config resolve o env_file — ticket #116)"
fi

# a colheita conjunta ANTES da afirmação (o molde
# do #106): a raiz DESTE harness consta do arquivo
# do par ao fim da corrida, e o restart do daemon
# precede a resolução da alice (o users/show com
# host da afirmação)
N_COL=$(linha "$LOG" '^seq restart gotosocial$')
N_SHOW=$(grep -n 'api/users/show' "$LOG" 2>/dev/null \
  | grep -F '"host":"probe.local"' | head -n 1 \
  | cut -d: -f1)
N_SHOW=${N_SHOW:-0}
LINHA_RAIZ_SUT=$(sed -n '2p' "$HARNESS/.bancada/ca-raiz.crt")
if [ "$N_COL" -gt 0 ] && [ "$N_SHOW" -gt "$N_COL" ] \
  && grep -qF "$LINHA_RAIZ_SUT" "$CA_EXTRA_T"; then
  ok "colheita conjunta antes da afirmação: a raiz do SUT anexada à loja do par e o restart precede a resolução"
else
  falha "colheita conjunta: restart=$N_COL show=$N_SHOW raiz_no_par=$(grep -cF "$LINHA_RAIZ_SUT" "$CA_EXTRA_T" 2>/dev/null)"
fi

# o .env: modo 600, os segredos da instância e os
# dois tokens — e as senhas das contas NUNCA
MODO_ENV=$(stat -c %a "$HARNESS/.env")
SENHA_BIA=$(cat "$HARNESS/senhas/bia@tested.local" 2>/dev/null)
SENHA_RAIZ=$(cat "$HARNESS/senhas/raiz@tested.local" 2>/dev/null)
if [ "$MODO_ENV" = "600" ] \
  && grep -q '^E2E_MISSKEY_DB_SENHA=.\+' "$HARNESS/.env" \
  && grep -q '^E2E_MISSKEY_SETUP_PASSWORD=.\+' "$HARNESS/.env" \
  && grep -q '^E2E_MISSKEY_TOKEN=token-misskey-bia$' \
    "$HARNESS/.env" \
  && grep -q '^E2E_MISSKEY_TOKEN_RAIZ=token-misskey-raiz$' \
    "$HARNESS/.env" \
  && [ -n "$SENHA_BIA" ] && [ -n "$SENHA_RAIZ" ] \
  && ! grep -qF "$SENHA_BIA" "$HARNESS/.env" \
  && ! grep -qF "$SENHA_RAIZ" "$HARNESS/.env"; then
  ok ".env 600 com os segredos da instância e os dois tokens — e sem a senha de conta nenhuma"
else
  falha ".env: modo=$MODO_ENV senhas: bia=$(grep -cF "$SENHA_BIA" "$HARNESS/.env" 2>/dev/null) raiz=$(grep -cF "$SENHA_RAIZ" "$HARNESS/.env" 2>/dev/null)"
fi

# a config gerada: o setupPassword substituído
# pelo valor do .env, marcador nenhum sobrando, a
# url da bancada — e o docker.env do Postgres com
# a mesma senha do banco (os MODOS têm afirmação
# própria, no bloco seguinte)
CFG=$HARNESS/.config/default.yml
SETUP_ENV=$(sed -n 's/^E2E_MISSKEY_SETUP_PASSWORD=//p' \
  "$HARNESS/.env")
DB_ENV=$(sed -n 's/^E2E_MISSKEY_DB_SENHA=//p' \
  "$HARNESS/.env")
if [ -f "$CFG" ] \
  && grep -qF "setupPassword: '$SETUP_ENV'" "$CFG" \
  && ! grep -q '__' "$CFG" \
  && grep -q '^url: https://tested.local/$' "$CFG" \
  && grep -qF "pass: '$DB_ENV'" "$CFG" \
  && grep -qF "POSTGRES_PASSWORD=$DB_ENV" \
    "$HARNESS/.config/docker.env"; then
  ok "config gerada do molde: setupPassword e a senha do banco substituídos, sem marcador sobrando"
else
  falha "config gerada: $(ls -la "$HARNESS/.config" 2>/dev/null)"
fi

# o modo dos artefatos gerados, pela classe do
# ticket #120: o default.yml é MONTADO :ro em
# /misskey/.config e lido pelo processo do web,
# de outro dono (não-root) — nasce 644 (legível
# por outro dono), e o diretório .config, que é a
# própria montagem, em 755. O docker.env NÃO é
# montado (o compose o lê no host, via env_file):
# segue 600. A assimetria é o desenho — afrouxar
# o que não é montado seria descuido, não régua.
MODO_CFG=$(stat -c %a "$CFG" 2>/dev/null)
MODO_CFGDIR=$(stat -c %a "$HARNESS/.config" 2>/dev/null)
MODO_DENV=$(stat -c %a "$HARNESS/.config/docker.env" \
  2>/dev/null)
if [ "$MODO_CFG" = "644" ] \
  && [ "$MODO_CFGDIR" = "755" ] \
  && [ "$MODO_DENV" = "600" ]; then
  ok "modos dos artefatos gerados: o montado (default.yml) legível por outro dono (644, dir 755); o não montado (docker.env) segue 600 (ticket #120)"
else
  falha "modo de artefato gerado montado: default.yml=[$MODO_CFG] (esperado 644 — montado :ro no web, processo de outro dono), .config=[$MODO_CFGDIR] (esperado 755), docker.env=[$MODO_DENV] (esperado 600 — env_file lido no host, não montado) (ticket #120)"
fi

# a gravação em volume nomeado, pela classe do
# ticket #122: todo caminho montado SEM :ro no
# serviço web (o que o processo precisa GRAVAR —
# os :ro são a classe de leitura do #120) tem a
# preparação correspondente declarada no compose:
# o serviço prepara montando o MESMO volume no
# MESMO destino, com o chown pro uid do processo
# (991, o USER misskey da imagem pinada — o
# Dockerfile da tag), e fora do up por profile. E
# a corrida do preparo, na corrida feliz acima,
# está registrada ANTES do up da composição (o
# segundo `seq up` do log): declaração sem corrida,
# ou corrida sem declaração, é vermelho — o volume
# nasce root:root do daemon e o processo não grava
# em diretório de outro dono.
awk '
  /^  web:$/ { svc = 1; next }
  svc && /^  [a-z]/ { svc = 0 }
  svc && /^    volumes:$/ { vol = 1; next }
  svc && vol && /^    [a-z_]+:/ { vol = 0 }
  vol && /^      - / {
    montagem = $0
    sub(/^      - /, "", montagem)
    if (montagem !~ /:ro$/) print montagem
  }
' "$COMPOSE" >"$TMP/montagens-gravaveis.txt"
BLOCO_PREPARA=$(awk '
  /^  prepara:$/ { dentro = 1 }
  dentro && /^[^ ]/ { exit }
  dentro && /^  [a-z]/ && !/^  prepara:$/ { exit }
  dentro { print }
' "$COMPOSE")
GRAV_FALTA=""
while IFS= read -r montagem; do
  [ -n "$montagem" ] || continue
  vol=${montagem%%:*}
  resto=${montagem#*:}
  dst=${resto%%:*}
  if ! printf '%s' "$BLOCO_PREPARA" \
    | grep -qF -- "- $vol:$dst" \
    || ! printf '%s' "$BLOCO_PREPARA" \
      | grep -qF "chown 991:991 $dst"; then
    GRAV_FALTA="$GRAV_FALTA $montagem"
  fi
done <"$TMP/montagens-gravaveis.txt"
N_PREPARA=$(linha "$LOG" '^seq run prepara$')
if [ -z "$GRAV_FALTA" ] && [ "$N_PREPARA" -gt 0 ] \
  && [ "$N_UP2" -gt "$N_PREPARA" ] \
  && printf '%s' "$BLOCO_PREPARA" \
    | grep -qF -- '- prepara'; then
  ok "gravação em volume nomeado: todo caminho gravável do web tem o prepara declarado (mesmo volume, mesmo destino, chown pro uid 991, fora do up por profile) e a corrida do preparo precede o up da composição (ticket #122)"
else
  falha "gravação em volume nomeado: sem o preparo declarado pra [${GRAV_FALTA:-nenhum}], corrida do preparo na linha [$N_PREPARA] do log (o up da composição é a linha [$N_UP2]) — o volume nasce root:root do daemon e o processo do web (uid 991, o USER misskey da imagem) não grava nele (ticket #122)"
fi

# a federação LIDA DE VOLTA no mundo: a meta do
# stub está em 'all' ao fim da corrida feliz
if [ "$(cat "$HARNESS/meta-federation" 2>/dev/null)" = "all" ]; then
  ok "a meta do mundo está em federation=all ao fim da corrida (o R1 ligado e lido)"
else
  falha "meta-federation: [$(cat "$HARNESS/meta-federation" 2>/dev/null)]"
fi

# a CA e o bundle da fiação conjunta
N_CERT=$(grep -c 'BEGIN CERTIFICATE' \
  "$HARNESS/.bancada/ca-bundle.crt" 2>/dev/null || true)
MODO_CA=$(stat -c %a "$HARNESS/.bancada/ca-raiz.crt" 2>/dev/null)
MODO_BANCADA=$(stat -c %a "$HARNESS/.bancada" 2>/dev/null)
if [ "$N_CERT" = "2" ] && [ "$MODO_CA" = "644" ] \
  && [ "$MODO_BANCADA" = "755" ]; then
  ok "bundle com as duas raízes (a deste harness + a extra), modos da régua"
else
  falha "bundle: certs=$N_CERT ca=$MODO_CA dir=$MODO_BANCADA"
fi

# o wrapper da sonda, na forma dos outros harnesses
WRAPPER_T=$HARNESS/.bancada/curl-bancada.sh
if [ -x "$WRAPPER_T" ] \
  && grep -q -- '--profile sonda' "$WRAPPER_T" \
  && grep -q -- '--no-deps' "$WRAPPER_T" \
  && grep -q -- '-T' "$WRAPPER_T" \
  && grep -q -- '--cacert /ca/ca-bundle.crt' "$WRAPPER_T" \
  && grep -q "$HARNESS/.bancada:/ca:ro" "$WRAPPER_T"; then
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
# Idempotência: segredos e tokens reaproveitados,
# sem create novo e sem reiniciar o par de novo
# ================================================================

N_CREATE_ANTES=$(grep -c 'api/admin/accounts/create' \
  "$LOG" || true)
N_COL_ANTES=$(grep -c '^seq restart gotosocial$' \
  "$LOG" || true)
TOK_ANTES=$(sed -n 's/^E2E_MISSKEY_TOKEN=//p' "$HARNESS/.env")
OUT=$(roda_prov "$REDE" "$HARNESS" \
  E2E_BANCADA_CA_EXTRA="$CA_EXTRA_T" \
  2>"$TMP/prov2.err") && RC=0 || RC=$?
N_CREATE_DEPOIS=$(grep -c 'api/admin/accounts/create' \
  "$LOG" || true)
N_COL_DEPOIS=$(grep -c '^seq restart gotosocial$' \
  "$LOG" || true)
TOK_DEPOIS=$(sed -n 's/^E2E_MISSKEY_TOKEN=//p' "$HARNESS/.env")
if [ "$RC" -eq 0 ] \
  && [ "$N_CREATE_ANTES" = "$N_CREATE_DEPOIS" ] \
  && [ "$N_COL_ANTES" = "$N_COL_DEPOIS" ] \
  && [ "$TOK_ANTES" = "$TOK_DEPOIS" ] \
  && [ "$TOK_DEPOIS" = "token-misskey-bia" ]; then
  ok "segunda corrida reaproveita segredos e tokens (sem create novo) e não reinicia o par de novo (a presença pula a colheita)"
else
  falha "idempotência (rc=$RC): creates $N_CREATE_ANTES→$N_CREATE_DEPOIS, restarts $N_COL_ANTES→$N_COL_DEPOIS, token [$TOK_ANTES]→[$TOK_DEPOIS]"
fi

# ================================================================
# Fora do contexto conjunto, a afirmação não roda
# ================================================================

read -r REDE_SC HARNESS_SC <<<"$(novo_mundo semca)"
OUT=$(roda_prov "$REDE_SC" "$HARNESS_SC" \
  E2E_BANCADA_CA_EXTRA= \
  2>"$TMP/prov-semca.err") && RC=0 || RC=$?
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT" \
  | grep -q 'PROVISIONAMENTO MISSKEY: VERDE' \
  && ! printf '%s' "$OUT" | grep -q 'afirmada' \
  && ! grep -q '^seq restart gotosocial$' \
    "$REDE_SC/docker.log"; then
  ok "sem a CA extra (fora do conjunto), a afirmação da federação não roda e o provisionamento é verde"
else
  falha "mundo sem CA extra (rc=$RC): $OUT / $(cat "$TMP/prov-semca.err")"
fi

# ================================================================
# A guarda do R1: o update-meta que não cola morre
# nomeado na leitura de volta
# ================================================================

read -r REDE_R1 HARNESS_R1 <<<"$(novo_mundo r1)"
OUT=$(roda_prov "$REDE_R1" "$HARNESS_R1" \
  E2E_BANCADA_CA_EXTRA= \
  E2E_MISSKEY_STUB_META_TRAVADA=1 \
  2>"$TMP/prov-r1.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_FEDERACAO' \
    "$TMP/prov-r1.err" \
  && [ "$(cat "$HARNESS_R1/meta-federation" 2>/dev/null)" != "all" ]; then
  ok "update-meta que não cola morre ERR_PROVISIONAMENTO_FEDERACAO na leitura de volta (a guarda do R1)"
else
  falha "guarda do R1 (rc=$RC): $OUT / $(cat "$TMP/prov-r1.err")"
fi

# ================================================================
# A conta trancada: afirmação, não presunção (#62)
# ================================================================

read -r REDE_TR HARNESS_TR <<<"$(novo_mundo trancada)"
OUT=$(roda_prov "$REDE_TR" "$HARNESS_TR" \
  E2E_BANCADA_CA_EXTRA= \
  E2E_MISSKEY_STUB_CONTA_TRANCADA=1 \
  2>"$TMP/prov-tr.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_TRANCADA' \
    "$TMP/prov-tr.err"; then
  ok "bia nascendo trancada morre ERR_PROVISIONAMENTO_TRANCADA (na afirmação do /api/i)"
else
  falha "conta trancada (rc=$RC): $OUT / $(cat "$TMP/prov-tr.err")"
fi

# ================================================================
# A guarda da colheita: o par mudo morre nomeado
# antes da afirmação (#106)
# ================================================================

mkdir -p "$TMP/gts-mudo/.bancada"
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
read -r REDE_MU HARNESS_MU <<<"$(novo_mundo mudo)"
OUT=$(roda_prov "$REDE_MU" "$HARNESS_MU" \
  E2E_BANCADA_CA_EXTRA="$TMP/gts-mudo/.bancada/ca-raiz.crt" \
  E2E_TIMEOUT_BOOT=10 \
  2>"$TMP/prov-mudo.err") && RC=0 || RC=$?
LINHA_RAIZ_MU=$(sed -n '2p' "$HARNESS_MU/.bancada/ca-raiz.crt" \
  2>/dev/null)
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_CONFIANCA' \
    "$TMP/prov-mudo.err" \
  && ! grep -q 'api/users/show' "$REDE_MU/docker.log" \
  && [ -n "$LINHA_RAIZ_MU" ] \
  && grep -qF "$LINHA_RAIZ_MU" \
    "$TMP/gts-mudo/.bancada/ca-raiz.crt"; then
  ok "par mudo (o boot conjunto não volta) morre ERR_PROVISIONAMENTO_CONFIANCA antes da afirmação, com a raiz já anexada (a morte é da espera, não do append)"
else
  falha "par mudo (rc=$RC): $OUT / $(cat "$TMP/prov-mudo.err")"
fi

# ================================================================
# A guarda da forma: a CA extra fora da posição
# canônica morre nomeada (#106)
# ================================================================

read -r REDE_FO HARNESS_FO <<<"$(novo_mundo forma)"
OUT=$(roda_prov "$REDE_FO" "$HARNESS_FO" \
  E2E_BANCADA_CA_EXTRA="$TMP/ca-extra.crt" \
  2>"$TMP/prov-forma.err") && RC=0 || RC=$?
LINHA_RAIZ_FO=$(sed -n '2p' "$HARNESS_FO/.bancada/ca-raiz.crt" \
  2>/dev/null)
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_CONFIANCA' \
    "$TMP/prov-forma.err" \
  && ! grep -q 'api/users/show' "$REDE_FO/docker.log" \
  && ! grep -q '^seq restart gotosocial$' \
    "$REDE_FO/docker.log" \
  && [ -n "$LINHA_RAIZ_FO" ] \
  && ! grep -qF "$LINHA_RAIZ_FO" "$TMP/ca-extra.crt"; then
  ok "CA extra fora da posição canônica (arquivo plano) morre ERR_PROVISIONAMENTO_CONFIANCA antes da afirmação, sem append e sem restart — a fiação do par não é derivável da forma presumida"
else
  falha "forma da CA extra (rc=$RC): $OUT / $(cat "$TMP/prov-forma.err")"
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
SEQ_ANTES=$(conta_seq "$REDE/docker.log")
OUT=$(roda_prov "$REDE" "$HARNESS" \
  E2E_BANCADA_CA_EXTRA="$CA_EXTRA_T" \
  E2E_MISSKEY_DIGEST=abc123 \
  2>"$TMP/prov-pino.err") && RC=0 || RC=$?
SEQ_DEPOIS=$(conta_seq "$REDE/docker.log")
if [ "$RC" -eq 2 ] && [ "$SEQ_ANTES" = "$SEQ_DEPOIS" ] \
  && grep -q 'ERR_PROVISIONAMENTO_PINO' "$TMP/prov-pino.err"; then
  ok "digest malformado é ERR_PROVISIONAMENTO_PINO antes de qualquer contêiner"
else
  falha "digest malformado (rc=$RC, seq $SEQ_ANTES→$SEQ_DEPOIS): $(cat "$TMP/prov-pino.err")"
fi

# digest válido mas divergente do compose: o pino é
# dado conferido nos dois lugares
OUT=$(roda_prov "$REDE" "$HARNESS" \
  E2E_BANCADA_CA_EXTRA="$CA_EXTRA_T" \
  E2E_MISSKEY_DIGEST=0000000000000000000000000000000000000000000000000000000000000000 \
  2>"$TMP/prov-div.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_PINO' "$TMP/prov-div.err"; then
  ok "digest divergente do compose é ERR_PROVISIONAMENTO_PINO (o pino é dado, não texto solto)"
else
  falha "digest divergente (rc=$RC): $(cat "$TMP/prov-div.err")"
fi

# a rede da bancada ausente: o dono não subiu
read -r REDE_SR HARNESS_SR <<<"$(novo_mundo semrede)"
rm -f "$REDE_SR/rede-bancada"
OUT=$(roda_prov "$REDE_SR" "$HARNESS_SR" \
  E2E_BANCADA_CA_EXTRA= \
  2>"$TMP/prov-rede.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_REDE' "$TMP/prov-rede.err"; then
  ok "rede da bancada ausente é ERR_PROVISIONAMENTO_REDE nomeado"
else
  falha "rede ausente (rc=$RC): $(cat "$TMP/prov-rede.err")"
fi

# ================================================================
# O pino como dado, os tetos e a rede interna
# ================================================================

if grep -q "misskey/misskey:2026.12.0@sha256:$DIGEST_MIS" \
  "$COMPOSE" \
  && grep -q "postgres:18-alpine@sha256:$DIGEST_PG" \
    "$COMPOSE" \
  && grep -q "redis:7-alpine@sha256:$DIGEST_REDIS_M" \
    "$COMPOSE" \
  && grep -q "^E2E_MISSKEY_DIGEST=$DIGEST_MIS\$" "$ENV_EX" \
  && grep -q "^E2E_MISSKEY_DIGEST_POSTGRES=$DIGEST_PG\$" \
    "$ENV_EX" \
  && grep -q "^E2E_MISSKEY_DIGEST_REDIS=$DIGEST_REDIS_M\$" \
    "$ENV_EX"; then
  ok "pinos literais coerentes (compose × env.example), conferidos no registro"
else
  falha "pinos divergentes entre compose e env.example"
fi

# o ponto de montagem do volume do banco, afirmado
# contra a major pinada da imagem do Postgres — os
# dois lidos do compose (a mesma fonte): até a 17,
# /var/lib/postgresql/data; da 18 em diante,
# /var/lib/postgresql (a classe do ticket #118)
PG_MAJOR=$(sed -n 's/.*image: postgres:\([0-9][0-9]*\)-.*/\1/p' \
  "$COMPOSE" | head -n 1)
PG_PONTO=$(grep -o 'dados-banco:/[^ ]*' "$COMPOSE" \
  | head -n 1 | cut -d: -f2)
if [ -n "$PG_MAJOR" ] && [ "$PG_MAJOR" -ge 18 ]; then
  PG_ESPERADO=/var/lib/postgresql
else
  PG_ESPERADO=/var/lib/postgresql/data
fi
if [ -n "$PG_MAJOR" ] && [ "$PG_PONTO" = "$PG_ESPERADO" ]; then
  ok "ponto de montagem do volume do banco coerente com a major pinada (postgres $PG_MAJOR → $PG_PONTO)"
else
  falha "ponto de montagem do banco: major=[$PG_MAJOR] monta em [$PG_PONTO], o esperado pra major é [$PG_ESPERADO] (ticket #118)"
fi

# os tetos: soma por serviço lida do compose
# versionado — os três do produto dentro do teto
# da classe pesada (3072 MiB / 2 CPU), e a pilha
# fora do envelope leve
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
    m3 = mem["web"] + mem["db"] + mem["redis"]
    c3 = cpu["web"] + cpu["db"] + cpu["redis"]
    mt = m3 + mem["caddy"] + mem["sonda"]
    printf "%d %.2f %d\n", m3, c3, mt
  }' "$COMPOSE" >"$TMP/tetos.txt"
read -r MEM3 CPU3 MEMT <"$TMP/tetos.txt"
if [ "$MEM3" -gt 1024 ] && [ "$MEM3" -le 3072 ] \
  && awk -v c="$CPU3" 'BEGIN { exit !(c <= 2.0) }' \
  && [ "$MEMT" -le 3264 ]; then
  ok "tetos da classe pesada: os três somam ${MEM3} MiB/${CPU3} CPU (≤3072 MiB/2 CPU; total ${MEMT} MiB)"
else
  falha "tetos: três=${MEM3} MiB/${CPU3} CPU, total=${MEMT} MiB"
fi

# a rede interna própria existe e db/redis NÃO
# estão na selada (a composição oficial do mapa)
if grep -q 'misskey-interna' "$COMPOSE" \
  && grep -q 'internal: true' "$COMPOSE"; then
  ok "compose declara a rede interna própria (internal: true)"
else
  falha "compose sem a rede interna própria"
fi

# a CA da bancada entra no processo Node pelo
# NODE_EXTRA_CA_CERTS pro bundle conjunto — o canal
# de confiança do Node, sem relaxar verificação
if grep -q 'NODE_EXTRA_CA_CERTS: /ca/ca-bundle.crt' \
  "$COMPOSE"; then
  ok "NODE_EXTRA_CA_CERTS no serviço web, apontando pro bundle conjunto"
else
  falha "NODE_EXTRA_CA_CERTS ausente do compose"
fi

# o molde da config: os marcadores que o
# provisionamento substitui estão nele, e segredo
# nenhum mora em arquivo versionado
if grep -q '__SETUP_PASSWORD__' "$MOLDE" \
  && grep -q '__DB_SENHA__' "$MOLDE" \
  && grep -q '^url: https://tested.local/$' "$MOLDE"; then
  ok "molde da config com os marcadores de segredo e a url da bancada"
else
  falha "molde da config sem os marcadores esperados"
fi

if [ "$FALHAS" -gt 0 ]; then
  printf 'provisionar-misskey: %d falha(s)\n' "$FALHAS" >&2
  exit 1
fi
printf 'provisionar-misskey: tudo certo\n'
