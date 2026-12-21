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
