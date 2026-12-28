# Misskey: o microblog de notas como tested server (tickets #9 e #112)

O Misskey é o quinto software sob teste (SUT) da bancada: o
microblog federado de notas, escrito em TypeScript sobre
Node.js, pinado na **2026.12.0** (a versão de calendário do
produto, publicada em 2026-12-12). Este ticket (#112, filho A
do #9) entrega o harness (`servidores/misskey/`) e o driver
(`drivers/misskey/driver.sh`) na interface única do contrato
do #4, com as provas offline contra stubs que reproduzem a
superfície **medida** no mapa do #9 (comentário 27127 daquele
ticket: a leitura da fonte da tag 2026.12.0, arquivo a
arquivo, conferida de novo na abertura deste ciclo — ver
«Conferido na fonte da tag» abaixo).

A integração com o runner é o filho B (#113) e a rodada viva
é a pendência seguinte aos dois filhos: é nela que as
superfícies medidas na fonte se medem de novo, ao vivo, e que
os desconhecidos nomeados deste documento (a seção «Riscos»)
se resolvem. A decisão de papéis está registrada no #9: o
Misskey entra como **SUT contra o GoToSocial fixo**, no
padrão consolidado das frentes anteriores — a frase antiga
do corpo do #9 ("rodada com o Trama como SUT") é da leva
inicial, anterior ao padrão, e ficou superada.

## O software, como ele é

- **Processo único**: um contêiner Node serve a API, a
  federação e as filas (BullMQ sobre o Redis) — não há
  processo separado de worker na composição oficial. A
  imagem oficial publicada é `misskey/misskey` no Docker
  Hub (o compose oficial do produto constrói da fonte; o
  harness usa a publicada, pinada por versão + digest,
  como nos outros harnesses).
- **A composição oficial tem três serviços**: o `web`
  (Node, `:3000`), o **Postgres 18** e o **Redis 7**. A
  busca é `sqlLike` por padrão — **sem Meilisearch**: o
  serviço de busca do compose de exemplo é opcional e fica
  fora, por desenho do produto e deste harness.
- **Sem TLS próprio**: o produto exige reverse proxy na
  frente (a `url` da config é a URL final, HTTPS) — o Caddy
  da bancada termina o TLS de `tested.local`, no molde dos
  outros harnesses.
- **Migrações na subida**: o `CMD` da imagem é
  `node scripts/start.mjs --migrate` — o boot migra o
  banco sozinho, sem one-off de init (conferido no
  Dockerfile da tag). Não há passo de migração separado
  neste harness; o que o provisionamento afirma é o boot
  servindo, não a migração presumida.
- **A config é um arquivo**, `.config/default.yml`,
  montado somente-leitura em `/misskey/.config` (a forma
  do compose oficial). O provisionamento o **gera** a
  partir do molde versionado deste harness
  (`servidores/misskey/default.yml.molde`), com os
  segredos substituídos na geração — segredo nenhum mora
  em arquivo versionado.
- **Registro fechado por desenho da bancada**: as contas
  nascem pela API de administração, nunca pela tela de
  registro nem pelo wizard da interface.

## Conferido na fonte da tag (2026.12.0, na abertura deste ciclo)

O mapa do #9 mediu a superfície em setembro sobre a linha
anterior; na abertura deste ciclo, os pontos que o desenho
deste filho consome foram conferidos de novo, na fonte da
tag pinada:

- **`.config/example.yml`**: `setupPassword` é chave de
  topo da config ("Password to initiate setting up admin
  account. It will not be used after the initial setup is
  complete."); `url` é a URL final acessível; `port: 3000`;
  `db:` com `host`/`port`/`db`/`user`/`pass`; `redis:` com
  `host`/`port`; `id: 'aidx'` é o padrão declarado;
  `fulltextSearch.provider: sqlLike` é o padrão declarado.
- **`trustProxy`**: o padrão do produto confia loopback e
  faixas privadas. O proxy deste harness (o Caddy) alcança
  o `web` pela rede interna de apoios, de endereço privado
  — o padrão cobre o salto. Mesmo assim o molde **declara
  a lista explicitamente** (as faixas do exemplo da tag):
  comportamento de bancada não depende de padrão de
  produto que pode mudar entre versões (o risco R3).
- **`packages/backend/src/server/api/endpoints/admin/accounts/create.ts`**:
  parâmetros `{username, password, setupPassword?}`; sem
  usuária raiz e sem token, o endpoint valida o
  `setupPassword` contra a config (erro nomeado do
  produto: `INCORRECT_INITIAL_PASSWORD`); com a raiz
  existente, exige sessão de administradora **sem token
  de aplicação** — o token **nativo** da raiz (que é o que
  este provisionamento usa) popula a sessão sem ser
  "token externo", e a criação passa. A resposta é o
  `MeDetailed` da conta **mais o campo `token`** — o
  token nativo da conta criada, devolvido uma vez, na
  resposta: é ele que o provisionamento grava, das duas
  contas (raiz e bia).
- **`compose_example.yml`**: `web` depende de `db` e
  `redis` **saudáveis** (`condition: service_healthy`,
  com `pg_isready` e `redis-cli ping` de healthcheck);
  volumes `./files:/misskey/files` e
  `./.config:/misskey/.config:ro`; as credenciais do
  Postgres vêm de `.config/docker.env`
  (`POSTGRES_USER`/`POSTGRES_PASSWORD`/`POSTGRES_DB`).
  Este harness espelha a forma, com volumes nomeados no
  lugar dos diretórios do exemplo.

## Pinos (versão + digest, conferidos no registro)

| Imagem | Pino |
| --- | --- |
| `misskey/misskey` | `2026.12.0@sha256:b8ab7fe234c70c4f43db6c615e296a1cea388fb050430dd7cb980f2793f87db6` |
| `postgres` | `18-alpine@sha256:8b91ad9fee480dd9c050dd82285299bd6922db2a7cf19afb00fdb936ec561ce5` |
| `redis` | `7-alpine@sha256:7f7d30b7fdd09467bac58198a1f166dd69789d348d4fe859cccb20e0cf287fbe` |
| `caddy` | molde da casa (`caddy:2.11.9-alpine`, digest no compose) |
| sonda | molde da casa (`curlimages/curl`, digest no compose) |

Os digests foram conferidos no registro (Docker Hub) em
2026-12-26; o do Misskey bate com o pino medido no mapa do
#9. O provisionamento confere em preflight que o compose
carrega exatamente o pino do `.env` (a guarda do #39: pino
é dado, não texto solto).

## Tetos e janela

O Misskey é **classe pesada** (teto da rodada de 3072 MiB /
2 CPU): processo Node único com filas no mesmo processo,
estimativa do mapa de 1,2–1,8 GiB da composição em repouso.
Tetos declarados por serviço, somando dentro do teto:

| Serviço | Memória | CPU |
| --- | --- | --- |
| web | 1792 MiB | 1.00 |
| db (Postgres 18) | 768 MiB | 0.50 |
| redis | 256 MiB | 0.25 |
| **soma** | **2816 MiB** | **1.75** |

Caddy (128 MiB) e sonda (64 MiB) são o molde compartilhado,
fora da soma — como nos harnesses do Mastodon e do Pixelfed.
A soma é afirmada na suíte de provisionamento. **Estouro
medido na rodada viva volta como decisão da Lumen** —
nenhum teto aqui foi encolhido em silêncio para caber.

## Harness (`servidores/misskey/`)

`compose.yaml`, `Caddyfile`, `env.example`,
`default.yml.molde` e `provisionar.sh`, no molde dos outros
harnesses:

- Rede selada da bancada como **externa** (dona: o harness
  do GoToSocial), subnet canônica `45.148.10.0/24` (a faixa
  global do #84/#86); rede interna própria
  (`misskey-interna`, `internal: true`) só para db/redis e
  o salto Caddy→web. Nenhuma porta publicada.
- A **CA da bancada entra no processo Node** por
  `NODE_EXTRA_CA_CERTS` apontando para o bundle conjunto
  em `.bancada/` — o canal de confiança do Node: é por ele
  que as entregas e os fetches federados do processo
  verificam o certificado do par, sem relaxar verificação
  nenhuma (o padrão das frentes anteriores, no consumidor
  desta frente).
- O Caddy termina o TLS de `tested.local` e faz proxy para
  o web em `:3000` (o Node serve HTTP puro por dentro).
- Volumes nomeados: `dados-banco` (o Postgres),
  `dados-redis` e `arquivos` (a mídia do drive, montada em
  `/misskey/files`).
- O **ponto de montagem do volume do Postgres é função
  da major pinada da imagem**: até a 17, os dados moram
  em `/var/lib/postgresql/data`; **da 18 em diante, a
  imagem reorganiza o layout** (o `PGDATA` passa a viver
  sob `/var/lib/postgresql/<major>/data`) e o volume
  cobre o pai, `/var/lib/postgresql` — montar no ponto
  antigo faz o entrypoint da 18 abortar antes de
  inicializar o banco. Medido na **tentativa 2 da rodada
  viva (ticket #118)**: o provisionamento inteiro a
  montante verde (a correção do #116 provada ao vivo) e
  o serviço `db` saindo com código 1 por esta causa. A
  suíte de provisionamento **afirma o ponto contra a
  major lida do próprio compose** — pino e ponto de
  montagem leem da mesma fonte, pra um bump de major
  sem o ajuste correspondente nascer vermelho, e não
  verde silencioso na próxima rodada viva.
- A config gerada (`.config/default.yml`) e o
  `.config/docker.env` do Postgres nascem do
  provisionamento, fora de versionamento (o `.gitignore`
  cobre `.config/` deste harness), com modo 600.
- O **modo de um artefato gerado que é MONTADO dentro
  de um contêiner é função de quem lê lá dentro**: o
  processo do contêiner roda com outro dono (não-root),
  e arquivo 600 do dono do host é ilegível pra ele —
  a régua é **nascer legível por outro dono** (bit de
  leitura pra outros, 644) ou com o dono casado com o
  usuário do contêiner. O que **não** é montado fica
  fechado: o `.env` do harness e o `.config/docker.env`
  (que o compose lê no host, via `env_file` — não é
  montagem) seguem 600, sem afrouxamento além da
  necessidade. Medido na **tentativa 3 da rodada viva
  (ticket #120)**: a montante inteira verde (as
  correções dos #116 e #118 provadas ao vivo, `db` e
  `redis` Healthy) e o `web` morrendo na migration com
  `EACCES` ao abrir `/misskey/.config/default.yml` —
  o `default.yml` nascia 600 montado `:ro` em
  `/misskey/.config`, a porta 3000 nunca abria e o
  boot morria no timeout (`ERR_ESPERA_MISSKEY_BOOT`).
  A correção: o `default.yml` nasce **644** pela régua
  do `garante_modo` (ele não carrega segredo que o
  próprio contêiner não receba — a senha do banco já
  vai ao `db` pelo env do compose) e o diretório
  `.config`, que é a própria montagem, fica pinado em
  755. A suíte de provisionamento **afirma a classe**:
  ao fim da corrida feliz, o modo de cada artefato
  gerado montado em contêiner é legível por outro
  dono — e o do `docker.env`, que não é montado,
  segue afirmado 600: a assimetria é o desenho, não
  descuido.
- A régua do #120 é de **leitura**; a de **gravação**
  é a irmã dela: **o volume nomeado que o processo
  do contêiner precisa GRAVAR nasce do daemon como
  root:root**, e processo não-root não grava em
  diretório de outro dono — a preparação é do
  harness, nomeada, **antes** de o serviço subir.
  No Misskey é o volume `arquivos`, montado em
  `/misskey/files` (a mídia do drive): o processo do
  `web` é o `USER misskey` da imagem pinada
  (**uid 991**, do `Dockerfile` da tag — `ARG
  UID="991"`, `USER misskey`), sem passo de
  entrypoint como root que acerte o volume. Medido
  na **tentativa 5 da rodada viva (ticket #122)**:
  a rodada inteira a montante verde (10/1/0, as
  correções dos #116, #118 e #120 exercitadas na
  mesma corrida) e o passo 9 morrendo na
  pré-condição — o upload (`/api/drive/files/create`)
  devolveu HTTP 500 com `EACCES: permission denied,
  copyfile … -> '/misskey/files/…'` no
  `InternalStorageService.saveFromPath`: o P3 nem
  pôde ser postado, o passo mediu a permissão, não
  o bloqueio. A preparação é a forma que a bancada
  já usa pra esta classe — o one-off **`prepara`**
  do harness do archelon (ticket #49): um serviço
  fora do `up` (profile próprio), com a imagem
  utilitária pinada da bancada, que acerta o dono
  do volume pro uid do processo (`chown 991:991
  /misskey/files`), rodado pelo provisionamento via
  `compose run` **antes** de a composição subir;
  falha dele é morte nomeada do provisionamento.
  Não se afrouxa caminho nenhum: o que se acerta é
  o **dono**, não o modo — e só deste volume. A
  suíte de provisionamento **estende a guarda da
  classe**: todo caminho montado **sem `:ro`** no
  serviço do produto (o que o processo precisa
  gravar, por exclusão do que é só leitura) é
  afirmado com a preparação correspondente
  declarada no compose (o serviço `prepara`
  montando o mesmo volume no mesmo destino, com o
  `chown` pro uid do processo) **e** com a corrida
  do preparo registrada **antes** do `up` da
  composição na corrida feliz — preparação
  declarada sem corrida, ou corrida sem declaração,
  nasce vermelha.

### A config gerada (`default.yml.molde`)

O molde declara, sem segredo nenhum: a `url`
`https://tested.local/`, a porta 3000, o `setupPassword`
como **marcador** substituído na geração, o `trustProxy`
explícito (a lista do exemplo da tag), o banco apontando
pro serviço `db` com a senha como marcador, o Redis
apontando pro serviço `redis`, o `id: 'aidx'` e o
`fulltextSearch.provider: sqlLike` pinados nos padrões que
o exemplo da tag declara. Molde com marcador por substituir
é morte nomeada do provisionamento
(`ERR_PROVISIONAMENTO_CONFIG`): config pela metade não
sobe em silêncio.

### Provisionamento (`provisionar.sh`)

Determinístico, sem UI, na ordem estrutural que a suíte
`tests/provisionar-misskey.sh` prova sobre os stubs:

1. **Preflights nomeados**, antes de qualquer contêiner:
   pino malformado ou divergente entre `.env` e compose,
   rede da bancada com nome divergente ou ausente, compose
   sem a rede canônica, harness copiado sem a âncora da
   árvore, molde da config ausente. **Uma exceção de
   ordem, medida na tentativa 1 da rodada viva (ticket
   #116)**: a validação do compose (`compose config -q`)
   **não** mora neste bloco — o compose declara
   `env_file: .config/docker.env`, e o `compose config`
   resolve o `env_file` na hora: sem o arquivo, aborta
   com "env file not found" mesmo com o compose válido.
   Preflight que depende de artefato gerado roda
   **depois** da geração desse artefato — a validação do
   compose é o passo 2b abaixo, ainda nomeada
   (`ERR_PROVISIONAMENTO`), ainda antes de qualquer
   contêiner.
2. **Segredos gerados no host**, antes do boot: a senha do
   Postgres e o `setupPassword` entram no `.env` (modo
   600) se faltarem — idempotente, nunca regenerados por
   cima. Deles nascem o `.config/docker.env` e o
   `.config/default.yml` gerados.
2b. **A validação do compose**, com o `.config/docker.env`
   já gerado: `compose config -q`, morte
   `ERR_PROVISIONAMENTO` se o compose não valida. É aqui
   — e não no bloco dos preflights — porque é o único
   preflight cuja superfície (o compose real) lê um
   artefato que o próprio provisionamento gera.
3. Sobe o Caddy, extrai a CA sob espera nomeada
   (`MISSKEY_CA`), monta o bundle conjunto (a raiz própria
   + a CA extra do runner, quando presente) e gera o
   wrapper da sonda na forma canônica dos outros
   harnesses.
4. Sobe o resto; **boot afirmado** pela espera nomeada
   `MISSKEY_BOOT` sobre `GET /` do produto (a página que o
   processo serve quando está de pé — a mesma superfície
   do healthcheck da imagem).
5. **A conta raiz**: `POST /api/admin/accounts/create`
   com `{username: raiz, password, setupPassword}` — a
   senha é gerada no host, usada só nesta chamada e **não
   persistida** (a raiz governa pelo token, não pela
   senha); o **token nativo** da resposta pousa no `.env`.
   Token já presente e autenticando (provado por
   `POST /api/i`) dispensa a criação — a segunda corrida
   é idempotente.
6. **A afirmação do R1 — a federação ligada e lida de
   volta**: instância nova nasce com a federação
   **desligada** (o `federation` da tabela `meta` tem
   padrão `'none'` na fonte da tag — medido no mapa; a
   correção ao conhecimento de setembro é que **não há**
   `registry_item` de federação nesta versão: o
   `registry_item` é configuração *por usuária*, e quem
   manda na instância é a `meta`). O provisionamento
   chama `POST /api/admin/update-meta`
   `{federation: 'all'}` com o token da raiz e **lê o
   modo de volta** por `POST /api/admin/meta`: fora de
   `'all'`, a morte é `ERR_PROVISIONAMENTO_FEDERACAO`
   nomeada. Ligar sem ler de volta é presumir — a classe
   de defeito que esta bancada mais paga.
7. **A conta da bia**: `POST /api/admin/accounts/create`
   com o token da raiz no corpo (campo `i`) — a senha é
   gerada na hora e **não persistida**; o token nativo
   dela, da resposta, pousa no `.env` como
   `E2E_MISSKEY_TOKEN`.
8. **A bia afirmada aberta** por `POST /api/i` com o
   token dela: `isLocked == false` lido da resposta (sem
   o `//` do jq — a armadilha do #62: campo ausente não é
   `false`). Bia trancada é `ERR_PROVISIONAMENTO_TRANCADA`
   — afirmar, nunca presumir (a lição do GtS).
9. **Afirmações públicas**: WebFinger, ator (com
   `publicKey`) e outbox da bia sob esperas nomeadas, com
   as sondas imprimindo o observado antes de morrer.
10. **A federação afirmada no contexto conjunto** (quando
    o runner passa a CA do par): o Misskey **não tem**
    diagnóstico de federação do produto (o risco R2 —
    não há equivalente ao `app:federation` do Pixelfed).
    A afirmação se faz pela superfície comum: **antes**
    dela, a colheita conjunta entrega a raiz deste
    harness à loja do par (o molde do #106: derivar o par
    da posição canônica da CA extra, anexar pela 2ª linha
    do PEM se ausente, reiniciar o daemon do par e
    esperar o boot dele — mortes
    `ERR_PROVISIONAMENTO_CONFIANCA`); **depois**, a
    resolução da alice pelo caminho do driver
    (`users/show` com `host: probe.local`, com o token da
    bia): a alice resolvida é a federação de saída
    exercitada de ponta a ponta (DNS, TLS com a CA da
    bancada, WebFinger, ator). Falha — inclusive o erro
    nomeado do produto, `FAILED_TO_RESOLVE_REMOTE_USER` —
    imprime o diagnóstico e morre
    `ERR_PROVISIONAMENTO_FEDERACAO`. Fora do contexto
    conjunto, a afirmação não roda: o SUT sozinho não
    federa com ninguém.

Fragilidade nomeada: se um token do `.env` morrer com a
conta já existente, **não há superfície oficial de
recuperação** — a raiz não lê o token de outra conta, e o
`admin/accounts/create` sobre conta existente é erro.
Nesse caso o provisionamento morre nomeado
(`ERR_PROVISIONAMENTO_TOKEN`), sem improviso (tinker,
SQL): a saída é derrubar os volumes e provisionar do zero,
como em qualquer rodada nova.

## Driver (`drivers/misskey/driver.sh`)

Na interface única do contrato do #4:

**O driver declara as 13 operações** — o mapa mediu
superfície real para todas, como no archelon e no Mastodon.
A API do produto é uniforme: `POST /api/<endpoint>` com
corpo JSON e o **token no corpo** (campo `i`) — sem header
de autorização, sem dança OAuth: o token nativo do
provisionamento é o transporte inteiro.

As divergências de forma, medidas no mapa, entram como
medidas:

- **Curtir é reagir**: não há endpoint de like. `curtir`
  é `notes/reactions/create` com a reação `❤️`, e a
  contagem de `curtidas` é a **soma dos valores do mapa
  `reactions`** do note (`notes/show`) — o produto não
  tem contador de like; somar o mapa é a leitura que a
  superfície oferece. A idempotência vem do `myReaction`
  do próprio note: reagir de novo sobre a mesma reação é
  no-op afirmado, não erro presumido.
- **Mídia com o alt no arquivo**: o upload é
  `drive/files/create` (multipart: o token no campo `i`,
  o arquivo no campo `file`) e o **alt mora no campo
  `comment`** do arquivo — gravado por
  `drive/files/update` quando o create não o carrega. O
  post referencia por `fileIds`. Para este uso a mídia é
  síncrona (o arquivo responde com URL no create); espera
  nenhuma é presumida — se a rodada viva medir
  assincronia, ela volta nomeada, como no #64.
- **Resolução remota pelo `users/show` com `host`**: a
  busca local não é a superfície de resolução desta API.
  `seguir` resolve a conta do par por
  `users/show {username, host}` — que dispara a
  descoberta federada — e segue por `following/create`.
  O erro de resolução do produto é nomeado:
  `FAILED_TO_RESOLVE_REMOTE_USER` (no corpo, em
  `.error.code`).
- **CW é campo nativo**: `notes/create` aceita `cw`
  junto do `text` — sem o truque do `sensitive` que o
  Pixelfed exige. Post de topo em texto puro é pleno
  (o anti-Pixelfed): P1, P2 e P4 têm superfície de topo;
  reply é `replyId`; boost é `notes/create` com
  `renoteId`; apagar é `notes/delete` (apagar de novo
  responde o erro nomeado `NO_SUCH_NOTE`, que o driver
  trata como o já-apagado do contrato).
- **`recebeu?`**: por item de corpus, a timeline home
  (`notes/timeline`) filtrada pelo autor do par e pelo
  conteúdo normalizado — com o corte local de bloqueio
  do molde dos outros drivers; por referência (URL), a
  resolução do objeto por `ap/show {uri}` e o `notes/show`
  do id resolvido. A referência que um note local expõe
  é o seu `uri` quando o produto o traz; sem `uri`, a
  forma `https://tested.local/notes/<id>` — a URL que o
  próprio produto serve como endereço da nota.
- **`seguidoras`/`seguindo`**: das listas
  (`users/followers`/`users/following`), com os handles
  montados de `username` + `host` (conta local, sem
  `host`, ganha o domínio da própria instância).
- **`reposts`**: o `renoteCount` do note.
  **`sumiu?`**: `notes/show` respondendo `NO_SUCH_NOTE`
  é o sumiço. **`bloquear`**: `blocking/create`, com o
  registro local do molde dos outros drivers.

Os erros do driver leem o **código nomeado do produto**
(`.error.code` do corpo JSON) além do status HTTP: é ele
que distingue o `NO_SUCH_NOTE` do erro genérico, e o
`FAILED_TO_RESOLVE_REMOTE_USER` da falha de rede.

Duas trilhas do #10 ficam **fora** deste driver por
desenho: quote post (T-QUOTE) e reação com emoji
customizado (T-REA) — a coreografia usa a reação ❤️ e o
renote puro; as trilhas têm tickets próprios na matriz.

## Riscos nomeados do mapa (medidos ou a medir na rodada viva)

- **R1 — federação desligada de nascença**: tratada no
  provisionamento (o passo 6 acima): ligar, ler de volta,
  morrer nomeado fora de `'all'`.
- **R2 — sem diagnóstico de federação do produto**: a
  afirmação do contexto conjunto se faz pela superfície
  comum (a resolução da alice), não por comando do
  produto. Se a resolução falhar, o diagnóstico impresso
  é o erro do `users/show` — menos rico que o
  `app:federation` do Pixelfed, e é o que a superfície
  oferece.
- **R3 — `trustProxy` atrás do Caddy**: o molde declara
  a lista explicitamente; a rodada viva mede se o salto
  Caddy→web se comporta (rate limit e IP de origem são os
  consumidores da chave).
- **R4 — como o par conta o EmojiReact**: o passo 6 da
  coreografia manda um Like e a bia responde com
  curtir=reagir; como o GoToSocial expõe a reação de
  volta é medição da rodada viva, não deste filho.
- **R5 — entrega assíncrona em processo único**: filas
  no mesmo processo do servidor; a latência sob os tetos
  declarados é desconhecido da rodada viva.
- **R6 — peso estimado**: os tetos somam 2816 MiB da
  estimativa do mapa (1,2–1,8 GiB); estouro medido volta
  como decisão da Lumen.
- **R7 — a frase antiga do corpo do #9**: decidida no
  próprio #9 (Misskey como SUT contra o GtS fixo); este
  documento a registra como superada.

## Provas offline (sem contêiner)

- `tests/misskey.sh` — a certificação do contrato do #4
  (suíte `drivers/contrato/suite.sh`) nas três combinações
  do molde: falso×misskey, misskey×falso, misskey×misskey,
  contra `tests/stubs/misskey-curl.sh`.
- `tests/misskey-driver.sh` — o driver contra o stub: a
  declaração exata das 13 operações, a resolução pelo
  `users/show` com `host`, o curtir como reação ❤️ e a
  contagem pela soma do mapa, a mídia com o alt no
  `comment`, o CW nativo, o vocabulário de erros nomeados
  do produto, o sem-URL nomeado do contrato.
- `tests/provisionar-misskey.sh` — o provisionamento
  contra os stubs de docker e de curl: ordem estrutural,
  preflights nomeados, pinos como dado, tetos somados na
  classe pesada, a **guarda do R1** (o mundo com o
  update-meta que não cola: a leitura de volta pega e a
  morte é nomeada), a conta trancada morrendo nomeada, os
  segredos fora de arquivo versionado, a idempotência, a
  colheita conjunta e a afirmação pela resolução no
  contexto conjunto (e a ausência dela fora dele).
- O stub `tests/stubs/misskey-curl.sh` reproduz a
  semântica **medida**: a API POST-JSON com o token no
  corpo, a federação que nasce `'none'` na `meta`, o
  token devolvido uma vez no `admin/accounts/create`, o
  `users/show` que resolve e marca conhecida, o mapa de
  reações como soma das curtidas, o `NO_SUCH_NOTE`
  nomeado. O stub do docker ganha o ramo do serviço
  `web` deste harness (as migrações são do boot da
  imagem: nenhum one-off é chamado).
- `tests/runner.sh` (configurações 17–19, ticket
  #113) — a seleção do SUT no executor: a coreografia
  inteira sobre os stubs com o placar declarado
  11/0/0, o provisionamento real conjunto (a fiação
  da CA, os logs antes da derrubada, o pacote sem o
  token nem os segredos da instância) e os tetos da
  classe pesada afirmados no orçamento do runner,
  com os pinos dos dois lados da fronteira de RAM.

## Executor (`runner/rodada.sh`, ticket #113)

A rodada GoToSocial × Misskey é a mesma coreografia
das outras, com o SUT selecionado pelo ambiente — a
forma integrada é:

```sh
E2E_SUT=misskey E2E_RUN_ID=<id-da-rodada> \
  runner/rodada.sh
```

- `E2E_SUT=misskey` escolhe o SUT; sem a variável, o
  padrão é `trama` e o comportamento é **idêntico**
  ao da rodada inaugural — a seleção não muda nada
  dos caminhos do Trama, do archelon, do Mastodon e
  do Pixelfed (as configurações antigas da suíte do
  runner provam). Valor desconhecido morre nomeado
  (`ERR_BANCADA_CONFIG`) nas pré-checagens, antes de
  subir qualquer contêiner.
- O que a seleção troca, e só isso: o diretório do
  harness do SUT (`E2E_MISSKEY_DIRETORIO`), o
  provisionamento chamado (o deste harness, com a
  âncora `E2E_MISSKEY_DRIVER` e a CA do GoToSocial
  como extra do bundle), o wrapper `drv-b` do pacote
  (prefixo `E2E_MISSKEY_*`, token resolvido do `.env`
  do harness na invocação — a tranca do #37), as
  chaves da varredura de segredo do pacote (o token
  da bia, o token da raiz e os segredos da instância
  que o provisionamento gera no `.env` — a senha do
  Postgres e o `setupPassword`; as senhas das contas
  nunca pousam em arquivo, então não há o que varrer
  delas), o nome do log do SUT no pacote
  (`misskey.log`), a ordem da derrubada (o SUT antes
  do GoToSocial, a régua do #41) e o nome/versão do
  SUT em `rodada.json` e na linha da tabela (padrão:
  `Misskey` e a linha pinada lida do
  `.env`/`env.example` do harness — a 2026.12.0;
  `E2E_SUT_NOME`/`E2E_SUT_VERSAO` continuam vencendo
  quando passados).
- **Os tetos da classe pesada entram no orçamento
  do runner pra esta configuração**: o teto do
  conjunto que a pré-checagem afirma
  (`ERR_BANCADA_SEM_JANELA` abaixo de teto + 1 GiB
  de reserva) é **3072 MiB** com o Misskey
  selecionado — não os 1024 MiB dos SUTs leves. A
  soma dos três serviços do produto (2816 MiB /
  1,75 CPU, a tabela da seção «Tetos e janela») cabe
  nesse teto e não cabe no envelope antigo, e a
  suíte do runner o afirma como dado: a soma lida do
  compose versionado, o teto que o runner aplica a
  esta configuração e a janela de boot do
  provisionamento (600s, em minutos — não os 180s
  da lib) são verificações nomeadas, não folga
  silenciosa. `E2E_TETO_CONJUNTO_MB` continua
  vencendo quando passado.
- A fiação conjunta tem a forma deste SUT: a
  entrega da confiança ao par acontece **dentro** do
  provisionamento do Misskey, antes da afirmação de
  federação (a `entrega_confianca_ao_par` do filho
  A, molde do #106: a raiz deste harness anexada à
  loja do GoToSocial, com o restart e a espera do
  boot do par pagos por quem reinicia) — a colheita
  do runner, que roda depois, encontra a raiz já no
  bundle e é no-op pra este SUT, como pro Pixelfed.
- **A régua declarada da rodada é o placar cheio**:
  o driver do Misskey declara as 13 operações do
  contrato (o mapa do #9 mediu superfície real pra
  todas, como no archelon e no Mastodon), então a
  coreografia inteira é executável e o veredito
  honesto esperado da configuração offline (drivers
  reais sobre os stubs) é **11 passam / 0 falham /
  0 não suportados** — nenhum passo nasce «não
  suportado» nesta configuração, e nenhum é forçado
  por fora do portão do contrato. Quem decide é a
  suíte (`tests/runner.sh`, configurações do
  Misskey), e a rodada viva é quem confirma contra
  os softwares de verdade — nela, os desconhecidos
  nomeados da seção «Riscos» (como o GtS conta o
  EmojiReact do passo 6, R4) se medem.

## A rodada viva (fechada na tentativa 6)

A rodada viva GoToSocial × Misskey rodou no
veículo tulipa-infra#524, contra a régua
declarada acima (11/0/0), em seis tentativas:
quatro abortos de provisionamento em camadas
sucessivas — cada um virou correção do
instrumento com guarda, nunca defeito do
Misskey —, um aborto por falha transitória de
rede e uma rodada em 10/1/0, até o placar
cheio. Os registros de cada tentativa moram
no ticket-pai (e2e#9), e os pacotes estão
arquivados nele.

A **tentativa 1** (main `b006dba`, run
`misskey-2026120-gts-inaugural`, 49,6s, placar
0/0/0) abortou no provisionamento sem subir
nenhum contêiner do Misskey: o preflight
rodava `compose config -q` **antes** da etapa
que gera o `.config/docker.env`, e o compose
referencia esse arquivo como `env_file` —
"env file not found". Defeito de ordenação do
script de provisionamento do harness; a suíte
do filho A não o pegou porque o mundo do stub
não reproduzia a dependência real do
`compose config` no arquivo de env ainda não
gerado. A correção é o ticket **#116** (a
validação do compose virou o passo 2b do
provisionamento, depois da geração — a seção
«Provisionamento» acima). Pacote parcial do
abort (a instrumentação do #104) no #9,
asset 58.

A **tentativa 2** (main `e61c4a0`, run
`misskey-2026120-gts-t2`, 76s, placar 0/0/0)
provou a correção do #116 inteira —
preflight, compose validado, `.config/docker.env`
e `default.yml` gerados, Caddy de pé e CA
extraída, o GtS verde — e abortou uma camada
abaixo: o serviço `db` (`postgres:18-alpine`)
saiu com código 1, porque o compose montava o
volume do banco em `/var/lib/postgresql/data`
e nas imagens Postgres 18+ o ponto de
montagem dos dados mudou pra
`/var/lib/postgresql` — o entrypoint aborta
antes de inicializar o banco. Defeito do
compose do harness (o mapa pinou o Postgres
18 sem registrar a mudança do ponto). A
correção é o ticket **#118** (o volume montado
no ponto novo e a classe guardada na suíte: o
ponto afirmado contra a major pinada da
imagem). Pacote do abort no #9, asset 60.

A **tentativa 3** (main `099687b`, run
`misskey-2026120-gts-t3`, 834,5s, placar
0/0/0) provou a correção do #118 ao vivo —
`db` e `redis` Healthy com o volume em
`/var/lib/postgresql`, o GtS inteiro — e
abortou no boot do `web`: `EACCES: permission
denied, open '/misskey/.config/default.yml'`
na migration. O provisionamento criava o
`default.yml` com **modo 600** (dono
`lumen:lumen`), montado `:ro` em
`/misskey/.config`, e o processo não-root do
contêiner não o lia: a porta 3000 nunca abriu
e o boot morreu no timeout de 600s
(`ERR_ESPERA_MISSKEY_BOOT`). Defeito do
provisionador (a permissão do artefato
gerado). A correção é o ticket **#120** (o
arquivo gerado nasce legível pelo usuário do
contêiner e a classe fica guardada na suíte:
o modo dos artefatos gerados montados em
contêiner). Pacote do abort no #9, asset 62.

A **tentativa 4** (main `9704400`, run
`misskey-2026120-gts-t4`, 13s, placar 0/0/0)
nem chegou ao SUT: o provisionamento da
contraparte fixa morreu no `docker compose
up`, com o pull da imagem do GoToSocial
falhando em `net/http: TLS handshake timeout`
baixando blob de
`production.cloudfront.docker.com` — **erro
transiente de rede**, sem defeito do harness
nem da correção do #120 (que seguiu provada
por suíte, ainda não exercitada ao vivo). A
rodada foi redespachada sem mudança nenhuma.
Pacote do abort no #9, asset 64.

A **tentativa 5** (main `9704400`, run
`misskey-2026120-gts-t5`, 5m7s) **rodou**:
**10 passam / 1 falha / 0 não suportados** —
os passos 0–8 e 10, com a federação de
conteúdo inteira provada ao vivo (a rede
selada, o P1 dos dois lados, os follows nos
dois sentidos, a curtida-reação, a reply, o
boost contando, o delete sumindo dos dois
lados, a derrubada limpa) e as correções dos
#116, #118 e #120 exercitadas na mesma
corrida. A única falha foi o **passo 9 na
pré-condição**: o upload da mídia
(`/api/drive/files/create`) devolveu HTTP 500
com `EACCES: permission denied, copyfile …
-> '/misskey/files/…'` dentro do contêiner
`web` (`InternalStorageService.saveFromPath`)
— o volume `/misskey/files` não era gravável
pelo processo do contêiner, a mesma família
do #120 agora no volume de arquivos: o P3 nem
pôde ser postado, e o passo mediu a
permissão, não o bloqueio. A correção é o
ticket **#122** (o dono/modo do volume de
arquivos acertado no provisionamento, com o
passo `prepara`, e a guarda da classe).
Pacote da rodada no #9, asset 66.

A **tentativa 6** (main `0af1ab1`, run
`misskey-2026120-gts-t6`, 3m12s,
09:48:53–09:52:05 -03:00) fechou a rodada:
**RODADA: SEM FALHAS** — exit 0, **11 passam /
0 falham / 0 não suportados**, o placar cheio
da régua declarada, sem nenhum desvio. A
conversa fluiu rápida (a bia consta das
seguidoras da alice em 2s; a alice, das da
bia, em 4s — os tempos do `passos.jsonl` do
pacote) e o passo 9 valeu inteiro: o upload
funcionou com o passo `prepara` do #122 e o
P3 da conta bloqueada não chegou ao test
server dentro do timeout curto (30s) — o
bloqueio vale ao vivo. As quatro correções da
saga (#116, #118, #120, #122) foram
exercitadas e provadas na mesma corrida. O
pacote da rodada está arquivado no #9
(asset 68, SHA-256
`24c937fbd3727f3723ebc9bc95936caf29954d685147a82517312d119f5841db`),
conferido na baixa, com a varredura de
segredos limpa — a varredura do fechamento
morre nomeada (`ERR_PACOTE_SEGREDO`) se acha
segredo no pacote, e a rodada saiu com
exit 0. A linha desta rodada na tabela de
interoperabilidade foi gravada dos dados do
pacote no ciclo do ticket #124, no molde dos
#47/#66/#79/#110. Com ela, a rodada viva
GtS × Misskey 2026.12.0 está executada,
medida e registrada — e o ticket-pai (e2e#9)
fecha com o merge deste registro.
