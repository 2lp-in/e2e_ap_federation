//! As atividades que os comandos do runner disparam: forma das
//! atividades de saída (Accept, Follow, Like, Announce, Block e
//! o Create do post por comando).

mod comum;

use agente::comandos;
use agente::corpus::Corpus;
use comum::*;

#[test]
fn accept_embute_o_follow_original() {
    let id = identidade_teste();
    let follow: serde_json::Value = serde_json::from_str(CORPO_VETOR).unwrap();
    let accept = comandos::atividade_accept(&id, &follow);
    assert_eq!(accept["type"], "Accept");
    assert_eq!(accept["actor"], ATOR_ALICE);
    assert_eq!(accept["object"], follow);
    // O id do Accept carrega o segmento final do id do Follow:
    assert_eq!(
        accept["id"],
        "https://probe.local/users/alice/activities/accept-follow-1"
    );
}

#[test]
fn follow_de_volta_aponta_pro_ator_remoto() {
    let id = identidade_teste();
    let follow = comandos::atividade_follow(&id, ATOR_BIA, "unico-1");
    assert_eq!(follow["type"], "Follow");
    assert_eq!(follow["actor"], ATOR_ALICE);
    assert_eq!(follow["object"], ATOR_BIA);
    assert!(follow["id"].as_str().unwrap().starts_with(ATOR_ALICE));
}

#[test]
fn like_anuncio_e_block_tem_forma() {
    let id = identidade_teste();
    let objeto = "https://tested.local/users/bia/statuses/p1-x";
    let like = comandos::atividade_like(&id, objeto, "unico-2");
    assert_eq!(like["type"], "Like");
    assert_eq!(like["object"], objeto);
    let anuncio = comandos::atividade_anuncio(&id, objeto, "unico-3");
    assert_eq!(anuncio["type"], "Announce");
    assert_eq!(anuncio["object"], objeto);
    let block = comandos::atividade_block(&id, ATOR_BIA, "unico-4");
    assert_eq!(block["type"], "Block");
    assert_eq!(block["object"], ATOR_BIA);
}

#[test]
fn create_do_p2_tem_mencao_hashtag_e_a_nota_certa() {
    let id = identidade_teste();
    let item = Corpus::carregar(&dir_corpus()).unwrap().item("P2").unwrap();
    let nota = comandos::nota_do_item(&id, &item, "rodada-42", &[ATOR_BIA.to_string()]);
    assert_eq!(nota["type"], "Note");
    assert_eq!(nota["attributedTo"], ATOR_ALICE);
    let conteudo = nota["content"].as_str().unwrap();
    assert!(conteudo.contains("@bia@tested.local"));
    assert!(conteudo.contains("#bancada"));
    assert!(conteudo.contains("rodada-42"));
    assert!(
        nota["to"].to_string().contains(ATOR_BIA),
        "endereçada à bia"
    );

    let create = comandos::atividade_create(&id, &nota);
    assert_eq!(create["type"], "Create");
    assert_eq!(create["actor"], ATOR_ALICE);
    assert_eq!(create["object"]["id"], nota["id"]);
    // O id do Create carrega o segmento final do id da nota:
    assert_eq!(
        create["id"],
        "https://probe.local/users/alice/activities/create-p2-rodada-42"
    );
}

/// A entrega de verdade, contra um ouvinte local que captura o
/// pedido: sai POST assinado com o corpo da atividade — e porta
/// fechada é erro nomeado, não sucesso silencioso.
#[test]
fn entregar_atividade_posta_assinado_e_reconhece_porta_fechada() {
    use std::io::{Read, Write};
    let ouvinte = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let porta = ouvinte.local_addr().unwrap().port();
    let capturado = std::sync::Arc::new(std::sync::Mutex::new(String::new()));
    let copia = capturado.clone();
    std::thread::spawn(move || {
        let (mut fluxo, _) = ouvinte.accept().unwrap();
        let mut bruto = Vec::new();
        let mut tampao = [0u8; 4096];
        // Lê até o fim dos cabeçalhos + o corpo do content-length.
        let cabecalho_fim = loop {
            let n = fluxo.read(&mut tampao).unwrap();
            bruto.extend_from_slice(&tampao[..n]);
            if let Some(pos) = bruto.windows(4).position(|j| j == b"\r\n\r\n") {
                break pos + 4;
            }
        };
        let texto = String::from_utf8_lossy(&bruto[..cabecalho_fim]).to_string();
        let tamanho: usize = texto
            .lines()
            .find_map(|l| {
                l.to_ascii_lowercase()
                    .strip_prefix("content-length:")
                    .map(|v| v.trim().parse().unwrap())
            })
            .unwrap_or(0);
        while bruto.len() < cabecalho_fim + tamanho {
            let n = fluxo.read(&mut tampao).unwrap();
            if n == 0 {
                break;
            }
            bruto.extend_from_slice(&tampao[..n]);
        }
        *copia.lock().unwrap() = String::from_utf8_lossy(&bruto).to_string();
        fluxo
            .write_all(b"HTTP/1.1 202 Accepted\r\ncontent-length: 0\r\n\r\n")
            .unwrap();
    });

    let id = identidade_teste();
    let cliente = agente::cliente::Cliente::novo(None).unwrap();
    let atividade = comandos::atividade_like(
        &id,
        "https://tested.local/users/bia/statuses/p1-x",
        "unico-entrega",
    );
    comandos::entregar_atividade(
        &cliente,
        &id,
        &chave_privada_alice(),
        &format!("http://127.0.0.1:{}/inbox", porta),
        &atividade,
        agente::tempo::agora_epoch(),
    )
    .unwrap();
    let pedido = capturado.lock().unwrap().clone();
    assert!(pedido.starts_with("POST /inbox"), "pedido: {}", pedido);
    assert!(
        pedido.to_ascii_lowercase().contains("signature:"),
        "sem cabeçalho de assinatura: {}",
        pedido
    );
    assert!(
        pedido.contains("\"Like\""),
        "corpo sem a atividade: {}",
        pedido
    );

    // Porta fechada: erro, nunca Ok silencioso.
    let fechado = comandos::entregar_atividade(
        &cliente,
        &id,
        &chave_privada_alice(),
        "http://127.0.0.1:1/inbox",
        &atividade,
        agente::tempo::agora_epoch(),
    );
    assert!(fechado.is_err());
}

#[test]
fn nota_escapa_html_do_texto() {
    let id = identidade_teste();
    let item = agente::corpus::ItemCorpus {
        id: "P2".to_string(),
        texto: "peixe & sal <frito>".to_string(),
        cw: None,
        alt: None,
        foto: None,
    };
    let nota = comandos::nota_do_item(&id, &item, "rodada-1", &[]);
    let conteudo = nota["content"].as_str().unwrap();
    assert!(
        conteudo.contains("peixe &amp; sal &lt;frito&gt;"),
        "{}",
        conteudo
    );
    assert!(!conteudo.contains("<frito>"));
}

/// A nota do P1 da subida tem id estável por rodada — é ela que o
/// outbox serve e que o SUT resolve.
#[test]
fn nota_do_p1_tem_id_estavel_por_rodada() {
    let id = identidade_teste();
    let item = Corpus::carregar(&dir_corpus()).unwrap().item("P1").unwrap();
    let a = comandos::nota_do_item(&id, &item, "rodada-42", &[]);
    let b = comandos::nota_do_item(&id, &item, "rodada-42", &[]);
    assert_eq!(a["id"], b["id"]);
    let outra = comandos::nota_do_item(&id, &item, "rodada-43", &[]);
    assert_ne!(a["id"], outra["id"]);
}
