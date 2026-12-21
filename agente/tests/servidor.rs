//! O servidor HTTP de ponta a ponta, em processo: sobe numa
//! porta efêmera, fala HTTP cru por TcpStream e prova as rotas
//! que a coreografia usa — inclusive o 401 que grava.

mod comum;

use agente::corpus::Corpus;
use agente::servidor::{self, Config, Resolvedor};
use comum::*;
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::Arc;

fn subir(nome: &str) -> (String, PathBuf) {
    let estado = dir_temporario(nome);
    let cfg = Config {
        identidade: identidade_teste(),
        estado: estado.clone(),
        corpus: Corpus::carregar(&dir_corpus()).unwrap(),
        run_id: "rodada-42".to_string(),
        avatar: PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("avatar.png"),
    };
    let ouvinte = TcpListener::bind("127.0.0.1:0").unwrap();
    let endereco = format!("127.0.0.1:{}", ouvinte.local_addr().unwrap().port());
    let resolver: Resolvedor = Arc::new(resolver_bia);
    std::thread::spawn(move || {
        let _ = servidor::servir(cfg, ouvinte, resolver);
    });
    (endereco, estado)
}

fn http(endereco: &str, pedido: &str) -> String {
    let mut fluxo = TcpStream::connect(endereco).unwrap();
    fluxo.write_all(pedido.as_bytes()).unwrap();
    let mut resposta = String::new();
    fluxo.read_to_string(&mut resposta).unwrap();
    resposta
}

#[test]
fn webfinger_e_ator_por_http() {
    let (endereco, _) = subir("http-docs");
    let wf = http(
        &endereco,
        "GET /.well-known/webfinger?resource=acct:alice@probe.local HTTP/1.1\r\nhost: probe.local\r\n\r\n",
    );
    assert!(wf.starts_with("HTTP/1.1 200"), "webfinger: {}", wf);
    assert!(
        wf.contains("\"rel\":\"self\"") || wf.contains("self"),
        "{}",
        wf
    );

    let ator = http(
        &endereco,
        "GET /users/alice HTTP/1.1\r\nhost: probe.local\r\naccept: application/activity+json\r\n\r\n",
    );
    assert!(ator.starts_with("HTTP/1.1 200"), "ator: {}", ator);
    assert!(ator.contains("publicKeyPem"), "{}", ator);
}

#[test]
fn post_assinado_no_inbox_responde_202_e_grava() {
    let (endereco, estado) = subir("http-inbox-ok");
    // Assinado na hora: o servidor confere a janela de data contra o
    // relógio dele, então o vetor de data fixa não serve aqui.
    let pedido = pedido_assinado(
        &chave_privada_bia(),
        KEY_ID_BIA,
        CORPO_VETOR.as_bytes(),
        agente::tempo::agora_epoch(),
    );
    let mut bruto = format!(
        "POST /users/alice/inbox HTTP/1.1\r\ncontent-length: {}\r\n",
        pedido.corpo.len()
    );
    for (n, v) in &pedido.cabecalhos {
        bruto.push_str(&format!("{}: {}\r\n", n, v));
    }
    bruto.push_str("\r\n");
    bruto.push_str(CORPO_VETOR);
    let resposta = http(&endereco, &bruto);
    assert!(
        resposta.starts_with("HTTP/1.1 202"),
        "resposta: {}",
        resposta
    );

    let reg = agente::inbox::RegistroInbox::novo(estado.join("inbox.jsonl"));
    let entradas = reg.ler().unwrap();
    assert_eq!(entradas.len(), 1);
    assert!(entradas[0].veredito.valida);
}

#[test]
fn post_com_assinatura_ruim_responde_401_e_grava() {
    let (endereco, estado) = subir("http-inbox-ruim");
    // Assinado com a chave ERRADA (a da alice) sob o keyId da bia,
    // com data fresca: a única causa de rejeição é a assinatura.
    let pedido = pedido_assinado(
        &chave_privada_alice(),
        KEY_ID_BIA,
        CORPO_VETOR.as_bytes(),
        agente::tempo::agora_epoch(),
    );
    let mut bruto = format!(
        "POST /users/alice/inbox HTTP/1.1\r\ncontent-length: {}\r\n",
        pedido.corpo.len()
    );
    for (n, v) in &pedido.cabecalhos {
        bruto.push_str(&format!("{}: {}\r\n", n, v));
    }
    bruto.push_str("\r\n");
    bruto.push_str(CORPO_VETOR);
    let resposta = http(&endereco, &bruto);
    assert!(
        resposta.starts_with("HTTP/1.1 401"),
        "resposta: {}",
        resposta
    );
    assert!(resposta.contains("ASSINATURA_INVALIDA"), "{}", resposta);

    let reg = agente::inbox::RegistroInbox::novo(estado.join("inbox.jsonl"));
    assert_eq!(reg.ler().unwrap().len(), 1, "rejeitado também grava");
}

#[test]
fn outbox_tem_p1_da_rodada() {
    let (endereco, _) = subir("http-outbox");
    let pagina = http(
        &endereco,
        "GET /users/alice/outbox?page=true HTTP/1.1\r\nhost: probe.local\r\n\r\n",
    );
    assert!(pagina.starts_with("HTTP/1.1 200"), "{}", pagina);
    assert!(pagina.contains("rodada-42"), "P1 com o run_id: {}", pagina);
    assert!(pagina.contains("Create"), "{}", pagina);
}
