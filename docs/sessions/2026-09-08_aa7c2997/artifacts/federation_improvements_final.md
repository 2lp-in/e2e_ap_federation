# Correções Finais da Federação

Acredito que agora cobrimos todos os "edge cases" das três plataformas. Aqui estão os detalhes das correções:

### 1. Comentário isolado do Mastodon
O Mastodon possui um detalhe específico na forma como recebe os parâmetros no `PostStatusService`. Em vez de aceitar o parâmetro `in_reply_to_id: ID` para respostas a instâncias remotas/locais (como a documentação original sugeria), a classe exige que seja passado o objeto completo na chave `thread: objeto_do_status`. Como o parâmetro correto não estava sendo passado, ele ignorava o status alvo e criava um post normal. **Corrigido!**

### 2. Misskey: Bypass da tela inicial
O uso da API `/api/i/registry/set` que tentei anteriormente atrelava as configurações ao `appId` do Token gerado para o script de testes (o banco salva isso na coluna `domain` da tabela `registry_item`). Como a configuração ficou presa ao escopo daquele token, a interface web do Misskey ignorava o valor e continuava pedindo o setup. 
A solução definitiva foi **voltar a usar o banco de dados**, mas desta vez inserindo um registro na tabela `registry_item` forçando o campo `domain` como `NULL`.

### 3. Pixelfed com problema de Avatar
Esse foi interessante: ao usar o comando `artisan user:create` no início, o Pixelfed cria uma tarefa em segundo plano chamada `CreateAvatar` para configurar o avatar inicial. Como nós rodávamos a injeção do nosso próprio avatar (`pixelfed_init.php`) *imediatamente* após criar o usuário, nosso script ganhava a corrida e atualizava o banco primeiro. Mas aí o Worker terminava de ler a fila e o `CreateAvatar` apagava nosso avatar e colocava `default.jpg` de volta!
Adicionei um `sleep 5` para esperar o Job terminar antes de injetarmos o nosso avatar.
