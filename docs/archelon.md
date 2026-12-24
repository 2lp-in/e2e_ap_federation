# Archelon: tested server ensaiando o Mastodon (tickets #19 e #49)

O archelon é o segundo *tested server* (SUT) do
instrumento: um servidor ActivityPub de verdade, de
fora da casa (projeto do Adriano, alteronauta), que
fala a API do Mastodon e autentica automação com
token de CLI, sem dança OAuth. O papel dele aqui é
o ensaio barato do driver do Mastodon (ticket #7):
em vez de subir os ~3 GiB do Mastodon pra descobrir
a forma do driver, a bancada roda contra um alvo
leve que expõe a mesma superfície — binário único e
SQLite. O test server continua sendo o GoToSocial
pinado do ticket #5; o archelon **não** serve de
test server (não tem conta observadora separada do
SUT e a coreografia pede dois papéis).

Este documento é o desenho das peças do #19 neste
repo — harness (`servidores/archelon/`) e driver
(`drivers/archelon/`) — e o registro honesto do
que a superfície real do archelon sustenta. O mapa
completo da leitura da fonte dele (CLI, config,
API, ActivityPub) está no ticket #19 (comentário
24168); aqui mora a parte permanente. A integração
com o executor (`runner/rodada.sh`, SUT
selecionável) é o ticket #50, filho B do #19.

## O software, como ele é

- Servidor ActivityPub de **usuária única por
  desenho**: a instância hospeda exatamente uma
  conta — servir mais não é objetivo do produto.
  Em Rust, **binário único estático** (musl),
  **SQLite** e uma pasta de mídia. Sem interface
  web: só as páginas do fluxo OAuth e um perfil
  estático em `/@usuária`.
- Licença AGPL-3.0-only. Versões em calendário
  `YY.M.patch`; a release pinada nesta frente é a
  **26.12.9**.
- **Distribuição**: as releases oficiais carregam
  o tarball `archelon-<versão>-linux-amd64.tar.gz`
  e o `SHA256SUMS`. A CI dele **não publica
  imagem** (as tags do registro param em 26.12.7);
  o `Containerfile` oficial empacota o binário da
  release sobre `gcr.io/distroless/static-debian12:nonroot`,
  processo como `nonroot` (uid 65532), dados em
  `/data`, config em `/data/archelon.toml`.
  → Diferença pro Trama (que builda do checkout
  irmão): aqui **a fonte oficial é a release**; o
  pino é versão + sha256 do tarball, conferido
  pelo provisionamento antes de qualquer uso.
- **CLI** (conferida na fonte): `init --domain D
  --username U [--base-url URL]` cria config +
  banco + par RSA das assinaturas + par VAPID e
  **recusa** config/banco já existentes; username
  e base_url são finais depois dele. `serve` é o
  padrão. `token create [--scopes LISTA]` emite o
  token de automação: escopos separados por
  vírgula ou espaço, e o token sai **sozinho no
  stdout** (a explicação vai pro stderr) — parse
  limpo. Só o hash do token é guardado. `passwd`
  define a senha das páginas OAuth — a bancada
  **não define**: a automação é 100% token de CLI,
  o caminho que o próprio projeto documenta.
- **Configuração**: toda chave do `archelon.toml`
  pode ser sobrescrita por env
  `ARCHELON_<SEÇÃO>__<CHAVE>`. Os ajustes da
  bancada vão por env no compose, sem editar o
  arquivo que o `init` gera.
- **ActivityPub**: WebFinger, host-meta, NodeInfo;
  ator, inbox compartilhada e inbox da conta,
  outbox; HTTP Signatures cavage + **RFC 9421**
  (double-knock após 400/401); fila de entrega com
  backoff sobre SQLite; dedup por `id` de
  atividade.
- **API Mastodon**: compatível com o Mastodon de
  referência 4.8.0-alpha.3 (API 11); a doc de
  compatibilidade dele afirma que nenhum endpoint
  da superfície documentada responde 501.

## Harness (`servidores/archelon/`)

- **Imagem a partir da release pinada**: o
  provisionamento baixa o tarball oficial da
  versão pinada (`E2E_ARCHELON_VERSAO`), confere
  o sha256 (`E2E_ARCHELON_SHA256`) contra o pino
  antes de extrair — divergência é
  `ERR_PROVISIONAMENTO_PINO` nomeado — e extrai
  o binário pra `bin/` (fora do git). O tarball
  oficial empacota tudo num subdiretório de topo
  `archelon-<versão>-linux-amd64/` (o binário
  dentro dele): a extração é com
  `--strip-components=1`, pra o binário pousar
  em `bin/archelon`, e a checagem do binário
  extraído segue nomeada — foi a rodada viva do
  tulipa-infra#406 que mediu o layout real (a
  fixture da suíte o reproduz, ticket #53). O
  temporário do download é limpo por trap de
  saída: qualquer aborto depois do download —
  sha divergente, extração ou a checagem do
  binário — não o deixa órfão. O
  `Dockerfile` do harness é o molde do
  `Containerfile` oficial: base distroless pinada
  por digest, `COPY` do binário, dados em `/data`.
  Os caminhos que o harness usa (binário em
  `/usr/local/bin/archelon`, config em
  `/data/archelon.toml`, porta 3000, uid 65532)
  são conferidos pela suíte contra a fixture
  `tests/fixtures/layout-archelon.txt`, extraída
  da fonte oficial — a guarda do #39 contra
  caminho presumido.
- **Um serviço `archelon`**, no modo de um
  domínio: `tested.local`, usuária única `bia`.
  Tetos: 512 MiB / 1 CPU (binário único + SQLite,
  comparável ao GoToSocial); Caddy 128 MiB /
  0,25; sonda 64 MiB / 0,25. O conjunto da rodada
  (GtS + SUT + Caddys) fica dentro do teto da
  SPEC-001 pra linha do GoToSocial.
- **Borda TLS e rede**: na rodada conjunta, os
  dois harnesses compartilham a rede selada da
  bancada. O compose deste harness declara a rede
  **externa** com o nome canônico
  `bancada-gotosocial_bancada` e o provisionamento
  confere, em preflight nomeado
  (`ERR_PROVISIONAMENTO_REDE`), que a rede
  declarada é a canônica e que ela existe — o
  dono da rede é o harness do GoToSocial, que a
  cria; sozinho, este harness não sobe (a prova
  solo deste SUT é a certificação offline; a
  rodada é sempre conjunta). Nenhuma porta
  publicada: o acesso do host é pela sonda
  efêmera dentro da rede, em paridade com os
  outros harnesses (decisão do #22).
- **A barreira da rede selada tem knob** (o
  anti-caso do lumen/trama#103): o archelon
  declara `[federation] allow_private_addresses`
  — "tests only" — que destrava fetch e entrega
  pra IPs privados; a bancada liga pela env
  `ARCHELON_FEDERATION__ALLOW_PRIVATE_ADDRESSES=true`.
  Sem ela, o cliente HTTP com guarda SSRF
  recusaria `probe.local` na LAN da bancada.
- **Confiança na CA**: o verificador de
  plataforma (rustls-native-certs) lê
  `SSL_CERT_FILE`. O harness monta o diretório
  `.bancada` em `/ca` e aponta
  `SSL_CERT_FILE=/ca/ca-bundle.crt`, o bundle com
  a raiz deste harness e a raiz extra do runner
  (`E2E_BANCADA_CA_EXTRA`, a do GoToSocial na
  rodada conjunta) — a mesma receita que a
  bancada de federação do próprio archelon usa
  contra 19 servidores. A CA deste harness é
  extraída sob espera nomeada (`ARCHELON_CA`),
  com a régua de permissões do #24.
- **Provisionamento determinístico**
  (`provisionar.sh`, molde do Trama):
  1. preflights nomeados — pinos com formato
     válido (versão não vazia, sha256 de 64 hex,
     digest da base de 64 hex), rede canônica
     declarada e existente, `compose config`
     válido;
  2. download + conferência do tarball e extração
     do binário (pulados quando o binário extraído
     já confere com o pino);
  3. Caddy sobe e a CA é extraída sob espera
     nomeada; o bundle é montado;
  4. one-off de **preparo**: o volume de dados
     nasce com o dono certo (uid 65532, o
     `nonroot` da imagem) antes de qualquer
     escrita do serviço — régua do #24, nada nasce
     do daemon com dono errado;
  5. `init` como one-off (`compose run`), com
     `--domain tested.local --username bia` —
     idempotente: WebFinger da bia respondendo
     dispensa o init (ele recusaria o banco
     existente, e a recusa é o sinal, não um
     erro);
  6. serviço sobe; espera nomeada de boot
     (`ARCHELON_BOOT`, `GET /api/v2/instance`);
  7. **token da bia** via `archelon token create`
     pelo `exec` no contêiner, com escopos
     `read,write,follow`: o stdout limpo é o
     token, gravado no `.env` do harness
     (`E2E_ARCHELON_TOKEN`); numa segunda
     execução, o token gravado é reaproveitado se
     ainda autentica (`verify_credentials`) —
     provisionamento verde 2× seguidas sem girar
     token;
  8. verificações nomeadas `ARCHELON_WEBFINGER`,
     `ARCHELON_ATOR` e `ARCHELON_OUTBOX` pela
     sonda, seguindo o link `self` do WebFinger
     (sem presumir o caminho do ator), com
     `Accept: application/activity+json` nas
     superfícies AP (régua do #43; o WebFinger
     não declara o Accept).
- **Âncora de árvore**: quando o runner copia o
  harness pra área temporária da rodada, a raiz
  deixa de ser a do checkout; o provisionamento
  ancora a lib e os stubs pela env
  `E2E_ARCHELON_DRIVER` que o runner exporta, e
  morre nomeado (`ERR_PROVISIONAMENTO_ARVORE`)
  sem ela — a lição do #41.
- **Wrapper da sonda em paridade**: o acesso do
  host à rede selada é o contêiner sonda efêmero
  (`--profile sonda`, `-T --no-deps`, montagens
  de identidade `.bancada:/ca:ro` + raiz + tmp +
  estado, `--cacert /ca/ca-bundle.crt`), a mesma
  forma dos harnesses do GoToSocial e do Trama —
  divergência entre os wrappers é defeito, e a
  suíte confere a paridade.
- **Rate limits ficam ligados**: o archelon
  limita por IP no padrão Mastodon (429). A chave
  pra desligar é "tests only" e desligar mudaria
  o SUT sob teste; a bancada não desliga. Se uma
  rodada viva esbarrar em 429, o achado volta
  nomeado, não contornado.

## Driver (`drivers/archelon/driver.sh`)

Irmão do driver do GoToSocial: a superfície é a
mesma API Mastodon, muda o prefixo de env
(`E2E_ARCHELON_*`, URL padrão
`https://tested.local`) e o papel (SUT). Pelo
contrato do #4, o driver declara as **13
operações** — a superfície real do archelon cobre
todas (mapa no ticket #19):

| Operação | Superfície |
|---|---|
| seguir | `POST /api/v1/accounts/:id/follow` |
| postar | `POST /api/v1/statuses` |
| responder | `POST /api/v1/statuses` com `in_reply_to_id` |
| curtir | `POST /api/v1/statuses/:id/favourite` |
| repostar | `POST /api/v1/statuses/:id/reblog` |
| bloquear | `POST /api/v1/accounts/:id/block` |
| deletar | `DELETE /api/v1/statuses/:id` |
| recebeu? | `GET /api/v1/accounts/:id/statuses` + busca v2 com resolve |
| seguidoras | `GET /api/v1/accounts/:id/followers` |
| seguindo | `GET /api/v1/accounts/:id/following` |
| curtidas | `favourites_count` do status |
| reposts | `reblogs_count` do status |
| sumiu? | `GET /api/v1/statuses/:id` → 404 |

- Sempre via API com o token da bia, nunca UI. Os
  erros são os nomeados do contrato
  (`ERR_DRIVER_ARGUMENTO`, `ERR_DRIVER_HTTP`,
  `ERR_DRIVER_RESPOSTA`, `ERR_DRIVER_TIMEOUT`).
- `seguir` e `bloquear` resolvem o par pela
  conta: primeiro o `lookup` da API (que **só
  enxerga conta já conhecida** — ver o fato
  medido abaixo), e no 404 a **busca com
  resolução** (`GET /api/v2/search?type=accounts
  &resolve=true`), que é o caminho de federação
  de verdade do archelon: com `resolve` e um
  handle exato, a busca resolve por WebFinger e
  devolve a conta resolvida primeiro
  (`search_accounts` na fonte). Toda resolução
  de conta por handle do driver passa por esse
  um ponto (`conta_id_de`) — `seguir`,
  `bloquear` e a resolução do par pras
  observações e reações por corpus. Referências
  de post seguem o molde dos outros drivers:
  estado local primeiro, busca com resolve depois,
  sem presumir o formato de URI de ninguém.
- **Fato medido (rodada viva, tulipa-infra#406,
  2ª tentativa; correção no ticket #55)**: o
  `accounts/lookup` do archelon 26.12.9 **não
  resolve handle remoto** — é busca no banco
  local e 404 pro desconhecido, sem disparar
  WebFinger nenhum (o handler na fonte diz o
  mesmo: "só contas já conhecidas, sem
  WebFinger"). A primeira versão deste driver
  presumia o contrário e a rodada mediu o erro:
  o passo 2 (`seguir`) chamou o lookup da alice,
  o archelon respondeu sem conta e os passos
  3–9 caíram como dependentes. A presunção
  passava offline porque as suítes semeiam as
  usuárias como pré-existentes na rede do stub;
  a guarda do #55 faz o stub distinguir
  *existir no mundo* de *ser conhecida desta
  instância* — lookup só acha conta local ou já
  resolvida por esta instância, e a busca com
  `resolve=true` é quem resolve e marca
  conhecida.
- **Fato medido (rodada viva, tulipa-infra#406,
  4ª tentativa; correção no ticket #64)**: a
  mídia do archelon 26.12.9 é **síncrona** — o
  `POST /api/v2/media` processa em processo e
  responde **200** com a mídia pronta, `url`
  preenchida já na resposta do upload (doc do
  módulo `routes/media.rs` na fonte: "o
  processamento é síncrono, então a v2 responde
  200 como a v1, nunca 202"; o teste de contrato
  do autor sobe pela v2 e usa o `id` na hora,
  afirmando a fixture com `url` preenchida). E
  **não existe** `GET /api/v2/media/{id}`: a
  leitura de mídia solta é só a v1
  (`GET /api/v1/media/{id}`). A primeira versão
  deste driver presumia a semântica do Mastodon
  (upload 202 com `url: null`, prontidão sondada
  na v2) — presunção que a prosa do próprio
  autor alimenta (o README e o `docs/design.md`
  dele chamam a v2 de "async", contra o código
  e os contratos dele) — e a espera nomeada
  `ARCHELON_MIDIA` sondou por 120s uma rota
  inexistente, com a mídia pronta desde o
  upload: o passo 9 da 4ª tentativa morreu
  nomeado (`ERR_ESPERA_ARCHELON_MIDIA`) sem um
  erro sequer no log do archelon, que é o
  retrato de 404 de rota não registrada. A
  prontidão passa a ser lida **da resposta do
  upload** (`id` + `url` não nula; sem `url`
  pronta, erro nomeado, sem sondar o que não
  existe), e o stub reproduz a forma medida —
  POST 200 com `url`, GET na v2 respondendo
  404 — pra presunção não voltar invisível.
- O perfil da bia (`display_name`) é do config do
  harness, não do driver: `update_credentials`
  sem `allow_api_edits` é só-leitura no archelon,
  e editar perfil não é operação do contrato.
- Reações emoji existem no archelon (dialeto
  Pleroma/Akkoma), mas **não** são operação do
  contrato do #4: registradas no mapa, fora do
  driver.

## Provas offline (sem contêiner)

- `tests/provisionar-archelon.sh`: o
  provisionamento inteiro sobre os stubs do
  docker e da sonda — ordem estrutural (preparo
  antes do init, init antes do up, token depois
  do boot), idempotência do token em 2×, pino
  vazio/malformado e sha divergente morrendo
  nomeados, rede divergente e rede ausente, CA
  tardia e ausente, harness copiado com e sem a
  âncora, paridade do wrapper da sonda, layout
  contra a fixture e o `Accept` nas superfícies
  AP.
- `tests/archelon-driver.sh`: as verificações
  próprias do driver — `capacidades` declara as
  13, operação desconhecida e argumento faltando
  morrem com os erros nomeados.
- `tests/archelon.sh`: a certificação pela suíte
  de contrato do #4 nas três combinações do
  aceite do #19 — falso × archelon, archelon ×
  falso, archelon × archelon — cada uma em mundo
  novo, sobre o stub da API
  (`tests/stubs/archelon-curl.sh`), que simula o
  archelon sobre a mesma rede compartilhada do
  driver falso: os pares mistos enxergam o mesmo
  mundo. O veredito honesto esperado é a
  coreografia inteira verde (o archelon declara
  as 13 operações) — quem decide é a suíte.
- O stub simula a resolução de contas como o
  archelon real (fato medido do #55): a rede
  guarda quem *existe* (`contas/`) e, por
  instância (o host da URL), quem ela já
  *conhece* (`conhecidas/<host>/`). O `lookup`
  só responde conta local da instância ou remota
  já conhecida dela — handle remoto desconhecido
  é 404, sem resolução nem efeito colateral. A
  busca v2 com `resolve=true` e handle exato é
  quem resolve: marca a conta conhecida da
  instância e a devolve; sem `resolve`, a busca
  de contas só enxerga o que a instância já
  conhece. É esta simulação que faz a presunção
  antiga (lookup resolve) quebrar a suíte se
  voltar.
- O stub simula a mídia como a real medida
  (fato do #64): o `POST /api/v2/media`
  responde 200 com a mídia pronta e a `url` na
  resposta; o `GET /api/v2/media/{id}` responde
  404 (a rota não existe — a leitura de mídia
  solta é só a v1); e o knob
  `E2E_ARCHELON_STUB_MIDIA_SEM_URL=1` devolve o
  upload sem a URL pronta. A suíte do driver
  afirma a prontidão lida do upload, a morte
  nomeada sem postar no cenário do knob, os
  pinos diretos da forma e o pino no nível da
  chamada (nenhum GET de mídia sai do driver):
  é esta simulação que faz a presunção antiga
  (mídia assíncrona sondada na v2) quebrar a
  suíte se voltar.

## Executor (`runner/rodada.sh`, ticket #50)

A rodada GoToSocial × archelon é a mesma
coreografia da rodada inaugural, com o SUT
selecionado pelo ambiente:

- `E2E_SUT=archelon` escolhe o SUT; sem a variável,
  o padrão é `trama` e o comportamento é
  **idêntico** ao da rodada inaugural — a seleção
  não muda nada do caminho do Trama (as
  configurações antigas da suíte do runner provam).
  Valor desconhecido morre nomeado
  (`ERR_BANCADA_CONFIG`) nas pré-checagens, antes
  de subir qualquer contêiner.
- O que a seleção troca, e só isso: o diretório do
  harness do SUT (`E2E_ARCHELON_DIRETORIO`), o
  provisionamento chamado (o deste harness, com a
  âncora `E2E_ARCHELON_DRIVER` e a CA do GoToSocial
  como extra do bundle), o wrapper `drv-b` do
  pacote (prefixo `E2E_ARCHELON_*`, token resolvido
  do `.env` do harness na invocação — a tranca do
  #37), as chaves da varredura de segredo do pacote
  (no archelon, só o token: não há senha), o nome
  do log do SUT no pacote (`archelon.log`), a
  ordem da derrubada (o SUT antes do GoToSocial, a
  régua do #41) e o nome/versão do SUT em
  `rodada.json` e na linha da tabela (padrão:
  `Archelon` e a versão da release do
  `.env`/`env.example` do harness;
  `E2E_SUT_NOME`/`E2E_SUT_VERSAO` continuam
  vencendo quando passados).
- A fiação conjunta é a mesma: a CA do SUT é
  anexada ao bundle do GoToSocial com restart e a
  espera nomeada do boot (`GTS_REINICIO_CONJUNTO`,
  ticket #45) — quem reinicia paga a espera, com
  qualquer SUT.
- O veredito honesto esperado da configuração
  offline (drivers reais sobre os stubs): a
  coreografia inteira passa, porque o archelon
  declara as 13 operações — diferente da rodada do
  Trama, onde os passos 2–9 caem nomeados pela
  lacuna do lumen/trama#101. Quem decide é a
  suíte (`tests/runner.sh`, configurações do
  archelon), e a rodada viva é quem confirma
  contra os softwares de verdade.

## Pendência nomeada: a rodada viva (pós-merge, via AGY)

A rodada viva GoToSocial × archelon **não** roda
desta VM (sem runtime de contêiner): ela é
despachada depois do merge dos filhos A (#49) e
B (#50), por veículo próprio no
`lumen/tulipa-infra`, executada pela AGY na área
da bancada do obizero (tulipa-infra#188), no
molde das rodadas do tulipa-infra#303/#378.
Roteiro:

1. Checkout deste repo na main pós-merge, na área
   da bancada. (O archelon não precisa de checkout
   irmão: o binário vem da release oficial pinada,
   baixado pelo provisionamento.)
2. `.env` das rodadas a partir dos `env.example`
   dos harnesses e dos drivers: o token da bia é
   criado pelo provisionamento e gravado no `.env`
   local; nenhum valor em ticket, log ou
   comentário.
3. Rodar `runner/rodada.sh` com `E2E_SUT=archelon`
   e `E2E_RUN_ID` nomeado (ex.:
   `archelon-gts-ensaio-1`): ele sobe os dois
   harnesses na rede selada compartilhada,
   provisiona os dois lados, executa os passos
   0–10, grava o pacote em `rodadas/<run_id>/` e
   derruba tudo com `down -v` nos dois projetos.
4. Anexar o pacote (ou o caminho dele na área) e
   o veredito por passo ao ticket #19; a linha da
   tabela de interoperabilidade volta pra este
   repo como commit posterior referenciando a
   rodada.
5. Sem contorno manual: defeito novo do
   instrumento volta pra este repo com a saída
   real; defeito do archelon é registrado com
   dono (projeto do Adriano) — a bancada não
   conserta o SUT, ela o mede.
6. A expectativa registrada **antes** da rodada: o
   archelon declara as 13 operações e tem a knob
   da rede selada que o Trama não tem, então a
   coreografia tende a rodar inteira; os pontos
   de atenção nomeados são a desreferência do
   ator da alice pelo archelon sob o Authorized
   Fetch do GoToSocial 0.22.6 (a sonda prova o
   caminho inverso; o caminho do SUT é da rodada)
   e os rate limits ligados.

A primeira tentativa da rodada (tulipa-infra#406,
run `archelon-gts-ensaio-1`, 2026-12-24) parou
no provisionamento do archelon, antes da
coreografia: o tarball baixado e conferido
empacota tudo num subdiretório de topo e a
extração presumia o binário na raiz — defeito do
instrumento, corrigido no ticket #53 (com o
temporário de download órfão no aborto, da
mesma seção). A pendência segue a mesma: o
redespacho do tulipa-infra#406 pós-merge do #53.

A segunda tentativa (redespacho na main
`736f610`, pós-merge do #53) teve os dois
provisionamentos verdes e a coreografia rodando:
3 passam (0, 1, 10), 8 falham, 0 não suportados —
o passo 2 mediu o fato do `accounts/lookup` sem
resolução (acima, no driver) e os passos 3–9
caíram como dependentes dele. Defeito do
instrumento (a presunção era do driver, não do
archelon), corrigido no ticket #55. A correção
pousou neste repo no ciclo do #55: o driver
resolve o handle remoto pela busca com
`resolve=true` no 404 do lookup, e o stub simula
o comportamento medido (existir ≠ ser conhecida)
— a presunção antiga quebra a suíte se voltar. A
pendência segue a mesma: o redespacho do
tulipa-infra#406 pós-merge do #55.

A terceira tentativa (redespacho na main
`c8deaa1`, pós-merge do #55) teve os dois
provisionamentos verdes e a coreografia rodando,
no mesmo placar: 3 passam (0, 1, 10), 8 falham,
0 não suportados. O passo 2 avançou a camada
inteira que o #55 corrigiu — o handle resolveu
pela busca com `resolve=true`, o archelon buscou
o WebFinger da alice e o GoToSocial
desreferenciou a bia inteira — e o `seguir`
voltou rc=0 com o Follow **entregue**: o POST ao
inbox da alice respondeu 202. A confirmação
`PASSO2_SEGUIDORAS` expirou nos 120s sem a bia
aparecer nas seguidoras da alice, e os passos
3–9 caíram como dependentes. A investigação do
ticket #57, sobre o pacote da tentativa
(arquivado no #19), mediu o resto no log do
GoToSocial: no mesmo segundo do POST, o worker
dele registrou o processamento do Follow
(`ProcessFromFediAPI`, a dupla interna (Create,
Follow) que o GtS usa pra criação de relação) —
e depois **nada**: nenhuma materialização na API
de followers da alice (lida sem parar pelos
120s), nenhum `Accept` de volta, nenhum erro,
nenhum rastro posterior. Não é tempo (o
processamento começou no mesmo segundo e o
desreferenciamento completo da bia, na mesma
rodada, levou menos de 1s) e não é a forma do
Follow: na fonte da release pinada 26.12.9, o
archelon constrói o Follow canônico (tipo,
ator, objeto e `to` na alice, `@context`
padrão), o pipeline atribui o `id`, assina em
draft-cavage e posta como
`application/activity+json` — e a suíte de
federação do próprio archelon passa o follow
contra o GoToSocial 0.22.1 no laboratório do
autor. O veredito honesto do passo 2 é **falha,
com causa medida no test server**: o GoToSocial
0.22.6 pinado recebeu, verificou a assinatura,
enfileirou e registrou o processamento do
Follow — e a relação não se materializou, num
no-op silencioso do processamento dele pra esta
entrega. A bancada não conserta o SUT nem
remenda o test server pinado: registra. (Limite
da evidência, registrado no #57: o corpo exato
do JSON entregue não é gravado no pacote; a
forma foi conferida pela fonte da release
pinada e pelo comportamento observado do GtS. A
superfície de pedidos de follow pendentes do
GtS não foi lida nesta rodada — um Follow
estacionado como pedido também não é a relação
que o passo 2 mede, então a hipótese não muda o
veredito, só a legenda.) Com isso, a rodada viva
do #19 está **executada e medida**: o que resta
não é execução, é decisão — o veredito vale pro
par pinado (GoToSocial 0.22.6 × archelon
26.12.9) e se revisita quando um dos dois lados
mudar de versão. A investigação completa, com a
linha do tempo medida e as três perguntas
respondidas uma a uma, está no ticket #57 (o
achado foi registrado lá antes deste registro).

A investigação aprofundada do ticket #59 (por
decisão da Lumen, antes de qualquer decisão
sobre o par pinado) identificou o mecanismo —
e ele muda a legenda do veredito: **não era um
no-op; é aprovação manual**. Na fonte oficial
do GoToSocial 0.22.6, o worker que processa o
Follow (`CreateFollowReq`, em
`internal/processing/workers/fromfediapi.go`)
só aceita automaticamente quando a conta alvo
**não** está `locked`
(`accept = !*TargetAccount.Locked`); com o alvo
locked, o Follow vira um pedido estacionado:
grava a notificação (`NotifyFollowRequest`,
que não emite log) e retorna sem erro — sem
relação, sem `Accept`, sem rastro no log,
exatamente o retrato do pacote da tentativa 3.
E a alice **nasce locked por desenho**: o
harness a cria com `admin account create`, que
monta a conta sem o campo `Locked`, e no
modelo do GtS o campo é
`bun:",nullzero,notnull,default:true"` — o
default `true` vale (a suíte do próprio GtS o
afirma em `TestPutAccountWithBunDefaultFields`).
O provisionamento da bancada nunca a
desbloqueia: o PATCH de perfil só manda `note`
e `avatar`. Classificação com dono: o
comportamento é **por desenho** do GtS
(documentado; nenhum bug upstream conhecido —
a issue próxima, #5135, é outra condição) e a
condição que o induz é **do provisionamento da
bancada** — dono do acerto, se houver, é o
instrumento. O experimento de confirmação ao
vivo está especificado no #59
(`verify_credentials` com `"locked": true` +
`GET /api/v1/follow_requests` listando a bia
durante a espera do passo 2), junto do cardápio
de decisões: ajustar a condição (desbloquear a
alice no provisionamento), aceitar o veredito,
ou trocar o pino do GtS — que **não resolve**,
porque o default é desenho antigo e corrente
do projeto, não regressão da 0.22.6. Nenhuma
das três foi executada: a decisão é dela.

**A decisão saiu (2026-12-24): ajustar a
condição** — o ticket #62 desbloqueia a alice
no provisionamento do GoToSocial, com a
afirmação do destrave antes de o test server
ser declarado pronto (o desenho mora no
`docs/gotosocial.md`). A varredura do mesmo
default deste lado, registrada no #62 com a
evidência de fonte da 26.12.9, deu **negativa**:
a bia nasce destravada por desenho — o schema
declara `locked INTEGER NOT NULL DEFAULT 0`
(`migrations/0001_initial.sql`), o insert da
conta local não grava a coluna e o campo
`[account] locked` do config tem default
`false`; nenhum acerto entra no harness do
archelon. A prova viva do acerto é o
redespacho do tulipa-infra#406 pós-merge do
#62, com a confirmação que o #59 especificou:
o passo 2 materializa a relação e nenhum
FollowRequest fica estacionado.

A quarta tentativa (redespacho na main
`dc51cd2`, pós-merge do #62) cumpriu a
confirmação do #59 e rodou a coreografia
**inteira** pela primeira vez: **10 passam / 1
falha / 0 não suportados**. O passo 2
materializou a relação (a prova do destrave da
alice está cumprida) e os passos 3–8, que
nunca tinham rodado ao vivo, passaram todos. A
única falha é o passo 9 (postar o P3), pelo
fato medido da mídia síncrona registrado acima
no driver: a espera `ARCHELON_MIDIA` sondou
por 120s o `GET /api/v2/media/{id}` — rota que
a 26.12.9 não tem — e morreu nomeada
(`ERR_ESPERA_ARCHELON_MIDIA`) com a mídia
pronta desde o upload e o log do archelon sem
um erro sequer. Defeito do instrumento (a
presunção era do driver e do stub, não do
archelon), corrigido no ticket #64: a
prontidão passa a ser lida da resposta do
upload e o stub reproduz a forma medida. A
pendência segue a mesma: o redespacho do
tulipa-infra#406 pós-merge do #64 — com o
passo 9 verde, a rodada fecha o placar cheio
que o mapa do #19 prometia.

A quinta tentativa (redespacho na main
`b9495f3`, pós-merge do #64) fechou a rodada:
**RODADA: SEM FALHAS** — exit 0, 2m29s
(20:14:11–20:16:40 -03:00), **11 passam / 0
falham / 0 não suportados**, a primeira rodada
de placar cheio da bancada. Os dois
provisionamentos verdes e a coreografia
inteira de ponta a ponta: o passo 2 com a
relação materializada (a prova viva do #62) e
o passo 9 verde com a prontidão da mídia lida
da resposta do upload (a prova viva do #64) —
o P3 da bia não chegou ao test server dentro
do timeout curto (31s): o bloqueio vale. O
pacote da rodada está arquivado no #19
(asset 42, SHA-256
`48bde5b6df3988495545d4ae4e0c7c5de8a8172584034b008192ea4bf1033c6a`),
conferido aberto, com a varredura de segredos
limpa (os tokens entram no pacote só como
`<redacted>` nos wrappers, por construção). A
linha desta rodada na tabela de
interoperabilidade foi gravada dos dados do
pacote no ciclo do ticket #66, no molde do
#47. Com ela, a rodada viva do #19 está
executada, medida e registrada — o que resta
é o fechamento do #19 com a nota de entrega,
pendência nomeada no #66.

## Decisões recusadas

- **Buildar o archelon da fonte no harness**
  (checkout irmão, molde do Trama): a fonte
  oficial de distribuição dele é a release com
  hash publicado; buildar da fonte trocaria o
  artefato que o projeto entrega por um que a
  bancada produziu — o SUT sob teste deixaria de
  ser o binário oficial. O pino é a release.
- **Usar a imagem do registro dele (26.12.7)**:
  está duas releases atrás da pinada e o projeto
  parou de publicar imagem; pinar digest de
  versão velha pra economizar o download do
  tarball troca o SUT, não o atalho.
- **Desligar os rate limits pela chave "tests
  only"**: mudaria o comportamento do SUT sob
  teste; a rodada mede o archelon como ele é.
- **Definir a senha da dona (`passwd`) pra ter
  login web**: a automação documentada do
  archelon é o token de CLI; senha e páginas
  OAuth não entram na coreografia, e segredo a
  mais na bancada é superfície a mais pra vazar.
- **Rede própria separada pro harness do
  archelon**: a rodada é **entre** os dois lados;
  duas redes seladas isoladas federariam nada.
  Uma rede só, compartilhada, com o passo 0
  provando o selo dos dois lados.
- **Driver editar o perfil da bia via API**:
  `update_credentials` é só-leitura sem
  `allow_api_edits`, e o perfil declarativo é do
  config do harness; ligar a chave só pro driver
  poder mexer seria contorno de uma decisão do
  produto, fora do contrato.
- **Desbloquear a alice dentro do ciclo de
  investigação do #59**: a investigação
  identificou o mecanismo e registrou o
  cardápio; executar a opção 1 (desbloquear no
  provisionamento) antes da decisão dela
  trocaria investigação por conserto. O acerto,
  se ela escolher, é ciclo próprio de harness,
  com o experimento de confirmação do #59 como
  prova.
- **Trocar o pino do GoToSocial pra escapar do
  `locked`**: o default `locked=true` é desenho
  antigo e corrente do projeto (não regressão
  da 0.22.6); trocar a versão revalidaria o
  harness inteiro sem mudar o comportamento
  medido.
- **Aumentar o timeout da espera da mídia**
  (#64): não há processamento posterior pra
  esperar — a fonte mede a prontidão na resposta
  do upload; timeout maior só demoraria a mesma
  morte nomeada sobre uma rota inexistente.
- **Trocar a sonda da mídia pra v1 mantendo a
  espera** (#64): a leitura
  `GET /api/v1/media/{id}` existe, mas sondá-la
  esperaria por um fato que a resposta do
  upload já entrega; a forma medida é a
  síncrona, e a espera nomeada fica pras
  propagações de federação, que são os fatos
  que de fato andam no tempo.
