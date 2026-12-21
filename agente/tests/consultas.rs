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
    assert!(
        consultas::consultar(&reg, &Consulta::LikeA(NOTA_P1_BIA.to_string())).unwrap()
    );
    assert!(
        consultas::consultar(&reg, &Consulta::DeleteDe(NOTA_P1_BIA.to_string())).unwrap()
    );
    // E o que não chegou, não confirma:
    assert!(
        !consultas::consultar(&reg, &Consulta::AnuncioDe(NOTA_P1_BIA.to_string())).unwrap()
    );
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
