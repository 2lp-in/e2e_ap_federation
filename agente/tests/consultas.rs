//! A superfície de observação: só entrada com veredito válido
//! confirma fato; sonda distingue "não chegou" de "chegou".

mod comum;

use agente::consultas::{self, Consulta};
use agente::corpus::Corpus;
use agente::inbox::{self, RegistroInbox};
use comum::*;

const NOTA_P1_BIA: &str = "https://tested.local/users/bia/statuses/p1-rodada-42";

fn registro_com(corpos: &[&[u8]], nome: &str) -> RegistroInbox {
    let reg = RegistroInbox::novo(dir_temporario(nome).join("inbox.jsonl"));
    for corpo in corpos {
        let pedido = pedido_assinado(&chave_privada_bia(), KEY_ID_BIA, corpo, AGORA_VETOR);
        inbox::receber(&pedido, AGORA_VETOR, &resolver_bia, &reg);
    }
    reg
}

fn corpo_create_p1() -> Vec<u8> {
    let item = Corpus::carregar(&dir_corpus()).unwrap().item("P1").unwrap();
    let texto = agente::corpus::texto_publicado(&item, "rodada-42");
    serde_json::json!({
        "@context": "https://www.w3.org/ns/activitystreams",
        "id": "https://tested.local/users/bia/activities/create-p1",
        "type": "Create",
        "actor": ATOR_BIA,
        "object": {
            "id": NOTA_P1_BIA,
            "type": "Note",
            "attributedTo": ATOR_BIA,
            "content": format!("<p>{}</p>", texto),
        }
    })
    .to_string()
    .into_bytes()
}

#[test]
fn follow_valido_confirma() {
    let reg = registro_com(&[CORPO_VETOR.as_bytes()], "follow-ok");
    let achou = consultas::consultar(&reg, &Consulta::FollowDe(ATOR_BIA.to_string())).unwrap();
    assert!(achou);
}

#[test]
fn follow_de_outro_ator_nao_confirma() {
    let reg = registro_com(&[CORPO_VETOR.as_bytes()], "follow-outro");
    let achou = consultas::consultar(
        &reg,
        &Consulta::FollowDe("https://tested.local/users/outra".to_string()),
    )
    .unwrap();
    assert!(!achou);
}

#[test]
fn create_com_conteudo_do_corpus_confirma() {
    let corpo = corpo_create_p1();
    let reg = registro_com(&[&corpo], "create-p1");
    let item = Corpus::carregar(&dir_corpus()).unwrap().item("P1").unwrap();
    let achou = consultas::consultar(
        &reg,
        &Consulta::CreateComConteudo(item, "rodada-42".to_string()),
    )
    .unwrap();
    assert!(achou);
}

#[test]
fn like_e_delete_confirmam() {
    let like = serde_json::json!({
        "id": "https://tested.local/users/bia/activities/like-1",
        "type": "Like",
        "actor": ATOR_BIA,
        "object": NOTA_P1_BIA,
    })
    .to_string()
    .into_bytes();
    let delete = serde_json::json!({
        "id": "https://tested.local/users/bia/activities/delete-1",
        "type": "Delete",
        "actor": ATOR_BIA,
        "object": {"id": NOTA_P1_BIA, "type": "Tombstone"},
    })
    .to_string()
    .into_bytes();
    let reg = registro_com(&[&like, &delete], "like-delete");
    assert!(consultas::consultar(&reg, &Consulta::LikeA(NOTA_P1_BIA.to_string())).unwrap());
    assert!(consultas::consultar(&reg, &Consulta::DeleteDe(NOTA_P1_BIA.to_string())).unwrap());
    // E o que não chegou, não confirma:
    assert!(!consultas::consultar(&reg, &Consulta::AnuncioDe(NOTA_P1_BIA.to_string())).unwrap());
}

#[test]
fn create_resposta_e_anuncio_confirmam() {
    let resposta = serde_json::json!({
        "id": "https://tested.local/users/bia/activities/create-r1",
        "type": "Create",
        "actor": ATOR_BIA,
        "object": {
            "id": "https://tested.local/users/bia/statuses/r1",
            "type": "Note",
            "attributedTo": ATOR_BIA,
            "inReplyTo": "https://probe.local/users/alice/statuses/p2-rodada-42",
            "content": "<p>resposta</p>",
        }
    })
    .to_string()
    .into_bytes();
    let anuncio = serde_json::json!({
        "id": "https://tested.local/users/bia/activities/announce-1",
        "type": "Announce",
        "actor": ATOR_BIA,
        "object": NOTA_P1_BIA,
    })
    .to_string()
    .into_bytes();
    let reg = registro_com(&[&resposta, &anuncio], "resposta-anuncio");
    assert!(consultas::consultar(
        &reg,
        &Consulta::CreateRespostaA(
            "https://probe.local/users/alice/statuses/p2-rodada-42".to_string()
        )
    )
    .unwrap());
    assert!(consultas::consultar(&reg, &Consulta::AnuncioDe(NOTA_P1_BIA.to_string())).unwrap());
    // Resposta a OUTRO objeto não confirma:
    assert!(!consultas::consultar(
        &reg,
        &Consulta::CreateRespostaA("https://probe.local/users/alice/statuses/p1-x".to_string())
    )
    .unwrap());
}

#[test]
fn create_com_conteudo_errado_nao_confere() {
    // Create + Note certos, conteúdo de outro post: o && do
    // conteúdo é quem segura.
    let corpo = serde_json::json!({
        "id": "https://tested.local/users/bia/activities/create-outro",
        "type": "Create",
        "actor": ATOR_BIA,
        "object": {
            "id": "https://tested.local/users/bia/statuses/outro",
            "type": "Note",
            "attributedTo": ATOR_BIA,
            "content": "<p>um texto que não é o P1</p>",
        }
    })
    .to_string()
    .into_bytes();
    let reg = registro_com(&[&corpo], "create-errado");
    let item = Corpus::carregar(&dir_corpus()).unwrap().item("P1").unwrap();
    assert!(!consultas::consultar(
        &reg,
        &Consulta::CreateComConteudo(item, "rodada-42".to_string())
    )
    .unwrap());
}

#[test]
fn like_com_objeto_nota_do_corpus_nao_e_create() {
    // Um Like cujo objeto é a Note com o conteúdo do P1: tipo
    // errado não confirma Create, por mais que o resto case.
    let item = Corpus::carregar(&dir_corpus()).unwrap().item("P1").unwrap();
    let texto = agente::corpus::texto_publicado(&item, "rodada-42");
    let corpo = serde_json::json!({
        "id": "https://tested.local/users/bia/activities/like-estranho",
        "type": "Like",
        "actor": ATOR_BIA,
        "object": {
            "id": NOTA_P1_BIA,
            "type": "Note",
            "attributedTo": ATOR_BIA,
            "content": format!("<p>{}</p>", texto),
        }
    })
    .to_string()
    .into_bytes();
    let reg = registro_com(&[&corpo], "like-nao-create");
    assert!(!consultas::consultar(
        &reg,
        &Consulta::CreateComConteudo(item, "rodada-42".to_string())
    )
    .unwrap());
}

#[test]
fn like_sozinho_nao_confirma_delete_e_vice_versa() {
    // Tipo é metade da consulta: Like do objeto não é Delete
    // dele, e Delete não é Like.
    let like = serde_json::json!({
        "id": "https://tested.local/users/bia/activities/like-2",
        "type": "Like",
        "actor": ATOR_BIA,
        "object": NOTA_P1_BIA,
    })
    .to_string()
    .into_bytes();
    let so_like = registro_com(&[&like], "so-like");
    assert!(!consultas::consultar(&so_like, &Consulta::DeleteDe(NOTA_P1_BIA.to_string())).unwrap());
    let delete = serde_json::json!({
        "id": "https://tested.local/users/bia/activities/delete-2",
        "type": "Delete",
        "actor": ATOR_BIA,
        "object": {"id": NOTA_P1_BIA, "type": "Tombstone"},
    })
    .to_string()
    .into_bytes();
    let so_delete = registro_com(&[&delete], "so-delete");
    assert!(!consultas::consultar(&so_delete, &Consulta::LikeA(NOTA_P1_BIA.to_string())).unwrap());
}

#[test]
fn entrada_invalida_nao_confirma() {
    // Um Follow com assinatura inválida está no log, mas não
    // confirma o passo: a consulta só conta veredito válido.
    let reg = RegistroInbox::novo(dir_temporario("invalida-nao-confirma").join("inbox.jsonl"));
    let mut pedido = pedido_vetor();
    trocar_cabecalho(
        &mut pedido,
        "signature",
        &format!(
            "keyId=\"{}\",algorithm=\"rsa-sha256\",headers=\"(request-target) host date digest\",signature=\"{}\"",
            KEY_ID_BIA, ASSINATURA_ALICE
        ),
    );
    inbox::receber(&pedido, AGORA_VETOR, &resolver_bia, &reg);
    let achou = consultas::consultar(&reg, &Consulta::FollowDe(ATOR_BIA.to_string())).unwrap();
    assert!(!achou);
}
