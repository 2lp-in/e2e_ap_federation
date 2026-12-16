# Correção de Interoperabilidade no Pixelfed

Dois bugs (ou particularidades) muito obscuros na base de código do Pixelfed causaram esses últimos dois problemas. Mas encontramos e consertamos ambos através de **Hotfixes no script**:

### Problema 1: Contadores de Following no UI
O Pixelfed delega o aumento do número de seguidores/seguindo para o `FollowPipeline`. Acontece que essa pipeline tem uma regra (*hardcoded*) que faz com que ela retorne e **ignore** qualquer processamento caso o perfil alvo não seja "local" (tenha domínio remoto). Portanto, ele salvava no banco que você seguia Mastodon e Misskey, mas deixava o contador oficial do UI (`following_count`) em `0`!

**Solução:** Adicionamos um *Hotfix* que usa o *Tinker* do Pixelfed para recalcular os contadores de `following_count` e `followers_count` diretamente pela tabela `followers` (ignorando o bloqueio da pipeline) após o pareamento, e limpar a cache visual (`AccountService::del`).

### Problema 2: Respostas Fantasmas (Reply Órfão)
O Pixelfed estava de fato registrando a resposta no banco e mandando pro Mastodon. Mas por que não aparecia no Mastodon?
Quando o Pixelfed lê o post do Mastodon via `statusFetch`, ele tem um bug onde salva a propriedade `url` (Web URL, ex: `/@aaron/123`) por cima da propriedade `uri` (ActivityPub URI verdadeiro, ex: `/users/aaron/statuses/123`).
Quando o Pixelfed manda a mensagem pro Mastodon com o `inReplyTo`, ele enviava a versão Web URL. O Mastodon, sendo rigoroso, procurava por aquele ID exato, não achava, e simplesmente **jogava fora/ignorava** o comentário no vácuo!

**Solução:** Adicionamos um *Hotfix* de SQL no script rodando na tabela `statuses` do Pixelfed antes de gerar os posts. Ele vai localizar os posts remotos do Mastodon e corrigir brutalmente a coluna `uri` usando regex/split_part no formato correto ActivityPub que o Mastodon exige. Assim, ao enviar a interação, o Mastodon a reconhece perfeitamente na thread original!
