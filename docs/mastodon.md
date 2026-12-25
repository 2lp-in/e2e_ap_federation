# Mastodon: o servidor de referência como tested server (tickets #7 e #68)

O Mastodon é o terceiro *tested server* (SUT) do
instrumento: o servidor de referência do fediverso,
o alvo de idiossincrasia que o texto do ticket #7
nomeia desde a abertura do projeto — a rodada real
contra ele é o objetivo central do estágio R. O
test server continua sendo o GoToSocial pinado do
ticket #5; o Mastodon entra como SUT, com a
`bia@tested.local`, contra a alice do GoToSocial.

Este documento é o desenho das peças do #7 neste
repo — harness (`servidores/mastodon/`) e driver
(`drivers/mastodon/`) — e o registro honesto do
que a superfície real do Mastodon sustenta. O mapa
completo da superfície (documentação oficial, fonte
da release, compose oficial, fonte da CLI) está no
ticket #7 (comentário 25156); aqui mora a parte
permanente. A integração com o executor
(`runner/rodada.sh`, `E2E_SUT=mastodon`) é o ticket
#69, filho B do #7, e mora na seção «Executor»
abaixo. A decisão de limites (teto e janela) é o
ticket #70, fechado com a decisão da Lumen
registrada nele.

## O software, como ele é

- Servidor ActivityPub **multiusuário por
  desenho**: Ruby on Rails (web/API) + Node.js
  (streaming), AGPL-3.0. É a implementação contra a
  qual o resto do fediverso se mede — inclusive o
  archelon do #19, que fala a API dele.
- **Versão: começa a 5.0.4, e a stack final roda
  as duas.** Decisão da Lumen (2026-12-24,
  registrada no #70): a frente começa pela
  **5.0.4** (release estável corrente, 2026-12-18;
  a linha 5.0 saiu em 2026-12-02) e, na stack
  final, a rodada roda **a 5.0.4 e a 4.7.10**
  (a linha madura, 2026-12-17) com o **mesmo**
  harness — cada uma com a sua linha na tabela de
  interoperabilidade. Por isso a versão é
  **parâmetro** do harness (ver «Pinos», abaixo),
  nunca fork de código: o que varia entre as
  linhas é dado (tags e digests das imagens), e
  divergência entre elas que o mapa não previu
  vira registro no ticket, não remendo silencioso.
  Dependências da 5.0.4: Ruby 4.0, PostgreSQL 14+,
  Redis 7.2+, Node 24+ (as imagens bundlam Node
  26.15.1), libvips 8.13+, FFmpeg 5.1+.
- **Distribuição**: imagens oficiais publicadas —
  `ghcr.io/mastodon/mastodon` (web e sidekiq) e
  `ghcr.io/mastodon/mastodon-streaming`
  (streaming). O pino é **versão + digest**,
  conferido no registro (os digests das duas
  linhas estão na tabela de pinos abaixo).
- **Composição real** (o `docker-compose.yml`
  oficial tem 5 serviços): `web` (Puma), `streaming`
  (Node, imagem própria), `sidekiq`, `db`
  (Postgres 14) e `redis` (Redis 7).
  Elasticsearch/OpenSearch é opcional no compose
  oficial e fica **fora**: a busca de resolução
  que o driver usa não depende dele (contas e
  hashtags são sempre pesquisáveis; `resolve=true`
  resolve handle por WebFinger e URL por resolução
  direta — só a busca textual completa de posts
  depende de backend de busca, e nenhuma operação
  do contrato a usa). O **streaming fica**: nenhuma
  operação usa websocket, mas ele é parte do
  produto entregue e do compose oficial — amputar
  serviço mudaria o SUT sob teste (a mesma régua
  com que a bancada não desliga os rate limits do
  archelon).
- **Toda a federação é fila do Sidekiq** (entrega
  na `push`, ingestão na `ingress`, 25 threads por
  padrão): as esperas da coreografia são esperas
  de fila. A latência real sob os tetos da bancada
  é desconhecido nomeado da rodada viva — se os
  timeouts de propagação do contrato medirem fila,
  o achado volta nomeado; nada de inflar timeout
  em silêncio (lacuna 3 do mapa).
- **ActivityPub**: WebFinger, host-meta, NodeInfo;
  ator, inbox compartilhada e da conta, outbox;
  HTTP Signatures em cavage, com RFC 9421 de saída
  como fallback (o agente validador só tem cavage —
  lacuna já registrada dele, não desta frente).
- **O documento do ator, na 5.0, só sai pra busca
  assinada** — a superfície que a tentativa 3 da
  rodada viva mediu e o #77 registra: o PR
  mastodon/mastodon#40283 (na 5.0.0) criou o valor
  `actors` pra `AUTHORIZED_FETCH` (busca de conta
  exige assinatura válida; posts e coleções seguem
  anônimos) e ele é o **padrão** da linha 5.0: sem
  a knob em contrário, o GET sem assinatura no
  ator é respondido **401**. O WebFinger é isento,
  a API REST com token é outra superfície, e a
  federação servidor-a-servidor não muda (os dois
  lados assinam as buscas um do outro). Quem não
  tem chave pra assinar é a **sonda da bancada** —
  por isso o harness declara a knob em `none`
  (ver «Configuração da instância»), e por isso o
  mapa do #7, que desenhava o ator servido
  publicamente (o comportamento pré-5.0), ficou
  desmentido pela rodada: o stub o reproduzia, e a
  divergência era invisível offline — a família
  do #55 e do #64.

## Pinos (versão + digest, conferidos no registro)

| Imagem | 5.0.4 (inicial) | 4.7.10 (stack final) |
|---|---|---|
| `ghcr.io/mastodon/mastodon` | `v5.0.4@sha256:43636fa58e4a441c44ad99aa2366de73f970b01517c69f1a32f8664d9067b526` | `v4.7.10@sha256:c3b355a7e4cda570faa77ec3077ec43dcc993bc96910d813a035e11a610c4e1d` |
| `ghcr.io/mastodon/mastodon-streaming` | `v5.0.4@sha256:575efd94b36bfd615a3542ee2b61bb3b1355b8e5ed65224410027a1fb4763d52` | `v4.7.10@sha256:4e4281815eb42f3a70d6dc264cc0129c6722ef9fbdaf3a70f8a461eea6e09ffc` |

Serviços de apoio, pinados iguais nas duas linhas:
`postgres:14-alpine@sha256:e7d9e6aac7fe3232f7661da103aebc0ce38b04105b46af5e9edd5ef6bc343f20`
e `redis:7-alpine@sha256:7f7d30b7fdd09467bac58198a1f166dd69789d348d4fe859cccb20e0cf287fbe`.
Caddy e sonda são as imagens já provadas dos outros
harnesses (o mesmo digest nos três).

Como a versão é parâmetro: o `compose.yaml`
interpola `E2E_MASTODON_VERSAO` (padrão `5.0.4`),
`E2E_MASTODON_DIGEST` e
`E2E_MASTODON_STREAMING_DIGEST` (padrões: os da
5.0.4), e o `env.example` documenta os dois
conjuntos. Rodar a 4.7.10 é declarar as três
variáveis com os valores da coluna dela — nenhum
arquivo muda. O preflight do provisionamento
confere a coerência do trio resolvido (a tag
resolvida no `compose config` tem que ser
`v<VERSAO>@sha256:<DIGEST>` declarado; digest
malformado ou tag divergente é
`ERR_PROVISIONAMENTO_PINO` antes do boot).

## Tetos e janela (a decisão do #70)

O Mastodon **não cabe** no envelope da linha do
GoToSocial (a rodada inteira ≤ 1 GiB / 1 CPU): a
pilha em repouso mora em 1–2 GiB. A decisão
registrada no #70 (forma sugerida pelo mapa,
adotada pela Lumen sem contestação):

- **Teto total da rodada pro lado do Mastodon:
  ~3 GiB / 2 CPU**, com tetos por serviço
  declarados no compose:

  | Serviço | Memória | CPU |
  |---|---|---|
  | web | 1 GiB | 0.75 |
  | sidekiq | 1 GiB | 0.75 |
  | streaming | 256 MiB | 0.20 |
  | db | 512 MiB | 0.20 |
  | redis | 128 MiB | 0.10 |
  | **soma** | **2944 MiB** | **2.00** |

  Caddy (128 MiB / 0.25) e sonda (64 MiB / 0.25)
  seguem o molde compartilhado dos outros
  harnesses, por cima dessa soma — como lá. A
  suíte de provisionamento **afirma** a soma dos
  cinco serviços contra o teto declarado: teto é
  dado do desenho, não comentário.
- **Janela orçada em minutos**: o boot é one-offs
  de segredos + preparo de banco + boot Rails em
  três processos + tootctl. A espera de boot do
  provisionamento nasce com orçamento de
  **600s** (`E2E_TIMEOUT_BOOT`, ajustável), contra
  os 180s padrão da lib — declarado no
  provisionamento, não escondido num timeout
  genérico. As esperas de propagação seguem os
  timeouts do contrato (a fila do Sidekiq é o
  desconhecido nomeado acima).

E o que a decisão **não** faz: encolher o Mastodon
pra caber — nada de cortar `WEB_CONCURRENCY` nem
threads do Sidekiq abaixo do padrão do produto. O
SUT sob teste é o Mastodon como ele é entregue.

## Harness (`servidores/mastodon/`)

- **Compose**: os 5 serviços oficiais + o Caddy
  do SUT, no molde dos outros harnesses. A rede
  selada canônica (`bancada-gotosocial_bancada`)
  entra como **externa** — quem a cria é o harness
  do GoToSocial, dono da rede e da CA de
  `probe.local`; rede com outro nome ou ausente é
  `ERR_PROVISIONAMENTO_REDE` no preflight, nunca
  descoberta no meio da rodada (a lição do #37).
  Por dentro, uma **rede interna própria**
  (`mastodon-interna`) liga web/streaming/sidekiq
  ao db e ao redis: banco e fila **não** entram na
  rede selada — quem federa é o web e o sidekiq, e
  só eles têm pé nos dois mundos. Nenhuma porta
  publicada pro host (a decisão do #22); o acesso
  é o contêiner sonda efêmero (profile `sonda`),
  dirigido pelo wrapper que o provisionamento
  gera, em paridade com os outros harnesses.
- **Configuração da instância** (por env no
  compose, sem editar arquivo do produto):
  `LOCAL_DOMAIN=tested.local` (sem `WEB_DOMAIN` —
  handle e hospedagem no mesmo domínio, molde dos
  outros SUTs); `ALLOWED_PRIVATE_ADDRESSES=
  45.148.10.0/24` — **a knob da rede selada** (ver
  abaixo); `AUTHORIZED_FETCH=none` no web e no
  sidekiq — **a knob da postura de federação**
  (ver abaixo); o bundle da CA da bancada montado +
  `SSL_CERT_FILE` no web e no sidekiq (o streaming
  não federa); segredos vindos do `.env` da rodada
  (gerados pelo provisionamento, nunca
  versionados). `DB_HOST`/`REDIS_HOST` apontam
  pros serviços da rede interna.
- **A barreira da rede selada: TEM knob** — o
  anti-caso do trama#103. `ALLOWED_PRIVATE_ADDRESSES`
  (doc oficial de configuração) lista as sub-redes
  privadas **removidas do bloqueio anti-SSRF** das
  requisições de saída; o mecanismo está no
  caminho compartilhado de saída (`Request`) — vale
  pra fetch (WebFinger, ator, mídia) e pra entrega
  (inbox do par). O valor da bancada é a sub-rede
  canônica da rede selada, `45.148.10.0/24` — o
  mesmo escopo do `GTS_HTTP_CLIENT_ALLOW_IPS`
  (#33), com o mesmo preflight de coerência: a
  subnet declarada na allowlist tem que ser a da
  rede que o compose consome, conferida antes do
  boot. Sem o knob, `probe.local` em IP privado
  morreria como no trama#103; com ele, a federação
  na LAN da bancada anda — e **nenhuma outra**
  proteção é desligada: a allowlist abre só a
  faixa declarada. Desde o #86 a faixa da bancada
  é **global** (a renumeração do #84): a knob fica
  inerte — IP global não está no bloqueio que ela
  recorta — mas segue declarada em lockstep com a
  subnet do dono, e o preflight de coerência segue
  valendo: a guarda é a coerência dos lugares onde
  o CIDR mora, não a necessidade do recorte.
- **A postura de federação: TEM knob, e a bancada
  a declara** — o #77. Na 5.0 o padrão de
  `AUTHORIZED_FETCH` é `actors`: o documento do
  ator só é servido a busca **assinada** (401 sem
  assinatura), desenho do PR #40283 pra saber
  quem conhece cada conta. A sonda da bancada não
  é um servidor federado e não tem chave: com o
  padrão, a verificação do ator do provisionamento
  é impossível por construção — foi a morte da
  tentativa 3 (a espera `MASTODON_ATOR` expirou
  com a sonda descartando o 401 em silêncio). O
  harness declara `AUTHORIZED_FETCH=none` no web
  e no sidekiq: é a knob oficial da postura, a
  mesma classe da allowlist ao lado — a bancada
  configura o SUT pelas knobs dele pra operar na
  rede selada, e o que a rodada mede (a
  coreografia entre os dois servidores) segue
  assinado dos dois lados, porque GtS e Mastodon
  assinam as buscas um do outro com ou sem a
  knob. A coerência é **preflight**, no mesmo
  molde da subnet × allowlist: compose sem a
  knob em `none` morre nomeado antes de qualquer
  contêiner, não em 120s de espera vazia. E as
  sondas do bloco de verificações **imprimem o
  observado** (código HTTP + trecho do corpo, e a
  evidência no sucesso): espera que expira nomeia
  a última resposta real da sonda — `(vazia)`
  nunca mais (o defeito irmão que o #77 nomeia:
  `ator_ok` capturava o corpo e não imprimia
  nada, no sucesso e na falha).
- **Provisionamento** (`provisionar.sh`), na
  ordem, tudo com esperas nomeadas e mortes
  nomeadas:
  1. *Preflights*: a árvore (lib/ e o driver, com
     a âncora `E2E_MASTODON_DRIVER` quando o
     harness é copiado pra área da rodada — a
     lição do #41); o trio do pino (versão +
     digests coerentes com o compose resolvido);
     a rede canônica presente e a coerência
     subnet × allowlist; a knob
     `AUTHORIZED_FETCH=none` declarada no compose
     (a coerência da postura, acima); o compose
     válido.
  2. *Segredos da rodada*, por one-offs **antes
     do boot** — o Mastodon em produção **recusa
     subir** sem eles: `SECRET_KEY_BASE` e
     `OTP_SECRET` (`rails secret`), o par VAPID
     (`mastodon:webpush:generate_vapid_key`) e as
     três `ACTIVE_RECORD_ENCRYPTION_*`
     (`db:encryption:init`, obrigatórias desde a
     4.3 — cifram inclusive as chaves privadas de
     federação em repouso). Tudo gerado na hora e
     gravado no `.env` da rodada, **fora do
     pacote** (segredo gerado na rodada, nunca em
     ticket/log/pacote). Rodada seguinte com os
     segredos já no `.env` os reaproveita — gerar
     de novo trocaria as chaves de cifragem sob o
     banco existente.
  3. *Preparo do banco* por one-off
     (`rails db:prepare`) e `up` dos serviços.
  4. *Caddy e a CA*: sobe o Caddy de
     `tested.local`, extrai a raiz da CA interna
     sob a espera nomeada `MASTODON_CA` (a lição
     do #41), monta o bundle conjunto (a raiz
     deste harness + a do GoToSocial, quando o
     runner a passa) e gera o wrapper da sonda em
     paridade com os outros harnesses.
  5. *Boot*: o web respondendo sob a espera
     `MASTODON_BOOT`, com o orçamento de janela da
     decisão.
  6. *A conta*: `tootctl accounts create bia
     --email <endereço da rodada> --confirmed
     --approve` — conferido na fonte da CLI: a
     senha é `SecureRandom.hex` impressa **uma
     vez** no stdout (`New password: ...`), e o
     provisionamento a captura dele; `--confirmed`
     grava `confirmed_at` e pula o e-mail;
     `--approve` aprova a conta; e o create roda
     com `bypass_registration_checks: true` —
     **independe do modo de registro da
     instância**. Nenhum passo depende de SMTP:
     com `--confirmed` nenhum e-mail sai (o ruído
     de mailer no log do Sidekiq é esperado, não
     defeito — lacuna 4 do mapa). Conta já
     existente (o WebFinger responde) dispensa o
     create. A senha **não é persistida em arquivo
     nenhum**: ela vive na corrida que a criou e
     serve à dança dela. Se uma corrida posterior
     encontra a conta pronta e o token inválido, a
     recuperação é nomeada e é do próprio tootctl:
     `tootctl accounts modify bia
     --reset-password`, que imprime a senha nova
     uma vez no stdout, no mesmo formato — a dança
     recomeça dela, e a senha nova também não
     pousa em arquivo.
  7. *O token*: **não existe comando de token no
     tootctl** (a superfície inteira da CLI foi
     conferida no mapa) e o **password grant foi
     removido** (restam authorization code e client
     credentials). O caminho é a dança do
     authorization code, o molde que o harness do
     GoToSocial já provou (#29): app por
     `POST /api/v1/apps` (registro sem
     autenticação, endpoint próprio do Mastodon)
     → `GET /oauth/authorize` (abre o fluxo e grava
     os parâmetros na sessão) → `POST /auth/sign_in`
     (com o cookie dessa sessão e a senha do
     tootctl) → `GET /oauth/authorize` (a página de
     consentimento, reconhecida pelo formulário
     dela) → `POST /oauth/authorize` (corpo vazio; o
     código out-of-band vem no `Location` do 302)
     → `POST /oauth/token`. **Cada passo espera o
     seu código exato** — divergência morre nomeada
     no passo que divergiu, nunca empurrada pro
     seguinte (a régua do #29). Escopos `read
     write`. **Os dois POSTs de formulário web da
     dança (o sign_in e a aprovação) carregam o
     `authenticity_token` da página que os precede**
     — medido na fonte da 5.0.4 e na tentativa 1 da
     rodada viva (#73): o Mastodon é Rails com
     `protect_from_forgery with: :exception` na
     aplicação inteira, e POST de formulário sem o
     token da sessão morre em **HTTP 422 antes de
     qualquer verificação de senha** (a dança
     presumida, herdada do molde do GoToSocial —
     que é Go e não tem CSRF de formulário — morreu
     exatamente aí: a senha do tootctl nunca chegou
     a ser verificada). Então o sign_in é precedido
     da busca da página de login na mesma sessão, e
     a aprovação submete o token colhido da página
     de consentimento; token que não se colhe é
     morte nomeada no passo, nunca POST sem ele.
     **E a sessão mora no cookie** — a camada que a
     tentativa 2 mediu e o **#75** corrige: a
     sessão do Mastodon é `cookie_store`
     (`config/initializers/session_store.rb`), a
     sessão inteira viaja no `_mastodon_session`,
     e o Devise **reseta o token CSRF bruto na
     autenticação** (`clean_up_csrf_token_on_
     authentication`, padrão `true`: o hook chama
     `reset_csrf_token` a cada login). O token
     novo nasce na próxima página de formulário
     renderizada — a de consentimento — e mora na
     sessão que a resposta dessa página devolve
     por `Set-Cookie`. Por isso **a busca da
     página de consentimento guarda o cookie da
     resposta (`-b` E `-c`, como a da página de
     login já fazia)**: descartá-lo é postar o
     token certo com a sessão errada — a sessão
     pós-login, com o CSRF resetado e nunca
     atualizado — e o Rails responde o mesmo
     **HTTP 422** do #73, uma camada abaixo (foi a
     morte da tentativa 2: o sign_in passou, a
     aprovação morreu). E **cada POST submete o
     formulário como a página o entregou**: os
     campos ocultos daquele formulário, todos, na
     ordem — nunca um subconjunto reconstruído. A
     página de consentimento real
     (`app/views/oauth/authorizations/new.html.
     haml`) tem DOIS formulários pro mesmo
     `/oauth/authorize` — aprovar (POST) e negar
     (DELETE) — cada um com o seu
     `authenticity_token`, porque o
     `load_defaults 8.1` liga os tokens por
     formulário (`per_form_csrf_tokens`: o token
     vale pra ação+método daquele formulário, o da
     negação não aprova), e cada formulário
     carrega sete campos ocultos
     (`authenticity_token`, `client_id`,
     `redirect_uri`, `code_challenge`,
     `code_challenge_method`, `state`,
     `response_type`, `scope`) — a extração é com
     escopo de formulário, e o formulário que não
     se extrai é morte nomeada no passo. O token mora no `.env` da rodada e o
     wrapper do driver o resolve na invocação:
     pacote sem segredo por construção.
  8. *Afirmações de estado* — nada presumido (a
     lição do #62): `verify_credentials` com a
     conta legível e **`locked=false` AFIRMADO**
     (a bia nasce aberta — o create monta a conta
     sem tocar em `locked`, e no Mastodon aprovação
     manual é opt-in: é o anti-caso do GoToSocial
     do #59; mesmo assim afirma-se, porque destrave
     presumido foi o silêncio que o #59 caçou);
     WebFinger, ator (com `publicKey`, seguindo o
     link `self` do WebFinger) e outbox sob as
     esperas nomeadas `MASTODON_WEBFINGER`,
     `MASTODON_ATOR` e `MASTODON_OUTBOX`, com o
     `Accept: application/activity+json` nas buscas
     AP e fora do WebFinger (a régua do #43).

## Driver (`drivers/mastodon/driver.sh`)

Irmão dos drivers do archelon e do GoToSocial —
mesma interface do contrato do #4, mesma máquina
de estado local, mesma régua de comparação da
lib — falando com a API do Mastodon de referência.
O archelon foi o ensaio barato desta forma; aqui
não há ensaio: é o alvo. O driver declara as
**13 operações** do contrato — o mapa mediu
superfície real pra todas, nenhuma
`ERR_DRIVER_NAO_SUPORTADO` esperada (quem decide
é a suíte de contrato, não o mapa):

| Operação | Superfície (a do mapa) |
|---|---|
| seguir | resolver a alice pela busca com `resolve=true` → `POST /api/v1/accounts/:id/follow` |
| postar | `POST /api/v1/statuses` (P4 com `spoiler_text`; P2 com a menção resolvida pelo servidor) |
| responder | `in_reply_to_id` = id **local** do alvo, obtido pela busca com resolve pela URL |
| curtir | `POST /api/v1/statuses/:id/favourite` (id local, mesma resolução) |
| repostar | `POST /api/v1/statuses/:id/reblog` |
| bloquear | `POST /api/v1/accounts/:id/block` (id da mesma resolução do seguir) |
| deletar | `DELETE /api/v1/statuses/:id` (a deleção federa via Sidekiq) |
| recebeu? | timeline home (os posts de quem a bia segue, como ela os vê) + a busca com resolve pela URL como conferência precisa |
| seguidoras | `GET /api/v1/accounts/:id/followers` (id próprio via `verify_credentials`) |
| seguindo | `GET /api/v1/accounts/:id/following` (as coleções nascem visíveis; `hide_collections` é opt-in e a bancada não liga) |
| curtidas | `favourites_count` de `GET /api/v1/statuses/:id` |
| reposts | `reblogs_count` de `GET /api/v1/statuses/:id` |
| sumiu? | `GET /api/v1/statuses/:id` → 404 |

As divergências nomeadas — a fonte contra o
óbvio, as três medidas no mapa antes do código:

1. **`accounts/lookup` NÃO resolve handle
   remoto.** A documentação da biblioteca de
   referência avisa que o lookup não faz
   WebFinger; quem resolve é a **busca com
   `resolve=true`** (handle desconhecido →
   WebFinger; URL → resolução do objeto). É a
   lição do archelon (#55) repetida — aqui
   documentada rio acima, sem custo de rodada.
   `conta_id_de` é o único ponto de resolução por
   handle do driver: tenta o lookup (a conhecida,
   barato) e, no 404, resolve pela busca, casando
   a conta pelo handle completo — nunca a
   primeira da lista.
2. **A mídia é assíncrona de verdade** — o
   anti-caso do archelon (#64). `POST
   /api/v2/media` devolve **200** pra imagem
   pequena processada na hora e **202** com
   `url: null` enquanto processa; a prontidão se
   lê em `GET /api/v1/media/:id` (**206**
   processando, **200** com `url` quando pronta);
   postar com mídia não pronta devolve **422**.
   O driver implementa a espera nomeada
   `MASTODON_MIDIA` sobre o GET da v1: aqui a
   espera existe porque a superfície a define,
   não por presunção — e postar sem a prontidão
   afirmada é morte nomeada, nunca post com
   mídia por processar. O P3 do corpus (PNG 1×1
   de 70 bytes) tende ao 200 síncrono, mas o
   caminho da espera é o mesmo nos dois casos.
3. **Reply remoto é por resolução de URL**: o
   `in_reply_to_id` é o id **local** da cópia que
   o Mastodon guarda; o post da alice normalmente
   já chegou pelo inbox (a bia a segue), e a
   busca com resolve pela URL é a obtenção
   determinística desse id — é a superfície por
   trás da receita herdada de setembro ("reply via
   ResolveURLService"), agora pela API pública,
   sem tocar em console nenhum.

Precisões do software real:

- A referência de um post é o `uri` da API (a URI
  canônica ActivityPub), não o `url` de leitura.
- Conteúdo volta como HTML: a comparação com o
  corpus normaliza os dois lados pela lib
  (`lib/texto.sh`), como nos outros drivers.
- `acct` de conta local vem sem domínio; as
  observações imprimem o handle completo.
- O formato da URI de post próprio **não** é
  presumido: referência desconhecida resolve pelo
  estado local ou pela busca com resolve, nunca
  por recorte de caminho (a régua do driver do
  archelon).

## Provas offline (sem contêiner)

- `tests/mastodon.sh` — a certificação do driver
  pela suíte de contrato do #4, nas três
  combinações do molde: falso × mastodon,
  mastodon × falso, mastodon × mastodon, sobre o
  stub da API (`tests/stubs/mastodon-curl.sh`), que
  simula a superfície **medida** do mapa sobre a
  rede compartilhada do driver falso: a busca que
  resolve (e o lookup que não resolve), a mídia
  200/202→206→200, a dança OAuth com os códigos
  exatos e o estado de sessão, a timeline home.
- `tests/mastodon-driver.sh` — os testes diretos:
  o vocabulário de erros, as 13 operações contra o
  stub, as idempotências, a resolução da remota
  desconhecida nos mundos frescos (a guarda do
  #55), a espera de mídia sobre a v1 com o
  processamento em 206 (a guarda do anti-#64: a
  espera existe e é sobre a rota que existe) e os
  pinos diretos da semântica da busca.
- `tests/provisionar-mastodon.sh` — o
  provisionamento sobre os stubs do docker e da
  API: a ordem estrutural (segredos → banco → up →
  CA → boot → tootctl → dança → afirmações), os
  preflights nomeados (pino, rede, árvore), a
  coerência subnet × allowlist, os tetos somados
  contra o teto da decisão, a idempotência
  (segredos reaproveitados, conta existente sem
  recriar, token refeito só quando recusado) e a
  classe de permissões dos artefatos montados. E
  a superfície do #77: a knob
  `AUTHORIZED_FETCH=none` como dado do compose e
  como preflight, o stub servindo o ator sob a
  postura medida (401 sem assinatura no padrão
  `actors`, o documento com `none` — a postura
  sai do compose do harness, por construção) e a
  corrida inteira contra a postura em **drift**
  (o servidor se comporta `actors` com o compose
  em `none`) morrendo na espera do ator **com o
  401 nomeado na mensagem** — a morte vazia da
  tentativa 3 provadamente morta.
- `tests/runner.sh` (configurações 10–12,
  ticket #69) — a seleção do SUT no executor: a
  coreografia inteira sobre os stubs com o
  placar 11/0/0, o provisionamento real conjunto
  (a fiação da CA, os logs antes da derrubada, o
  pacote sem o token nem os segredos da
  instância) e os tetos/janela do #70 afirmados
  no orçamento do runner, com os pinos dos dois
  lados das fronteiras de RAM.

## Executor (`runner/rodada.sh`, ticket #69)

A rodada GoToSocial × Mastodon é a mesma
coreografia das outras, com o SUT selecionado
pelo ambiente — a forma integrada é:

```sh
E2E_SUT=mastodon E2E_RUN_ID=<id-da-rodada> \
  runner/rodada.sh
```

- `E2E_SUT=mastodon` escolhe o SUT; sem a
  variável, o padrão é `trama` e o comportamento
  é **idêntico** ao da rodada inaugural — a
  seleção não muda nada dos caminhos do Trama e
  do archelon (as configurações antigas da suíte
  do runner provam). Valor desconhecido morre
  nomeado (`ERR_BANCADA_CONFIG`) nas
  pré-checagens, antes de subir qualquer
  contêiner.
- O que a seleção troca, e só isso: o diretório
  do harness do SUT (`E2E_MASTODON_DIRETORIO`),
  o provisionamento chamado (o deste harness,
  com a âncora `E2E_MASTODON_DRIVER` e a CA do
  GoToSocial como extra do bundle), o wrapper
  `drv-b` do pacote (prefixo `E2E_MASTODON_*`,
  token resolvido do `.env` do harness na
  invocação — a tranca do #37), as chaves da
  varredura de segredo do pacote (o token e os
  segredos da instância que o provisionamento
  gera no `.env` — `SECRET_KEY_BASE`,
  `OTP_SECRET`, a chave privada VAPID, a senha
  do banco e as três de cifragem; a senha da bia
  nunca pousa em arquivo, então não há o que
  varrer dela), o nome do log do SUT no pacote
  (`mastodon.log`), a ordem da derrubada (o SUT
  antes do GoToSocial, a régua do #41) e o
  nome/versão do SUT em `rodada.json` e na linha
  da tabela (padrão: `Mastodon` e a linha pinada
  lida do `.env`/`env.example` do harness — a
  5.0.4 agora, a 4.7.10 na rodada dela;
  `E2E_SUT_NOME`/`E2E_SUT_VERSAO` continuam
  vencendo quando passados).
- **Os tetos do #70 entram no orçamento do
  runner pra esta configuração**: o teto do
  conjunto que a pré-checagem afirma
  (`ERR_BANCADA_SEM_JANELA` abaixo de teto +
  1 GiB de reserva) é **3072 MiB** com o
  Mastodon selecionado — não os 1024 MiB dos
  SUTs leves, que são a linha do GoToSocial na
  SPEC. A soma dos cinco serviços (2944 MiB /
  2,00 CPU) cabe nesse teto e não cabe no
  antigo, e a suíte do runner o afirma como
  dado: a soma lida do compose versionado, o
  teto que o runner aplica a esta configuração
  e a janela de boot do provisionamento (600s,
  em minutos — não os 180s da lib) são
  verificações nomeadas, não folga silenciosa.
  `E2E_TETO_CONJUNTO_MB` continua vencendo
  quando passado.
- A fiação conjunta é a mesma: a CA do SUT é
  anexada ao bundle do GoToSocial com restart e
  a espera nomeada do boot
  (`GTS_REINICIO_CONJUNTO`, ticket #45) — quem
  reinicia paga a espera, com qualquer SUT.
- O veredito honesto esperado da configuração
  offline (drivers reais sobre os stubs): a
  coreografia inteira passa, porque o Mastodon
  declara as 13 operações — como o archelon e
  diferente da rodada do Trama, onde os passos
  2–9 caem nomeados pela lacuna do
  lumen/trama#101. Quem decide é a suíte
  (`tests/runner.sh`, configurações do
  Mastodon), e a rodada viva é quem confirma
  contra os softwares de verdade.

## Pendência nomeada: a rodada viva (pós-merge, via AGY)

A rodada viva GoToSocial × Mastodon é pendência
separada, como em todos os SUTs: veículo
tulipa-infra próprio, pedida pela conversa da
bancada. A **tentativa 1** rodou (tulipa-infra#461,
main `0907236`): o test server provisionou inteiro,
o Mastodon subiu em 13s, a bia foi criada pelo
tootctl — e a dança OAuth morreu no sign_in com
HTTP 422, placar 0/0/0. A investigação do **#73**
mediu a causa no pacote e na fonte da 5.0.4: o
422 era a rejeição de CSRF do Rails
(`protect_from_forgery with: :exception`), não a
senha — a dança presumida POSTava sem o
`authenticity_token` da sessão, e a senha nunca
foi verificada. A correção (dança e stub
alinhados à superfície medida) é o #73. A
**tentativa 2** rodou pós-merge dele (main
`38bad3b`): a correção do #73 funcionou — o
sign_in passou — e a dança morreu um passo
depois, na aprovação, com o mesmo HTTP 422,
placar 0/0/0. A investigação do **#75** mediu a
causa no pacote e na fonte: a sessão descartada
— a busca da página de consentimento não
guardava o cookie da resposta, e com a sessão
`cookie_store` e o reset de CSRF do Devise no
login, o POST de aprovação apresentava a sessão
errada pro token certo (o registro completo
está no #75). A correção (o cookie guardado, os
formulários submetidos como a página os
entregou, o stub com a superfície das três
camadas) é o #75. A **tentativa 3** rodou
pós-merge dele (main `8058bfd`): as duas
correções da dança seguraram — a OAuth concluiu
inteira, o token foi gravado, o WebFinger
confirmou — e o provisionamento morreu na
espera seguinte, `MASTODON_ATOR`, com a sonda
vazia pelos 120s inteiros, placar 0/0/0. A
investigação do **#77** mediu a causa no pacote
e na fonte: na 5.0 o documento do ator só é
servido a busca **assinada** (o padrão `actors`
de `AUTHORIZED_FETCH`, PR #40283) — a sonda da
bancada, sem chave, recebia 401 a cada
sondagem, e a sonda capturava a resposta sem
nunca imprimi-la: a espera expirou sem causa
legível (o registro completo está no #77). A
correção (a knob `none` declarada no harness
com preflight de coerência, as sondas do bloco
de verificações imprimindo o observado, o stub
reproduzindo a superfície medida com a postura
saindo do compose) é o #77.

A **tentativa 4** (redespacho do tulipa-infra#461
na main `41e9bb8`, pós-merge do #77) fechou a
rodada: **RODADA: SEM FALHAS** — exit 0, 3m50s
(02:43:08–02:46:58 -03:00), **11 passam / 0
falham / 0 não suportados**, a coreografia
inteira de ponta a ponta. As três correções da
escalada seguraram ao vivo: a dança OAuth
concluiu (a prova dos #73/#75), a espera do ator
passou com a postura declarada (a prova do #77)
e o passo 2 materializou em 1s; o passo 9
fechou pelo `RECEBEU_P3` em 31s — o P3 da bia
não chegou ao test server dentro do timeout
curto: o bloqueio vale. O pacote da rodada está
arquivado no #7 (asset 47, SHA-256
`a837ebce2f0190a8e2aad9133c3bb41ec437c513641214b4e3a5509645a2cfbc`),
conferido aberto, com a varredura de segredos
limpa. A linha desta rodada na tabela de
interoperabilidade foi gravada dos dados do
pacote no ciclo do ticket #79, no molde dos
#47/#66. Com ela, a rodada viva da 5.0.4 está
executada, medida e registrada.

O que resta da frente é a segunda metade da
**stack final** (a decisão do #70): a rodada da
**4.7.10**, com o mesmo harness e a versão como
parâmetro — o seu pacote de auditoria e a sua
linha na tabela, quando rodar. Desconhecidos
nomeados que só ela mede: a latência das filas
do Sidekiq sob os tetos, o tempo real do boot
frio e qualquer divergência entre as duas
linhas que o mapa não previu (que volta como
registro no #68, não como remendo).

## Decisões recusadas

- **Encolher o Mastodon pra caber no envelope do
  GoToSocial** (cortar `WEB_CONCURRENCY`, threads
  do Sidekiq, amputar o streaming): mudaria o SUT
  sob teste. A decisão do #70 é o contrário:
  teto novo, declarado, e o produto como ele é.
- **Token por password grant ou por console**:
  o grant foi removido rio acima e não existe
  comando de token no tootctl; inventar um
  terceiro caminho (console Rails, SQL no banco)
  escreveria por fora do software no estado dele —
  a bancada automatiza pela superfície que o
  produto expõe: a dança OAuth.
- **Resolver handle por `accounts/lookup`**: a
  presunção que a rodada do archelon mediu errada
  (#55) e que a doc da biblioteca de referência
  desmente; a busca com resolve é a superfície.
- **Assinar a sonda ou trocar a verificação do
  ator pela entidade REST** (#77): a sonda não é
  um servidor federado — dar-lhe uma chave a
  transformaria em par da federação, e a
  entidade de `verify_credentials`/`lookup` não
  é o documento AP (não carrega `publicKey`):
  provaria outra coisa com o nome desta. A
  postura se declara pela knob do produto, e a
  verificação segue sobre o documento servido.
- **Mídia sem espera, "porque o P3 é pequeno"**:
  a prontidão assíncrona é a superfície medida;
  o driver espera o fato (206→200), não o
  tamanho do arquivo.
- **Elasticsearch no harness**: nenhuma operação
  do contrato usa a busca textual completa;
  serviço a mais é peso e superfície sem função
  na bancada.
- **Trazer as receitas herdadas de setembro
  (`harnesses/mastodon/`) como base executável**:
  são conhecimento — os defeitos conhecidos do #7
  endereçados no desenho —, não base. O harness
  nasce em `servidores/`, no molde dos demais.
