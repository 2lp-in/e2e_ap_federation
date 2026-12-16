# Melhorias no Gatilho de Tempo

Você tem toda a razão, confiar apenas num `sleep 20` fixo causa um monte de condições de corrida (*race conditions*). Se o *Worker* demorar alguns milissegundos a mais para processar a fila, o script avança e os posts são disparados antes de todo mundo estar se seguindo.

Para resolver, mudei toda a arquitetura de interação inicial no script:

### Loop de Retry e Polling Ativo
Removi o `sleep 20` e troquei por um "Wait Trigger" ativo (um loop de `for i in {1..30}`). O script agora faz o seguinte:

1. Executa os pedidos de *Follow* do Mastodon, Pixelfed e Misskey.
2. Consulta **diretamente nos bancos de dados** do Mastodon e Pixelfed para contar o número exato de `followers` e `following`.
3. Se os números não baterem (no caso, Mastodon precisa estar seguindo 3 instâncias e ter no mínimo 2 seguidores), o script dorme 2 segundos, **reenvia o pedido de *Follow* caso algum tenha se perdido na rede ou Webfinger falhado** e checa de novo.
4. Ele só avança para criar os posts (comentários) se o DB confirmar "Follows Propagated!", ou se esgotar o timeout limite de 60 segundos. 

Adicionalmente, injetei um limpador de cache (`Rails.cache.delete('webfinger:' + uri)`) antes de cada chamada no Mastodon para prevenir que ele ignore tentativas subsequentes por falso-positivos em cache 404 durante o "boot" inicial das outras redes.
