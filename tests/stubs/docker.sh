#!/usr/bin/env bash
# docker.sh — stub do docker pros testes offline do
# provisionamento (servidores/gotosocial/provisionar.sh).
# Simula só o que o provisionamento chama:
#
#   docker compose up -d | down -v   → sucesso seco
#   docker compose config   → sucesso, MAS resolve os
#       env_file do compose como o binário real: arquivo
#       referenciado ausente é abort "env file not found"
#       (a superfície medida do ticket #116)
#   docker compose cp <servico>:<caminho> <destino>
#     → escreve no destino uma raiz de CA de mentira (é o
#       que o provisionamento extrai do Caddy, ticket #20)
#       PRESERVANDO o modo 0600 do arquivo dentro do
#       contêiner, como o daemon real faz (é a causa raiz
#       do GTS_BOOT da 3ª rodada do tulipa-infra#303,
#       ticket #24): quem chama é que tem que abrir a
#       leitura pra sonda (uid 100) depois da extração.
#       Com E2E_STUB_CP_FALHA_ATE=N, as N primeiras
#       tentativas falham (a PKI local do Caddy ainda
#       não gerou o arquivo — a corrida do TRAMA_CA da
#       rodada inaugural na main 909c472, ticket #41),
#       registradas como `cp falhou` no docker.log.
#       O corpo do certificado carrega o harness do
#       destino (ticket #45): no mundo real cada Caddy
#       gera a SUA PKI, então a raiz de um harness nunca
#       é a do outro — com a mesma raiz de mentira nos
#       dois, a linha da CA do Trama já constava do
#       bundle do GtS e o append + restart conjunto do
#       runner nunca aconteciam offline: o caminho
#       inteiro era invisível pras suítes, e foi assim
#       que o defeito do restart sem espera de boot
#       passou (rodada inaugural na main 29887a7).
#   docker compose exec -T gotosocial <bin> admin account
#     create --username U --email E --password P
#     → registra a conta no mundo do stub da API
#       (E2E_GTS_STUB_REDE/contas + senhas), como o GtS real:
#       conta criada pela CLI já nasce confirmada; criar de
#       novo é erro. E marca o cache do daemon como SUJO
#       (E2E_GTS_STUB_REDE/cache-sujo): a CLI escreve no
#       "banco" por fora do daemon, e a vista dele não se
#       atualiza — o stub da API responde 404 no WebFinger
#       e no ator pra conta que está no banco mas fora da
#       vista, até um `restart` (ou um `up` fresco) limpar
#       a sujeira. E `up -d` sobre o daemon já no ar é
#       no-op (não limpa): só boot fresco ou restart
#       enxergam a conta. É a causa raiz da 4ª rodada do
#       tulipa-infra#303, correção do ticket #27.
#   docker compose restart <servico>
#     → registra na sequência e limpa o cache-sujo: o
#       daemon relê o banco e volta a enxergar a conta.
#       E o boot leva tempo (ticket #45): com o knob
#       E2E_STUB_BOOT_FALHA_ATE=N, o restart do
#       gotosocial arma a janela de boot na rede
#       (boot-falhas-restantes=N) — enquanto ela dura,
#       o stub da API responde 503 em tudo, até as
#       sondas de /api/v1/instance a consumirem: é o
#       daemon fora do ar que a rodada inaugural na
#       main 29887a7 encontrou no passo 1, quando o
#       runner voltava do restart conjunto sem esperar
#       o boot.
#   docker compose logs
#     → registra `seq logs projeto=` na sequência (é
#       ela que a prova usa pra conferir a ORDEM da
#       coleta — antes da derrubada, ticket #45) e
#       imprime o log falso do projeto. Dois knobs do
#       ticket #104: com E2E_STUB_LOGS_FALHA=1, o logs
#       imprime a falha no stderr e sai 1 (a colheita
#       quebrada: o abort tem que seguir com o erro
#       dele, com a falha registrada no pacote); e o
#       texto impresso é o de E2E_STUB_LOGS_CONTEUDO,
#       quando dado (o padrão é a linha falsa de
#       sempre) — é por ele que a prova planta um
#       segredo da rodada no log colhido e afirma a
#       varredura do pacote parcial.
#   docker compose exec -T db psql ... (só na
#     composição do Lemmy, despacho pelo compose,
#     ticket #141) → o psql do provisionamento: o
#     UPDATE local_site SET federation_signed_fetch
#     = true, a virada da terceira chave do R1 no
#     estado persistido do site — nesta versão ela
#     não tem setter de API nem de config (medido na
#     fonte da tag). Aplica no arquivo site do mundo
#     do stub do Lemmy (E2E_LEMMY_STUB_DIR), registra
#     `seq exec db psql federation_signed_fetch=true`
#     e responde UPDATE 1. Com o knob
#     E2E_LEMMY_STUB_ASSINACAO_TRAVADA=1, responde
#     UPDATE 1 SEM aplicar — a deriva que a leitura
#     de volta do provisionamento existe pra pegar
#     (a filosofia do SITE_TRAVADO do stub da API).
#     E a LEITURA DA PARTIDA do backend do Lemmy: no
#     up da composição dele e no restart do serviço
#     lemmy, o stub grava no mundo o site-boot — o
#     federation_signed_fetch com que o backend
#     NASCEU (a config de federação do produto é
#     montada na partida, src/lib.rs da tag): é ele,
#     não o estado cru, que o stub da API consulta
#     pra decidir se o fetch de resolução sai
#     assinado.
#   A sequência das chamadas estruturais (up, exec create,
#   restart, down) é registrada em
#   E2E_GTS_STUB_REDE/docker.log como linhas `seq ...`:
#   é ela que a prova usa pra conferir a ORDEM do
#   provisionamento (o restart depois do create, e um só).
#   Cada `down` ganha também a linha `seq down projeto=`,
#   com o diretório do compose da invocação: é ela que a
#   prova usa pra conferir a ORDEM da derrubada
#   (ticket #41).
#   O `up` registra também se o .bancada do harness já
#   existia (`seq up bancada=presente|ausente`): ele é a
#   origem das montagens da sonda e do daemon, e tem que
#   nascer do provisionamento ANTES do up, nunca do
#   daemon (tickets #24/#31).
#   docker compose [globais] run [flags] sonda <args...>
#     → o transporte do ticket #22: registra a invocação em
#       E2E_GTS_STUB_REDE/docker.log (serviço, volumes e
#       comando) e despacha os args pro stub da API
#       (E2E_GTS_STUB_CURL, ou E2E_CURL) — é o papel que a
#       imagem de curl pinada faz dentro da rede selada.
#       As globais do compose (--project-directory, -f,
#       --profile...) são puladas, como o compose real.
#       De quebra (ticket #24), cada volume tem o modo e o
#       dono da origem registrados (`run volume-modo`), e
#       origem que NÃO existe na hora do `run` vira
#       `run volume-ausente`: é o caso em que o daemon
#       real criaria o diretório como root:root — a prova
#       confere a classe de permissões sobre esse registro.
#
#   Na rodada CONJUNTA (os dois harnesses de pé, ticket
#   #37), o mesmo stub do docker atende os wrappers dos
#   dois lados — e cada lado tem o seu stub de API. O
#   despacho é pelo compose da invocação: se o -f cai
#   sob E2E_TRAMA_STUB_DIR, quem responde é
#   E2E_TRAMA_STUB_CURL; senão, o de sempre
#   (E2E_GTS_STUB_CURL ou E2E_CURL). Sem as duas
#   variáveis do Trama, o comportamento é o histórico.
#
#   No harness do ARCHELON (ticket #49), o mesmo molde:
#   o despacho da sonda é por E2E_ARCHELON_STUB_DIR /
#   E2E_ARCHELON_STUB_CURL, e há dois usos a mais do
#   compose, que o harness do Trama não tem:
#     docker compose run --rm prepara
#       → o one-off que acerta o dono do volume de
#         dados pro uid do serviço: sucesso seco,
#         registrado como `seq run prepara`.
#     docker compose run --rm archelon <bin> init
#       --domain D --username U
#       → cria a conta única no mundo do stub da API
#         (contas/) e a marca archelon-init; rodar de
#         novo é a RECUSA real do binário (config/banco
#         já existem) — é ela que torna a
#         não-idempotência do provisionamento visível.
#     docker compose exec -T archelon <bin> token
#       create|list|revoke
#       → o banco de tokens em archelon-tokens.tsv na
#         rede (id, valor); o valor criado é semeado em
#         tokens/ pro stub da API autenticar, e o
#         `token create` imprime SÓ o token no stdout
#         (a explicação, no binário real, vai pro
#         stderr) — é o parse que o provisionamento
#         faz que está sob prova.
#
#   No harness do MASTODON (ticket #68), o mesmo molde
#   de despacho (E2E_MASTODON_STUB_DIR /
#   E2E_MASTODON_STUB_CURL pra sonda) e os one-offs do
#   serviço web, que nenhum outro harness tem:
#     docker compose run --rm web bundle exec rails
#       secret
#       → um segredo falso em hex (o provisionamento
#         chama duas vezes: SECRET_KEY_BASE e
#         OTP_SECRET), registrado como
#         `seq run web rails secret`.
#     docker compose run --rm web bundle exec rake
#       mastodon:webpush:generate_vapid_key
#       → as linhas VAPID_PRIVATE_KEY=/VAPID_PUBLIC_KEY=
#         falsas, no formato que o provisionamento
#         captura.
#     docker compose run --rm web bundle exec rails
#       db:encryption:init
#       → as três linhas ACTIVE_RECORD_ENCRYPTION_*=
#         falsas, no formato de variáveis de ambiente
#         que a tarefa real imprime.
#     docker compose run --rm web bundle exec rails
#       db:prepare
#       → sucesso seco com a marca mastodon-db na rede.
#     docker compose run --rm web bundle exec tootctl
#       accounts create <usuaria> --email <e>
#       --confirmed --approve
#       → cria a conta no mundo do stub da API
#         (contas/ com locked=false — a bia nasce
#         ABERTA, o anti-caso do GtS — e senhas/ com a
#         senha gerada), e imprime a senha UMA vez no
#         stdout, na linha `New password: ...` que o
#         provisionamento captura. Criar de novo é
#         erro, como o tootctl real sobre conta
#         existente.
#     docker compose run --rm web bundle exec tootctl
#       accounts modify <usuaria> --reset-password
#       → troca a senha no mundo e imprime a nova na
#         mesma linha `New password: ...`: é a
#         recuperação do token quando a senha da
#         criação se perdeu entre corridas.
#   E no despacho da sonda do Mastodon (ticket #77),
#   a POSTURA de federação do mundo: o stub a extrai
#   do compose do harness (o AUTHORIZED_FETCH
#   declarado nele) e a entrega ao stub da API como
#   E2E_MASTODON_STUB_AUTORIZADO — a superfície sai
#   do mesmo arquivo que a pilha real roda, por
#   construção; sem a knob no compose, o padrão é
#   `actors`, o medido da 5.0.4. Um
#   E2E_MASTODON_STUB_AUTORIZADO já presente no
#   ambiente VENCE a extração: é o knob só-da-suíte
#   que simula o drift de postura (o servidor se
#   comporta diferente do que o compose declara).
#
#   No harness do PIXELFED (ticket #82), o mesmo
#   molde de despacho (E2E_PIXELFED_STUB_DIR /
#   E2E_PIXELFED_STUB_CURL pra sonda) e os one-offs
#   do serviço app, os comandos artisan oficiais do
#   provisionamento:
#     docker compose run --rm app php artisan
#       instance:actor
#       → marca pixelfed-instancia-ator na rede.
#     docker compose run --rm app php artisan
#       passport:keys
#       → marca pixelfed-passport-keys na rede.
#     docker compose run --rm app php artisan
#       passport:client --personal --name <nome>
#       --provider=users
#       → sucesso seco registrado. O stub MODELA o
#         comando real (a fonte do Passport v13.10.0,
#         a versão que a tag fixa — ticket #93): sem
#         --provider e sem --no-interaction, o comando
#         PERGUNTA o provider — o stub imprime a
#         pergunta e lê a resposta do stdin (com o
#         stdin em EOF, morre na hora, como o
#         MissingInputException do Symfony; com
#         terminal, a leitura tem teto curto: nunca
#         pendura a suíte). Com --no-interaction e sem
#         --provider, devolve o padrão da pergunta
#         (o provider do guard api) e passa — o
#         comportamento medido que faz a suíte pinar
#         a flag explícita nos argumentos, em vez de
#         confiar no cinto.
#     docker compose run --rm app php artisan
#       migrate:status
#       → a tabela com as migrações Ran e NENHUMA
#         Pending: é ela que o provisionamento lê
#         pra AFIRMAR as migrações do AUTORUN (não
#         presumir).
#     docker compose run --rm app php artisan
#       user:create --name <n> --username <u>
#       --email <e> --password <p> --confirm_email=1
#       → cria a conta no mundo do stub da API
#         (contas/ com locked=false — a bia nasce
#         ABERTA e confirmada, como o real com
#         --confirm_email=1 — e senhas/ com a senha
#         das opções). Criar de novo é erro, como o
#         real sobre conta existente.
#     docker compose run --rm app php artisan
#       app:federation --remote=@alice@probe.local
#       --only=remote --json
#       → o diagnóstico oficial de federação do
#         produto (a fonte da tag,
#         App\Console\Commands\Admin\AppFederation):
#         com --json, imprime {domain, version,
#         generated_at, healthy, summary, results:
#         [{group, status, label, detail, hint}],
#         data} e sai 1 se algum check é fail. O
#         stub serve o grupo remote na forma medida,
#         com os checks que precedem e incluem o do
#         WebFinger — {group: remote, status: ok,
#         label: "WebFinger acct:alice@probe.local"}
#         no mundo feliz. Com o knob
#         E2E_PIXELFED_STUB_FEDERACAO_FALHA=1, esse
#         check vem fail (o erro de TLS medido no
#         #101 como detail) e o comando sai 1: é a
#         deriva da guarda da afirmação do
#         provisionamento.
#         A SAÍDA É A MEDIDA INTEIRA (ticket #108,
#         a tentativa 10 da rodada viva): o compose
#         run nasce um contêiner novo do app e o
#         entrypoint da imagem (serversideup/php,
#         AUTORUN_ENABLED=true) imprime o banner e
#         as etapas de inicialização (Runtime,
#         storage:link, config:clear, migrate,
#         optimize) ANTES de executar o comando —
#         o objeto JSON vem DEPOIS do ruído, nunca
#         sozinho no stdout. Servir o JSON puro foi
#         a presunção que escondeu o defeito do
#         parser da afirmação. Com o knob
#         E2E_PIXELFED_STUB_FEDERACAO_SEM_JSON=1, a
#         saída é SÓ o ruído (o artisan morreu antes
#         do diagnóstico); com =2, o ruído e um
#         bloco iniciado por '{' que NÃO é JSON (o
#         diagnóstico truncado no meio): as derivas
#         da guarda do extrator — extrair nunca é
#         tolerar.
#
# Qualquer outra chamada é erro nomeado no stderr: o stub
# não finge o que o provisionamento não usa.

set -u

REDE=${E2E_GTS_STUB_REDE:?E2E_GTS_STUB_REDE é obrigatório}
mkdir -p "$REDE/contas" "$REDE/senhas"

if [ "${1:-}" = "network" ]; then
  # docker network inspect <nome>: a rede da bancada
  # existe se a marca está na rede simulada (o harness
  # do GoToSocial já subiu)
  if [ "${2:-}" = "inspect" ] && [ -f "$REDE/rede-bancada" ]; then
    printf '[{}]\n'
    exit 0
  fi
  printf 'stub docker: rede não encontrada\n' >&2
  exit 1
fi

if [ "${1:-}" != "compose" ]; then
  printf 'stub docker: só "docker compose" é simulado (veio: %s)\n' "$*" >&2
  exit 1
fi
shift

# globais do compose, antes do subcomando: pula flag e, nas
# que têm valor, o valor junto — e guarda o arquivo do
# compose, que é quem diz de que harness é a invocação
# (o despacho do `run` entre os stubs de API, ticket #37)
ARQ_COMPOSE=""
while [ $# -gt 0 ]; do
  case $1 in
    --file | -f)
      ARQ_COMPOSE=$2
      shift 2
      ;;
    --project-directory | --profile | --env-file | --project-name | -p | --ansi | --parallel)
      shift 2
      ;;
    -*)
      shift
      ;;
    *)
      break
      ;;
  esac
done

lemmy_registra_boot() {
  # lemmy_registra_boot: a leitura da partida do
  # backend do Lemmy (ticket #141) — a config de
  # federação do produto é montada na partida
  # (src/lib.rs da tag lê o estado persistido do
  # site), então o que governa o fetch assinado é o
  # valor com que o backend NASCEU, não o estado
  # cru. Nas invocações da composição do Lemmy (o
  # despacho é o do arquivo do compose, como o da
  # sonda do ticket #37), grava no mundo do stub
  # dele (site-boot) o federation_signed_fetch
  # corrente do estado. Chamado do up (o boot
  # fresco lê o estado) e do restart do backend.
  [ -n "${E2E_LEMMY_STUB_DIR:-}" ] || return 0
  [ -n "$ARQ_COMPOSE" ] || return 0
  case $ARQ_COMPOSE in
    "$E2E_LEMMY_STUB_DIR"/*) ;;
    *) return 0 ;;
  esac
  local v=""
  if [ -f "$E2E_LEMMY_STUB_DIR/site" ]; then
    v=$(sed -n 's/^federation_signed_fetch=//p' \
      "$E2E_LEMMY_STUB_DIR/site" | head -n 1)
  fi
  printf 'federation_signed_fetch=%s\n' "${v:-false}" \
    >"$E2E_LEMMY_STUB_DIR/site-boot"
}

case "${1:-}" in
  run)
    shift
    # flags do run: as de valor são registradas quando são
    # volumes (é a montagem que a prova confere); o resto é
    # pulado até o nome do serviço. O -T é notado à parte:
    # é ele que a prova dos one-offs do Pixelfed confere
    # (a ausência do pseudo-TTY, ticket #93)
    RUN_SEM_TTY=0
    while [ $# -gt 0 ]; do
      case $1 in
        -T | --no-tty)
          RUN_SEM_TTY=1
          shift
          ;;
        -v | --volume)
          printf 'run volume=%s\n' "$2" >>"$REDE/docker.log"
          # o registro da classe de permissões (ticket #24):
          # modo e dono da origem na hora do run — e a
          # marca de ausente, que no mundo real é o daemon
          # criando o diretório como root
          vol_src=${2%%:*}
          vol_resto=${2#*:}
          vol_dst=${vol_resto%%:*}
          if [ ! -e "$vol_src" ]; then
            printf 'run volume-ausente=%s\n' "$vol_src" \
              >>"$REDE/docker.log"
          else
            printf 'run volume-modo src=%s dst=%s modo=%s dono=%s\n' \
              "$vol_src" "$vol_dst" \
              "$(stat -c %a "$vol_src")" "$(stat -c %u "$vol_src")" \
              >>"$REDE/docker.log"
            if [ "$vol_dst" = "/ca" ] \
              && [ -f "$vol_src/ca-raiz.crt" ]; then
              printf 'run volume-arquivo dst=/ca/ca-raiz.crt modo=%s\n' \
                "$(stat -c %a "$vol_src/ca-raiz.crt")" \
                >>"$REDE/docker.log"
            fi
          fi
          shift 2
          ;;
        -e | --env | --entrypoint | --name | -w | --workdir | -u | --user)
          shift 2
          ;;
        -*)
          shift
          ;;
        *)
          break
          ;;
      esac
    done
    servico=${1:-}
    shift || true
    if [ "$servico" = "prepara" ]; then
      # o one-off de preparo do volume do archelon
      # (ticket #49): sucesso seco, registrado — a
      # ORDEM dele (antes do init) é o que a prova
      # confere
      printf 'seq run prepara\n' >>"$REDE/docker.log"
      exit 0
    fi
    if [ "$servico" = "archelon" ]; then
      # o one-off da CLI do archelon (ticket #49): o
      # entrypoint da imagem É o binário, então o
      # comando do run é o subcomando direto
      case ${1:-} in
        init)
          shift
          dominio=""
          usuaria=""
          while [ $# -gt 0 ]; do
            case $1 in
              --domain)
                dominio=$2
                shift 2
                ;;
              --username)
                usuaria=$2
                shift 2
                ;;
              *) shift ;;
            esac
          done
          if [ -f "$REDE/archelon-init" ]; then
            # a recusa real do binário: init sobre
            # instância já inicializada é erro, não
            # no-op — provisionamento que chama o
            # init duas vezes quebra aqui
            printf 'stub docker: archelon init recusado: config/banco já existem\n' >&2
            exit 1
          fi
          : >"$REDE/archelon-init"
          printf 'username=%s\ndomain=%s\n' "$usuaria" "$dominio" \
            >"$REDE/contas/$usuaria@$dominio"
          printf 'seq run archelon init\n' >>"$REDE/docker.log"
          printf 'instância inicializada: %s@%s\n' "$usuaria" "$dominio"
          exit 0
          ;;
        check)
          if [ -f "$REDE/archelon-init" ]; then
            printf 'seq run archelon check\n' >>"$REDE/docker.log"
            exit 0
          fi
          printf 'stub docker: archelon check sem init\n' >&2
          exit 1
          ;;
        *)
          printf 'stub docker: comando do archelon via run não simulado: %s\n' \
            "$*" >&2
          exit 1
          ;;
      esac
    fi
    if [ "$servico" = "web" ]; then
      # os one-offs do Mastodon (ticket #68): só valem
      # no compose do harness dele — o despacho é pelo
      # diretório do compose, como o da sonda
      case $ARQ_COMPOSE in
        "${E2E_MASTODON_STUB_DIR:-/nenhum-harness}"/*) ;;
        *)
          printf 'stub docker: run web fora do harness do mastodon: %s\n' \
            "$ARQ_COMPOSE" >&2
          exit 1
          ;;
      esac
      # fora o `bundle exec`, o comando é o one-off
      [ "${1:-}" = "bundle" ] && shift
      [ "${1:-}" = "exec" ] && shift
      # um contador pros valores falsos (determinístico
      # por rede: a prova confere a FORMA, não o valor)
      n_web=0
      [ -f "$REDE/mastodon-contador" ] \
        && n_web=$(cat "$REDE/mastodon-contador")
      n_web=$((n_web + 1))
      printf '%s\n' "$n_web" >"$REDE/mastodon-contador"
      hash_web=$(printf 'mastodon-stub-%s' "$n_web" | sha256sum \
        | cut -d' ' -f1)
      case "${1:-} ${2:-}" in
        "rails secret")
          printf 'seq run web rails secret\n' >>"$REDE/docker.log"
          printf '%s%s\n' "$hash_web" "$hash_web"
          exit 0
          ;;
        "rake mastodon:webpush:generate_vapid_key")
          printf 'seq run web rake vapid\n' >>"$REDE/docker.log"
          b64_web=$(printf 'vapid-%s' "$n_web" | base64 \
            | tr '/+' '_-' | tr -d '=\n')
          printf 'VAPID_PRIVATE_KEY=%s\n' "$b64_web"
          printf 'VAPID_PUBLIC_KEY=%s\n' "$b64_web"
          exit 0
          ;;
        "rails db:encryption:init")
          printf 'seq run web rails db:encryption:init\n' \
            >>"$REDE/docker.log"
          b64_web=$(printf 'encryption-%s' "$n_web" | base64 \
            | tr -d '=\n')
          printf 'ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY=%s\n' "$b64_web"
          printf 'ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY=%s\n' "$b64_web"
          printf 'ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT=%s\n' "$b64_web"
          exit 0
          ;;
        "rails db:prepare")
          printf 'seq run web rails db:prepare\n' >>"$REDE/docker.log"
          : >"$REDE/mastodon-db"
          printf 'Database prepared (stub)\n'
          exit 0
          ;;
        "tootctl accounts")
          if [ "${3:-}" = "modify" ]; then
            # tootctl accounts modify <usuaria>
            # --reset-password (ticket #68): a
            # recuperação do token quando a senha da
            # criação se perdeu — troca a senha no
            # mundo e imprime a nova UMA vez, na
            # mesma linha `New password: ...`
            usuaria_mod=${4:-}
            email_mod=""
            for arq_mod in "$REDE"/contas/*; do
              [ -f "$arq_mod" ] || continue
              if grep -qx "username=$usuaria_mod" "$arq_mod"; then
                email_mod=$(basename "$arq_mod")
              fi
            done
            if [ -z "$email_mod" ]; then
              printf 'stub docker: tootctl modify: conta %s não existe\n' \
                "$usuaria_mod" >&2
              exit 1
            fi
            mkdir -p "$REDE/senhas"
            printf '%s\n' "$hash_web" >"$REDE/senhas/$email_mod"
            printf 'seq run web tootctl accounts modify\n' \
              >>"$REDE/docker.log"
            printf 'New password: %s\n' "$hash_web"
            exit 0
          fi
          if [ "${3:-}" != "create" ]; then
            printf 'stub docker: tootctl sem create: %s\n' "$*" >&2
            exit 1
          fi
          shift 3
          usuaria_web=""
          email_web=""
          while [ $# -gt 0 ]; do
            case $1 in
              --email)
                email_web=$2
                shift 2
                ;;
              --*)
                shift
                ;;
              *)
                usuaria_web=$1
                shift
                ;;
            esac
          done
          mkdir -p "$REDE/contas" "$REDE/senhas"
          if [ -f "$REDE/contas/$email_web" ]; then
            printf 'stub docker: tootctl: a conta %s já existe\n' \
              "$email_web" >&2
            exit 1
          fi
          # a bia nasce ABERTA (locked=false gravado):
          # o create real monta a conta sem tocar em
          # locked, e no Mastodon aprovação manual é
          # opt-in — o anti-caso do GtS do #59
          printf 'username=%s\ndomain=%s\nlocked=false\n' \
            "$usuaria_web" "${email_web#*@}" \
            >"$REDE/contas/$email_web"
          printf '%s\n' "$hash_web" >"$REDE/senhas/$email_web"
          printf 'seq run web tootctl accounts create\n' \
            >>"$REDE/docker.log"
          printf 'User %s created\n' "$email_web"
          printf 'New password: %s\n' "$hash_web"
          exit 0
          ;;
        *)
          printf 'stub docker: one-off do mastodon não simulado: %s\n' \
            "$*" >&2
          exit 1
          ;;
      esac
    fi
    if [ "$servico" = "app" ]; then
      # os one-offs do Pixelfed (ticket #82): só
      # valem no compose do harness dele — o despacho
      # é pelo diretório do compose, como o da sonda
      case $ARQ_COMPOSE in
        "${E2E_PIXELFED_STUB_DIR:-/nenhum-harness}"/*) ;;
        *)
          printf 'stub docker: run app fora do harness do pixelfed: %s\n' \
            "$ARQ_COMPOSE" >&2
          exit 1
          ;;
      esac
      # o registro da invocação inteira (o comando
      # depois do serviço) e do TTY: é sobre ele que a
      # suíte afirma a forma não interativa dos
      # one-offs (os argumentos do artisan e a
      # ausência do pseudo-TTY, ticket #93)
      printf 'run comando=%s\n' "$*" >>"$REDE/docker.log"
      if [ "$RUN_SEM_TTY" = "1" ]; then
        printf 'run tty=ausente\n' >>"$REDE/docker.log"
      else
        printf 'run tty=presente\n' >>"$REDE/docker.log"
      fi
      # o comando é `php artisan <subcomando> ...`
      [ "${1:-}" = "php" ] && shift
      [ "${1:-}" = "artisan" ] && shift
      case "${1:-}" in
        instance:actor)
          printf 'seq run app php artisan instance:actor\n' \
            >>"$REDE/docker.log"
          : >"$REDE/pixelfed-instancia-ator"
          printf 'Instance actor created (stub)\n'
          exit 0
          ;;
        passport:keys)
          printf 'seq run app php artisan passport:keys\n' \
            >>"$REDE/docker.log"
          : >"$REDE/pixelfed-passport-keys"
          printf 'Encryption keys generated successfully (stub).\n'
          exit 0
          ;;
        passport:client)
          printf 'seq run app php artisan passport:client\n' \
            >>"$REDE/docker.log"
          shift
          tem_provider=0
          tem_no_interaction=0
          while [ $# -gt 0 ]; do
            case $1 in
              --provider | --provider=*) tem_provider=1 ;;
              --no-interaction) tem_no_interaction=1 ;;
            esac
            shift
          done
          if [ "$tem_provider" = "1" ]; then
            printf 'Personal access client created successfully (stub).\n'
            exit 0
          fi
          if [ "$tem_no_interaction" = "1" ]; then
            # o Symfony não interativo devolve o padrão
            # da pergunta (o provider do guard api, que
            # na tag é users): sucesso SEM a flag
            # explícita — o comportamento medido que
            # faz a suíte pinar o --provider nos
            # argumentos, não confiar no cinto (#93)
            printf 'Personal access client created successfully (stub).\n'
            exit 0
          fi
          # sem provider e interativo: o comando real
          # PERGUNTA (a fonte do Passport v13.10.0) — o
          # stub imprime a pergunta e lê a resposta do
          # stdin: com o stdin em EOF (o /dev/null da
          # guarda) a leitura morre na hora, como o
          # MissingInputException do Symfony; com um
          # terminal aberto, a leitura tem teto curto
          # — perguntar aqui nunca pendura a suíte (#93)
          printf 'Which user provider should this client use to retrieve users? [users]: '
          if read -t 2 -r _resposta_prompt; then
            printf 'Personal access client created successfully (stub).\n'
            exit 0
          fi
          printf '\n'
          printf 'stub docker: passport:client: a pergunta do provider ficou sem resposta (MissingInput)\n' >&2
          exit 1
          ;;
        migrate:status)
          printf 'seq run app php artisan migrate:status\n' \
            >>"$REDE/docker.log"
          printf 'Migration name .......................................... Batch / Status\n'
          printf '2014_10_12_000000_create_users_table ........................... [1] Ran\n'
          printf '2018_04_16_000000_create_statuses_table ........................ [1] Ran\n'
          exit 0
          ;;
        app:federation)
          printf 'seq run app php artisan app:federation\n' \
            >>"$REDE/docker.log"
          # a saída REAL medida (ticket #108): o
          # entrypoint da imagem imprime o banner e
          # as etapas de inicialização do AUTORUN
          # ANTES do objeto — o compose run nasce um
          # contêiner novo do app, e a inicialização
          # é parte da execução dele. O ruído é
          # prefixo nos mundos todos (feliz, falha e
          # derivas): é a superfície que o parser da
          # afirmação lê.
          printf '%s\n' '=== banner da imagem (serversideup/php): o entrypoint se apresenta ==='
          printf '%s\n' 'Runtime: apache + php (a etapa Runtime da inicialização)'
          printf '%s\n' 'storage:link (etapa do AUTORUN): a ligação de storage criada'
          printf '%s\n' 'config:clear (etapa do AUTORUN): o cache de configuração limpo'
          printf '%s\n' 'migrate (etapa do AUTORUN): as migrações executadas'
          printf '%s\n' 'optimize (etapa do AUTORUN): a otimização executada'
          if [ "${E2E_PIXELFED_STUB_FEDERACAO_SEM_JSON:-}" = "1" ]; then
            # a deriva do #108: a saída sem objeto
            # nenhum — só o ruído acima (o artisan
            # morreu antes de imprimir o diagnóstico)
            exit 1
          fi
          if [ "${E2E_PIXELFED_STUB_FEDERACAO_SEM_JSON:-}" = "2" ]; then
            # a deriva irmã do #108: um bloco
            # iniciado por '{' que NÃO é JSON — o
            # diagnóstico truncado no meio da
            # impressão, com um fragmento de status
            # ok dentro: quem lê por grep tolerante
            # lê verde; o extrator estrito morre
            # nomeado
            printf '%s\n' '{"domain":"tested.local","results":[{"group":"remote","status":"ok","label":"WebFinger acct:alice@probe.local"'
            exit 1
          fi
          # o diagnóstico oficial na forma medida da
          # tag (AppFederation::finish com --json):
          # results de {group, status, label, detail,
          # hint}, summary por status, healthy =
          # nenhum fail — e exit 1 quando há fail. O
          # grupo remote do mundo feliz: os gates do
          # host (DNS, validateUrl) e o check do
          # WebFinger da alice, ok. Na deriva do knob,
          # o WebFinger é fail com o erro de TLS
          # medido no #101 (o handshake que morre sem
          # a âncora certa) e o comando sai 1.
          if [ "${E2E_PIXELFED_STUB_FEDERACAO_FALHA:-}" = "1" ]; then
            printf '%s\n' '{"domain":"tested.local","version":"0.15.2","generated_at":"2026-12-25T13:00:00-03:00","healthy":false,"summary":{"ok":2,"warn":0,"fail":1,"info":2,"skip":0},"results":[{"group":"remote","status":"info","label":"Target","detail":"probe.local (account alice)","hint":null},{"group":"remote","status":"info","label":"Instance row","detail":"none yet, this server has never been seen","hint":null},{"group":"remote","status":"ok","label":"DNS","detail":"probe.local -> 45.148.10.11","hint":null},{"group":"remote","status":"ok","label":"Helpers::validateUrl() accepts the host","detail":null,"hint":null},{"group":"remote","status":"fail","label":"WebFinger acct:alice@probe.local","detail":"cURL error 60: SSL certificate problem: unable to get local issuer certificate","hint":null}],"data":{}}'
            exit 1
          fi
          printf '%s\n' '{"domain":"tested.local","version":"0.15.2","generated_at":"2026-12-25T13:00:00-03:00","healthy":true,"summary":{"ok":3,"warn":0,"fail":0,"info":2,"skip":0},"results":[{"group":"remote","status":"info","label":"Target","detail":"probe.local (account alice)","hint":null},{"group":"remote","status":"info","label":"Instance row","detail":"none yet, this server has never been seen","hint":null},{"group":"remote","status":"ok","label":"DNS","detail":"probe.local -> 45.148.10.11","hint":null},{"group":"remote","status":"ok","label":"Helpers::validateUrl() accepts the host","detail":null,"hint":null},{"group":"remote","status":"ok","label":"WebFinger acct:alice@probe.local","detail":"https://probe.local/users/alice","hint":null}],"data":{}}'
          exit 0
          ;;
        user:create)
          shift
          nome_app=""
          usuaria_app=""
          email_app=""
          senha_app=""
          while [ $# -gt 0 ]; do
            case $1 in
              --name=*) nome_app=${1#--name=} ;;
              --name)
                nome_app=$2
                shift
                ;;
              --username=*) usuaria_app=${1#--username=} ;;
              --username)
                usuaria_app=$2
                shift
                ;;
              --email=*) email_app=${1#--email=} ;;
              --email)
                email_app=$2
                shift
                ;;
              --password=*) senha_app=${1#--password=} ;;
              --password)
                senha_app=$2
                shift
                ;;
              *) ;;
            esac
            shift
          done
          mkdir -p "$REDE/contas" "$REDE/senhas"
          if [ -f "$REDE/contas/$email_app" ]; then
            printf 'stub docker: user:create: a conta %s já existe\n' \
              "$email_app" >&2
            exit 1
          fi
          # a bia nasce ABERTA e CONFIRMADA
          # (locked=false gravado): é o efeito do
          # --confirm_email=1 do comando real — sem
          # aprovação manual por padrão, o anti-caso
          # do GtS do #59
          printf 'username=%s\ndomain=%s\nlocked=false\n' \
            "$usuaria_app" "${email_app#*@}" \
            >"$REDE/contas/$email_app"
          printf '%s\n' "$senha_app" >"$REDE/senhas/$email_app"
          printf 'seq run app php artisan user:create\n' \
            >>"$REDE/docker.log"
          printf 'User created: %s (%s)\n' "$nome_app" "$email_app"
          exit 0
          ;;
        *)
          printf 'stub docker: one-off do pixelfed não simulado: %s\n' \
            "$*" >&2
          exit 1
          ;;
      esac
    fi
    if [ "$servico" != "sonda" ]; then
      printf 'stub docker: run só nos serviços sonda, prepara, archelon, web e app (veio: %s)\n' \
        "$servico" >&2
      exit 1
    fi
    printf 'run servico=%s\n' "$servico" >>"$REDE/docker.log"
    printf 'run comando=%s\n' "$*" >>"$REDE/docker.log"
    CURL_STUB=${E2E_GTS_STUB_CURL:-${E2E_CURL:-}}
    # rodada conjunta (ticket #37): o compose do harness
    # do Trama despacha pro stub de API dele
    if [ -n "${E2E_TRAMA_STUB_CURL:-}" ] \
      && [ -n "${E2E_TRAMA_STUB_DIR:-}" ]; then
      case $ARQ_COMPOSE in
        "$E2E_TRAMA_STUB_DIR"/*) CURL_STUB=$E2E_TRAMA_STUB_CURL ;;
      esac
    fi
    # e o do archelon (ticket #49), pelo mesmo molde
    if [ -n "${E2E_ARCHELON_STUB_CURL:-}" ] \
      && [ -n "${E2E_ARCHELON_STUB_DIR:-}" ]; then
      case $ARQ_COMPOSE in
        "$E2E_ARCHELON_STUB_DIR"/*) CURL_STUB=$E2E_ARCHELON_STUB_CURL ;;
      esac
    fi
    # e o do mastodon (ticket #68), pelo mesmo molde
    if [ -n "${E2E_MASTODON_STUB_CURL:-}" ] \
      && [ -n "${E2E_MASTODON_STUB_DIR:-}" ]; then
      case $ARQ_COMPOSE in
        "$E2E_MASTODON_STUB_DIR"/*)
          CURL_STUB=$E2E_MASTODON_STUB_CURL
          # a postura de federação do mundo sai do
          # compose DESTE harness (ticket #77): o
          # AUTHORIZED_FETCH declarado nele é a
          # superfície que o stub da API serve; sem
          # a knob, o padrão medido da 5.0.4
          # (`actors`). Um valor já presente no
          # ambiente vence — é o knob só-da-suíte
          # do drift de postura.
          if [ -z "${E2E_MASTODON_STUB_AUTORIZADO:-}" ]; then
            postura_af=$(sed -n \
              's/.*AUTHORIZED_FETCH: *//p' \
              "$ARQ_COMPOSE" | head -n 1 | tr -d '"')
            export E2E_MASTODON_STUB_AUTORIZADO=${postura_af:-actors}
          fi
          ;;
      esac
    fi
    # e o do pixelfed (ticket #82), pelo mesmo molde
    if [ -n "${E2E_PIXELFED_STUB_CURL:-}" ] \
      && [ -n "${E2E_PIXELFED_STUB_DIR:-}" ]; then
      case $ARQ_COMPOSE in
        "$E2E_PIXELFED_STUB_DIR"/*) CURL_STUB=$E2E_PIXELFED_STUB_CURL ;;
      esac
    fi
    # e o do misskey (ticket #112), pelo mesmo molde —
    # o harness dele não tem one-off nenhum (as
    # migrações são do boot da imagem, pelo CMD com
    # --migrate): o único despacho novo é o da sonda
    if [ -n "${E2E_MISSKEY_STUB_CURL:-}" ] \
      && [ -n "${E2E_MISSKEY_STUB_DIR:-}" ]; then
      case $ARQ_COMPOSE in
        "$E2E_MISSKEY_STUB_DIR"/*) CURL_STUB=$E2E_MISSKEY_STUB_CURL ;;
      esac
    fi
    # e o do lemmy (ticket #130), pelo mesmo molde —
    # o one-off prepara dele cai no ramo genérico do
    # prepara (acima): o único despacho novo é o da
    # sonda
    if [ -n "${E2E_LEMMY_STUB_CURL:-}" ] \
      && [ -n "${E2E_LEMMY_STUB_DIR:-}" ]; then
      case $ARQ_COMPOSE in
        "$E2E_LEMMY_STUB_DIR"/*) CURL_STUB=$E2E_LEMMY_STUB_CURL ;;
      esac
    fi
    if [ -z "$CURL_STUB" ]; then
      printf 'stub docker: run sem E2E_GTS_STUB_CURL/E2E_CURL\n' >&2
      exit 1
    fi
    exec "$CURL_STUB" "$@"
    ;;
  up)
    # o .bancada do harness (cwd do up é o diretório do
    # harness, pelo cd do provisionamento) tem que existir
    # ANTES do up: ele é a origem das montagens /ca (da
    # sonda) e /ca-bancada (do daemon, ticket #31) — no
    # mundo real, origem ausente na criação do contêiner
    # nasceria do daemon como root:root (a classe do
    # #24). O registro é a prova conferindo a ordem.
    if [ -d ./.bancada ]; then
      printf 'seq up bancada=presente\n' >>"$REDE/docker.log"
    else
      printf 'seq up bancada=ausente\n' >>"$REDE/docker.log"
    fi
    printf 'seq up\n' >>"$REDE/docker.log"
    # a partida do backend do Lemmy lê o estado
    # persistido do site (ticket #141): o boot
    # registra a leitura no mundo dele
    lemmy_registra_boot
    # `up -d` com o daemon já no ar é no-op no compose
    # real (não reinicia contêiner de pé): a sujeira de
    # cache SOBREVIVE a ele. Só o boot fresco — daemon
    # fora do ar, marcado em daemon-no-ar — nasce com a
    # vista lida do banco e limpa a sujeira (ticket #27)
    if [ ! -f "$REDE/daemon-no-ar" ]; then
      : >"$REDE/daemon-no-ar"
      rm -f "$REDE/cache-sujo"
    fi
    exit 0
    ;;
  ps)
    # ps -q: nenhum contêiner, salvo a marca de ocupação
    if [ -f "$REDE/ocupada" ]; then
      printf 'conteiner-falso\n'
    fi
    exit 0
    ;;
  logs)
    # o projeto da invocação, como no down: é a
    # sequência logs×down que a prova do ticket #45
    # confere (coletar antes de derrubar)
    printf 'seq logs projeto=%s\n' \
      "$(basename "$(dirname "${ARQ_COMPOSE:-desconhecido}")")" \
      >>"$REDE/docker.log"
    if [ "${E2E_STUB_LOGS_FALHA:-}" = "1" ]; then
      printf 'stub: logs falhou (E2E_STUB_LOGS_FALHA)\n' >&2
      exit 1
    fi
    printf '%s\n' "${E2E_STUB_LOGS_CONTEUDO:-stub: log falso do projeto}"
    exit 0
    ;;
  down)
    printf 'seq down\n' >>"$REDE/docker.log"
    # e o projeto derrubado, pelo compose da invocação:
    # é ele que a prova usa pra conferir a ORDEM da
    # derrubada (ticket #41 — Trama antes de GtS)
    printf 'seq down projeto=%s\n' \
      "$(basename "$(dirname "${ARQ_COMPOSE:-desconhecido}")")" \
      >>"$REDE/docker.log"
    # o daemon morreu: a próxima subida é boot fresco e
    # relê o banco — nem vista nem sujeira sobrevivem
    rm -f "$REDE/daemon-no-ar" "$REDE/cache-sujo"
    exit 0
    ;;
  restart)
    shift
    # pula flags do restart até o nome do serviço
    while [ $# -gt 0 ]; do
      case $1 in
        -*) shift ;;
        *) break ;;
      esac
    done
    printf 'seq restart %s\n' "${1:-}" >>"$REDE/docker.log"
    # o restart DO BACKEND DO LEMMY relê o estado
    # persistido do site na nova partida (ticket
    # #141): a leitura fica registrada no mundo dele
    if [ "${1:-}" = "lemmy" ]; then
      lemmy_registra_boot
    fi
    # só o restart DO GOTOSOCIAL relê o banco: a vista do
    # daemon volta a enxergar o que a CLI gravou por fora
    # dele (ticket #27). Restart de outro serviço (o
    # caddy, por exemplo) não toca no cache dele.
    if [ "${1:-}" = "gotosocial" ]; then
      rm -f "$REDE/cache-sujo"
      # e o boot leva tempo (ticket #45): com o knob
      # armado, a janela de boot é (re)armada a cada
      # restart — a API do stub responde 503 em tudo
      # até as sondas de instance a consumirem
      if [ "${E2E_STUB_BOOT_FALHA_ATE:-0}" -gt 0 ]; then
        printf '%s' "$E2E_STUB_BOOT_FALHA_ATE" \
          >"$REDE/boot-falhas-restantes"
      fi
    fi
    exit 0
    ;;
  ps)
    exit 0
    ;;
  config)
    # o compose REAL resolve os env_file declarados
    # no compose na hora da validação: arquivo
    # referenciado que ainda não existe é abort com
    # "env file not found", mesmo com o compose
    # válido (medido ao vivo na tentativa 1 da
    # rodada viva do Misskey, ticket #116 — o
    # provisionamento rodava este preflight ANTES de
    # gerar o .config/docker.env que o compose
    # declara). Sucesso seco aqui escondia a
    # dependência; o stub reproduz a superfície
    # medida: env_file ausente é config recusado.
    if [ -n "$ARQ_COMPOSE" ] && [ -f "$ARQ_COMPOSE" ]; then
      DIR_COMPOSE=$(dirname "$ARQ_COMPOSE")
      ALVOS_ENV=$(awk '
        function indent(s,   n) {
          n = match(s, /[^[:space:]]/)
          return n ? n - 1 : length(s)
        }
        {
          line = $0
          if (dentro) {
            if (line ~ /^[[:space:]]*$/) next
            if (indent(line) <= ind_env) {
              dentro = 0
            } else if (line ~ /^[[:space:]]*-[[:space:]]*/) {
              v = line
              sub(/^[[:space:]]*-[[:space:]]*/, "", v)
              sub(/[[:space:]]+$/, "", v)
              print v
              next
            } else {
              dentro = 0
            }
          }
          if (line ~ /^[[:space:]]*env_file:/) {
            resto = line
            sub(/^[[:space:]]*env_file:[[:space:]]*/, "", resto)
            sub(/[[:space:]]+$/, "", resto)
            if (resto != "") {
              print resto
            } else {
              dentro = 1
              ind_env = indent(line)
            }
          }
        }
      ' "$ARQ_COMPOSE")
      while IFS= read -r envf; do
        [ -n "$envf" ] || continue
        case $envf in
          /*) alvo=$envf ;;
          *) alvo=$DIR_COMPOSE/$envf ;;
        esac
        if [ ! -f "$alvo" ]; then
          printf 'env file %s not found: stat %s: no such file or directory\n' \
            "$alvo" "$alvo" >&2
          exit 1
        fi
      done <<FIM_ENV
$ALVOS_ENV
FIM_ENV
    fi
    exit 0
    ;;
  cp)
    shift
    destino=${2:-}
    if [ -z "$destino" ]; then
      printf 'stub docker: compose cp sem destino\n' >&2
      exit 1
    fi
    # a PKI do Caddy é gerada assíncrona ao up: o knob
    # E2E_STUB_CP_FALHA_ATE=N faz as N primeiras
    # tentativas de cp desta rede falharem como no
    # mundo real (o arquivo ainda não existe no
    # contêiner), pra prova da espera nomeada da
    # extração da CA (ticket #41). Sem o knob, o cp
    # acerta de primeira, como sempre foi.
    tent=0
    if [ -f "$REDE/cp-tentativas" ]; then
      tent=$(cat "$REDE/cp-tentativas")
    fi
    tent=$((tent + 1))
    printf '%s' "$tent" >"$REDE/cp-tentativas"
    if [ "$tent" -le "${E2E_STUB_CP_FALHA_ATE:-0}" ]; then
      printf 'cp falhou tentativa=%s destino=%s\n' \
        "$tent" "$destino" >>"$REDE/docker.log"
      printf 'stub docker: %s ainda não existe no contêiner\n' \
        "${1:-}" >&2
      exit 1
    fi
    # a raiz é DESTE harness (ticket #45): o projeto sai
    # do destino (<harness>/.bancada/ca-raiz.crt), que é
    # quem o cp de cada provisionamento recebe — no
    # mundo real, cada Caddy gera a sua PKI e as raízes
    # dos dois harnesses nunca coincidem
    projeto_cp=$(basename "$(dirname "$(dirname "$destino")")")
    printf '%s\n' '-----BEGIN CERTIFICATE-----' \
      "raiz-de-ca-de-mentira-da-bancada-$projeto_cp" \
      '-----END CERTIFICATE-----' >"$destino"
    # o daemon preserva o modo do arquivo de origem
    # (0600 na PKI do Caddy): a extração nasce ilegível
    # pra sonda, como na 3ª rodada do tulipa-infra#303
    chmod 600 "$destino"
    printf 'cp destino=%s modo=%s\n' "$destino" \
      "$(stat -c %a "$destino")" >>"$REDE/docker.log"
    exit 0
    ;;
  exec)
    shift
    # pula flags do exec (-T, --no-TTY...) até o serviço;
    # -e/--env carregam o valor junto e pulam dois
    while [ $# -gt 0 ]; do
      case $1 in
        -e | --env) shift 2 ;;
        -*) shift ;;
        *) break ;;
      esac
    done
    servico=${1:-}
    shift || true
    if [ "$servico" = "trama" ]; then
      # exec no SUT Trama (ticket #6): o binário
      # trama-identity, com o banco de tokens dele em
      # trama-tokens.tsv na rede (id, nome, valor,
      # escopos, estado) — o valor, quando criado, é
      # semeado em tokens/ pro stub do curl autenticar,
      # como o token-create real o mostraria uma vez.
      shift || true # o caminho do binário
      mkdir -p "$REDE/tokens"
      TSV=$REDE/trama-tokens.tsv
      touch "$TSV"
      case ${1:-} in
        setup)
          printf 'seq exec trama-identity setup\n' >>"$REDE/docker.log"
          : >"$REDE/trama-setup"
          printf 'criada identidade @bia (https://tested.local/ap/actor#main-key)\n'
          exit 0
          ;;
        token-create)
          nome=${2:-}
          escopos=${3:-}
          n=$(($(wc -l <"$TSV") + 1))
          valor="token-trama-$n"
          printf 'tkt-%s\t%s\t%s\t%s\tativo\n' \
            "$n" "$nome" "$valor" "$escopos" >>"$TSV"
          printf 'bia@tested.local\n' >"$REDE/tokens/$valor"
          printf 'seq exec trama-identity token-create\n' \
            >>"$REDE/docker.log"
          printf 'id: tkt-%s\n' "$n"
          printf 'token (mostrado uma vez, guarde agora): %s\n' "$valor"
          exit 0
          ;;
        token-list)
          awk -F '\t' '{printf "%s  %s  origem=api  escopos=%s  %s\n", $1, $2, $4, $5}' \
            "$TSV"
          exit 0
          ;;
        token-revoke)
          id=${2:-}
          awk -F '\t' -v id="$id" 'BEGIN {OFS = "\t"} {
            if ($1 == id) {
              system("rm -f '"$REDE"'/tokens/" $3)
              $5 = "REVOGADO"
            }
            print
          }' "$TSV" >"$TSV.tmp" && mv "$TSV.tmp" "$TSV"
          printf 'seq exec trama-identity token-revoke\n' \
            >>"$REDE/docker.log"
          printf 'revogado\n'
          exit 0
          ;;
        *)
          printf 'stub docker: comando do trama-identity não simulado: %s\n' \
            "$*" >&2
          exit 1
          ;;
      esac
    fi
    if [ "$servico" = "archelon" ]; then
      # exec no SUT archelon (ticket #49): a CLI de
      # tokens, com o banco em archelon-tokens.tsv na
      # rede (id, valor, estado) — o valor, quando
      # criado, é semeado em tokens/ pro stub da API
      # autenticar, e sai SOZINHO no stdout, como o
      # binário real (a explicação dele vai pro stderr)
      shift || true # o caminho do binário
      mkdir -p "$REDE/tokens"
      TSV=$REDE/archelon-tokens.tsv
      touch "$TSV"
      if [ "${1:-}" != "token" ]; then
        printf 'stub docker: comando do archelon não simulado: %s\n' \
          "$*" >&2
        exit 1
      fi
      shift
      case ${1:-} in
        create)
          n=$(($(wc -l <"$TSV") + 1))
          valor="token-archelon-$n"
          printf 'tok-%s\t%s\tativo\n' "$n" "$valor" >>"$TSV"
          printf 'bia@tested.local\n' >"$REDE/tokens/$valor"
          printf 'seq exec archelon token create\n' \
            >>"$REDE/docker.log"
          printf 'token de API criado (escopos: read write follow)\n' >&2
          printf '%s\n' "$valor"
          exit 0
          ;;
        list)
          awk -F '\t' '{printf "%s  %s\n", $1, $3}' "$TSV"
          exit 0
          ;;
        revoke)
          id=${2:-}
          awk -F '\t' -v id="$id" 'BEGIN {OFS = "\t"} {
            if ($1 == id) {
              system("rm -f '"$REDE"'/tokens/" $2)
              $3 = "REVOGADO"
            }
            print
          }' "$TSV" >"$TSV.tmp" && mv "$TSV.tmp" "$TSV"
          printf 'seq exec archelon token revoke\n' \
            >>"$REDE/docker.log"
          printf 'revogado\n'
          exit 0
          ;;
        *)
          printf 'stub docker: subcomando de token não simulado: %s\n' \
            "$*" >&2
          exit 1
          ;;
      esac
    fi
    if [ "$servico" = "db" ]; then
      # exec no banco da composição do Lemmy (ticket
      # #141): o psql do provisionamento — a virada
      # da terceira chave do R1 no estado persistido
      # do site (UPDATE local_site SET
      # federation_signed_fetch = true), que nesta
      # versão não tem setter de API nem de config
      # (medido na fonte da tag). O despacho é o da
      # composição (como o da sonda, ticket #37):
      # fora da composição do Lemmy, exec em db não
      # é simulado.
      case $ARQ_COMPOSE in
        "${E2E_LEMMY_STUB_DIR:-/sem-dir-lemmy}"/*) ;;
        *)
          printf 'stub docker: exec no db fora da composição do Lemmy não é simulado (compose: %s)\n' \
            "$ARQ_COMPOSE" >&2
          exit 1
          ;;
      esac
      if [ "${1:-}" != "psql" ]; then
        printf 'stub docker: exec no db só simula o psql (veio: %s)\n' \
          "${1:-}" >&2
        exit 1
      fi
      shift
      # os argumentos do psql: as flags com valor
      # pulam dois, as sem valor pulam um, e o SQL é
      # o argumento solto (o do -c, na forma da
      # chamada do provisionamento)
      sql=""
      while [ $# -gt 0 ]; do
        case $1 in
          -U | -d | -h | -p) shift 2 ;;
          -*) shift ;;
          *)
            sql=$1
            shift
            ;;
        esac
      done
      sql_norm=$(printf '%s' "$sql" \
        | tr -s '[:space:]' ' ' | tr 'a-z' 'A-Z')
      case $sql_norm in
        *"UPDATE LOCAL_SITE SET FEDERATION_SIGNED_FETCH = TRUE"*)
          if [ "${E2E_LEMMY_STUB_ASSINACAO_TRAVADA:-}" \
            != "1" ]; then
            # aplica no estado do mundo do stub (o
            # arquivo site, na forma chave=valor dele)
            touch "$E2E_LEMMY_STUB_DIR/site"
            if grep -q '^federation_signed_fetch=' \
              "$E2E_LEMMY_STUB_DIR/site"; then
              sed -i \
                's|^federation_signed_fetch=.*|federation_signed_fetch=true|' \
                "$E2E_LEMMY_STUB_DIR/site"
            else
              printf 'federation_signed_fetch=true\n' \
                >>"$E2E_LEMMY_STUB_DIR/site"
            fi
          fi
          printf 'seq exec db psql federation_signed_fetch=true\n' \
            >>"$REDE/docker.log"
          printf 'UPDATE 1\n'
          exit 0
          ;;
        *)
          printf 'stub docker: psql não simulado: %s\n' \
            "$sql" >&2
          exit 1
          ;;
      esac
    fi
    if [ "$servico" != "gotosocial" ]; then
      printf 'stub docker: exec só nos serviços gotosocial, trama, archelon e db/lemmy (veio: %s)\n' \
        "$servico" >&2
      exit 1
    fi
    # pula o caminho do binário; o resto é o comando do GtS
    shift || true
    if [ "${1:-} ${2:-} ${3:-}" != "admin account create" ]; then
      printf 'stub docker: comando do GtS não simulado: %s\n' "$*" >&2
      exit 1
    fi
    shift 3
    user=""
    email=""
    senha=""
    while [ $# -gt 0 ]; do
      case $1 in
        --username)
          user=$2
          shift 2
          ;;
        --email)
          email=$2
          shift 2
          ;;
        --password)
          senha=$2
          shift 2
          ;;
        *) shift ;;
      esac
    done
    # nesta bancada o email da usuária é o próprio handle
    handle=$email
    if [ -f "$REDE/contas/$handle" ]; then
      printf 'stub docker: conta %s já existe\n' "$handle" >&2
      exit 1
    fi
    printf 'username=%s\ndomain=%s\nlocked=true\n' "$user" "${handle#*@}" \
      >"$REDE/contas/$handle"
    printf '%s\n' "$senha" >"$REDE/senhas/$handle"
    printf 'seq exec admin account create\n' >>"$REDE/docker.log"
    # a CLI escreveu no "banco" por fora do daemon em
    # execução: a vista dele fica suja até o restart —
    # a conta existe e ele não a enxerga (ticket #27)
    : >"$REDE/cache-sujo"
    printf 'conta criada: %s\n' "$handle"
    exit 0
    ;;
  *)
    printf 'stub docker: subcomando compose não simulado: %s\n' "$1" >&2
    exit 1
    ;;
esac
