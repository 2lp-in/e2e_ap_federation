# Lemmy: a federação de comunidades como tested server (tickets #126 e #130)

O Lemmy é o sexto software sob teste (SUT) da bancada: o
agregador de links e fórum federado, escrito em Rust, pinado
na **0.19.22** (a estável corrente da linha 0.19.x, publicada
em 2026-12-08; a 1.0.0 está em beta, com API nova — o pino é
decisão da Lumen, registrada no #126: a bancada mede a versão
que o mundo roda). Este ticket (#130, filho A do #126) entrega
o harness (`servidores/lemmy/`) e o driver
(`drivers/lemmy/driver.sh`) na interface única do contrato do
#4, com as provas offline contra stubs que reproduzem a
superfície **medida** no mapa do #126 (comentário 30361
daquele ticket: documentação oficial, fonte da linha pinada,
compose oficial e registro das imagens — conferida de novo na
abertura deste ciclo, com duas correções ao mapa registradas
em «Conferido na fonte da tag» abaixo).

A integração com o runner é o filho B (#131, entregue: a
seção «Executor» abaixo), o cenário específico do Lemmy é o
filho C (#132, entregue: a seção «A coreografia do Lemmy»
abaixo), e a rodada viva é a pendência seguinte aos dois
filhos. A decisão de régua da Lumen está registrada
no #126: a coreografia **padrão** roda como ela é — e trava
nomeado onde o desenho do produto não a modela —, e o cenário
**específico** deste SUT (a trilha T-LEMMY do filho B, na
gramática das trilhas do #10) é desenhado sobre a superfície
que ele tem, pra passar inteiro. Este filho entrega a
superfície e a declaração honestas das duas linhas: o driver
declara 8 das 13 operações, e as 5 fora respondem nomeadas.

## O software, como ele é

- **A comunidade é o centro**: no Lemmy quase nada acontece
  fora de uma **comunidade** (ator `Group`, federação de grupo
  na forma da FEP-1b12). Post é `Page` com **título
  obrigatório**, comentário é `Note`, voto é `Like`/`Dislike`,
  e quem distribui tudo pros seguidores é a comunidade, via
  `Announce`. Não existe post avulso de usuária, seguir
  usuária, nem boost de usuária — o mapa inteiro é a
  consequência disso, e a declaração do driver também.
- **Processo único de API e federação**: o backend Rust
  (`dessalines/lemmy`, porta **8536**) serve a API, o
  WebFinger, os atores e a federação, e roda as tarefas de
  entrega em fila no mesmo processo. O **pictrs**
  (`asonix/pictrs`) hospeda as imagens, atrás do próprio
  backend (a rota `/pictrs/` é dele). O **Postgres** guarda o
  estado.
- **A composição oficial tem seis serviços** (proxy nginx,
  backend, UI, pictrs, Postgres, postfix). Na bancada o
  conjunto encolhe por desenho, como nos outros SUTs:
  **backend + Postgres + pictrs** são o SUT de fato (toda a
  superfície do driver é API do backend); a UI é peso morto
  pra rodada (nenhum driver desta bancada usa UI — e a UI do
  Lemmy **não** faz proxy da API); o postfix não tem função
  aqui; o papel do proxy é do Caddy do harness.
- **A config é um arquivo**: `config.hjson` (hjson), montado
  em `/config/config.hjson` — a forma do compose oficial. O
  bloco `setup` dele é lido **só na primeira subida**, com o
  banco vazio, e cria o site e a conta admin: sem wizard, sem
  formulário — o anti-caso do wizard do Misskey, resolvido
  por arquivo.
- **Migrações na subida**: o backend migra o banco no boot,
  antes de servir — não há one-off de init neste harness; o
  que o provisionamento afirma é o boot servindo (o
  `GET /api/v3/site` respondendo), não a migração presumida.
- **Conta "aberta" não é um conceito deste produto**: a
  `Person` do Lemmy nem publica coleção de seguidores (o
  documento do ator não tem o campo), e não há
  seguir-com-aprovação pra usuárias. Quem segue a
  **comunidade** é aceito automaticamente por desenho
  (Accept/Follow automático). A afirmação análoga à "conta
  aberta" dos outros SUTs é a do registro aberto (§
  Provisionamento) mais os atores servidos.

## Conferido na fonte da tag (0.19.22, na abertura deste ciclo)

O mapa do #126 mediu a superfície sobre a documentação
oficial e a fonte; na abertura deste ciclo, os pontos que o
desenho deste filho consome foram conferidos de novo, na
fonte da tag pinada — e **dois pontos do mapa não
conferiram**. A fonte manda, e as correções ficam nomeadas
aqui e no desenho que as consome:

- **`config/defaults.hjson` e `crates/utils/src/settings/structs.rs`**:
  o bloco `setup` tem **só quatro campos**
  (`admin_username`, `admin_password` — 10 a 60 caracteres —,
  `site_name` — até 20 caracteres — e `admin_email`
  opcional), com `deny_unknown_fields` na struct. O mapa
  falava em declarar `open_registration: true` no bloco
  `setup`: **esse campo não existe na 0.19.22** — declará-lo
  quebraria a config na leitura. A correção do modo de
  registro é pela **API de administração** (o `EditSite`
  abaixo), com leitura de volta — a alternativa que o próprio
  mapa registrava ("ou, equivalentemente, corrige depois via
  admin"). É a forma que o provisionamento usa.
- **`structs.rs`, de novo**: a config **não tem chave de
  federação** — o bloco `federation` do arquivo é só o do
  worker (`concurrent_sends_per_instance`). O liga/desliga da
  federação é **estado do site**: `LocalSite.federation_enabled`
  (`crates/db_schema/src/source/local_site.rs`), editável
  pelo admin. As listas de instâncias permitidas/bloqueadas
  também são do site, não do arquivo. Segunda correção ao
  mapa — a chave nasce contra a bancada do mesmo jeito (o
  R1), mas a alavanca é a API de admin, não o `config.hjson`.
  (E a alavanca tem método: a edição é o `PUT /api/v3/site`;
  o `POST` da mesma rota é o CreateSite — medido na
  tentativa 1 da rodada viva e corrigido no ticket #136,
  § «A correção da chamada do site».)
- **`local_site.rs`**: o `LocalSite` carrega, legíveis de uma
  vez, `registration_mode` (enum `Open`/`Closed`/
  `RequireApplication`), `federation_enabled`,
  `captcha_enabled`, `require_email_verification`,
  `private_instance` e `community_creation_admin_only` — e o
  `GET /api/v3/site` os devolve em `site_view.local_site`. É
  a superfície única de afirmação das chaves do R1: o
  provisionamento corrige pelo `POST /api/v3/site`
  (`EditSite`, que tem `federation_enabled`,
  `registration_mode` e `captcha_enabled`) e **lê de volta**
  pelo GET.
- **`crates/api_common/src/person.rs`**: `Register`
  `{username, password, password_verify, email?, captcha_uuid?,
  captcha_answer?, honeypot?, answer?}` devolve
  `LoginResponse` — com o modo em `RequireApplication`, o
  `jwt` volta **nulo** e `registration_created: true`: o
  registro em si denuncia o modo errado, sem ambiguidade.
  `Login` `{username_or_email, password}` devolve o JWT, que
  vai nas chamadas como `Authorization: Bearer` (a forma que
  a linha 0.19.22 aceita). `BlockPerson` é `{person_id, block}`.
- **`community.rs`, `post.rs`, `comment.rs`, `site.rs`** (as
  formas que o driver fala): `CreateCommunity {name, title, …}`
  e `GetCommunity {name}` (a leitura por nome, com
  `community_view.community.posting_restricted_to_mods`);
  `CreatePost {name, community_id, url?, body?, alt_text?,
  nsfw?, …}` — o `alt_text` **existe** na struct, "an optional
  alt_text, usable for image posts"; `CreateComment {content,
  post_id, parent_id?}`; os votos são `CreatePostLike
  {post_id, score}` e `CreateCommentLike {comment_id, score}`,
  com score em −1/0/1; as deleções são `DeletePost
  {post_id, deleted}` e `DeleteComment {comment_id, deleted}`;
  as listagens `GetPosts`/`GetComments` aceitam
  `community_id`; e a resolução de objeto é
  `ResolveObject {q}` → `{post?, comment?, community?,
  person?}`. As contagens moram nos `counts` das views:
  `PostView.counts` e `CommentView.counts` trazem `upvotes`,
  `downvotes` e `score` como campos distintos.
- **O compose oficial** (`lemmy-docs/assets/docker-compose.yml`):
  o pictrs é `asonix/pictrs:0.5.25`, com `user: 991:991`,
  volume em `/mnt` e a chave em `PICTRS__SERVER__API_KEY`;
  o Postgres é `pgautoupgrade/pgautoupgrade:19-alpine`, com o
  volume em **`/var/lib/postgresql`** (a forma nova medida no
  ticket #118) e `shm_size: 1g` (teto de memória
  compartilhada, não consumo); o backend monta
  `./lemmy.hjson:/config/config.hjson`.
- **`crates/routes/src/images.rs`**: o upload de imagem
  (`POST /api/v3/image/upload`, multipart) é um proxy pro
  pictrs que exige login e devolve a resposta dele —
  `{files: [{file, delete_token}], msg}`; a URL pública da
  imagem é a rota `/pictrs/image/<file>`, servida pelo
  próprio backend. A chave do pictrs (a `api_key` da config)
  é exigida pras deleções de imagem e casa com a do serviço.
- **Os erros da API são nomeados na string `error`** do corpo
  (`{"error": "couldnt_find_person"}` e família): são os
  nomes que o driver carrega nas mensagens dele —
  `couldnt_find_person`, `couldnt_find_object`,
  `couldnt_find_community`, `couldnt_find_post`.

## Pinos (versão + digest, conferidos no registro)

| Imagem | Pino |
| --- | --- |
| `dessalines/lemmy` | `0.19.22@sha256:313babf09eff312200e5e21db77a80e090adacb9a34cbb478b53fff558f95716` |
| `asonix/pictrs` | `0.5.25@sha256:6c64d7d282b67931716861b92bce48392791b57b571f5b7bbe132a10b4f0c39e` |
| `pgautoupgrade/pgautoupgrade` | `19-alpine@sha256:830a3a68b44ea68ed62cf4410a1dfee3f52e24367e57ca5cfe089a0dcfe5e3bf` |
| `caddy` | molde da casa (`caddy:2.11.9-alpine`, digest no compose) |
| sonda | molde da casa (`curlimages/curl`, digest no compose) |

Os digests foram conferidos no registro (Docker Hub) em
2026-12-28; o do backend bate com o pino medido no mapa do
#126. A tag do Postgres é a linha do compose oficial
(`19-alpine` — tag móvel por natureza; quem pina é o digest,
como em todo harness da bancada). O provisionamento confere
em preflight que o compose carrega exatamente o pino do
`.env` (a guarda do #39: pino é dado, não texto solto).

## Tetos e janela

O Lemmy é o **mais leve dos SUTs pesados até aqui** (o mapa
estima ~0,5–1,0 GiB da composição em repouso, com ~150 MB
citados pela documentação oficial pro backend): fica na
fronteira do envelope leve e cabe no pesado com folga. Os
tetos declarados são da **classe pesada** (teto da rodada de
3072 MiB / 2 CPU) — teto é teto, não consumo, e encolher
teto pra caber em envelope menor seria otimização sem
medição (o risco R6: os tetos saem da literatura; a primeira
subida viva mede, e estouro medido volta como decisão):

| Serviço | Memória | CPU |
| --- | --- | --- |
| lemmy (backend) | 1024 MiB | 1.00 |
| db (Postgres 19) | 512 MiB | 0.50 |
| pictrs | 256 MiB | 0.25 |
| **soma** | **1792 MiB** | **1.75** |

Caddy (128 MiB) e sonda (64 MiB) são o molde compartilhado,
fora da soma — como nos outros harnesses. A soma é afirmada
na suíte de provisionamento. A janela de boot é a dos SUTs
pesados (`E2E_TIMEOUT_BOOT` com padrão 600 neste harness):
a primeira subida roda as migrações do banco, e a espera
nomeada é quem diz.

## Harness (`servidores/lemmy/`)

`compose.yaml`, `Caddyfile`, `env.example`,
`config.hjson.molde` e `provisionar.sh`, no molde dos outros
harnesses:

- Rede selada da bancada como **externa** (dona: o harness
  do GoToSocial), subnet canônica `45.148.10.0/24` (a faixa
  global do #84/#86 — aqui ela é inócua, ver a nota da guarda
  abaixo); rede interna própria (`lemmy-interna`,
  `internal: true`) só para db/pictrs e o salto Caddy→backend.
  Nenhuma porta publicada.
- **A guarda de federação deste produto julga o NOME, não o
  IP resolvido** (medida na fonte pelo mapa, a guarda
  `check_is_apub_id_valid` do crate `apub`): recusa host
  `localhost`/IP literal e casa esquema+domínio com a config.
  Como a bancada federa por **nomes** sobre HTTPS, a guarda
  passa por construção — a renumeração é inócua aqui, e
  nenhuma lista de instâncias é declarada: listas vazias =
  federação aberta entre os dois lados da rede selada, que é
  o que a rodada quer.
- A **CA da bancada entra no backend** pelo `SSL_CERT_FILE`
  apontando pro bundle conjunto em `.bancada/` — o canal da
  loja do sistema, que é a forma que a pilha TLS em Rust lê
  (o mapa mediu o backend como reqwest sobre a loja do
  sistema). Nenhuma verificação é relaxada em lado nenhum: a
  confiança se estabelece nomeando a CA certa. Se a pilha da
  imagem pinada não ler a loja por esse canal, a rodada viva
  mede e o desenho volta nomeado — é o risco R9 deste filho.
- O Caddy termina o TLS de `tested.local` e faz proxy pro
  backend em `:8536` (o backend serve HTTP puro por dentro;
  o esquema e o domínio que ele anuncia vêm da **config** —
  `hostname: tested.local` + `tls_enabled: true` —, não de
  cabeçalho de proxy: config divergente do domínio servido
  recusa tudo, dos dois lados — o risco R8 do mapa, casado
  por construção).
- Volumes nomeados: `dados-banco` (o Postgres) e
  `arquivos-pictrs` (o pictrs, em `/mnt`).
- O **ponto de montagem do volume do Postgres é função da
  major pinada da imagem** (a classe do ticket #118): o
  `pgautoupgrade` é a imagem do Postgres na forma nova — da
  18 em diante os dados moram sob `/var/lib/postgresql`
  (o `PGDATA` em `/var/lib/postgresql/<major>/data`), e o
  compose oficial monta o pai. A suíte de provisionamento
  afirma o ponto contra a major lida do próprio compose —
  pino e ponto leem da mesma fonte.
- A **gravação em volume nomeado** é a classe do ticket
  #122, e aqui ela mora no **pictrs**: o volume
  `arquivos-pictrs` nasce do daemon como root:root, e o
  processo do pictrs é o `991:991` da forma oficial, sem
  entrypoint como root que acerte o volume — a primeira
  escrita em `/mnt` morreria EACCES. A preparação é a forma
  da bancada pra esta classe — o one-off **`prepara`** (o
  molde do archelon, ticket #49): serviço fora do `up`
  (profile próprio), imagem utilitária pinada da casa,
  `chown 991:991 /mnt`, rodado pelo provisionamento via
  `compose run` **antes** de a composição subir. O backend
  não tem montagem gravável (as dele são `:ro`), e o volume
  do banco é de imagem cujo entrypoint roda como root e
  prepara o próprio diretório — a varredura da classe está
  no desenho da suíte: todo caminho montado sem `:ro` nos
  serviços do produto tem o preparo correspondente
  declarado, e a corrida do preparo precede o `up`.
- A config gerada (`.config/config.hjson`) e os env_files
  (`.config/docker.env` do Postgres, `.config/pictrs.env`
  do pictrs) nascem do provisionamento, fora de
  versionamento, dos moldes versionados. O **modo segue a
  régua do ticket #120**: o `config.hjson` é **montado**
  `:ro` no backend e lido pelo processo dele, de outro dono
  (uid 1000) — nasce **644**, legível por outro dono (ele
  carrega os segredos do próprio contêiner: a senha do banco
  já vai ao `db` pelo env, e a senha do admin é o segredo de
  setup do próprio backend); o diretório `.config` fica em
  755. Os env_files **não** são montados (o compose os lê no
  host) — seguem **600**, como o `.env` do harness. A
  assimetria é o desenho.

## Provisionamento (`servidores/lemmy/provisionar.sh`)

Determinístico, sem UI e sem passo manual, na ordem do
molde — cada passo que depende de artefato gerado roda
depois da geração dele (a classe do ticket #116), e cada
fato que o produto deixa ler é **lido de volta**, nunca
presumido:

1. **Preflight nomeado, antes de qualquer contêiner**: os
   pinos (a versão em forma X.Y.Z e os três digests em 64
   hex) e a presença deles, literais, no compose (a guarda
   do #39); a rede declarada no compose é a canônica da
   bancada e ela existe (o dono já subiu — sem o outro lado,
   SUT não federa com ninguém); o molde da config está no
   diretório.
2. **Os segredos da instância, gerados no host**: a senha do
   Postgres, a senha do admin (24 hex — dentro da faixa de
   10–60 do produto) e a chave do pictrs, gravados no `.env`
   (600) e reaproveitados entre corridas (segredo regenerado
   invalidaria a instância viva). As senhas das **contas**
   não se persistem: a do admin mora no `.env` como segredo
   da instância (é ela que o login de cada corrida usa — o
   produto não tem token de admin separável da conta); a da
   bia é gerada na corrida do registro, serve à chamada e é
   **descartada** — a conta governa pelo JWT, que pousa no
   `.env`.
3. **A config gerada** do molde, com os três marcadores
   substituídos (marcador sobrando é morte nomeada —
   config pela metade não sobe), nos modos da régua do
   #120 (acima); e o **passo 2b**: a validação do compose,
   que resolve os env_files gerados neste passo — depois da
   geração, nunca antes (ticket #116).
4. **Caddy, CA e o wrapper da sonda**, no molde da casa: a
   raiz extraída sob a espera nomeada `LEMMY_CA`, o bundle
   conjunto com a raiz do par quando o runner a passa, e o
   wrapper em paridade de forma com os outros harnesses.
5. **O preparo do volume do pictrs** (a classe do #122,
   acima): a corrida do `prepara` antes do `up`.
6. **A composição inteira e o boot afirmado**: o boot é o
   `GET /api/v3/site` respondendo 200 pela sonda (a espera
   `LEMMY_BOOT`) — servir é ter migrado e ter lido a config,
   incluindo o bloco `setup` da primeira subida.
7. **O admin, pelo login**: `POST /api/v3/user/login` com a
   senha do `.env` devolve o JWT do admin (por corrida, não
   persistido). Login recusado é morte nomeada: o admin não
   nasceu do setup.
8. **As chaves do R1 — corrigidas e LIDAS DE VOLTA**
   (a guarda central deste harness, na forma corrigida da
   fonte): o site nasce com `federation_enabled == false` e
   `registration_mode == RequireApplication` — esquecer
   qualquer uma nasce como rodada muda ou bia presa em fila
   de aprovação, sem erro óbvio. O provisionamento corrige
   as duas pelo `POST /api/v3/site` do admin
   (`federation_enabled: true`, `registration_mode: "Open"`)
   e **lê de volta** pelo `GET /api/v3/site`: federação fora
   de `true` é `ERR_PROVISIONAMENTO_FEDERACAO`; modo fora de
   `Open`, verificação de e-mail ligada ou captcha ligado
   (os outros dois muros do registro sem UI) é
   `ERR_PROVISIONAMENTO_REGISTRO`. Corrigir sem ler de volta
   é presumir — a classe de defeito que esta bancada mais
   paga. (A forma da chamada de correção é a do § «A
   correção da chamada do site»: o EditSite é o
   `PUT /api/v3/site` com o objeto completo do formulário
   projetado do site lido — o `POST` desta rota é o
   CreateSite. Correção do ticket #136.) **A terceira
   chave** (correção do ticket #141, § «A correção da
   assinatura do fetch»): `federation_signed_fetch` também
   nasce `false` — e sem ela o fetch de resolução sai
   **sem assinatura** e morre no Authorized Fetch da
   contraparte (HTTP 401 medido na tentativa 4). Ela não
   é campo do EditSite nem chave de config nesta versão:
   o provisionamento a grava no estado persistido do
   site, no banco da própria composição, **reinicia o
   backend** (a config de federação nasce na partida) e
   a **lê de volta** pelo mesmo `GET /api/v3/site` —
   fora de `true`, `ERR_PROVISIONAMENTO_FEDERACAO`.
9. **A comunidade fixa da rodada**: `bancada@tested.local`,
   criada pelo admin (`POST /api/v3/community`) se a leitura
   por nome a não achar, e **lida de volta**: ela tem que
   existir com `posting_restricted_to_mods == false` (a bia
   posta nela como membro comum; comunidade restrita a
   moderadores é `ERR_PROVISIONAMENTO_COMUNIDADE`). A
   comunidade é configuração fixa do harness — como uma sala
   fixa —, não uma segunda usuária: as ações do driver
   seguem sendo da bia; é a comunidade que assina a
   distribuição do que ela faz.
10. **A bia, pelo registro público**: `POST /api/v3/user/register`
    devolve o JWT dela **na resposta** (o token sem dança
    deste produto — a forma mais simples das frentes até
    aqui). JWT nulo na resposta é o modo errado denunciado
    pelo próprio registro (`registration_created`) — morte
    `ERR_PROVISIONAMENTO_REGISTRO`, nunca um improviso. E a
    fragilidade é a do molde: **não há superfície oficial de
    recuperação** — JWT do `.env` morto com a conta já
    existente é `ERR_PROVISIONAMENTO_TOKEN` nomeado (a senha
    foi descartada por desenho); a saída é derrubar os
    volumes e provisionar do zero, como em qualquer rodada
    nova. Token válido no `.env` dispensa o registro (a
    segunda corrida é idempotente — a validade é afirmada
    pelo `my_user` do `/api/v3/site` com o próprio token).
11. **As superfícies públicas dos DOIS atores**: o WebFinger,
    o ator (com `publicKey`) e a outbox da **bia** (`Person`),
    e o WebFinger e o ator da **comunidade** (`Group`, com
    `publicKey`) — esperas nomeadas sobre a sonda, com o
    observado impresso (a régua do ticket #77).
12. **No contexto conjunto** (a CA do par presente): a
    **colheita conjunta antes da afirmação** (o molde do
    ticket #106 — a raiz deste harness entregue à loja do
    par, com restart e boot conjunto esperados, na posição
    canônica da fiação; forma inderivável é
    `ERR_PROVISIONAMENTO_CONFIANCA` antes de afirmar), e a
    **afirmação da federação de saída**: a resolução da
    alice pelo caminho do driver (o `resolve_object` com a
    URL do ator dela, com o JWT da bia), que exercita DNS,
    TLS com a CA da bancada, a busca do ator e a resposta —
    falha imprime o observado e morre
    `ERR_PROVISIONAMENTO_FEDERACAO`. Fora do conjunto, a
    afirmação não roda: SUT sozinho não federa com ninguém.

## Driver (`drivers/lemmy/driver.sh`)

O driver fala **REST JSON em `/api/v3/…`**, com o JWT da
usuária padrão em `Authorization: Bearer` — sempre pela API,
nunca por clique em UI. Configuração própria (do chamador,
nunca valor em arquivo versionado — ver o `env.example` ao
lado do driver): `E2E_LEMMY_URL` (sem padrão: sem ela, toda
operação que fala com o software é `ERR_DRIVER_INTERFACE`
nomeado — presumir o domínio esconderia a fiação errada),
`E2E_LEMMY_TOKEN` (o JWT da bia, do `.env` do harness),
`E2E_LEMMY_CURL` (a costura dos testes offline),
`E2E_LEMMY_ESTADO` (o estado local: os posts e comentários
conhecidos, com o tipo de cada um, e os bloqueios feitos —
é a memória que `deletar` idempotente e `sumiu?` sobre item
conhecido exigem; quem confirma o fato é sempre a API) e
`E2E_LEMMY_COMUNIDADE` (o nome da comunidade fixa da rodada,
padrão `bancada` — configuração do harness, resolvida por
nome a cada processo e cacheada no estado).

### A declaração: 8 das 13 operações

| Operação | Superfície | Nota |
| --- | --- | --- |
| `postar` | `POST /api/v3/post {name, body, community_id, url?, alt_text?}` | sempre **dentro da comunidade**; o título é composto (R4, abaixo) |
| `responder` | `POST /api/v3/comment {content, post_id, parent_id?}` | pleno sobre post/comentário conhecido deste lado |
| `curtir` | `POST /api/v3/post/like {post_id, score: 1}` / `comment/like` | **curtir é voto** (abaixo) |
| `bloquear` | `POST /api/v3/user/block {person_id, block: true}` | existe, mas é **só local** (abaixo) |
| `deletar` | `POST /api/v3/post/delete` / `comment/delete` | pleno; deletar o já deletado é sucesso |
| `recebeu?` | `post/list` + `comment/list` da comunidade; `resolve_object` por referência | observa o que a comunidade distribui e o que responde nela |
| `curtidas` | `GET /api/v3/post` / `comment` → `counts.upvotes` | **upvotes, nunca o score** (abaixo) |
| `sumiu?` | `GET /api/v3/post` / `comment` → `deleted` (ou 404) | a view direta é a superfície: listagem filtrada não prova sumiço |

**As 5 fora da declaração, todas nomeadas** — invocadas, respondem
`ERR_DRIVER_NAO_SUPORTADO` com o motivo, nunca silêncio nem fingimento:

- `seguir` — seguir `Person` **não é modelado**: o único
  Follow do produto é o de comunidade (`POST /api/v3/community/follow`).
  A usuária do Lemmy não assina pessoas.
- `repostar` — a usuária não anuncia nada: `Announce` é ato
  **da comunidade** sobre o conteúdo dela, não ação de usuária
  sobre post alheio.
- `seguidoras` — a `Person` não publica coleção de
  seguidores (o ator nem tem o campo) e a API não lista quem
  segue uma usuária; a comunidade publica só a **contagem**.
- `seguindo` — a API lista as **comunidades** que a usuária
  assina (`followed_communities`), nunca um handle `Person`;
  o par da coreografia jamais consta dessa lista.
- `reposts` — não há contagem de anúncios por post: o
  `Announce` da comunidade é distribuição, não métrica.

As 5 nascem da mesma raiz, medida no mapa: **o Lemmy não
modela a usuária como nó social; modela a comunidade**. É a
declaração mais curta da bancada — e é uma declaração de
desenho do produto, não de quebra.

### Divergências nomeadas

- **Curtir é voto.** O Lemmy federa `Like` como upvote (e tem
  o irmão `Dislike`, `score: -1`, que o contrato não usa). A
  contagem de `curtidas` é o campo **`upvotes`** dos counts —
  **nunca o `score`**, que é up − down: com downvote no site,
  ler o score é ler outra coisa. A suíte do driver pina a
  distinção com um downvote plantado.
- **Postar exige título (R4).** Todo post é `Page` com
  `name` obrigatório; o corpus P1–P4 é texto corrido, sem
  título. **A forma deste filho**: o título é a **primeira
  linha do corpo** do item (espaços colapsados, corte em 200
  caracteres — o teto do campo no produto), e o corpo
  comparável mora no `body`. O que o par faz com o `name` ao
  ingerir a `Page` é medição da rodada viva (parte do R2).
- **Bloquear é só local.** O `user/block` esconde o conteúdo
  pra bia e **não federa** — o `Block` do documento de
  federação do produto é ato de **moderação** (ban de
  comunidade/instância), não o bloqueio pessoal. O driver
  declara a operação com a divergência nomeada e mantém o
  corte local de observação (o molde dos outros drivers):
  `recebeu?` não enxerga conteúdo de quem este lado bloqueou.
  Nenhum passo da coreografia padrão exercita o bloqueio do
  lado do SUT (o do passo 9 é do test server) — e o passo 9
  adaptado mede o caminho inverso (o R3 do mapa).
- **P3 tem o campo certo.** O upload é `POST /api/v3/image/upload`
  (multipart, com o JWT) e o post nasce com `url` = a URL da
  imagem (`/pictrs/image/<file>`) e **`alt_text`** — o campo
  existe na struct de criação. Se o alt **federa** (e como o
  par o enxerga) é medição da rodada viva; a superfície local
  é plena.
- **P4 não tem CW — e o driver nomeia por item.** Não há
  texto de aviso/spoiler no post do Lemmy; o vizinho `nsfw`
  é booleano sem texto, e usá-lo seria **perder o aviso em
  silêncio**. `postar P4` e `responder … P4` respondem
  `ERR_DRIVER_NAO_SUPORTADO` nomeado **pro item** (a operação
  é declarada; o item é que não tem superfície fiel). É a
  mesma honestidade da declaração parcial, um nível abaixo.
- **A resolução do post avulso do par é a fronteira.** O
  `resolve_object` resolve o que tem contexto de comunidade
  (post da comunidade, comentário nela ou sobre post dela) e
  responde `couldnt_find_object` pro post avulso de `Person`
  sem comunidade — post de pessoa sem comunidade **não é
  ingerido** por este produto, por desenho. O driver carrega
  o nome do produto no `ERR_DRIVER_ALVO` dele; a medição ao
  vivo dessa fronteira é o passo 5 da linha padrão.
- **A referência** de um post é o `ap_id` que a API devolve
  (`https://<domínio>/post/<id>`; comentário,
  `…/comment/<id>`) — a URL que o próprio produto serve como
  endereço do objeto.
- **`recebeu?` de corpus** procura nas listagens **da
  comunidade** (posts e comentários), casando autor e
  conteúdo normalizado (a régua única de `lib/texto.sh`):
  é lá que mora o que a comunidade distribui e o que
  respondem nela. Post avulso do par não consta — por
  desenho, não por quebra, e a distinção está nomeada no
  item anterior.

## Riscos e desconhecidos

Os do mapa do #126, na forma que este filho os consome:

- **R1 — Três chaves nascem contra a bancada** (forma
  corrigida na fonte, § «Conferido na fonte»):
  `federation_enabled == false`,
  `registration_mode == RequireApplication` e
  `federation_signed_fetch == false`, as três como
  **estado do site**. A guarda é a do § Provisionamento:
  correção pelo `EditSite` + **leitura de volta** das duas
  primeiras — mais a verificação de e-mail e o captcha, os
  outros muros do registro sem UI, afirmados na mesma
  leitura — e a terceira pelo estado persistido +
  restart + a mesma leitura de volta (o § «A correção da
  assinatura do fetch», ticket #141: sem ela, o fetch de
  resolução sai sem assinatura e a afirmação morre no 401
  da contraparte).
- **R2 — O par GtS × `Group`/`Page` nunca foi medido** (o
  risco que carrega a rodada viva, do filho B): seguir um
  ator `Group` e guardar o Accept, ingerir
  `Announce/Create/Page` de comunidade seguida e processar
  `Announce/Delete` são superfícies do **lado do GtS**. Se
  ele recusar, a coluna do Lemmy nasce com **teto nomeado**
  — não com defeito do Lemmy, que entrega o que a FEP-1b12
  promete.
- **R3 — O passo 9 mede o bloqueio ATRAVÉS da comunidade**:
  o bloqueio da alice é sobre a `Person` bia; a distribuição
  é do `Group`. Qual identidade o GtS honra ao receber o
  `Announce` é a pergunta do passo, registrada antes.
- **R4 — Título obrigatório × corpus sem título**: a forma
  está decidida acima (primeira linha do corpo); o que o
  GtS faz com o `name` da `Page` é parte do R2.
- **R5 — Entrega assíncrona por fila**: a federação sai por
  fila de atividades do backend (com retry); os wait
  triggers da coreografia absorvem, mas a janela da rodada
  espera propagação de fila, não resposta de API.
- **R6 — Peso é estimativa**: a faixa 0,5–1,0 GiB é
  literatura de operação + o número oficial do backend, não
  medição nossa; a primeira subida viva mede e os tetos se
  revisitam pelo medido.
- **R7 — Roteamento é superfície**: quem serve WebFinger,
  atores, inbox, API e `/pictrs/` é o backend (8536); na
  bancada o Caddy faz o papel do proxy oficial. Rota errada
  nasce como 404 mudo em ator/WebFinger.
- **R8 — Identidade é o hostname da config**: a guarda de
  federação casa esquema e domínio de toda ID com o
  `hostname`/`tls_enabled` configurados; o harness nasce com
  os dois casados com o domínio servido por construção.
- **R9 — A loja de confiança TLS do backend** (novo, deste
  filho): o desenho entrega a CA pelo `SSL_CERT_FILE` (a
  loja do sistema). É a forma padrão do ecossistema Rust,
  mas a imagem pinada é quem decide — a prova é da rodada
  viva, e falha nela volta como desenho nomeado, nunca como
  verificação relaxada.

## Executor (`runner/rodada.sh`, ticket #131)

A rodada GoToSocial × Lemmy é a **linha padrão** da
coreografia, com o SUT selecionado pelo ambiente — a
forma integrada é:

```sh
E2E_SUT=lemmy E2E_RUN_ID=<id-da-rodada> \
  runner/rodada.sh
```

- `E2E_SUT=lemmy` escolhe o SUT; sem a variável, o
  padrão é `trama` e o comportamento é **idêntico** ao
  da rodada inaugural — a seleção não muda nada dos
  caminhos do Trama, do archelon, do Mastodon, do
  Pixelfed e do Misskey (as configurações antigas da
  suíte do runner provam). Valor desconhecido morre
  nomeado (`ERR_BANCADA_CONFIG`) nas pré-checagens,
  antes de subir qualquer contêiner.
- O que a seleção troca, e só isso: o diretório do
  harness do SUT (`E2E_LEMMY_DIRETORIO`), o
  provisionamento chamado (o deste harness, com a
  âncora `E2E_LEMMY_DRIVER` e a CA do GoToSocial como
  extra do bundle), o wrapper `drv-b` do pacote
  (prefixo `E2E_LEMMY_*`, token resolvido do `.env`
  do harness na invocação — a tranca do #37), as
  chaves da varredura de segredo do pacote (o token
  da bia e os segredos da instância que o
  provisionamento gera no `.env` — a senha do
  Postgres, a senha do admin do bloco `setup` e a
  chave do pictrs; a senha da bia nunca pousa em
  arquivo, então não há o que varrer dela), o nome
  do log do SUT no pacote (`lemmy.log`), a ordem da
  derrubada (o SUT antes do GoToSocial, a régua do
  #41) e o nome/versão do SUT em `rodada.json` e na
  linha da tabela (padrão: `Lemmy` e a linha pinada
  lida do `.env`/`env.example` do harness — a
  0.19.22; `E2E_SUT_NOME`/`E2E_SUT_VERSAO` continuam
  vencendo quando passados).
- **Os tetos da classe pesada entram no orçamento
  do runner pra esta configuração**: o teto do
  conjunto que a pré-checagem afirma
  (`ERR_BANCADA_SEM_JANELA` abaixo de teto + 1 GiB
  de reserva) é **3072 MiB** com o Lemmy selecionado
  — não os 1024 MiB dos SUTs leves. A soma dos três
  serviços do produto (1792 MiB / 1,75 CPU, a tabela
  da seção «Tetos e janela») cabe nesse teto e não
  cabe no envelope antigo, e a suíte do runner o
  afirma como dado: a soma lida do compose
  versionado, o teto que o runner aplica a esta
  configuração e a janela de boot do
  provisionamento (600s, em minutos — não os 180s
  da lib) são verificações nomeadas, não folga
  silenciosa. `E2E_TETO_CONJUNTO_MB` continua
  vencendo quando passado.
- A fiação conjunta tem a forma deste SUT: a
  entrega da confiança ao par acontece **dentro** do
  provisionamento do Lemmy, antes da afirmação de
  federação (a `entrega_confianca_ao_par` do filho
  A, molde do #106: a raiz deste harness anexada à
  loja do GoToSocial, com o restart e a espera do
  boot do par pagos por quem reinicia) — a colheita
  do runner, que roda depois, encontra a raiz já no
  bundle e é no-op pra este SUT, como pro Pixelfed e
  pro Misskey.

### A linha padrão com a adaptação-mãe

A coreografia **não se dobra** pra este SUT (a
decisão registrada no #126): a linha padrão roda
como ela é, e o Lemmy trava nomeado onde o produto
não modela — as falhas declaradas são a medida da
divergência. A única adaptação é a **mãe**, a do
mapa: o conteúdo mora na comunidade, então a bia
posta nela e a alice a assina. O que muda de forma,
passo a passo:

- **Passo 2 — não suportado nomeado, sem cascata.**
  O veredito sai da declaração (`seguir` não
  declarado pelo lado b: a usuária do Lemmy não
  assina `Person`) e **não arma o bloqueio** que,
  na máquina genérica, marcaria os passos 3, 4 e 8
  como dependentes dele. Nesta linha o vínculo não
  nasce aqui — nasce no passo 3, na forma adaptada;
  bloquear os dependentes do 2 leria como defeito
  um vínculo que existe, só não é de pessoa.
- **Passo 3 — adaptado: a alice assina a
  comunidade.** A ação é `seguir` sobre o handle da
  comunidade fixa (`bancada@tested.local` — o nome é
  a configuração do harness, `E2E_LEMMY_COMUNIDADE`,
  a mesma do driver; o domínio é o do SUT). A
  confirmação é o Accept observável **no lado do
  test server**: a comunidade consta do `seguindo`
  da alice (a lista do GtS só carrega follows
  aceitos, e a comunidade aceita automaticamente,
  por desenho do produto). A contagem de assinantes
  no lado do SUT não é superfície do contrato —
  `seguidoras` fala da `Person` — então o mesmo fato
  se confirma pelo lado do par, e a distribuição em
  si se prova no passo 4.
- **Passos 4, 8 e 10 — a forma padrão.** O P1 da
  bia nasce na comunidade e chega à alice pelo
  `Announce` dela; a deleção (`Delete` do post) e a
  derrubada não mudam de forma.
- **Passo 5 — falha declarada, na segunda metade.**
  A primeira metade tem que passar: a alice curte o
  P1 da bia e a contagem de votos dele lê 1 no SUT
  — é ela que separa «o produto não ingere post de
  `Person`» de «nada federou». A segunda metade é a
  divergência medida: o P2 da alice, post avulso de
  `Person`, **não é ingerido** pelo produto (o
  `recebeu?` do driver só observa as listagens da
  comunidade), então o passo fecha em falha nomeada
  na confirmação do recebimento — por desenho, não
  por defeito.
- **Passo 6 — falha por dependência do 5**, na
  forma padrão da máquina de vereditos.
- **Passo 7 — não suportado por declaração, não
  por cascata.** `repostar`/`reposts` não têm
  superfície em **nenhum** estado da rodada: a
  usuária não anuncia e não há contagem de
  anúncios — o `Announce` é ato da comunidade. O
  veredito de capacidade se registra da declaração,
  independente da falha do passo 5 (o passo também
  dependeria do 6, e a nota o diz). Só com o
  bloqueio armado nos passos 3/4 — a rodada morta
  no vínculo ou no conteúdo — o dependente herda
  nomeado, na forma padrão.
- **Passos 8 e 9 — dependem do vínculo (3) e do P1
  (4), não do P2.** A falha armada no passo 5 se
  libera pra eles (o único dependente dela é o
  passo 6, que já a herdou); armada nos passos 3/4,
  ela fica e os dependentes herdam nomeado.
- **Passo 9 — a medição aberta (R3).** No mundo
  offline o passo passa pelo corte de observação do
  driver (o molde do bloqueio em todos os drivers:
  depois do `Block`, os posts da bia deixam de ser
  observáveis pela alice). A rodada viva é quem
  mede qual identidade o GtS de verdade honra
  quando o anúncio do P3 sai do ator comunidade,
  que não é o bloqueado — o palpite registrado no
  mapa é a falha.

**As réguas declaradas**: a da rodada viva é
**6 passam / 2 falham / 2 não suportados / 1 a
medir** (passam 0, 1, 3, 4, 8, 10; falham 5 e 6;
não suportados 2 e 7; o 9 a medir). O veredito
honesto esperado da configuração offline (drivers
reais sobre os stubs) é **7 passam / 2 falham / 2
não suportados** — o 9 passa pelo corte de
observação, que é a resposta do mundo do stub; a
rodada viva confirma ou refuta. Quem decide é a
suíte (`tests/runner.sh`, configurações do Lemmy).
A coreografia própria do Lemmy — a trilha de grupo,
desenhada pra passar inteira — é o filho C (#132),
fora deste ciclo.

### A correção de integração no driver

A integração achou um defeito do filho A, provado
contra o mundo dos stubs: as operações de contagem
do contrato leem a contagem sobre o post que
**este** lado publicou (o molde «próprio» dos
drivers do GtS e do Misskey), mas o `curtidas` do
driver do Lemmy resolvia pelo corpus o post **do
par** — na linha padrão, a primeira confirmação do
passo 5 morreria `ERR_DRIVER_ALVO` sobre o P1 da
própria bia. Este filho corrige o driver: o
`curtidas` resolve o item próprio (do estado local
do driver, ou das listagens da comunidade com a
autoria da própria usuária). A prova é da suíte do
runner (o passo 5 falha na confirmação do
recebimento do P2, não na contagem) e da suíte do
driver (a contagem sobre o post próprio).

## A coreografia do Lemmy — a trilha de grupo (ticket #132)

A segunda linha da decisão registrada no #126
(comentário 30631): ao lado da linha padrão — que
não se dobra e mede a divergência —, o Lemmy ganha
uma coreografia **nos termos dele**, a instanciação
da trilha de grupo do desenho do #10 (a comunidade
como distribuidora). A régua declarada desta
linha é **passar em todas**: ela mede se o Lemmy
federa completo no modelo que ele mesmo propõe —
o conteúdo mora na comunidade, a comunidade
distribui pros assinantes, e o fio de comentários,
os votos e a deleção atravessam a federação.

A forma é a da SPEC-001: os mesmos papéis
(`alice@probe.local` no test server,
`bia@tested.local` no SUT), o mesmo pacote de
auditoria de 11 passos (0–10) e os mesmos
destrutivos no fim. Os passos 0, 1 e 10 são os da
SPEC-001 sem mudança (a prova negativa de
vazamento, a sanidade do test server e a
derrubada); o P1 avulso da alice no passo 1 é
sanidade de infraestrutura — nesta trilha ele não
é consumido pelo SUT, como na linha padrão. O que
muda é o roteiro dos passos 2–9:

| # | Quem age | Ação | Quem confirma | Critério |
| --- | --- | --- | --- | --- |
| 2 | test server | alice assina a comunidade (`seguir bancada@tested.local`) | test server | a comunidade consta do `seguindo` da alice — `GRUPO2_SEGUINDO_COMUNIDADE` (a lista só carrega follows aceitos; o `Accept` da comunidade é automático, por desenho do produto) |
| 3 | SUT | bia posta P1 **na comunidade** | test server | o `Create` anunciado pela comunidade chega à assinante, conteúdo igual ao corpus — `GRUPO3_RECEBEU` (`recebeu? P1`, lado a) |
| 4 | test server | alice vota no P1 da bia (`curtir P1`) | SUT | a contagem de votos do P1 lê 1 — `upvotes`, nunca o `score` — `GRUPO4_CURTIDAS` |
| 5 | test server | alice responde ao P1 da bia com P2 (`responder P1 P2`) | SUT | o comentário remoto é ingerido e observável pela bia, por referência — `GRUPO5_RECEBEU` |
| 6 | SUT | bia vota na resposta da alice e responde a ela (`curtir P2`; `responder P2 P2`) | test server e SUT | a contagem da resposta da alice lê 1 no test server — `GRUPO6_CURTIDAS`; a resposta da bia é observável pela alice, por referência — `GRUPO6_RECEBEU` |
| 7 | SUT | bia posta P3 na comunidade (a foto, com o texto alternativo) | test server | o post de mídia chega à assinante, conteúdo igual ao corpus — `GRUPO7_RECEBEU` |
| 8 | SUT | bia bloqueia a alice (`bloquear alice@probe.local`) | SUT | o corte de observação vale: o conteúdo da alice deixa de ser observável pela bia (a resposta dela some da observação da bia; espera com timeout curto) — `GRUPO8_CORTE` |
| 9 | SUT | bia deleta o P1 (`deletar P1`) | test server e SUT | o post some dos dois lados — `GRUPO9_SUMIU_PAR` (`sumiu? P1`, lado a) e `GRUPO9_SUMIU_PROPRIO` (`sumiu? <referência do P1>`, lado b) |

Toda confirmação é por **wait trigger nomeado**
(a coluna do critério), nunca por relógio — a
regra da SPEC-001 vale nesta trilha sem exceção.
Toda ação e toda observação usam **só operações
declaradas** pelo driver do filho A (8 das 13):
`seguir` e `curtir`/`curtidas` do lado do test
server; `postar`, `responder`, `curtir`,
`bloquear`, `deletar`, `recebeu?`, `curtidas` e
`sumiu?` do lado do SUT. A trilha passa no portão
de declaração por construção.

### O corpus nesta trilha

- **P1** é o post da comunidade (passo 3), o alvo
  do voto (4), da resposta (5) e da deleção (9).
- **P2** carrega o fio: a resposta da alice (5) e
  a resposta da bia (6). Decisão nomeada: o corpus
  é fechado (P1–P4 na SPEC-001; item novo seria
  roteiro forjado), o P1 é o post da própria bia,
  o P3 é a foto e o P4 não tem superfície neste
  produto — então as duas falas do único fio da
  trilha usam o item de conversa do corpus.
  Nenhuma confirmação fica ambígua: cada uma
  resolve por referência ou por (lado, corpus), e
  os dois comentários têm autoras distintas. O
  preço nomeado: o texto do P2 menciona a bia, e
  na fala da bia a menção é a ela mesma.
  Alternativas recusadas: um passo 6 só com o
  voto (a trilha perderia o `Create` de comentário
  do SUT pro test server — metade do que ela
  existe pra medir); o corpo do P4 sem o aviso de
  conteúdo (é exatamente o fingimento que o
  driver nomeia por item); um item de corpus novo
  só pra esta trilha (o corpus é da bancada, não
  da trilha).
- **P3** é o post de mídia na comunidade (7).
- **P4 fica fora, nomeado**: o driver recusa o
  aviso de conteúdo por item (`postar` e
  `responder` respondem `ERR_DRIVER_NAO_SUPORTADO`
  pro P4, desenho do filho A — o produto não tem
  `summary` na superfície declarada). A trilha não
  contorna: o item simplesmente não entra, e a
  ausência é esta nota, não um veredito.

### Moderação: a superfície declarada e a nomeada

O passo 8 mede o bloqueio **nos termos que o
driver declara**: o bloqueio local da bia sobre a
alice, com o corte de observação como critério (o
molde do bloqueio em todos os drivers da
bancada). A moderação federada de verdade — o ban
de comunidade ou de instância, o `RemovePost` do
moderador sobre conteúdo alheio — **não é
superfície declarada do driver do filho A**, e
este ciclo não estende o driver: a decisão
registrada é que a trilha mede o bloqueio
declarado e o ban de moderação fica **nomeado
como superfície futura**, pra um filho que
estenda o driver com a declaração correspondente.
Pelo mesmo desenho, o passo 9 da linha padrão (o
`Announce` da comunidade contra o `Block` da
alice) não é passo desta trilha: aqui o bloqueio
medido é o do lado do Lemmy, na direção dele.

### A seleção no executor

O executor aprende a escolher a coreografia:
`E2E_COREOGRAFIA` — `padrao` (a omissão, a linha
da SPEC-001 como cada frente a instancia) ou
`grupo` (esta trilha). A trilha de grupo é do
Lemmy: `grupo` com outro SUT, ou um valor
desconhecido, é erro de configuração nomeado
(`ERR_BANCADA_CONFIG`) antes de qualquer passo —
a seleção errada não roda a linha errada em
silêncio. O pacote registra a escolha: o
`rodada.json` ganha o campo `coreografia` e a
nota da linha na tabela nomeia a trilha
(`coreografia: grupo (trilha T-GRUPO)`), pra
linha do Lemmy na tabela se ler sabendo qual
roteiro a produziu. As configurações existentes
não mudam: sem a variável, tudo roda como antes.

### A prova offline: quatro fidelidades da rede falsa

O mundo dos stubs tem que reproduzir a superfície
medida pra esta trilha ser provável offline, e
quatro pontos da rede falsa nasceram tortos pros
passos 5–6 (a linha padrão nunca exercitou a
ligação de resposta entre os dois lados):

- **A comunidade de um comentário é a do post
  pai.** No produto, o comentário mora na
  comunidade do post — a criação local já copia o
  campo, e a listagem por comunidade o enxerga. O
  stub do Lemmy passa a derivar a comunidade do
  comentário da do post de que ele é resposta
  quando o registro não a carrega (é o caso do
  comentário que nasce no test server), na
  listagem por comunidade e na vista do
  comentário.
- **A resposta grava a referência canônica do
  alvo.** O `inReplyTo` do protocolo é o id do
  objeto respondido; na rede falsa, a resposta
  passa a gravar a referência que a meta do alvo
  carrega (a canônica dele), não uma URL
  sintetizada pelo stub de quem responde. Sem
  isso, o comentário da alice nascia ligado a um
  endereço que não é o do post da bia, e o SUT o
  pendurava num post inexistente.
- **A busca do test server resolve pela
  referência canônica, qualquer a forma.** O
  resolve do GoToSocial busca o objeto pelo id
  canônico dele — inclusive a referência do
  produto de origem (a do comentário do Lemmy é
  `https://tested.local/comment/<id>`), não só a
  forma da rede falsa. O stub do GtS passa a
  resolver a busca pela referência gravada do
  item, com a forma da rede como repouso pros
  itens sem referência própria. Sem isso, a
  resposta da bia era invisível à confirmação
  por referência do test server.
- **O item de fora ganha um id local numérico.**
  Os ids do Lemmy são inteiros locais: o que a
  instância ingere ganha um número dela, e é por
  ele que a API o endereça (a referência canônica
  segue sendo o `ap_id`). O stub do Lemmy passa a
  apresentar o item de fora — cujo id na rede
  falsa é o da instância de origem — por um
  número local estável, alocado do contador
  compartilhado e lembrado, com a tradução de
  volta em cada operação que recebe id. Sem
  isso, a vista do comentário remoto nem se
  monta (o id de fora não é número) e o voto e a
  resposta sobre ele não têm endereço.

**A régua declarada**: offline (drivers reais
sobre os stubs) e na rodada viva, a trilha fecha
**11 passam / 0 falham / 0 não suportados**,
saída 0. Quem decide offline é a suíte
(`tests/runner.sh`, a configuração da trilha); a
rodada viva das duas linhas é a do #126, em
veículo próprio, depois deste filho.

## A correção da chamada do site (ticket #136)

A tentativa 1 da rodada viva (veículo tulipa-infra#707,
laudo 31657) abortou as duas linhas no provisionamento,
antes do passo 0: a afirmação do R1 chamava
`POST /api/v3/site` só com `{federation_enabled,
registration_mode}` e o produto respondeu HTTP 400 —
`{"error":"unknown","message":"Json deserialize error:
missing field \`name\` at line 1 column 54"}` (a forma
exata está no pacote da tentativa, arquivado no #126).
O stub do filho A aceitava o payload parcial:
reproduzia a presunção do desenho, não a superfície
medida — o padrão que esta bancada mais paga.

### A causa, refinada na fonte da tag

O desenho do filho A presumiu `POST /api/v3/site` =
EditSite. A tabela de rotas da tag 0.19.22
(`src/api_routes_http.rs`) diz outra coisa:

- `GET /api/v3/site` → GetSite;
- `POST /api/v3/site` → **CreateSite**;
- `PUT /api/v3/site` → **EditSite**.

O 400 medido é a desserialização do **CreateSite**
(`crates/api_common/src/site.rs`): o primeiro campo
dele é `name: String` — obrigatório, não é `Option` —
e o corpo parcial não o trazia. A regra de
desserialização destas structs, medida na mesma
rodada: campo `Option` ausente entra como `None` (o
login da tentativa 1 entrou sem `totp_2fa_token`);
campo obrigatório ausente é `missing field` nomeado,
na ordem da struct, com a coluna no fim do corpo. E
mesmo com `name`, o POST cairia na validação do
CreateSite: o site deste mundo já nasce `site_setup`
do bloco `setup`, e criar de novo é
`site_already_exists`
(`crates/api_crud/src/site/create.rs`). O defeito era
de **método e de corpo**: a edição mora no PUT, e o
corpo dela é o objeto completo do EditSite projetado
do site lido.

### O conserto

- **O provisionamento** monta o corpo do EditSite
  projetando o objeto lido no `GET /api/v3/site`
  corrente: os campos do formulário (os 44 da struct
  da tag) tirados de onde a leitura os expõe — `name`,
  `sidebar`, `description`, `icon` e `banner` do
  `site_view.site`; os de estado do
  `site_view.local_site`; os `rate_limit_*` do
  `site_view.local_site_rate_limit`; o
  `discussion_languages` da resposta. Os que a leitura
  não expõe na forma do formulário
  (`allowed_instances`, `blocked_instances`,
  `blocked_urls`, `taglines`) vão **presentes como
  `null`** — no formulário, `null` é «sem mudança», e
  é campo ausente que a desserialização recusa. Por
  cima do objeto lido, as duas chaves do R1:
  `federation_enabled: true` e
  `registration_mode: "Open"`. A chamada é
  `PUT /api/v3/site` com o JWT do admin; as leituras
  de volta que afirmam as chaves seguem as mesmas.
- **O stub** alinha à superfície medida: o
  `POST /api/v3/site` vira o CreateSite — sem `name`,
  o 400 medido, na forma exata do produto (`error:
  "unknown"`, a mensagem com o campo e a coluna do
  fim do corpo); com `name`, `site_already_exists`
  (o site do stub nasce `site_setup`, como o real). O
  `PUT /api/v3/site` é o EditSite: só admin, aplica os
  campos presentes — os knobs de deriva
  (`SITE_TRAVADO`, `REGISTRO_TRAVADO`) passam pra ele.
- **A suíte** ganha a guarda nos dois sentidos: o
  corpo do EditSite que o stub recebeu fica gravado
  no mundo dele (`editsite-corpo`) e a suíte afirma o
  objeto completo — os 44 campos presentes, o `name`
  lido (o do bloco `setup`), as duas chaves aplicadas
  e valores lidos carregados no corpo (não
  constantes); e a forma antiga — o POST com o corpo
  parcial — é exercitada contra o stub e morre no 400
  medido, com a mensagem nomeada.

### A varredura da mesma classe

A classe é: corpo sem campo obrigatório do formulário
que o endpoint desserializa. Varrido o harness
inteiro e o driver, contra as structs da tag:

- **login** (`POST /api/v3/user/login`): os
  obrigatórios (`username_or_email`, `password`)
  vão; o `Option` ausente é `None` — provado ao vivo
  na tentativa 1. Fora da classe.
- **criação da comunidade** (`POST /api/v3/community`,
  CreateCommunity): os obrigatórios são `name` e
  `title` — os dois vão. Fora da classe.
- **registro da bia** (`POST /api/v3/user/register`):
  `username`, `password` e `password_verify` vão; o
  resto é `Option`. Fora da classe.
- **resolve_object**: `{q}`, o único campo, vai.
  Fora da classe.
- **driver**: `CreatePost` (`name`, `community_id`),
  `CreateComment` (`content`, `post_id`), os votos
  (`post_id`/`comment_id`, `score`), o bloqueio
  (`person_id`, `block`) e as deleções (`id`,
  `deleted`) mandam os obrigatórios dos seus
  formulários; e nenhum outro endpoint de edição (os
  PUT de post, comentário e comunidade) é chamado
  pelo harness ou pelo driver. **A chamada do site
  era a única instância da classe.**

**Entrega (#136)**: o conserto acima está no
provisionamento e no stub, provado pela suíte com a
guarda nos dois sentidos e pela mutação 3/3 (a
chamada de volta ao POST parcial, um campo fora da
projeção, o stub sem a recusa — o registro mora no
cabeçalho de `tests/provisionar-lemmy.sh`). A prova
ao vivo é a rodada do #126 redespachada: é nela que
a afirmação do R1 atravessada pelo PUT se mede
contra o produto, junto do R2 e do R3.

## A correção do resolve_object (ticket #139)

A tentativa 3 da rodada viva (veículo tulipa-infra#707,
laudo 31968) atravessou o R1 ao vivo — o EditSite do
#136 leu de volta `federation_enabled=true,
registration_mode=Open` — e abortou **um passo depois**,
nas duas linhas: a `afirma_federacao` chama
`POST /api/v3/resolve_object` com `{q: <a URL da alice>}`
e o produto respondeu **HTTP 405**. O stub aceitava o
POST: presunção de **método**, a mesma família das
tentativas anteriores (a 1 foi corpo, a do #136 foi
método+corpo da chamada do site).

### A causa, conferida na fonte da tag

A tabela de rotas da tag 0.19.22
(`src/api_routes_http.rs`) registra o recurso assim:

```rust
web::resource("/resolve_object")
  .route(web::get().to(resolve_object))
```

**Só GET.** O handler (`lemmy_apub::api::resolve_object`)
lê o `ResolveObject {q}` da **query** — não há corpo.
Um POST sobre um recurso que só registra GET é 405
no actix, antes de qualquer handler: é a assinatura
medida ao vivo. A forma certa é
`GET /api/v3/resolve_object?q=<a referência>`, com o
`q` codificado na query (o `@uri` do jq, o padrão dos
drivers da casa pros parâmetros de busca).

### O conserto

- **As três chamadas viram GET com `q` na query**:
  a `afirma_federacao` do provisionamento (a URL do
  ator da alice, com o JWT da bia — o GET o carrega
  igual) e as duas do driver (`resolve_ref` e a sonda
  de recebimento por referência), que passam a montar
  o caminho com o `q` codificado por `@uri`.
- **O stub** alinha à superfície medida em duas
  camadas:
  - o handler do `resolve_object` passa a ser o do
    **GET**, lendo o `q` da query e decodificando os
    `%XX` que a codificação produz (`%3A`, `%2F`,
    `%40` — a forma das stubs irmãs), com a mesma
    lógica de resolução de hoje;
  - nasce a **resposta 405 ao método errado nas
    rotas modeladas**: caminho que o stub modela com
    outro método responde 405 (o corpo vazio do
    actix), em vez de cair no «chamada não modelada».
    É a guarda que fecha a classe inteira, não só
    esta rota: qualquer chamada futura com o método
    presumido errado morre nomeada na suíte, não ao
    vivo.
- **As suítes** ganham a guarda nos dois sentidos:
  o POST no `resolve_object` morre no 405 medido; o
  GET com o `q` codificado resolve como antes (a
  afirmação da federação no provisionamento e a
  fronteira `couldnt_find_object` do driver seguem
  provadas sobre a forma nova).

### A varredura de método — e o que a do #136 não viu

A varredura do #136 conferiu **corpos**: a classe era
«campo obrigatório ausente do formulário», e cada
chamada foi julgada contra a struct que o endpoint
desserializa. Do `resolve_object`, ela registrou:
«`{q}`, o único campo, vai. Fora da classe.» — verdade
sobre o corpo, e cega sobre o método: como a chamada
carrega corpo, o POST foi presumido junto, e nenhuma
linha daquela varredura confrontou **método × caminho**
com a tabela de rotas. A lição fecha neste ciclo: corpo
confere-se contra a struct, **método confere-se contra
a tabela de rotas** — são duas superfícies distintas da
mesma fonte.

Varridas **todas** as chamadas do harness e do driver
contra a tabela de rotas da tag (`src/api_routes_http.rs`;
o upload confere contra `crates/routes/src/images.rs`):

| Chamada | Na tabela | Chamada | Na tabela |
|---|---|---|---|
| GET `/site` | GET ✓ | POST `/post` | POST ✓ |
| PUT `/site` (EditSite) | PUT ✓ | GET `/post` | GET ✓ |
| POST `/site` (CreateSite, só no stub) | POST ✓ | GET `/post/list` | GET ✓ |
| POST `/user/login` | POST ✓ | POST `/post/like` | POST ✓ |
| POST `/user/register` | POST ✓ | POST `/post/delete` | POST ✓ |
| GET `/user` | GET ✓ | POST `/comment` | POST ✓ |
| POST `/user/block` | POST ✓ | GET `/comment` | GET ✓ |
| POST `/community` | POST ✓ | GET `/comment/list` | GET ✓ |
| GET `/community` | GET ✓ | POST `/comment/like` | POST ✓ |
| POST `/image/upload` | POST ✓ | POST `/comment/delete` | POST ✓ |
| **POST `/resolve_object` (×3)** | **só GET ✗** | | |

**O `resolve_object` era a única instância da classe**
— nas três cópias da mesma presunção (provisionamento
e driver ×2). Com o conserto e a guarda do 405 no
stub, a classe fecha: método errado em rota modelada
não passa mais pela suíte.

**Entrega (#139)**: o conserto acima no provisionamento,
no driver e no stub, provado pelas suítes com a guarda
nos dois sentidos e pela mutação no ponto (o registro
mora nos cabeçalhos das suítes). A prova ao vivo é a
rodada do #126 redespachada no veículo #707: é nela
que a `afirma_federacao` inteira — EditSite **e**
resolução — se mede contra o produto, junto do R2 e
do R3.

**Validação do ciclo (#139)**: suítes do Lemmy verdes
por execução direta (provisionamento 36/0, driver
33/0, `lemmy.sh` verde nas 3 rodadas); mutação manual
**3/3 mortos** — o `resolve_ref` de volta ao POST (a
fronteira perde o `couldnt_find_object`), a afirmação
de volta ao POST (a corrida feliz e a idempotente
morrem no 405 medido) e o stub sem o `resolve_object`
na camada de 405 (a guarda direta morre nas duas
suítes) — com a regressão completa das **25 suítes
verde** como controle; auditoria local 33/35, só as
falhas conhecidas do ambiente. Registro de guarda: o
ciclo usou `--force` uma única vez, no commit da ph5,
sob autorização nomeada da Lumen (2026-12-29), pela
causa do cccp#267 — o registro da ph4 inclui o stub
como suíte e ele sozinho falha por construção.

## A correção da assinatura do fetch (ticket #141)

A tentativa 4 da rodada viva (veículo tulipa-infra#707,
laudo 32272; diagnóstico no #126, comentário 32273)
atravessou o 405 do #139 — o `resolve_object` como GET
funciona — e abortou **no passo seguinte da mesma
afirmação**, nas duas linhas: o Lemmy busca o ator da
alice (`https://probe.local/users/alice`) e o
GoToSocial responde **HTTP 401** —
`AuthenticateFederatedRequest: http request wasn't
signed or http signature was invalid`. A evidência de
que o fetch chegou **sem assinatura verificável** é
dos pacotes: no log do GtS a requisição morre em
2,1 ms e **o GtS nunca buscou a chave pública no
Lemmy** — a rejeição é anterior a qualquer
verificação. O Lemmy tenta parsear o corpo do 401
como objeto, falha, e a resolução responde
`couldnt_find_object`: o provisionamento morre
`ERR_PROVISIONAMENTO_FEDERACAO`. O GtS da bancada
exige fetch assinado (o Authorized Fetch ligado na
contraparte fixa), e Mastodon, Misskey e Pixelfed
atravessaram esta mesma afirmação assinando. A
pergunta que abriu o ciclo é a do ticket: o fetcher
deste produto assina? A fonte da tag responde — e a
resposta decide o desfecho.

### A fonte: o fetcher assina, com a chave da instância, quando a instância liga

- **A crate pinada é `activitypub_federation`
  0.5.12** (o `Cargo.lock` da tag). Em
  `src/fetch/mod.rs`, `fetch_object_http_with_accept`
  — a função por onde passam a desreferência de
  `ObjectId` (o caminho do `resolve_object` com URL)
  e o WebFinger (`src/fetch/webfinger.rs` chama a
  mesma função) — monta o GET e o assina com
  `sign_request` **se e somente se**
  `config.signed_fetch_actor` está presente; sem
  ele, o fetch sai **sem assinatura**. O builder da
  config (`src/config.rs`) documenta o método:
  "Sets an actor to use to sign all federated fetch
  requests".
- **O Lemmy liga a chave na partida, com o ator do
  site** (`src/lib.rs`): montada a
  `FederationConfig`, `if local_site.
  federation_signed_fetch { federation_config_
  builder.signed_fetch_actor(&site) }` — o signatário
  é o **ator do site** (o `ApubSite`, a instância
  como ator `Application`, `https://tested.local/`),
  e o `keyId` é o `main_key_id` do ator
  (`src/http_signatures.rs` da crate:
  `https://tested.local/#main-key`), com
  `http_signature_compat(true)` no mesmo builder —
  a forma de assinatura compatível com Mastodon.
- **A chave é o `LocalSite.federation_signed_fetch`**
  (`crates/db_schema/src/source/local_site.rs`), e
  o comentário do próprio schema a documenta:
  "Whether to sign outgoing Activitypub fetches
  with private key of local instance. Some
  Fediverse instances and platforms require this."
  É feature do produto, feita exatamente pras
  plataformas que exigem fetch assinado — o GtS é
  uma delas.
- **Ela nasce `false`**: a migração
  `2023-11-02-120140_apub-signed-fetch` a cria
  `NOT NULL DEFAULT FALSE`, e a criação do site
  (`src/code_migrations.rs`) não a liga — o
  `LocalSiteInsertForm` da criação carrega só
  `site_id` e `site_setup`. Na mesma criação nasce
  o par de chaves do ator do site
  (`generate_actor_keypair`): **a chave de
  assinatura existe por construção**; o que falta é
  a instância ligar a chave.
- **Nenhuma superfície de API ou de config a liga
  nesta versão** — medido por varredura exaustiva
  de `signed_fetch` na árvore da tag: fora o
  schema, o `LocalSite` e o consumo na partida, o
  nome não aparece. O `EditSite`
  (`crates/api_common/src/site.rs`, os 44 campos do
  #136) **não tem o campo**; o `CreateSite` também
  não; o handler da edição
  (`crates/api_crud/src/site/update.rs`) monta o
  `LocalSiteUpdateForm` campo a campo e o que falta
  cai no `..Default::default()` (sem mudança); os
  structs de settings não têm a chave. Mandar
  `federation_signed_fetch` no corpo do EditSite
  seria **ignorado em silêncio** pela
  desserialização — a presunção nova que este
  ciclo recusa (é a família dos #136/#139: campo
  que não é do formulário não corrige nada). A
  **leitura** existe: o `GET /api/v3/site` expõe
  `site_view.local_site.federation_signed_fetch` —
  a leitura de volta que afirma a correção mora na
  API, como a das outras duas chaves.
- **A config de federação é montada uma vez, na
  partida** (o builder roda antes de o servidor
  servir): ligar a chave pede **restart do
  backend** pra valer. E o restart não derruba os
  JWTs: o segredo de assinatura deles é uma linha
  da tabela `secret` do próprio banco
  (`Secret::init` lê-ou-cria na partida;
  `crates/db_schema/src/source/secret.rs`) — o JWT
  do admin, colhido antes do restart, segue válido
  depois dele, pela fonte.

### O desfecho: há caminho assinado suportado (o 1 do ticket)

O fetcher **assina** neste caminho quando a
instância liga a chave que o produto fez pra isso.
A superfície de acionamento em 0.19.22 é o **estado
persistido do site** — a mesma natureza das duas
chaves do R1 (estado do site, não config), com o
canal mais fundo porque a API desta versão não o
expõe. Declarar divergência de interop (o desfecho
2) seria **medição falsa**: Lemmy × GtS com fetch
autorizado é capacidade documentada e publicada do
produto, não parede. O conserto é de
provisionamento, e a divergência real que fica
nomeada é outra: **a chave não tem setter de API
nem de config em 0.19.22** — quem opera esta versão
a liga no estado persistido, e é isso que o
provisionamento passa a fazer, com a leitura de
volta pela API afirmando o efeito.

### O conserto: a terceira chave do R1

A guarda do R1 ganha a terceira chave, na mesma
seção do provisionamento, depois das duas do
EditSite:

1. **Lê** `federation_signed_fetch` pelo
   `GET /api/v3/site` (a `site_local` de sempre).
2. **Fora de `true`**: grava o estado do produto
   no banco **da própria composição** —
   `compose exec -T -e PGPASSWORD=<a senha do
   banco> db psql -U lemmy -d lemmy -tAc "UPDATE
   local_site SET federation_signed_fetch =
   true"` — e **reinicia o backend**
   (`compose restart lemmy`), esperando o boot de
   novo pela espera nomeada `LEMMY_BOOT`. A senha é
   o segredo que o próprio harness gera e guarda
   no `.env` (o `E2E_LEMMY_DB_SENHA`): vai como
   ambiente do `exec`, nunca impressa nem no
   comando — a chamada não presume `pg_hba` local
   nenhum, usa a credencial que a composição já
   tem. Gravar sem reiniciar é a meia-correção que
   a partida desmente: a config já nasceu sem a
   chave, e o fetch seguiria sem assinatura com o
   estado dizendo `true`.
3. **Lê de volta** pelo `GET /api/v3/site`: fora
   de `true` é `ERR_PROVISIONAMENTO_FEDERACAO`,
   como as irmãs. **Idempotente**: já `true` na
   leitura, não há escrita nem restart — a partida
   que vale é a que leu o estado persistido, e
   toda partida desta composição o lê (a invariante
   do desenho: `true` no estado ⇒ o backend no ar
   nasceu com ele, ou foi reiniciado por este
   passo na corrida que o gravou).

**Por que a escrita no banco não é o "improviso
por fora da API" que este harness proíbe** (o
cabeçalho do provisionamento veda SQL pra
**recuperação de conta/token**): a vedação é
contra **inventar** estado que o produto não
modela pra contornar o produto — fabricar uma
sessão, ressuscitar um token. Aqui a escrita
aciona **o interruptor que o produto modela,
documenta e consome**, na persistência do próprio
produto, sobre a composição que é do harness (o
banco nasce da imagem oficial, com a senha que o
harness gera): nenhum comportamento é fabricado —
quem assina é o produto, com a chave dele, pelo
caminho dele; o provisionamento só entrega o
estado que a instância operaria, e a afirmação do
efeito é pela superfície pública de leitura do
produto. A distinção fica escrita porque é ela que
separa este conserto do atalho proibido.

### O stub alinhado à superfície medida

- **`site_json` para de fixar
  `federation_signed_fetch: true`**: o valor vem do
  estado do site (`site_campo
  federation_signed_fetch false`) — o site deste
  mundo **nasce com a chave desligada**, como o
  produto (hoje o stub a responde sempre `true`:
  presunção embutida, da família que esta bancada
  paga — com ela, nem a leitura de volta teria o
  que afirmar).
- **O EditSite não aplica o campo**: o PUT segue
  aplicando os campos do formulário; um corpo
  carregando `federation_signed_fetch` o deixa
  intocado — a guarda direta contra o stub pina os
  dois lados (o campo no corpo não vira a chave; a
  chave lida é a do estado).
- **O canal da virada é modelado no stub do
  docker**: o `exec` no serviço `db` da composição
  do Lemmy roda o `psql` do UPDATE — aplica a
  chave no arquivo de estado do mundo do stub,
  registra a sequência no `docker.log` e responde
  `UPDATE 1`; com o knob
  `E2E_LEMMY_STUB_ASSINACAO_TRAVADA=1`, responde
  sucesso **sem aplicar** (a deriva que a leitura
  de volta existe pra pegar, na filosofia do
  `SITE_TRAVADO`).
- **A leitura da partida é modelada**: no `up` da
  composição do Lemmy e no `restart lemmy`, o stub
  do docker grava no mundo o valor com que o
  backend nasceu (`site-boot`) — é ele, não o
  estado cru, que governa o comportamento do
  fetch, como no produto a config nasce na
  partida.
- **A consequência medida entra no modelo**: no
  `resolve_object` do stub do Lemmy, resolver um
  **ator remoto** (o ramo do ator, o caminho da
  afirmação) exige o fetch assinado vigente na
  partida — sem ele, a resolução morre
  `couldnt_find_object`, a forma exata da
  tentativa 4 (o 401 da contraparte vira este
  erro nomeado no produto); com ele, resolve como
  hoje. Os mundos pré-provisionados (a suíte do
  driver e a configuração sem provisionamento do
  runner) plantam o estado provisionado: a chave
  no estado **e** no registro da partida.
- **As guardas da suíte** (provisionamento): a
  ordem no `docker.log` (o `exec` do UPDATE antes
  do `restart lemmy`, o restart antes da
  afirmação); o mundo ao fim com a chave `true` no
  estado e na partida; a deriva do knob morrendo
  `ERR_PROVISIONAMENTO_FEDERACAO` na leitura de
  volta; a idempotência (a segunda corrida não
  grava nem reinicia de novo); e as guardas
  diretas do stub acima.

### Recusados neste ciclo

- **O desfecho 2 do ticket** (declarar divergência
  de interop e re-escopar a afirmação pra entrega
  de atividades): recusado pela fonte — a
  divergência seria falsa; o caminho assinado
  existe e é feature do produto. O que o desfecho
  2 tem de verdade fica registrado: **sem** ligar
  a chave, o fetch de resolução deste produto sai
  sem assinatura — é o comportamento por padrão,
  não uma parede de interop.
- **`federation_signed_fetch` no corpo do
  EditSite**: a struct não tem o campo; seria
  ignorado em silêncio. Presunção nova, recusada
  — e o stub passa a nem aplicá-lo, pra forma
  errada morrer na suíte se um dia for tentada.
- **Desligar o Authorized Fetch no GtS**: a
  contraparte é fixa (a coluna 1 da bancada); os
  outros SUTs atravessam assinando. Não se dobra
  a contraparte pra caber no SUT.
- **Remendar o binário ou a imagem pinada**: a
  bancada mede o produto publicado; o conserto é
  estado do produto, não código no produto.

**Entrega (#141)**: o conserto acima no
provisionamento e nos stubs, provado pelas suítes
com as guardas nomeadas e pela mutação no ponto (o
registro mora nos cabeçalhos das suítes). A prova
ao vivo é a rodada do #126 redespachada no veículo
#707: é nela que a afirmação da federação atravessa
com o fetch assinado pelo ator do site (o `keyId`
dele no log do GtS), junto do R2 e do R3 — e o que
depender de fetch de objeto além do ator (a
ingestão de `Page` remota, que sai pelo mesmo
fetcher e portanto pela mesma chave) se mede lá,
não aqui: este ciclo modela a superfície medida, a
do ator.

**Validação do ciclo (#141)**: suítes do Lemmy
verdes por execução direta (provisionamento,
driver, `lemmy.sh` nas 3 rodadas e o runner);
mutação manual **3/3 mortos** — a gravação
gravando `false` (a terceira chave nomeada:
estado ausente, partida `false`), o restart
virado no-op (5 falhas: estado `true`, partida
`false` — a meia-correção que o desenho nomeia)
e a afirmação da leitura de volta vacuizada
(1 falha, cirúrgica: o caso da assinatura
travada sai rc=0 em vez de morrer nomeado) —
com a regressão completa das **25 suítes
verde** como controle; auditoria local 33/35,
só as falhas conhecidas do ambiente.
Registro de guarda: o ciclo usou `--force`
uma única vez, no commit da ph5, sob
autorização nomeada da Lumen (2026-12-31),
pela causa do cccp#267 — o registro da ph4
inclui os stubs (`docker` e `lemmy-curl`)
como suítes e eles sozinhos falham por
construção; as duas suítes reais do registro
estavam verdes.

## Pendências (fora deste ticket)

- **Filho C (#132)**: entregue neste ciclo — o
  desenho acima e o suporte no executor. Resta a
  rodada viva.
- **A rodada viva** GtS × Lemmy 0.19.22, em veículo próprio
  no tulipa-infra, depois dos dois filhos: é nela que o R2,
  o R3 e o R9 se medem, e que os tetos do R6 saem da
  literatura pra medição.
