# Trama: tested server da rodada inaugural (ticket #6)

O Trama é o primeiro *tested server* (SUT) do instrumento:
software real da casa, contra o GoToSocial pinado do
ticket #5 no papel de test server. Este documento é o
desenho das peças do #6 neste repo — harness
(`servidores/trama/`), driver (`drivers/trama/`) e
executor da coreografia (`runner/`) — e o registro
honesto do que a superfície real do Trama sustenta hoje.
O mapa completo da leitura do repo do Trama (rotas,
CLI, adapter, fetcher) está no ticket #6 (comentários
23607 e 23615); aqui mora a parte permanente.

## O software, como ele é

- Dois binários Rust: `trama-server` (serve tudo; worker
  interno processa as filas de saída — webmention e
  entrega ActivityPub — a cada 30 s) e `trama-identity`
  (bootstrap e CLI de identidade/tokens). Banco SQLite
  próprio, mídia em diretório ao lado do banco, segredos
  em diretório separado. Nenhum serviço auxiliar.
- Identidade única por tenant: actor em
  `https://<domínio>/ap/actor`, WebFinger
  `acct:<handle>@<domínio>`, inbox em `/ap/inbox` (e
  `/ap/shared-inbox`), outbox em `/ap/outbox`.
- A API de operadora é o **Micropub**: `POST /micropub`
  cria e gere entradas (note, photo, reply, like,
  repost, bookmark; `action=delete` apaga) atrás de
  Bearer (escopo `post:write`; `POST
  /micropub/media` recebe arquivo com `media:upload`;
  `GET /micropub?q=source` lê as entradas próprias. O
  token nasce pela CLI: `trama-identity token-create`.
- Toda criação passa pelo miolo único do servidor e
  enfileira a entrega ActivityPub (Create/Like/Announce/
  Delete, assinada draft-cavage) **pras seguidoras
  aceitas** da autora.

## Harness (`servidores/trama/`)

- **Build a partir do repo irmão, sem imagem
  publicada**: o Trama tem `Dockerfile` próprio na raiz
  do repo dele, mas nenhuma imagem publicada em
  registro. Pin de imagem por digest não existe pra
  pinar; o pino deste harness é o **commit do Trama**,
  registrado no pacote de auditoria de cada rodada e no
  `.env` da rodada (`E2E_TRAMA_COMMIT`, conferido pelo
  provisionamento contra o checkout). Trocar o pino é
  apontar outro commit e registrar. A alternativa —
  publicar imagem em registro só pra bancada — é
  infra nova pra resolver um problema que o build
  local já resolve; recusada e registrada aqui.
- O compose constrói a imagem (`trama-bancada:local`)
  do checkout irmão e roda **um** serviço `trama`, no
  modo de um domínio: `TRAMA_BASE_URL=https://tested.local`,
  `TRAMA_HANDLE=bia`, `TRAMA_BIND=0.0.0.0:3000`, banco e
  segredos em volume nomeado. Tetos: 512 MiB / 1 CPU
  (o conjunto da rodada — GtS + SUT + Caddys — fica
  dentro do teto da SPEC-001 pra linha do GoToSocial).
- **Borda TLS e rede**: na rodada conjunta, os dois
  harnesses compartilham a rede selada da bancada. O
  compose deste harness **não cria rede**: ele se liga
  à rede externa `bancada` (criada pelo harness do
  GoToSocial, `internal: true`, sub-rede
  45.148.10.0/24), e o Caddy dele serve `tested.local`
  com `tls internal` na mesma rede, com alias
  `tested.local`. A CA interna é extraída e injetada
  na loja de confiança do contêiner do Trama
  (`SSL_CERT_FILE`, no molde do #31): sem ela, o
  fetcher do Trama não confere o TLS do test server.
  Nenhuma porta publicada no host, como no #22.
  O **nome canônico** da rede é
  `bancada-gotosocial_bancada` — quem a declara é o
  dono: o projeto `bancada-gotosocial` do compose do
  GoToSocial (é esse o nome das oito rodadas vivas do
  tulipa-infra#303). A primeira preparação da rodada
  inaugural (tulipa-infra#378) achou este harness
  esperando `e2e-gotosocial_bancada`, nome que nunca
  existiu ao vivo; a correção é do ticket #37 e a
  coerência virou preflight **nos dois lados**, no
  molde do #33: o provisionamento do GoToSocial
  confere o `name:` do próprio compose contra a
  constante canônica, e o do Trama confere o nome
  externo que o compose dele declara contra a mesma
  constante — divergência morre
  `ERR_PROVISIONAMENTO_REDE` antes do `up`, nunca no
  meio da rodada. O provisionamento solo do
  GoToSocial não muda: o nome já era o dele.
- **Provisionamento** (`provisionar.sh`): pré-checagens
  nomeadas (árvore do repo, checkout do Trama no commit
  pinado, rede da bancada presente), sobe o conjunto,
  espera o boot por sonda (`/healthz` via sonda da
  rede, no molde do #22), roda `trama-identity setup`
  e `token-create` por `docker compose exec` (a régua
  do #27 não se aplica: o setup é anterior ao daemon
  servir a identidade, e o token nasce no banco que o
  daemon lê a cada pedido — conferido por sonda, não
  por presunção), grava o token no `.env` da rodada e
  verifica a superfície do passo 1 **do lado do SUT**:
  WebFinger, actor com `publicKey` e outbox respondem.
  O **wrapper** que ele gera (`curl-bancada.sh`) tem
  paridade funcional com o do GoToSocial (correção do
  ticket #37; o da primeira versão era pobre: sem
  profile, sem montagens, CA errada): roda a sonda com
  `--project-directory`, `--profile sonda`,
  `-T --no-deps`, monta `.bancada` em `/ca` (só
  leitura), a raiz do repo, o tmp efêmero e o
  diretório de estado — os dois últimos criados por
  este script, com o modo conferido, na régua do #24
  (o estado nasce aqui, nunca do daemon; é nele que o
  driver grava `-D`/`-o` das chamadas) — e valida o
  TLS pelo **bundle** da fiação conjunta
  (`/ca/ca-bundle.crt`: a raiz deste harness e a do
  GoToSocial), porque o lado do Trama também consulta
  `https://probe.local`. O pino do Trama mora
  preenchido no `env.example` (SHA completo do HEAD
  da main do `lumen/trama`, conferido na forja), e
  `E2E_TRAMA_REPO` é o **caminho** do checkout irmão
  na área da bancada (`/home/lumen/stacks/trama-bancada/trama`,
  ao lado do checkout deste repo) — o código consome
  o valor como caminho (preflight com `git -C`, build
  context do compose), nunca como URL; pino vazio ou
  malformado quebra a suíte de testes (ticket #37).
- **Pino de imagem por digest, com guarda mecânica**
  (correção do ticket #39): o Caddy deste harness é a
  mesma imagem pinada do harness do GoToSocial, com o
  mesmo digest — mas a rodada inaugural redespachada
  (tulipa-infra#378) morreu no `TRAMA_SOBE` porque o
  digest daqui tinha **66 caracteres hex** onde o
  válido tem 64: um typo num pino, que nenhuma suíte
  conferia porque nenhuma validava o formato. Typo em
  pino é classe, e classe se fecha com guarda
  mecânica: a suíte varre **todo** digest pinado nos
  composes do instrumento (`servidores/*/compose.yaml`)
  e exige `sha256:` seguido de exatamente 64 hex —
  digest malformado quebra o teste antes de quebrar
  uma rodada.
- **Caminhos dentro do contêiner do SUT não se
  presumem** (correção do ticket #39): o
  provisionamento invoca a CLI do Trama por
  `docker compose exec`, e o caminho que ele chama é
  o que o `Dockerfile` do Trama instala no commit
  pinado: `/usr/local/bin/trama-identity` (e o servidor
  é o `ENTRYPOINT` da imagem, `/usr/local/bin/trama-server`).
  A primeira versão presumia `/app/trama-identity` —
  caminho que não existe na imagem — e a rodada
  redespachada só o descobriria no `TRAMA_SETUP`, se o
  digest a tivesse deixado chegar lá. A régua: caminho
  de contêiner se confere na fonte (o `Dockerfile` do
  commit pinado), nunca de memória; e a conferência
  fica guardada numa **fixture do layout real**
  (`tests/fixtures/layout-trama.txt`: binários,
  `WORKDIR`, diretórios de dados e porta, extraídos do
  `Dockerfile` pinado) contra a qual a suíte confere
  os caminhos que o provisionamento e o compose usam —
  divergência quebra o teste, e trocar o pino sem
  atualizar a fixture é uma divergência visível, não
  silenciosa. A varredura completa (o que estava
  errado, o que estava certo e conferido) está
  registrada no ticket #39.
- **A extração da CA espera a PKI existir**
  (correção do ticket #41): a raiz que o
  provisionamento extrai do Caddy
  (`/data/caddy/pki/authorities/local/root.crt`) só
  existe depois que o Caddy gera a PKI local do
  `tls internal` — e essa geração é assíncrona em
  relação ao `up`: o arquivo nasce segundos depois
  do contêiner, não com ele. A primeira versão
  extraía **uma única vez, sem espera**, e a rodada
  inaugural na main `909c472` (tulipa-infra#378)
  perdeu a corrida: `root.crt` ainda não existia e
  o provisionamento morreu `ERR_PROVISIONAMENTO_CA`
  com o SUT de pé. A régua é a do harness do
  GoToSocial, que resolve a mesma extração com
  espera nomeada (`esperar GTS_CA extrai_ca`): aqui,
  a extração é sondada pelo `esperar` da lib sob o
  gatilho **`TRAMA_CA`**, com o timeout de boot do
  provisionamento — fato que amadurece se espera
  nomeado, nunca com tiro único nem com `sleep`
  fixo; `ERR_PROVISIONAMENTO_CA` só depois de
  esgotada a espera. A suíte simula a CA aparecendo
  só na N-ésima tentativa (o stub do docker falha o
  `cp` as primeiras vezes) e a CA que nunca aparece
  (morte nomeada, com mais de uma tentativa
  registrada).
- **Superfície ActivityPub se busca com o Accept de
  ActivityPub** (correção do ticket #43): o Trama
  faz **negociação de conteúdo** nas superfícies AP —
  `GET /ap/actor` sem `Accept:
  application/activity+json` não devolve o ator:
  responde **307** pra `/` com corpo vazio. A
  primeira versão do provisionamento buscava o ator
  (a sonda do `ator_pronto` e a captura do `ATOR`) e
  a outbox **sem o cabeçalho**, e a rodada inaugural
  na main `58b4632` (tulipa-infra#378) morreu na
  confirmação do ator com tudo o resto verde —
  identidade criada, webfinger confirmado: a espera
  `TRAMA_ATOR` queimou os 60s contra um 307 e a
  captura voltou vazia
  (`ERR_PROVISIONAMENTO_ATOR`). Os outros chamadores
  da mesma superfície já mandavam o Accept — a busca
  assinada do ator no harness do GoToSocial e o
  `http_publico` do driver deste SUT; o script de
  provisionamento era o desencontrado. A régua:
  quem busca superfície AP declara
  `application/activity+json`, no provisionamento e
  no driver, nos dois harnesses — e a guarda é
  mecânica: os stubs de curl registram o `Accept` de
  cada chamada e as suítes o afirmam nas buscas de
  ator (provisionamento dos dois harnesses e driver
  do Trama). Busca fora da classe (saúde, WebFinger,
  API autenticada do próprio SUT) não ganha o
  cabeçalho: Accept de AP nelas seria ruído, não
  correção. A varredura completa da classe está
  registrada no ticket #43.

## Driver (`drivers/trama/driver.sh`)

Implementa o contrato do ticket #4 **só com a API do
Trama** (Micropub + superfícies públicas), nunca UI:

| Operação | Como |
| --- | --- |
| `postar` | `POST /micropub` (JSON); foto do corpus sobe antes pelo endpoint de mídia, com o alt do corpus; o CW do P4 vai na propriedade `summary`; a referência devolvida é o `Location` (URL canônica) |
| `responder` | idem, com `in-reply-to` = referência do alvo |
| `curtir` / `repostar` | `POST /micropub` com `like-of` / `repost-of` = referência do alvo |
| `deletar` | `POST /micropub` com `action=delete` e a URL canônica própria; deletar o já deletado é sucesso |
| `recebeu?` | post próprio via `q=source`; post do par: reply dele ancorada numa entrada própria aparece como reação na página canônica dela — é essa a confirmação |
| `curtidas` / `reposts` | a linha-resumo de reações da página canônica pública da entrada própria (`N curtidas · … · N reposts`) |
| `sumiu?` | post próprio some do `q=source`; post do par conhecido some das reações/páginas onde constava |

**Capacidades declaradas: 9 das 13.** As quatro que
**não** são declaradas — invocadas com argumentos
bem-formados, respondem `ERR_DRIVER_NAO_SUPORTADO`:

- `seguir` — o Trama não segue ninguém: não há tabela
  de following, nenhuma superfície emite `Follow` e o
  inbox ignora Accept/Reject de Follow próprio
  (**lumen/trama#101**).
- `bloquear` — bloquear é só o formulário do painel
  (sessão + CSRF) e nenhum `Block` é emitido
  (**lumen/trama#104**).
- `seguidoras` / `seguindo` — as coleções
  `/ap/followers` e `/ap/following` expõem só
  `totalItems`, com `orderedItems` sempre vazio por
  decisão declarada do Trama; o contrato pede handles,
  e handle não se fabrica de contagem
  (**lumen/trama#101** cobre a metade do following).

Precisões das declaradas:

- Alvo de `curtir`/`repostar`/`responder` é a
  **referência** que o runner guardou do `postar` do
  par (a forma exata do contrato). Na forma corpus_id
  de post do par, o driver resolve pela descoberta AP
  pública do par (WebFinger → actor → outbox) e casa o
  conteúdo normalizado com o corpus; sem post
  correspondente observável, `ERR_DRIVER_ALVO` —
  nunca um chute de URL.
- `recebeu?` de post **avulso** do par é saída 1 (não
  achou) por desenho do Trama: Create remoto sem
  `inReplyTo` pra entrada local é descartado pelo
  inbox dele (ADR-004) e não há timeline onde o post
  more (**lumen/trama#102**). Reply do par a post
  próprio, ao contrário, é reação gravada e
  observável — `recebeu?` a confirma.
- `curtidas`/`reposts` raspam o HTML público porque a
  API de reações não existe: o escopo
  `reactions:read` está definido e consentível, mas
  nenhuma rota o usa (**lumen/trama#105**). A página
  canônica é superfície pública real do software; a
  fragilidade é nomeada aqui, não escondida.

## A barreira da rede selada (lumen/trama#103)

Mesmo onde a superfície existe, a rodada viva tem uma
barreira anterior a qualquer passo: o fetcher
anti-SSRF do Trama (`GuardedFetcher::new()`, o do
binário) bloqueia **todo** IP não público, e a
allowlist exata dele só existe em teste
(`for_tests`), sem knob de configuração. Na rede
selada da bancada, `probe.local` resolve pra IP
privado: o Trama não busca o actor da alice, não
entrega na inbox dela e não resolve o actor de quem
lhe escreve. É o análogo exato do que o GoToSocial
resolve com `http-client.allow-ips` escopado (aqui,
ticket #33) — e lá a knob é do software, não da
bancada. **A bancada não contorna**: sem a knob, a
rodada viva registra a federação barrada na fonte,
com o dono nomeado (trama#103), em vez de a bancada
reescrever a guarda do SUT por fora.

**Atualização do #86 (a renumeração do #84):** desde
aquele ciclo a rede selada usa a faixa **global**
`45.148.10.0/24`. A guarda do Trama julga o IP
resolvido — e IP global passa nela: no ambiente da
bancada, o bloqueio desta seção se dissolve **sem
tocar no Trama** (a medição está no #84). A guarda de
produção segue exatamente como está, o trama#103
segue aberto como pedido do consumidor, e uma nova
rodada viva do Trama é chamada separada da Lumen —
não é consequência automática deste ciclo.

## Executor da coreografia (`runner/rodada.sh`)

O runner é a única peça que conhece a coreografia
(SPEC-001): pré-checagens (nenhum projeto da bancada
de pé — `ERR_BANCADA_OCUPADA`; janela de RAM —
`ERR_BANCADA_SEM_JANELA`), subida dos dois harnesses,
provisionamento dos dois lados, passos 0–10 com toda
confirmação por `esperar` sobre as observações dos
drivers, **pacote de auditoria** no formato da SPEC e
`down -v` dos dois projetos no fim — também em caso de
falha, com o veredito registrado antes de derrubar.
Essa última frase é uma garantia **estrutural**, não
um passo da coreografia: ver a derrubada garantida,
abaixo.

- Passo sem a operação no driver (capacidades) recebe
  veredito `não suportado` **com a lacuna nomeada** —
  é contra a declaração que o runner julga, nunca por
  chute (regra da SPEC).
- Passo que depende de passo falho/não suportado
  recebe o mesmo veredito com a dependência nomeada;
  os passos independentes seguintes **rodam mesmo
  assim** quando a dependência é só de suporte (a
  rodada inaugural existe pra mapear o que funciona,
  não pra parar no primeiro buraco) — mas falha de
  **execução** (erro nomeado, timeout) para a rodada
  no passo, como a SPEC manda.
- A linha da rodada é **acrescentada** a
  `docs/INTEROPERABILIDADE.md` (nunca reescrita): uma
  linha por rodada, com veredito por passo e as
  idiossincrasias/lacunas na nota.
- **A derrubada é estrutural, não um passo**
  (correção do ticket #39): no desenho original, quem
  derrubava era o passo 10 — que só executa se a
  rodada **chegar** a ele. Quando o provisionamento de
  um lado falhava, o runner saía nomeado
  (`ERR_BANCADA_PROVISIONAMENTO`) antes do passo 10 e
  o lado que já subiu ficava de pé na área da bancada:
  foi o que a rodada inaugural redespachada
  (tulipa-infra#378) deixou atrás de si. Agora, a
  partir do momento em que a subida começa, o runner
  arma um **trap de saída**: qualquer saída — sucesso,
  falha de provisionamento, falha de passo, sinal —
  executa `down -v` nos **dois** projetos, preservando
  o pacote já gravado e o código de saída original da
  rodada (o trap limpa; quem julga continua sendo a
  rodada). O passo 10 segue existindo no caminho
  normal: é ele quem **registra o veredito** da
  derrubada no `passos.jsonl` — e a função de derrubada
  é a mesma, chamada uma vez só: trap depois do passo
  10 é no-op, e rodada que morre antes dele derruba
  sem veredito de passo 10, porque quem morreu foi a
  rodada, não a limpeza. E a derrubada tem **ordem**
  (correção do ticket #41): desce o Trama **antes**
  do GoToSocial — quem usa a rede externa sai antes
  de quem a possui. Na ordem original (GtS primeiro),
  os contêineres do Trama ainda ligados à
  `bancada-gotosocial_bancada` impediam o `down` do
  dono de removê-la, e o `down` do Trama não remove
  rede `external: true`: a rodada inaugural na main
  `909c472` (tulipa-infra#378) deixou a rede órfã na
  área, removida à mão na limpeza. A suíte afirma a
  ordem das invocações de `down` (Trama antes de
  GtS), não só a contagem — o stub do docker
  registra o projeto de cada `down`. No modo
  `E2E_PULAR_PROVISIONAMENTO` o runner não sobe nada,
  então não arma trap nenhum: a derrubada do passo 10
  continua sendo a do caminho normal.
- **Quem reinicia um daemon na fiação conjunta paga
  a espera do boot** (correção do ticket #45): o
  runner anexa a CA do Trama ao bundle do GoToSocial
  e reinicia o daemon pra ele reler a confiança — e a
  primeira versão retornava no `Started`, sem esperar
  o boot. O passo 0 resolve em ~1s e o passo 1 batia
  no Caddy com o GtS ainda subindo: `HTTP 503`, e os
  passos 2–9 caíam como dependentes — foi o placar
  da rodada inaugural na main `29887a7`
  (tulipa-infra#378): dois provisionamentos verdes
  pela primeira vez, coreografia executada, 2 passam
  e 9 falham de uma causa só. A régua: depois do
  restart, o `provisiona()` espera o boot com gatilho
  nomeado (`GTS_REINICIO_CONJUNTO`, sonda
  `GET /api/v1/instance` pelo wrapper da sonda do
  harness, o mesmo transporte das outras sondas do
  runner) e só retorna com o daemon respondendo;
  boot não confirmado é `ERR_BANCADA_PROVISIONAMENTO`.
  A guarda mora nos stubs: cada Caddy gera a **sua**
  PKI, então a raiz extraída é distinta por harness —
  com a mesma raiz de mentira nos dois stubs, o
  append e o restart conjunto nunca aconteciam
  offline e o caminho inteiro era invisível; e o
  knob `E2E_STUB_BOOT_FALHA_ATE` faz a API do stub
  responder 503 em tudo depois de um restart até as
  sondas de boot confirmarem, como o daemon fora do
  ar de verdade.
- **O pacote coleta os logs ANTES de derrubar**
  (correção do ticket #45): a coleta morava no
  fechamento do pacote, que roda depois do passo 10
  — e o passo 10 derruba. Contêiner removido não tem
  log: `logs/gotosocial.log` e `logs/trama.log`
  saíram com 0 bytes na rodada inaugural na main
  `29887a7`. A ordem estrutural é coletar →
  derrubar: a coleta é função própria, chamada pelo
  passo 10 antes da derrubada (que segue estrutural,
  pelo trap, na ordem Trama→GtS). A suíte afirma a
  ordem na sequência do stub do docker (os dois
  `logs` antes dos dois `down`) e o conteúdo dos
  logs do pacote.
- **A causa da falha de driver viaja pelo arquivo,
  e é a linha nomeada** (correção do ticket #45): a
  ação de driver roda em subshell (a substituição de
  comando que captura a saída), então variável que o
  `_drv` grava não persiste no pai — o
  `passos.jsonl` e a tabela registravam `ação saiu 2:`
  sem causa na rodada inaugural na main `29887a7`. A
  fonte única é o arquivo que o `_drv` já grava a
  cada chamada (`transcricao/.<lado>.err`): o
  `ultimo_erro` lê **dele** a linha do erro nomeado
  (`ERR_*`); sem linha nomeada, vale a última linha
  significativa — nunca a primeira cega (o `head -n 1`
  de ontem pegaria o `Creating` do compose antes do
  `ERR_DRIVER_*`).
- **O pacote não carrega segredo — por construção e
  por varredura** (correção do ticket #37; a primeira
  versão gravava os tokens dos dois drivers em texto
  plano nos wrappers `bin/drv-a`/`drv-b` do pacote, e
  o pacote é justamente o artefato que se anexa a
  ticket e se referencia em commit). Por construção:
  os wrappers que o runner monta **não trazem o valor
  do token** — eles o resolvem na invocação, lendo o
  `.env` do harness (que mora fora do pacote); o
  mesmo arquivo é o wrapper vivo da rodada e o modelo
  que o pacote guarda. Por varredura: antes de
  escrever a linha da tabela, o fechamento do pacote
  procura os valores de `E2E_GTS_TOKEN`,
  `E2E_GTS_SENHA_ALICE`, `E2E_TRAMA_TOKEN` e
  `E2E_TRAMA_SENHA_BIA` (lidos dos `.env` dos dois
  harnesses) em **todos** os arquivos do pacote —
  logs, transcrição, corpus, `rodada.json`; achou
  qualquer um, a rodada morre nomeada
  `ERR_PACOTE_SEGREDO`, listando os arquivos
  ofensores (nunca os valores), e a tabela não ganha
  linha de um pacote sujo. A prova negativa faz parte
  da suíte: tokens canário não aparecem em arquivo
  nenhum do pacote, e um vazamento plantado na
  transcrição dispara o erro nomeado.

## Provas offline (sem contêiner)

- `tests/trama.sh` — a suíte de contrato do #4 nas
  combinações do molde do #5: falso × trama e
  trama × falso sobre o stub da API do Trama
  (`tests/stubs/trama-curl.sh`), que simula as
  superfícies do Trama **e** a descoberta AP do par
  sobre a mesma rede falsa do driver falso. O
  veredito esperado é o honesto: forma verde, e os
  passos que dependem de `seguir`/`bloquear`/
  `seguidoras`/`seguindo` saem `não suportado`
  nomeados — a suíte sai 0 porque `não suportado` não
  é falha (regra da SPEC), e o relatório nomeia cada
  um com a lacuna.
- `tests/trama-driver.sh` — testes diretos do driver:
  vocabulário de erros, as 9 operações declaradas
  contra o stub, idempotências e as precisões
  booleanas das observações.
- `tests/provisionar-trama.sh` — o provisionamento
  sobre o stub do docker, no molde do
  `provisionar-gotosocial.sh`; cobre também o pino
  (o `env.example` versionado tem que trazer o pino
  preenchido em SHA completo) e a geração do wrapper
  em paridade com o do GoToSocial (ticket #37).
  Cobre ainda as guardas do ticket #39: **todo**
  digest pinado nos composes do instrumento tem
  formato válido (`sha256:` + 64 hex) — o digest de
  66 hex que matou a rodada redespachada no
  `TRAMA_SOBE` quebra aqui — e os caminhos que o
  provisionamento e o compose usam dentro do
  contêiner do SUT conferem com a fixture do layout
  real do `Dockerfile` pinado
  (`tests/fixtures/layout-trama.txt`) — o
  `/app/trama-identity` presumido quebra aqui.
  Cobre ainda a extração da CA sob espera nomeada
  do ticket #41: a CA que aparece só na N-ésima
  tentativa (o stub falha o `cp` as primeiras
  vezes) provisiona verde, e a que nunca aparece
  morre `ERR_PROVISIONAMENTO_CA` depois de
  esgotada a espera.
- `tests/runner.sh` — o executor roda a coreografia
  **inteira** contra stubs dos dois lados (falso ×
  falso e gotosocial-stub × trama-stub) e o pacote de
  auditoria é conferido peça por peça: `rodada.json`,
  `passos.jsonl` com veredito por passo, transcrição,
  logs e a linha acrescentada à tabela (numa cópia
  temporária dela). Na configuração de provisionamento
  real sobre stubs (sem `E2E_PULAR_PROVISIONAMENTO`),
  cobre o pacote sem segredo do ticket #37: a rodada
  com tokens canário fecha verde sem canário em
  arquivo nenhum do pacote, e o vazamento plantado
  na transcrição morre `ERR_PACOTE_SEGREDO` antes da
  linha da tabela. E cobre a derrubada estrutural do
  ticket #39: com uma **falha plantada no
  provisionamento do segundo lado** (o pino do Trama
  divergente, com o GoToSocial já de pé), a rodada
  morre `ERR_BANCADA_PROVISIONAMENTO` com a saída 2
  da falha original — e o registro do stub mostra o
  `down -v` dos **dois** projetos, executado pelo
  trap, sem passo 10 no `passos.jsonl`. E afirma a
  **ordem** da derrubada do ticket #41 — o `down`
  do Trama antes do do GoToSocial, registrado
  projeto a projeto pelo stub — na configuração da
  falha plantada e na de provisionamento real.

As três correções do ticket #39 nasceram do laudo da
rodada inaugural redespachada (tulipa-infra#378): a
rodada mediu o instrumento antes de medir a
federação, e cada defeito virou guarda mecânica —
digest com formato validado, caminho conferido
contra fixture, derrubada por trap. A prova delas ao
vivo é o novo redespacho do #378, na seção seguinte.

As correções do ticket #41 nasceram do laudo da
rodada inaugural na main `909c472` (tulipa-infra#378):
a corrida da extração da CA contra a PKI do Caddy
virou espera nomeada `TRAMA_CA`, a derrubada que
funcionou mas deixou a rede órfã ganhou ordem
(Trama antes do GtS), e a primeira espera com
guarda do provisionamento expôs — e corrigiu — a
âncora da árvore que faltava no harness copiado
(`E2E_TRAMA_DRIVER`, com morte nomeada
`ERR_PROVISIONAMENTO_ARVORE`). A prova delas ao
vivo é o novo redespacho do #378, na seção
seguinte.

A correção do ticket #43 nasceu do laudo da rodada
inaugural na main `58b4632` (tulipa-infra#378): com
as correções do #41 todas provadas ao vivo, o
provisionamento do Trama foi até a confirmação do
ator e morreu nela — a busca sem o Accept de
ActivityPub, contra a negociação de conteúdo do
SUT. O defeito virou a régua da seção de
provisionamento (superfície AP se busca com o
Accept de AP) e guarda mecânica no registro de
cabeçalhos dos stubs. A prova dela ao vivo é o
quinto redespacho do #378, na seção seguinte.

As correções do ticket #45 nasceram do laudo da
rodada inaugural na main `29887a7` (tulipa-infra#378):
a primeira rodada com os dois provisionamentos
verdes e a coreografia executada — passo 0 e passo
10 verdes, e os outros 9 passos caindo de três
defeitos do caminho do runner (o restart conjunto
sem espera de boot, os logs coletados depois da
derrubada, a causa da falha perdida no subshell).
Os três viraram as réguas da seção do executor
(quem reinicia paga a espera do boot; coletar
antes de derrubar; a causa viaja pelo arquivo,
como a linha nomeada) e guardas mecânicas nos
stubs e na suíte do runner. A prova delas ao vivo
é o sexto redespacho do #378, na seção seguinte.

## Pendência nomeada: a rodada viva (pós-merge, via AGY)

A rodada viva **não** roda desta VM (sem runtime de
contêiner): ela é despachada depois do merge, por
veículo no `lumen/tulipa-infra`, executada pela AGY na
área da bancada do obizero (tulipa-infra#188), no
molde das rodadas do tulipa-infra#303. Roteiro:

1. Checkout deste repo na main pós-merge e do
   `lumen/trama` no commit pinado em
   `servidores/trama/env.example` (`E2E_TRAMA_COMMIT`)
   — os dois como irmãos na área da bancada
   (`<área>/e2e_ap_federation` e `<área>/trama`).
2. `.env` das rodadas a partir dos `env.example` dos
   dois harnesses e dos dois drivers: senhas geradas
   na hora, só nos `.env` locais; nenhum valor em
   ticket, log ou comentário.
3. Rodar `runner/rodada.sh` com `E2E_RUN_ID` nomeado
   (`trama-gts-inaugural-1`): ele sobe os dois
   harnesses na rede selada compartilhada, provisiona
   os dois lados, executa os passos 0–10, grava o
   pacote em `rodadas/<run_id>/` e derruba tudo com
   `down -v` nos dois projetos.
4. Anexar o pacote (ou o caminho dele na área) e o
   veredito por passo ao ticket #6; a linha da tabela
   volta pra este repo como commit posterior
   referenciando a rodada — a tabela é histórica,
   quem escreve nela é a rodada, não a memória.
5. Sem contorno manual: defeito novo do instrumento
   volta pra este repo com a saída real; defeito do
   Trama vira ticket no `lumen/trama` (os cinco
   iniciais são #101–#105).
6. A primeira preparação desta rodada (tulipa-infra#378,
   2026-12-23) parou antes de subir contêiner e achou
   três defeitos do instrumento — o pino vazio, a rede
   divergente com o wrapper pobre, e os tokens em
   texto plano no pacote — corrigidos no ticket #37
   (pino preenchido com teste anti-vazio, nome
   canônico conferido nos dois preflights, wrapper em
   paridade, pacote sem segredo por construção e por
   varredura). O redespacho do #378, com esta correção
   mergeada, é a prova viva dela. A expectativa registrada
   **antes** da rodada: sem o trama#103, a federação
   entre os dois lados é barrada pelo fetcher do
   Trama na fonte — a rodada mede exatamente onde,
   com a transcrição no pacote.
7. **Pendência cumprida (2026-12-24)**: a rodada
   inaugural completou no sexto redespacho do
   tulipa-infra#378, na main `511b975` — **RODADA:
   SEM FALHAS**, exit 0, sem contorno manual. Os
   dois provisionamentos verdes e a coreografia
   executada: passos 0, 1 e 10 passam; passos 2–9
   não suportados, com a causa raiz nomeada no
   pacote (operação seguir não declarada pelo
   lado b, no passo 2 — o buraco é do Trama,
   trama#101). O pacote de auditoria está
   arquivado como anexo do ticket #6 e a primeira
   linha da tabela de interoperabilidade foi
   entregue pelo ticket #47, preenchida do pacote.

## Decisões recusadas

- **Publicar imagem do Trama em registro pra pinar
  digest**: infra nova (registro, credencial, esteira)
  pra um problema que o build do checkout irmão
  resolve; o pino é o commit, conferido pelo
  provisionamento.
- **Driver declarar `seguir` imitando Follow por fora
  do Trama** (ex.: o runner assinar um Follow com a
  chave da bia): a chave é do SUT e o ato é dele; um
  Follow que o software não emitiu provaria a
  bancada, não o Trama. O buraco é do Trama
  (trama#101) e o veredito o nomeia.
- **`seguidoras`/`seguindo` devolvendo o handle do
  par quando a contagem é 1**: fabricar observação de
  contagem é mentir a sonda — o wait trigger passaria
  a "confirmar" fatos que ninguém observou.
- **`bloquear` pelo formulário do painel com sessão e
  CSRF**: é clique em UI por outro nome; o contrato
  proíbe, e a lacuna é do Trama (trama#104).
- **Relaxar a guarda SSRF do Trama a partir da
  bancada** (patch no checkout, build com `for_tests`,
  IP público falso pra `probe.local`): mexer no SUT
  por fora invalida a rodada; a knob é decisão do
  Trama (trama#103), como a do GoToSocial foi dele.
- **Rede própria separada pro harness do Trama**: a
  rodada é **entre** os dois lados; duas redes seladas
  isoladas federariam nada. Uma rede só, compartilhada,
  com o passo 0 provando o selo dos dois lados.
