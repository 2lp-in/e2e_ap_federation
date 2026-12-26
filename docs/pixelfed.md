# Pixelfed: a rede social de fotos como tested server (tickets #8 e #82)

O Pixelfed é o quarto software sob teste (SUT) da bancada: a
rede social federada de fotos, escrita em PHP sobre Laravel,
pinada na **0.15.2**. Este ticket (#82, filho A do #8) entrega o
harness (`servidores/pixelfed/`) e o driver
(`drivers/pixelfed/driver.sh`) na interface única do contrato do
#4, com as provas offline contra stubs que reproduzem a
superfície **medida** no mapa do #8 (comentário 25637 daquele
ticket: a leitura da fonte da tag v0.15.2, arquivo a arquivo).

A integração com o runner é o filho B (#83) e mora na
seção «Executor» abaixo. A **barreira da rede selada**
(seção própria abaixo) se resolveu sem bypass nenhum:
a decisão do **#84** foi renumerar a rede selada pra
faixa global, implementada no **#86**. Harness e driver
nasceram sem bypass nenhum, e a integração com o runner
não muda isso: ela roda sobre os stubs, como nos filhos
B anteriores. A tentativa 1 da rodada viva morreu no
provisionamento pelo pino do banco (o MySQL 9 do
compose oficial × a migration do Pulse), corrigido no
**#89** — seção «O banco» abaixo. A tentativa 2 avançou
uma camada e morreu na sonda de boot: o harness
esperava `/up`, rota que a 0.15.2 não tem, corrigido
no **#91** — seção «A superfície de saúde» abaixo; a
tentativa 3 é a pendência nomeada no fim deste roteiro.

## O software, como ele é

- Laravel servido por **FrankenPHP** na imagem oficial
  publicada `ghcr.io/pixelfed/pixelfed` (sem build em runtime).
  A composição oficial do produto tem **cinco serviços**: o
  `app` (web, `:8080`, único com `AUTORUN_LARAVEL_MIGRATION=true`),
  o `horizon` (toda a federação assíncrona mora na fila dele),
  o `scheduler`, o **MySQL 8.4** e o **Redis 8**. O Postgres da
  bancada improvisada de setembro/2026 era desvio *best
  effort* do desenho oficial; aqui vale o oficial. A linha
  do banco é a única divergência em relação ao compose
  oficial (que pina o MySQL 9): ela é medida, e a seção
  "O banco" abaixo a registra.
- Registro fechado por padrão (`OPEN_REGISTRATION=false`,
  `ENFORCE_EMAIL_VERIFICATION=true`): a conta da rodada nasce
  pela CLI oficial, nunca pela tela de registro.
- `AUTHORIZED_FETCH` existe e o padrão do produto é `false`;
  a bancada não liga — o ator da bia é servido a quem pede,
  como no desenho dos outros harnesses.
- A federação é fila do Horizon: toda entrega e todo fetch
  remoto é assíncrono. A latência sob teto é um desconhecido
  nomeado da rodada viva, não uma presunção deste filho.

## Pinos (versão + digest, conferidos no registro)

| Imagem | Pino |
| --- | --- |
| `ghcr.io/pixelfed/pixelfed` | `v0.15.2@sha256:e95f23f061d48b5c1d1df57fe7516d05a763679822445ef4b0623f3d9d92447e` |
| `mysql` | `8.4@sha256:40cbe63f35f4ebcf8261d4bf3eceabce8a7d0043fef38b36315206a0c91a60ea` |
| `redis` | `8-alpine@sha256:7c001f908c1ff6b7cb87fabf75dce17abea4de0f4a4a1e26d94a43a7c2a4ddb2` |
| `caddy` | molde da casa (`caddy:2.11.9-alpine`, digest no compose) |
| sonda | molde da casa (`curlimages/curl`, digest no compose) |

Os digests foram conferidos no registro em 2026-12-25; o do
Pixelfed bate com o pino da bancada de setembro. O
provisionamento confere em preflight que o compose carrega
exatamente o pino do `.env` (a guarda do #39: pino é dado,
não texto solto).

## O banco: MySQL 8.4, não o 9 do compose oficial (ticket #89)

A única divergência deste harness em relação à composição
oficial da 0.15.2 é a linha do banco — e ela é um achado
sobre o produto, medido na tentativa 1 da rodada viva
(veículo tulipa-infra#475, laudo 25912):

- A migration do Pulse que o produto publica
  (`database/migrations/2023_06_07_000001_create_pulse_tables.php`)
  define o `key_hash` das três tabelas `pulse_*`, pro driver
  MySQL/MariaDB, como generated column com
  `unhex(md5(`key`))`.
- O MySQL depreciou `MD5()`/`SHA1()` na 9.4.0 e os **removeu
  do binário do servidor na 9.6.0**, movidos pro componente
  `component_classic_hashing` (não instalado por padrão).
  Função carregável não é permitida em expressão de
  generated column nem com o componente instalado: o
  servidor responde o erro **3763** — `Expression of
  generated column contains a disallowed function` —, o
  erro exato da rodada, com a tag flutuante `mysql:9`
  resolvendo pra 9.7.4. O AUTORUN morre na migration e o
  `/up` nunca sobe.
- O suporte que o produto **documenta** (README da 0.15.2)
  é "MySQL 8+ ou MariaDB 11+" — a linha documentada é o
  MySQL 8, não o 9. E nada no upstream exercita essa
  migration contra MySQL: o CI obrigatório roda só com
  SQLite em memória, e o CI de matriz de bancos é
  experimental, manual, "expected to fail" e
  `continue-on-error` em tudo (e usa `mysql:9` também).

O pino aqui é, portanto, **`mysql:8.4`** — a linha LTS,
dentro do suporte documentado, com o `MD5()` nativo e
permitido em generated column: a migration roda como o
produto a entrega, sem tocar no SUT. **Alternativa
recusada: MariaDB 11/12** — também documentada e também
rodaria a migration, mas troca o fornecedor do banco em
relação ao compose oficial, e o próprio README marca a
divergência que é superfície do SUT (no MariaDB o strict
mode é o padrão; no MySQL, não). A correção é a
divergência mínima que resolve a causa medida. Recusados
também: pinar um 9.x anterior à remoção (linha Innovation,
de janela curta — apodrece na próxima remoção) e instalar
o `component_classic_hashing` no banco (provado inútil pra
generated column, e seria modificar o SUT em runtime).

## A superfície de saúde: `/api/v1/instance`, não o `/up` que a tag não tem (ticket #91)

A tentativa 2 da rodada viva (veículo tulipa-infra#475,
laudo 26001) avançou uma camada — o banco do #89
segurou, migrações verdes, FrankenPHP de pé — e morreu
na sonda de boot: o harness esperava `GET /up` e a
0.15.2 respondeu **404**, com o app vivo
(`GET /api/v1/instance` respondeu 200 no mesmo
instante). A medição na fonte da tag (registro no #91)
achou a causa em três níveis:

- A tag **declara** `health: '/up'` no
  `bootstrap/app.php` (linha 72), mas registra as rotas
  por um callback `using:` próprio. No framework
  travado no `composer.lock` da tag (laravel/framework
  v13.38.0), o `withRouting()` só constrói o callback
  que registra a rota de saúde
  (`Route::get($health, HealthCheck::class)`) quando
  `using` é null — com `using` próprio, o `health:` é
  silenciosamente ignorado. **A rota `/up` não existe
  na 0.15.2**: é declaração morta no próprio produto.
- O compose oficial da tag aponta
  `HEALTHCHECK_PATH: "/up"` (linha 53) pra essa mesma
  rota morta — o healthcheck oficial nasce quebrado
  contra a própria tag, e o harness herdou os dois
  apontamentos dele: o do compose e o da
  `sonda_boot()` do provisionamento.
- A sonda nasceu de **presunção** (o `/up` é o padrão
  de saúde do Laravel), não da superfície medida da
  tag — a classe de defeito que esta bancada já pagou
  nos #53/#55/#64/#73/#75/#77.

A superfície de boot deste harness é
**`GET /api/v1/instance`** (`routes/api.php:138` →
`ApiV1Controller@instance`, pública):

- É o **molde da casa**: o GoToSocial boota em
  `/api/v1/instance`, o Mastodon em
  `/api/v2/instance` — a sonda de boot da bancada é o
  endpoint de instância da API do produto.
- **Medida ao vivo** na tentativa 2: 200 com o app de
  pé, no mesmo instante do 404 do `/up`.
- **Atravessa a pilha inteira** — Caddy, FrankenPHP,
  roteamento, controller — e, na primeira resposta
  (cache frio), consulta o banco (`User::count`,
  `User::whereIsAdmin`, `Instance::count`) e grava no
  cache: prova app + banco + cache servindo, não só o
  servidor web. O cache de 1800s do endpoint não
  enfraquece a sonda: quem libera a espera é a
  primeira resposta 200, e as afirmações seguintes do
  provisionamento (migrações, WebFinger, ator,
  `verify_credentials`) têm superfícies próprias.
- O limitador `api` do produto é 512/min por IP
  (`AppServiceProvider` da tag): a sondagem de 2s em
  2s não chega perto.

**Alternativa recusada: `GET /api/service/health-check`**
— a rota de saúde dedicada do produto
(`routes/api.php:61` → `HealthCheckController@get`,
pública, 200 `OK` em texto puro). O controller
devolve uma constante sem tocar banco nem cache:
prova que o Laravel roteia, não que o app serve os
dados de que os passos seguintes do provisionamento
dependem. Fica registrada como superfície medida
existente — não é a sonda de boot desta bancada.

Os dois consumidores da superfície — o
`HEALTHCHECK_PATH` do compose e a `sonda_boot()` do
provisionamento — apontam pra **mesma** rota, e a
suíte de provisionamento afirma a coerência dos dois
contra a superfície medida: o stub responde **404**
ao `/up` (o fato da tag), então uma sonda de volta
pra rota morta é boot que nunca confirma, e a
superfície medida inteira fica pinada no stub
(`/up` 404, `/api/service/health-check` 200,
`/api/v1/instance` 200). A correção fechou com a
bateria inteira verde (as 19 suítes, o runner
incluído) e mutação manual 5/5 mortos sobre a
sonda, o healthcheck, a guarda de coerência e a
superfície do stub.

## Os one-offs não perguntam: o `passport:client` e a guarda anti-prompt (ticket #93)

A tentativa 3 da rodada viva morreu no provisionamento,
sem nenhum passo executado: o one-off
`passport:client --personal --name bancada-e2e` **travou
num prompt interativo** — *"Which user provider should
this client use to retrieve users? [users]"* — e ficou
esperando entrada até a execução ser interrompida, aos
900s. O comando pergunta quando falta o provider, e a
chamada do harness não era não interativa: é defeito do
instrumento, da classe que esta bancada mais paga (a
superfície presumida no lugar da medida).

**A medição** (fontes primárias: o `composer.lock` da
tag v0.15.2 fixa `laravel/passport v13.10.0`; a fonte é
o `ClientCommand` dessa versão):

- A assinatura do comando declara
  `{--provider= : The name of the user provider}` — a
  flag existe. No caminho `--personal`, o provider é
  `option('provider') ?: components->choice('Which user
  provider should this client use to retrieve
  users?', ...)` — a pergunta do laudo, verbatim. **Com
  `--provider` passado, a pergunta nunca é feita.**
- O nome só é perguntado sem `--name` — o harness já o
  passa. No caminho pessoal, `--name` + `--provider`
  cobrem **todas** as perguntas do comando.
- O provider certo, medido no `config/auth.php` da tag:
  `auth.providers` tem exatamente um, **`users`**
  (eloquent) — o mesmo que o prompt exibia como padrão.
- O Pixelfed não sobrescreve o comando.

**A forma adotada**: `passport:client --personal
--name bancada-e2e --provider=users` — explícita, com o
valor medido na tag.

**Alternativa recusada: `--no-interaction` sozinho.**
Com input não interativo, o Symfony devolve o *padrão*
da pergunta sem perguntar — e o padrão aqui é
`config('auth.guards.api.provider')`, que na tag vale
`users` por coincidência de configuração (o guard `api`
é passport/users), não por declaração da chamada. A
correção dependeria de um default implícito de config,
e em qualquer outro comando um prompt futuro passaria
a ser respondido em silêncio pelo padrão em vez de
falhar nomeado. Recusada como correção; ela entra só
como cinto estrutural, abaixo.

**A guarda estrutural** — prompt futuro falha rápido e
nomeado, nunca trava a rodada: o `oneoff()` do
provisionamento roda com `compose run -T` (sem
pseudo-TTY), **stdin em `/dev/null`** (EOF imediato: no
Symfony atual, pergunta sem entrada morre com
`MissingInputException` em vez de esperar) e
**`--no-interaction`** anexado a toda chamada artisan
(pergunta residual devolve o padrão sem tocar no stdin,
nunca espera). Combinadas, as três tornam a espera
infinita estruturalmente impossível: ou a pergunta nem
é feita, ou ela morre na hora. A suíte de
provisionamento prova a guarda dos dois lados: a
corrida feliz registra os argumentos do one-off (a
flag explícita e o cinto, com o TTY ausente), e o stub
modela o comando real — sem `--provider` e sem
`--no-interaction`, ele imprime a pergunta e morre em
segundos com o stdin em EOF, como o comando de verdade.

**Varredura da classe** (todos os one-offs do
provisionamento, lidos na fonte da tag e do Passport
v13.10.0): `migrate:status` é relatório somente-leitura;
`instance:actor` não tem `ask`/`confirm`/`choice`;
`passport:keys` não pergunta — com chaves existentes e
sem `--force`, erra e devolve FAILURE (falha rápida por
desenho); `user:create` só pergunta no ramo em que
falta nome, username, email ou senha, e o harness passa
os quatro + `--confirm_email=1`. O `passport:client`
sem `--provider` era o único one-off com uma pergunta
de pé. Nos outros harnesses a classe não aparece nesta
forma: archelon e trama não rodam artisan, e GtS e
Mastodon rodam CLIs próprias (`gotosocial`/`tootctl`)
por `compose run`, sem prompt Symfony por padrão neste
caminho. A correção fechou com a bateria inteira
verde (as 19 suítes, o runner incluído), a suíte de
provisionamento em 36 verificações e mutação manual
6/6 mortos sobre a flag explícita, as três peças do
cinto e o modelo do stub.

## A dança casa o formulário como a página o entrega: action absoluto, e o negar vem primeiro (ticket #95)

A tentativa 4 da rodada viva (veículo tulipa-infra#475)
avançou mais uma camada — boot em 107s, migrações
completas, one-offs não interativos, conta da bia
criada, GtS verde — e morreu na **dança OAuth**: o
provisionamento procurava o formulário de login pela
correspondência literal do action relativo, mas a tag
renderiza o action **absoluto**. Sem casar o formulário,
a dança não colhe o `_token`, o login não produz o 302
esperado e o token nunca sai. A medição (fontes
primárias: os templates da tag v0.15.2 e o Passport
v13.10.0 do `composer.lock` dela; registro no ticket
#95) mediu a superfície inteira da dança:

- **A página de login** (`resources/views/auth/
  login.blade.php:168`): o formulário principal é
  `route('login')` — renderiza `https://tested.local/
  login`, absoluto. Os outros formulários do template
  são de outras etapas (2FA, verificação) e não
  renderizam no GET simples; um terceiro, de action
  relativo (`/auth/raw/mastodon/start`), é condicional
  ao remote-auth e não renderiza na bancada — a mesma
  página mistura as duas formas, e presumir uma só é o
  defeito.
- **A página de consentimento NÃO é a view publicada
  do Passport**: o produto declara
  `Passport::authorizationView('auth.oauth.authorize')`
  (AppServiceProvider) e usa a view própria,
  `resources/views/auth/oauth/authorize.blade.php`.
  Nela, **o formulário de negar vem PRIMEIRO** (linha
  320) e o de **aprovar vem SEGUNDO** (linha 330) — os
  dois com o mesmo action absoluto,
  `https://tested.local/oauth/authorize` — e um
  terceiro formulário depois, o de logout. Os campos
  ocultos medidos: negar = `_token`, `_method=DELETE`,
  `state`, `client_id`, `auth_token`; aprovar =
  `_token`, `state`, `client_id`, `auth_token` (sem os
  `redirect_uri`/`response_type`/`scope` que o stub
  modelava a mais). **O discriminador entre aprovar e
  negar é o `_method=DELETE`**: o de aprovar é o que
  não o carrega. E o `auth_token` é exigido de verdade
  pelo Passport (a sessão o compara no POST) — a
  colheita como-entregue o carrega.

A varredura da classe na dança achou quatro pontos da
mesma presunção: a colheita casava o action por literal
exato; o passo do consentimento afirmava a página por
um `grep` do action literal; a submissão postava numa
URL presumida em vez do action extraído da página; e a
seleção "o primeiro formulário com esse action" — que
na página real é o de **negar**: mesmo com o casamento
corrigido, a dança submeteria a negação e receberia
`access_denied`. A correção aplica o princípio do #75
inteiro: a dança **identifica cada formulário pelo
caminho final do action renderizado** (casa absoluto e
relativo), **extrai o action como a página o entregou
e posta nele** (relativo resolvido contra a base da
instância; action de outro host é morte nomeada) e
**seleciona o formulário de aprovar como o que não
carrega `_method`**. O stub modela a superfície medida
(actions absolutos, negar primeiro, campos medidos, o
formulário de logout presente), e a suíte guarda a
fonte do provisionamento contra o casamento literal de
action presumido. A correção fechou com a bateria
inteira verde (as 19 suítes, o runner incluído), a
suíte de provisionamento em 38 verificações e mutação
manual 5/5 mortos sobre o casamento, a seleção, a
resolução do action e o modelo do stub.

## A aprovação OOB responde 200 com o código em JSON: o controlador é do produto, não o do Passport (ticket #97)

A tentativa 5 da rodada viva (veículo tulipa-infra#475)
avançou mais uma camada — boot em 115s, migrações
completas, one-offs não interativos, conta da bia
criada, login da dança OK, formulário de aprovação
localizado e submetido com `_token` — e morreu no
passo seguinte: a submissão da aprovação devolveu
**HTTP 200 em vez do 302 esperado** com o `code` no
`Location`, e a dança encerrou sem access token. A
medição (fontes primárias: a tag v0.15.2; registro no
ticket #97) achou a causa — e ela não é uma
re-renderização nem um erro de validação:

- **O approve do Pixelfed NÃO é o approve do
  Passport**: `routes/web.php` (grupo `passport.` sob
  `oauth`) aponta o `POST /oauth/authorize` pro
  controlador **próprio do produto**,
  `App\Http\Controllers\OAuth\OobAuthorizationController`,
  que estende o do Passport mas sobrescreve a forma da
  resposta.
- Aprovada a autorização, o controlador ramifica pelo
  `redirect_uri` do pedido (`isOutOfBandRequest()`):
  **sendo a URN `urn:ietf:wg:oauth:2.0:oob`, ele
  devolve `response()->json(['code' => …, 'state' =>
  …])` — HTTP 200 com o código em JSON no corpo, SEM
  redirect**; fora do OOB, devolve a resposta
  convertida do Passport (o 302 com `Location`). A tag
  traz teste de unidade pinando essa semântica
  (`tests/Unit/OobAuthorizationTest.php`).
- A dança **fixa o pedido no ramo OOB por desenho**:
  registra o app com `redirect_uris` = a URN `oob` e
  abre o authorize com esse `redirect_uri`. A
  submissão medida no #95 (os campos do formulário de
  aprovar, na sessão do jar) é exatamente a que o
  controlador aceita — o 200 da tentativa 5 É o ramo
  de sucesso: **o código chegou, no corpo JSON da
  resposta**, e a dança o descartou (`-o /dev/null`)
  porque presumia a forma do Passport padrão.

A correção: o passo da aprovação **captura o corpo**
da resposta e espera a forma medida — **HTTP 200 com
JSON contendo `code`**, extraído do corpo; outro
status ou código ausente é `ERR_PROVISIONAMENTO_OAUTH`
nomeado. **Alternativa recusada, nomeada:** aceitar as
duas formas (200 JSON ou 302 `Location`) "por
tolerância" — o ramo OOB é o único alcançável do
controlador real pra esta dança (ela mesma fixa o
`redirect_uri`), e tolerar a outra forma é tolerar
deriva de superfície em silêncio; se o registro do app
mudar um dia, o erro nomeado é quem avisa. O stub é
alinhado à superfície medida (aprovar com OOB → 200
JSON `{code, state}`), e a suíte guarda a forma:
aprovação respondendo 302 (a deriva presumida) faz a
dança morrer nomeada. A correção fechou com a bateria
inteira verde (as 19 suítes, o runner incluído), a
suíte de provisionamento em 39 verificações e mutação
manual 5/5 mortos sobre a espera do status, a
extração do código, o modelo do stub e a captura do
corpo.

## A CA chega ao PHP pelo ini, e a federação de saída se afirma no provisionamento (ticket #101)

A tentativa 7 da rodada viva repetiu o placar 3/8/0
da tentativa 6 — provisionamento verde, passos 0, 1
e 10 passando — mas a falha do passo 2 desceu uma
camada: a correção do #99 funcionou (o lookup
devolveu o 400 medido, o driver o tratou e seguiu
pro fallback), e a busca
`GET /api/v2/search?resolve=true` respondeu **HTTP
200 com a lista vazia**, sem a conta da alice. O
dado decisivo, no log do GtS: **nenhuma requisição
WebFinger ou ActivityPub vinda do Pixelfed chegou**
depois do P1. A medição (fontes primárias: o pacote
da tentativa 7, a fonte da tag v0.15.2 e as versões
do `composer.lock` dela; registro no ticket #101)
provou a causa:

- **O caminho de resolução é síncrono e é a única
  superfície**: `ApiV2Controller@search` →
  `SearchApiV2Service::resolveQuery()` →
  `WebfingerService::lookup()` →
  `FetchCacheService::getJson()`, sem job e sem
  fila — e **toda exceção é engolida** (`catch` →
  `return $default`): a lista vazia é o modo de
  falha de todas as camadas abaixo, sem registro
  nenhum. Hipóteses mortas na fonte: resolução
  assíncrona, portão de configuração (nenhum config
  porta este caminho) e superfície alternativa de
  resolução por handle (não há outra no produto).
- **A camada HTTP foi alcançada — a impressão
  digital temporal**: a busca da tentativa 7 durou
  **1,739s**. O `getJson` é o único ponto do
  caminho com espera: o `Http::retry(3, …)` do
  framework pinado impõe **1.500ms de esperas**
  quando as três tentativas falham por exceção. Os
  portões anteriores (DNS/IP) não têm espera nem
  mecanismo pra consumir 1,73s: a resolução passou,
  a conexão foi pinada ao IP da bancada e **o fetch
  foi tentado três vezes**.
- **Morreu no handshake TLS**: tentativa que
  completa o TLS aparece no log do par; nenhuma
  chegou. A única entrada do handshake que depende
  da bancada é a **confiança no certificado da CA
  do par**.
- **O canal da CA pra este consumidor é só o
  ambiente do processo**: o Guzzle pinado (8.3.0)
  com `verify=true` (o padrão, que nada no produto
  sobrescreve) **não fixa `CURLOPT_CAINFO`** — sem
  ele, quem decide é o caminho-padrão do
  OpenSSL/libcurl, alimentado pelo `SSL_CERT_FILE`
  do processo. E a imagem pinada **não define
  `curl.cainfo` nem `openssl.cafile`** (o único ini
  dela é o `zz-pixelfed.ini`, com `ffi.enable=true`):
  nenhum ini ancora a CA. Todos os outros
  consumidores de `SSL_CERT_FILE` da bancada (o
  curl da sonda, o Rust do archelon, o Ruby do
  Mastodon) provaram o canal ao vivo nas rodadas
  deles; o consumidor PHP/Guzzle/FrankenPHP é o
  único nunca exercido — e é o que falhou, em
  silêncio.

A correção, em duas partes — configuração de
ambiente do SUT pelo harness, sem remendo no
produto:

1. **A CA também pelo ini do PHP**: o arquivo
   `servidores/pixelfed/php-bancada.ini`, montado
   no `conf.d` dos três processos PHP
   (`/usr/local/etc/php/conf.d/99-bancada.ini` — o
   mesmo diretório onde a imagem grava o ini dela),
   com `curl.cainfo` e `openssl.cafile` apontando
   pro mesmo `/ca/ca-bundle.crt`. O `curl.cainfo` é
   aplicado pela extensão curl na criação de cada
   handle, e o Guzzle com `verify=true` não o
   sobrescreve: é o canal que o PHP garante,
   independente de SAPI e de ambiente. O
   `SSL_CERT_FILE` fica — os dois canais apontam
   pro mesmo bundle.
2. **A federação de saída AFIRMADA no
   provisionamento**: no contexto conjunto (quando
   o runner passa a CA do par,
   `E2E_BANCADA_CA_EXTRA`), o provisionamento roda
   a superfície oficial de diagnóstico do produto
   **de dentro do processo PHP** —
   `php artisan app:federation
   --remote=@alice@probe.local --only=remote
   --json` (o comando existe na tag, com o grupo
   `remote` feito pra isto: DNS nomeado, WebFinger,
   ator assinado) — e afirma pelo JSON o check
   `WebFinger acct:alice@probe.local` com status
   `ok`. A forma medida do JSON é `{domain,
   version, generated_at, healthy, summary,
   results: [{group, status, label, detail,
   hint}], data}`, e o comando sai 1 se algum check
   é `fail` — a afirmação julga **o check
   nomeado**, não o código de saída. Fora da forma
   afirmada, a morte é
   `ERR_PROVISIONAMENTO_FEDERACAO`, com a saída
   inteira do diagnóstico impressa no log: **o
   pacote da rodada passa a carregar o erro
   medido, não o silêncio** — é esta guarda que
   impede a próxima falha desta classe de se
   disfarçar de "lista vazia" no passo 2.

**Alternativas recusadas, nomeadas:** confiar só
no `SSL_CERT_FILE` (é o estado que falhou em
silêncio — o canal não se provou neste
consumidor); desligar a verificação TLS no produto
(não há superfície oficial pra isso, e a bancada
tem CA própria justamente pra verificar — desligar
seria trocar a causa por um furo); afirmar pela
busca do driver em vez do diagnóstico (a busca é a
superfície que engole o erro: afirmar por ela é
afirmar pelo silêncio); e remendar o produto (o
harness configura o ambiente do SUT, nunca o
código dele — a régua de todos os harnesses).

## A colheita conjunta chega antes da afirmação: a raiz do SUT na loja do GtS (ticket #106)

A tentativa 8 provou a correção do #101 item a
item — DNS ok, `validateUrl` ok, HTTPS alcançável
ok (a CA pelo ini funcionou), WebFinger ok — e
morreu no item seguinte do diagnóstico: **a busca
do ator, assinada e sem assinatura, HTTP 401 nas
duas**. A investigação do **#103** confinou a falha
a três passos da autenticação federada do GtS, cada
um com um texto de erro próprio no log dele; a
tentativa 9, com a colheita de logs do abort do
**#104**, capturou a linha discriminante: é o
**primeiro passo, a busca da chave pública**. Pra
verificar a assinatura do Pixelfed, o GtS
desreferencia `https://tested.local/i/actor#main-key`
— e a verificação TLS falha:
`certificate signed by unknown authority`, com
`ECDSA verification failure` contra a candidata
`Caddy Local Authority - 2026 ECC Root`. A
candidata é a raiz do **próprio** harness do GtS:
toda CA local do Caddy tem o mesmo nome de emissor,
mas cada harness gera a sua chave — no instante da
busca, a loja do daemon só contém a raiz dele. O
401 sem assinatura é o GtS exigindo fetch assinado:
correto por desenho, não é falha.

A causa é de **ordem na fiação conjunta**. A
confiança do GtS no certificado de um SUT existe
nesta bancada por um mecanismo só: a **colheita do
runner** — depois que o provisionamento do SUT
volta, o runner anexa a raiz do SUT ao arquivo de
confiança do daemon (`/ca-bancada/ca-raiz.crt`, o
`SSL_CERT_FILE` dele, montado como diretório),
reinicia o GtS e espera o boot conjunto
(`GTS_REINICIO_CONJUNTO`). Foi assim que archelon
e Mastodon federaram 11/0/0: a direção GtS→SUT só
era exercida na coreografia, que roda depois da
colheita. O Pixelfed é o primeiro SUT cujo
**provisionamento** afirma a federação contra o
par (a guarda do #101) — e a afirmação roda *antes*
da colheita, exercitando a direção GtS→Pixelfed
que ainda não tem confiança entregue. A afirmação
morre, o provisionamento aborta, e a colheita
nunca é alcançada: é a imagem espelhada do #101 —
lá, a saída do Pixelfed não confiava no lado do
GtS; aqui, o GtS não confia no lado do Pixelfed, e
o elo que falta é o mesmo mecanismo, consumido
mais cedo.

A correção é a **colheita análoga, no ponto em que
ela é consumida** — o runner não muda (a colheita
dele segue canônica e vira no-op pro Pixelfed,
pela guarda de presença que ele já tem). No
contexto conjunto, **antes** de afirmar a
federação, o provisionamento do Pixelfed entrega
a própria raiz à loja do par, na forma medida do
runner:

1. **A CA extra é o endereço da loja do par**: o
   runner a passa como
   `<harness do GtS>/.bancada/ca-raiz.crt` — o
   próprio arquivo de confiança do daemon. É dessa
   posição canônica que se derivam o compose e o
   wrapper da sonda do par. Fora dessa forma, ou
   com o arquivo ausente, a fiação não é derivável:
   a morte é `ERR_PROVISIONAMENTO_CONFIANCA`,
   nomeada, antes de qualquer diagnóstico — nunca
   tolerância silenciosa. (A suíte usava a CA extra
   como um arquivo plano solto: é a presunção que
   escondia este elo inteiro, e ela passa a ser a
   deriva que a guarda nomeia.)
2. **Presença antes de append**: se a raiz deste
   harness já consta do arquivo do par (a mesma
   guarda do runner, pela 2ª linha do PEM), nada se
   faz — corrida repetida não anexa nem reinicia de
   novo. Ausente, ela é anexada.
3. **Quem reinicia paga a espera**: com append, o
   daemon é reiniciado pelo compose dele
   (`docker compose -f <harness do GtS>/compose.yaml
   restart gotosocial`, a forma do runner) e o boot
   conjunto é esperado pela mesma sonda
   (`GTS_REINICIO_CONJUNTO`: `GET /api/v1/instance`
   pelo wrapper da sonda do harness do GtS) — a
   lição do #45, de novo: restart sem espera é o
   passo seguinte batendo num daemon ainda subindo.
4. **Falha nomeada em qualquer passo** — forma,
   append, restart ou boot — é
   `ERR_PROVISIONAMENTO_CONFIANCA`, antes de o
   diagnóstico rodar: afirmar a federação contra um
   par cuja confiança não foi entregue é repetir a
   tentativa 9 com outro nome.

**Alternativas recusadas, nomeadas:** desligar ou
relaxar a verificação TLS do GtS (a bancada tem CA
própria justamente pra verificar; e o daemon é a
contraparte fixa de todas as rodadas — afrouxá-lo
desenharia errado o test server); tirar a
afirmação do provisionamento e afirmá-la no runner
depois da colheita dele (quebra o desenho do #101:
a afirmação é do provisionamento, e o SUT sozinho
continua sem afirmar nada — o que muda é a
confiança estar entregue quando ela roda); fatiar
o provisionamento do SUT em duas fases no runner
pra intercalar a colheita (mexe no contrato de
todos os SUTs por um consumo que é só deste); e
presumir a entrega sem a sonda de boot (é o silêncio
que a bancada já pagou no #45).

## O diagnóstico se lê pelo objeto, não pelo stdout cru: o ruído do entrypoint precede o JSON (ticket #108)

A tentativa 10 da rodada viva provou a correção do
#106 ao vivo — o diagnóstico devolveu
`"healthy": true`, 5 checks ok, a busca do ator
assinada em HTTP 200 — e a rodada abortou **no
parser do harness**, com o diagnóstico verde
impresso no próprio log do abort. A afirmação de
federação capturava o stdout inteiro do
`compose run --rm -T app php artisan
app:federation …` e o entregava cru ao `jq`. Mas o
`compose run` nasce um contêiner **novo** do
serviço `app`, e o entrypoint da imagem
(serversideup/php, com o `AUTORUN_ENABLED=true`
que o compose declara) imprime o **banner e as
etapas de inicialização** (Runtime, storage:link,
config:clear, migrate, optimize) antes de executar
o comando: o objeto JSON do diagnóstico vem
**depois** do ruído. O `jq` falhava no texto
pré-JSON, o `2>/dev/null || status=""` silenciava a
falha, e o provisionamento morria
`ERR_PROVISIONAMENTO_FEDERACAO` com o status lido
como "ausente" — a forma exata de silêncio que a
guarda do #101 nasceu pra matar, agora produzida
pelo próprio parser dela.

Os outros one-offs deste harness convivem com o
mesmo entrypoint e nunca pagaram: nenhum parseia o
stdout como JSON (o `migrate:status` é lido por
grep de `Pending`; os demais têm a saída ignorada).
O `app:federation` é o único consumidor de saída
estruturada do harness — é só nele que o ruído é
defeito.

**A forma escolhida é extrair o objeto da saída
mista** — o objeto medido chega íntegro no fim da
saída (o laudo da tentativa 10 leu `healthy: true`
e os 5 checks dele); o defeito é só do parser, que
presumia stdout puro. A extração é estrita, pra
nunca aceitar lixo:

1. **O objeto é o último bloco iniciado por uma
   linha `{`**, dele até o fim da saída — o ruído
   medido é prefixo (banner e etapas vêm antes;
   depois do objeto, nada).
2. **O bloco é validado pelo `jq`** contra a forma
   do diagnóstico: o status lido é o do check
   nomeado em `.results`. Bloco ausente, JSON
   inválido ou check ausente → status vazio → a
   mesma morte nomeada de sempre,
   `ERR_PROVISIONAMENTO_FEDERACAO`, com a saída
   inteira impressa antes — o comportamento de
   pacote do #101 está preservado.
3. **A extração mora no consumidor de saída
   estruturada** (hoje, só a afirmação); um one-off
   futuro que parseie saída estruturada usa o mesmo
   extrator. Os demais one-offs não mudam de forma
   nem de parser.

E o **stub se alinha à superfície medida**: o
`app:federation` do stub do docker passa a servir
banner + etapas + objeto, nos mundos feliz e de
falha (o entrypoint roda antes do artisan nos
dois). Até aqui o stub servia o JSON puro — a
presunção que escondia o defeito, a mesma classe de
stub dos #95/#97/#101. As guardas novas pegam a
classe nos dois sentidos: o diagnóstico verde **com**
o ruído pré-JSON é lido como verde; e o diagnóstico
**sem** JSON válido (saída só de ruído; bloco `{`
que não é JSON) continua morrendo nomeado —
extrair nunca é tolerar.

**Alternativas recusadas, nomeadas:** suprimir o
ruído na origem trocando o entrypoint do run
(`--entrypoint`, env de entrypoint) — o entrypoint
do serversideup/php não é só ruído: é ele que
resolve o usuário de execução e a inicialização do
contêiner, e rodar o artisan fora dele é superfície
**não medida** nesta bancada (o stub modelaria uma
presunção, a classe dos #95/#97); suprimir só o
AUTORUN (`AUTORUN_ENABLED=false` no run) — apaga as
etapas do Laravel, mas o banner continua, a saída
segue mista e o parser deve a mesma tolerância: a
supressão parcial não elimina a classe, só a
encolhe sem medir o que sobra; e aplicar qualquer
das supressões aos one-offs todos — mexer na
execução de superfícies que nunca pagaram por causa
de um único consumidor de JSON é escopo sem causa.

## Tetos e janela

O Pixelfed é **classe pesada** (teto da rodada de 3072 MiB /
2 CPU). A medição pública de terceiros registrada no mapa
aponta ~2,4 GiB em repouso, com o Horizon dominante
(~1,5 GiB). Tetos declarados por serviço, somando o teto:

| Serviço | Memória | CPU |
| --- | --- | --- |
| app | 512 MiB | 0.5 |
| horizon | 1664 MiB | 0.75 |
| scheduler | 256 MiB | 0.15 |
| db (MySQL 8.4) | 512 MiB | 0.4 |
| redis | 128 MiB | 0.1 |
| **soma** | **3072 MiB** | **1.9** |

Caddy (128 MiB) e sonda (64 MiB) são o molde compartilhado,
fora da soma — como no harness do Mastodon. A soma é afirmada
na suíte de provisionamento. **Estouro medido na rodada viva
volta como decisão da Lumen** — nenhum teto aqui foi encolhido
em silêncio para caber.

## Harness (`servidores/pixelfed/`)

`compose.yaml`, `Caddyfile`, `env.example` e
`provisionar.sh`, no molde dos outros harnesses:

- Rede selada da bancada como **externa** (dona: o harness do
  GoToSocial), subnet canônica `45.148.10.0/24` (a faixa
  global do #84/#86); rede interna
  própria (`pixelfed-interna`, `internal: true`) só para
  db/redis e os três processos PHP. Nenhuma porta publicada.
- A **CA da bancada entra nos três processos PHP** (app,
  horizon, scheduler) por `SSL_CERT_FILE` apontando para o
  bundle conjunto — é o horizon que faz os fetches federados,
  e processo PHP sem a CA não fala com o par — **e pelo ini
  da bancada** (`php-bancada.ini` montado no `conf.d`, com
  `curl.cainfo`/`openssl.cafile` pro mesmo bundle): o canal
  do ambiente sozinho não se provou no consumidor
  PHP/Guzzle — o achado do #101, na seção «A CA chega ao
  PHP pelo ini» acima.
- O Caddy termina o TLS de `tested.local` e faz proxy para o
  app em `:8080` (o FrankenPHP serve HTTP puro por dentro).
- O volume `storage` é compartilhado pelos três processos PHP
  (é onde moram as chaves do Passport e a mídia).

### Provisionamento (`provisionar.sh`)

Determinístico, sem UI, na ordem estrutural que a suíte
`tests/provisionar-pixelfed.sh` prova sobre os stubs:

1. **Preflights nomeados**, antes de qualquer contêiner:
   pino malformado ou divergente entre `.env` e compose,
   rede da bancada com nome divergente ou ausente, compose
   sem a rede canônica, harness copiado sem a âncora da
   árvore.
2. **Segredos gerados no host**: `APP_KEY` no formato do
   Laravel (`base64:` + 32 bytes) e as senhas do MySQL
   (banco e root) entram no `.env` (modo 600) se faltarem —
   idempotente, nunca regenerados por cima.
3. Sobe o Caddy, extrai a CA sob espera nomeada
   (`PIXELFED_CA`), monta o bundle conjunto e gera o wrapper
   da sonda na forma canônica dos outros harnesses.
4. Sobe o resto; **boot afirmado** pela espera nomeada
   `PIXELFED_BOOT` sobre a superfície de saúde do produto
   (`/api/v1/instance` — seção «A superfície de saúde»), e
   **migrações afirmadas** pelo one-off
   `php artisan migrate:status` sem nada pendente
   (`ERR_PROVISIONAMENTO_MIGRACOES`) — as migrações são do
   `AUTORUN` do app, e afirmar é ler o estado, não presumir.
5. **One-offs oficiais**, por `compose run --rm app`:
   `php artisan instance:actor`, `php artisan passport:keys`
   e `php artisan passport:client --personal`.
6. **A conta**: `php artisan user:create` com todas as
   opções e `--confirm_email=1` (nesse caminho a CLI não
   pergunta nada) — só se o WebFinger da bia ainda não
   responde. A senha é gerada na hora, vive só na memória do
   provisionamento para a dança, e **nunca pousa em arquivo**
   (o `.env` ganha o token, nunca a senha).
7. **O token**, pela dança do authorization code (abaixo).
8. **Afirmações públicas**: WebFinger, ator e outbox da bia
   sob esperas nomeadas, e a conta **afirmada aberta** por
   `GET /api/v1/accounts/verify_credentials`
   (`locked=false`) — a lição do #62: afirmar, nunca
   presumir. Bia trancada é `ERR_PROVISIONAMENTO_TRANCADA`.
9. **A federação de saída afirmada** (só no contexto
   conjunto, quando o runner passa a CA do par): o
   diagnóstico oficial do produto rodado de dentro do
   processo PHP — `php artisan app:federation
   --remote=@alice@probe.local --only=remote --json` —
   afirmando pelo JSON o check do WebFinger da alice com
   status `ok`; fora da forma,
   `ERR_PROVISIONAMENTO_FEDERACAO` com a saída inteira do
   diagnóstico no log (o #101, na seção «A CA chega ao
   PHP pelo ini» acima).

Fragilidade nomeada: o produto **não tem CLI de reset de
senha**. Se o token do `.env` morrer com a conta já existente,
o provisionamento morre `ERR_PROVISIONAMENTO_OAUTH` nomeando
a causa — não há superfície oficial de recuperação, e
inventar uma (tinker, SQL) seria sair da superfície medida.

### A dança do token (authorization code)

O caminho principal do mapa, já nascendo com as lições do
#73 (CSRF) e do #75 (sessão descartada):

1. `POST /api/v1/apps` registra o cliente da bancada
   (`redirect_uris` = URN `oob`); reaproveitado se já houver.
2. `GET /oauth/authorize` sem sessão → o Passport redireciona
   para o login do Laravel, guardando os parâmetros OAuth na
   sessão.
3. `GET /login`: a página é colhida e o **formulário é
   submetido como entregue** — action e campos ocultos
   lidos da própria página (o `_token` CSRF entre eles),
   nunca remontados nem presumidos: o formulário é
   identificado pelo caminho final do action renderizado
   (na tag, absoluto — a seção do #95, acima).
4. `POST /login` com e-mail/senha da bia. O Laravel
   **regenera o id da sessão** no login: o cookie da resposta
   é guardado (`-b` **e** `-c` em todas as chamadas da dança)
   — descartar a sessão nova é a morte medida do #75.
5. `GET /oauth/authorize` de novo → a página de consentimento;
   o formulário de aprovação é colhido **por formulário**:
   na view real do produto o de negação vem **primeiro**
   (com `_method=DELETE`) e o de aprovação é selecionado
   por não carregá-lo — submeter o errado nega o cliente.
6. `POST /oauth/authorize` como entregue → **200 com o
   `code` em JSON no corpo**: o approve é o controlador
   próprio do produto (`OobAuthorizationController`), e
   pro `redirect_uri` OOB que a dança fixa ele responde
   JSON, não redirect — a seção do #97, acima. (A forma
   302 com o código no `Location` é a do Passport
   padrão, que este controlador sobrescreve.)
7. `POST /oauth/token` (`grant_type=authorization_code`)
   troca o código pelo `access_token`, que pousa no `.env`.

Token já presente e válido (provado por
`verify_credentials`) dispensa a dança — a segunda corrida é
idempotente.

## Driver (`drivers/pixelfed/driver.sh`)

Na interface única do contrato do #4, com a declaração
julgada no comentário 25665 do #82:

**O driver declara 12 das 13 operações. `postar` NÃO é
declarado.**

A divergência 1 do mapa, medida na fonte da 0.15.2:
`storeStatus` recusa com **403 `Empty statuses are not
allowed`** o post de topo sem `media_ids` e sem
`in_reply_to_id`. P1, P2 e P4 como post de topo não têm
superfície; P3 (foto) é pleno; reply em texto é pleno.

A forma foi julgada contra o contrato, não por gosto: a
suíte de contrato e o runner tratam qualquer saída ≠ 0 de
ação de passo como **falha** — não existe "não suportado por
item" dentro de operação declarada. O único canal de
não-suportado da SPEC-001 é a declaração de `capacidades`.
Declarar `postar` pelo P3 seria declarar pelo item que
passa; anexar mídia ao P1/P2/P4 só para contornar a recusa
seria contorno, não superfície. Fora da declaração, o driver
responde `postar` com `ERR_DRIVER_NAO_SUPORTADO` nomeado
carregando a divergência — e a certificação sai verde nas
três combinações com o padrão nomeado de não-suportados, no
molde do Trama (9 de 13).

As outras operações, sobre a superfície medida:

- **`responder`** pleno: reply em texto é aceito pelo
  produto; com mídia quando o item a tem (P3). A maquinaria
  de mídia mora aqui: upload em `POST /api/v2/media` com o
  alt do corpus e **espera nomeada** (`PIXELFED_MIDIA`) sobre
  o `GET /api/v1/media/<id>` até a mídia ter URL — o
  processamento é assíncrono (Horizon) e postar antes é 422
  nomeado, nunca silêncio.
- **CW**: `spoiler_text` só cola com `sensitive=true` junto
  (medido no mapa) — o driver manda os dois sempre que o
  item tem CW, e a suíte pina os dois lados (sem
  `sensitive`, o spoiler cai no stub como cai no produto).
- **`seguir`**: a resolução de conta
  remota é pela **busca v2 com `resolve=true`** — o
  `accounts/lookup` não resolve remoto (divergência 2 do
  mapa). Lookup primeiro (barato e local); desconhecida →
  busca que resolve. A forma de "desconhecida" do lookup é
  a medida no #99, na fonte da tag (`accountLookupById`):
  **HTTP 400 com `{"error":"Record not found"}`** — não o
  404 que os outros produtos devolvem e que o driver
  presumia (a tentativa 6 da rodada viva morreu nisso: o
  driver abortava antes do fallback). É a forma de todos
  os ramos de "não achou" do método (local inexistente,
  remoto desconhecido, perfil suspenso, handle
  malformado); os 404 do método pressupõem o perfil
  existente, e a validação do `acct` é 422. O driver
  trata **código + corpo** como desconhecida e cai pra
  busca; qualquer outro código/corpo segue o erro
  nomeado de sempre. Os demais 404 presumidos do driver
  conferem com a fonte (statuses da conta, status por id
  e delete respondem 404 de verdade) — o lookup é o ponto
  fora da curva do próprio produto.
- **`seguidoras`/`seguindo`**: lidos **das listas**
  (`followers`/`following`), nunca dos contadores do perfil
  — a idiossincrasia registrada desde setembro (divergência
  3: o recálculo de contadores ignorava o alvo remoto) não
  tem como contaminar a leitura. A divergência 3 fica
  nomeada para re-medição na rodada viva.
- **`recebeu?`**: timeline home para o item de corpus; para
  referência (URL), a busca com `resolve` pela URL como
  conferência precisa — os dois caminhos do mapa.
- **`curtidas`/`reposts`**: os contadores do status
  (`favourites_count`/`reblogs_count`) do post próprio, no
  molde dos outros drivers.
- **`sumiu?`**: `GET` do status → 404. **`deletar`**: DELETE
  do status próprio. **`bloquear`**: a rota de block da
  API v1; o corte vale nos dois sentidos na leitura do
  próprio servidor, e o driver registra o bloqueio no
  estado local pras observações seguintes (o molde dos
  outros drivers).
- A `uri` AP que o produto expõe pode vir sobrescrita pela
  URL web (registro de setembro, divergência 4): o driver
  trabalha com os **ids da API**, nunca parseando a `uri` —
  a divergência fica nomeada para a rodada viva medir de
  novo, com dono nela.

## A barreira da rede selada (a decisão do #84)

Medida no mapa e repetida aqui porque ela desenha o que
este filho **não** faz: o `Helpers::validateUrl()` do
produto rejeita qualquer host que resolve para IP
não-global — "the SSRF signal and is never allowed" — e os
alívios oficiais (denylist configurável, exceções de
desenvolvimento) **não cobrem o par da bancada**. Não há
knob. É o caso do trama#103 sem a válvula que o archelon
tem (`ALLOW_PRIVATE_ADDRESSES`).

O precedente de setembro foi remendo no SUT (desligar o
`isPublicIp()` em runtime). **Este filho não embute bypass
nenhum**: harness e driver nascem com a barreira declarada.
As superfícies que o provisionamento afirma são servidas
pelo SUT a quem pede de dentro da rede selada — a barreira
só morde a federação SUT→par.

**A resolução (decisão do #84, implementação do #86):**
a saída foi a terceira, desenhada pela Lumen — *mudar a
faixa*. A medição registrada no #84 provou na fonte da
0.15.2 que o único julgamento sobre o par é o
`isPublicIp()` sobre os IPs resolvidos, e que o fetch
fixa a conexão nesses mesmos IPs (`CURLOPT_RESOLVE`):
não há caminho em que a validação veja uma coisa e o
fetch conecte noutra. A rede selada da bancada foi
renumerada pra faixa **global** `45.148.10.0/24`
(alocação RIPE, sem anúncio nosso, sem rota pra fora —
a rede segue `internal: true` e o passo 0 prova o
vazamento impossível a cada rodada): o Pixelfed
enxerga IP global e federa **com o SUT intocado** —
sem bypass, sem remendo, sem knob. As faixas de
documentação (TEST-NET) foram medidas e rejeitadas
pelo mesmo filtro; a faixa privada antiga também. O
risco residual aceito está registrado no #84 (espaço
de terceiro, seguro só pela rede sem saída).

## Provas offline (sem contêiner)

- `tests/pixelfed.sh` — a certificação do contrato do #4
  (suíte `drivers/contrato/suite.sh`) nas três combinações
  do molde: falso×pixelfed, pixelfed×falso,
  pixelfed×pixelfed, contra `tests/stubs/pixelfed-curl.sh`.
- `tests/pixelfed-driver.sh` — o driver contra o stub:
  a declaração exata (12 operações, `postar` fora), o
  não-suportado nomeado, o pin do 403 no stub, o CW com e
  sem `sensitive`, a mídia assíncrona com espera nomeada, a
  resolução pela busca (e o lookup que não resolve), as
  listas como verdade dos contadores, o vocabulário de
  erros do contrato.
- `tests/provisionar-pixelfed.sh` — o provisionamento
  contra os stubs de docker e de curl: ordem estrutural,
  preflights nomeados, pinos como dado, tetos somados na
  classe pesada, a dança na ordem com a sessão regenerada
  mantida, a conta trancada morrendo nomeada, a senha que
  não pousa em arquivo, a idempotência, a superfície de
  saúde medida pinada (o `/up` 404 do stub e a coerência
  sonda de boot × `HEALTHCHECK_PATH` do compose), a
  forma não interativa dos one-offs pinada (o
  `--provider=users` e o cinto do `oneoff()`, com o
  stub modelando a pergunta do Passport que morre em
  segundos no EOF).
- `tests/runner.sh` (configurações 13–15, ticket #83) —
  a seleção do SUT no executor: a coreografia inteira
  sobre os stubs com o placar que a declaração promete
  (5/0/6 — a seção «Executor»), o provisionamento real
  conjunto (a fiação da CA, os logs antes da derrubada,
  o pacote sem o token nem os segredos da instância) e
  os tetos da classe pesada afirmados no orçamento do
  runner, com os pinos dos dois lados da fronteira
  de RAM.
- O stub `tests/stubs/pixelfed-curl.sh` reproduz a
  semântica **medida**: a recusa 403 do post de topo sem
  mídia, o spoiler que só cola com `sensitive`, a busca v2
  que resolve e marca conhecida (e o lookup que não), a
  mídia assíncrona, as listas como verdade, a dança OAuth
  com sessão Laravel (regeneração no login, `_token` por
  sessão, formulário de negação distinto do de aprovação).

Resultado do ciclo (o registro completo é o laudo da
ph9 no ticket #82): certificação verde nas três
combinações — falso×pixelfed com **3 passam / 0 falham /
6 não suportados** (os passos 1–3 passam; do postar do
Pixelfed em diante, o padrão nomeado da declaração),
pixelfed×falso e pixelfed×pixelfed com **0/0/9** (o
postar do lado A bloqueia a coreografia no portão, como
o contrato manda); suítes do driver e do
provisionamento verdes; as 16 suítes existentes sem
regressão; mutação manual nos pontos críticos com
**6/6 mutantes mortos** (o 403 fora do stub, o CW sem
`sensitive` nos dois lados, `postar` de volta na
declaração, a sessão velha sobrevivendo ao login e a
afirmação do `locked` desligada).

## Executor (`runner/rodada.sh`, ticket #83)

A rodada GoToSocial × Pixelfed é a mesma coreografia
das outras, com o SUT selecionado pelo ambiente — a
forma integrada é:

```sh
E2E_SUT=pixelfed E2E_RUN_ID=<id-da-rodada> \
  runner/rodada.sh
```

- `E2E_SUT=pixelfed` escolhe o SUT; sem a variável, o
  padrão é `trama` e o comportamento é **idêntico** ao
  da rodada inaugural — a seleção não muda nada dos
  caminhos do Trama, do archelon e do Mastodon (as
  configurações antigas da suíte do runner provam).
  Valor desconhecido morre nomeado
  (`ERR_BANCADA_CONFIG`) nas pré-checagens, antes de
  subir qualquer contêiner.
- O que a seleção troca, e só isso: o diretório do
  harness do SUT (`E2E_PIXELFED_DIRETORIO`), o
  provisionamento chamado (o deste harness, com a
  âncora `E2E_PIXELFED_DRIVER` e a CA do GoToSocial
  como extra do bundle), o wrapper `drv-b` do pacote
  (prefixo `E2E_PIXELFED_*`, token resolvido do `.env`
  do harness na invocação — a tranca do #37), as
  chaves da varredura de segredo do pacote (o token e
  os segredos da instância que o provisionamento gera
  no `.env` — o `APP_KEY` e as senhas do MySQL, do
  banco e do root; a senha da bia nunca pousa em
  arquivo, então não há o que varrer dela), o nome do
  log do SUT no pacote (`pixelfed.log`), a ordem da
  derrubada (o SUT antes do GoToSocial, a régua do
  #41) e o nome/versão do SUT em `rodada.json` e na
  linha da tabela (padrão: `Pixelfed` e a linha
  pinada lida do `.env`/`env.example` do harness —
  0.15.2; `E2E_SUT_NOME`/`E2E_SUT_VERSAO` continuam
  vencendo quando passados).
- **Os tetos da classe pesada entram no orçamento
  do runner pra esta configuração**: o teto do
  conjunto que a pré-checagem afirma
  (`ERR_BANCADA_SEM_JANELA` abaixo de teto + 1 GiB
  de reserva) é **3072 MiB** com o Pixelfed
  selecionado — não os 1024 MiB dos SUTs leves. A
  soma dos cinco serviços do produto (3072 MiB /
  1,90 CPU, a tabela da seção «Tetos e janela») é
  exatamente esse teto e não cabe no envelope
  antigo, e a suíte do runner o afirma como dado: a
  soma lida do compose versionado, o teto que o
  runner aplica a esta configuração e a janela de
  boot do provisionamento (600s, em minutos — não
  os 180s da lib) são verificações nomeadas, não
  folga silenciosa. `E2E_TETO_CONJUNTO_MB` continua
  vencendo quando passado.
- A fiação conjunta é a mesma: a CA do SUT é
  anexada ao bundle do GoToSocial com restart e a
  espera nomeada do boot (`GTS_REINICIO_CONJUNTO`,
  ticket #45) — quem reinicia paga a espera, com
  qualquer SUT.
- O veredito honesto esperado da configuração
  offline (drivers reais sobre os stubs) **não é o
  placar cheio**: o driver do Pixelfed declara 12
  das 13 operações, com o `postar` fora pela
  divergência nº 1 — então os passos 0–3 passam, o
  passo 4 é **não suportado** nomeado (operação
  `postar` não declarada pelo lado do SUT), os
  passos 5–9 herdam o veredito nomeado como
  dependentes dele e o passo 10 (a derrubada)
  passa: **5 passam / 0 falham / 6 não suportados**,
  rodada SEM FALHAS — «não suportado» é veredito
  com nota da SPEC-001, não reprovação. É o que a
  declaração promete, nomeado na configuração da
  suíte (`tests/runner.sh`, configurações do
  Pixelfed): nenhum placar inflado, nenhum passo
  forçado por fora do portão do contrato.
- A integração roda sobre os stubs e **não toca na
  barreira da rede selada**: nenhum bypass entra
  aqui. A barreira se resolveu pela renumeração
  (decisão do **#84**, implementação do **#86** —
  seção própria acima); a rodada viva vem depois do
  merge do #86, e o veredito offline é a promessa do
  instrumento, não a prova viva.

## Pendência nomeada: a rodada viva (fechada na tentativa 11)

A tentativa 1 da rodada viva (veículo tulipa-infra#475)
abortou no provisionamento: a migration do Pulse contra
o MySQL 9 pinado — o achado da seção "O banco", corrigido
no **#89** com o pino `mysql:8.4`. A tentativa 2 avançou
uma camada — o banco segurou, migrações verdes — e
morreu na sonda de boot: o `/up` que o harness esperava
não existe na 0.15.2 — o achado da seção «A superfície
de saúde», corrigido no **#91**. A tentativa 3 avançou
outra camada — boot confirmado em 118s, migrações
completas, GtS provisionado — e morreu no one-off
`passport:client`, travado no prompt do provider — o
achado da seção «Os one-offs não perguntam», corrigido
no **#93**. A tentativa 4 avançou outra camada — boot
em 107s, one-offs não interativos, conta criada — e
morreu na dança OAuth: o formulário de login era
procurado pelo action literal relativo, mas a tag o
renderiza absoluto — o achado da seção «A dança casa o
formulário como a página o entrega», corrigido no
**#95**. A tentativa 5 avançou outra camada — login e
consentimento submetidos como a página os entrega — e
morreu na resposta da aprovação: 200 em vez do 302
presumido, porque o approve é o controlador próprio
do produto e responde o código em JSON no corpo pro
redirect OOB — o achado da seção «A aprovação OOB
responde 200 com o código em JSON», corrigido no
**#97**. Nenhum passo rodou em nenhuma das cinco; o
placar esperado da declaração segue 5/0/6 como régua. A
**tentativa 6 rodou**: o provisionamento fechou pela
primeira vez e a coreografia executou — placar 3/8/0,
passos 0, 1 e 10 passando — e o passo 2 falhou na
resolução de handle: o lookup devolve 400
`Record not found` pra conta desconhecida, não o 404
presumido, e o driver abortava antes do fallback de
resolução — o achado do bullet do `seguir` acima,
corrigido no **#99**. Os passos 3–9 caíram por
dependência do 2. A **tentativa 7 repetiu o placar
3/8/0**, com a falha uma camada abaixo: a correção do
#99 funcionou (o 400 tratado, o fallback chamado) —
mas a busca com `resolve=true` respondeu 200 com a
**lista vazia**, sem nenhum WebFinger chegar ao GtS,
e o passo 2 morreu sem alvo. A medição do **#101**
(seção própria acima) provou a causa: o fetch de
federação do PHP morreu no **handshake TLS** — a
âncora de confiança do processo dependia só do
`SSL_CERT_FILE`, o canal do ambiente que o
consumidor PHP/Guzzle nunca tinha exercido nesta
bancada — e o produto engole a exceção em silêncio.
Corrigido no **#101**: a CA chega ao PHP também pelo
ini da bancada, e o provisionamento afirma a
federação de saída pelo diagnóstico oficial do
produto. A **tentativa 8 avançou até a afirmação e
provou o #101 item a item** — DNS, validação, HTTPS
e WebFinger verdes no diagnóstico — e morreu no item
seguinte: a busca do ator, 401 assinada e sem
assinatura, e a rodada abortou no provisionamento
sem pacote (a evidência morava no log do GtS, que o
abort não recolhia). A investigação do **#103**
confinou a falha a três passos da autenticação
federada do GtS e nomeou o gap de instrumento; a
decisão foi colher os logs no abort antes de rodar
de novo — corrigido no **#104** (o pacote parcial do
abort). A **tentativa 9**, já com a colheita, trouxe
a linha discriminante no pacote parcial: a busca da
chave pública do Pixelfed pelo GtS morre na
verificação TLS, porque a loja do daemon ainda não
tem a raiz deste harness quando a afirmação roda — a
colheita conjunta do runner chega depois do
provisionamento, e a afirmação a consome durante. O
achado e a correção são a seção «A colheita conjunta
chega antes da afirmação», ticket **#106**. A
**tentativa 10** (redespacho na main pós-merge do
#106) provou a correção ao vivo — o diagnóstico
devolveu `healthy: true`, os 5 checks ok, a busca
do ator assinada em HTTP 200 — e a rodada abortou
**no parser do próprio harness**: a afirmação lia
o stdout cru do one-off, mas o entrypoint da
imagem imprime o banner e as etapas de
inicialização antes do comando, e o objeto JSON
do diagnóstico vem depois do ruído — o `jq`
falhava no texto pré-JSON e a morte saía nomeada
com o status lido como ausente. O achado e a
correção são a seção «O diagnóstico se lê pelo
objeto», ticket **#108**: o parser extrai o objeto
da saída mista e o valida, e o stub passou a
servir a superfície medida (ruído + JSON). A
**tentativa 11** (redespacho do tulipa-infra#475
na main `36db813`, pós-merge do #108) fechou a
rodada: **RODADA: SEM FALHAS** — exit 0, 5m57s
(02:08:54–02:14:51 -03:00), **5 passam / 0
falham / 6 não suportados**, o placar cheio da
régua declarada, sem nenhum desvio: os passos 0,
1, 2, 3 e 10 passam (a bia segue a alice em 3s; a
alice segue de volta em 5s), o passo 4 é o não
suportado nomeado pelo portão (o driver não
declara `postar` — o post de topo sem mídia não
tem superfície no produto) e os passos 5–9 herdam
a causa como dependentes. O pacote da rodada está
arquivado no #8 (asset 56, SHA-256
`c6b4d4ec2d2a63c937e361476f20335b33fc8c78110c1a73daa70d1a5cedb6a7`),
conferido aberto, com a varredura de segredos
limpa. A linha desta rodada na tabela de
interoperabilidade foi gravada dos dados do
pacote no ciclo do ticket #110, no molde dos
#47/#66/#79. Com ela, a rodada viva GtS ×
Pixelfed 0.15.2 está executada, medida e
registrada.

## Decisões recusadas

- **Token pessoal do Passport como caminho principal**:
  exige ligar `OAUTH_PAT_ENABLED` (o exemplo oficial do
  produto traz `false` — virar a chave muda a postura do
  SUT por conveniência do instrumento) e cunhar o token
  não tem superfície de CLI. Fica como alternativa nomeada
  no mapa, não como desenho.
- **`postar` declarado com não-suportado por item**: o
  contrato não absorve (ação ≠ 0 é falha na suíte e no
  runner); a forma absorvida é a declaração, julgada no
  #82 (comentário 25665).
- **Postgres no lugar do MySQL**: era o desvio de setembro;
  a composição oficial da 0.15.2 é MySQL (a linha pinada é
  a 8.4, pelo #89), e harness de SUT segue o produto, não
  o improviso.
- **Build da imagem em runtime**: a imagem oficial é
  publicada e pinada por digest; compilar o SUT na rodada
  quebraria a hermeticidade da bancada.
- **Remendo da barreira embutido no harness**: recusado
  de vez. A decisão do #84 foi a renumeração da rede
  (#86), medida na fonte e no filtro — o bypass
  explícito e o spike, as outras duas saídas daquele
  ticket, morreram na medição: não há o que remendar
  quando a faixa muda.
