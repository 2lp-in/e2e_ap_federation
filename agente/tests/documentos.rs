//! Forma do WebFinger e do documento de ator da alice.

mod comum;

use comum::*;

#[test]
fn webfinger_aponta_pro_ator() {
    let id = identidade_teste();
    let jrd = id
        .webfinger("acct:alice@probe.local")
        .expect("o recurso da alice resolve");
    assert_eq!(jrd["subject"], "acct:alice@probe.local");
    let links = jrd["links"].as_array().unwrap();
    let self_link = links
        .iter()
        .find(|l| l["rel"] == "self")
        .expect("link self presente");
    assert_eq!(self_link["type"], "application/activity+json");
    assert_eq!(self_link["href"], ATOR_ALICE);
}

#[test]
fn webfinger_de_outro_recurso_e_none() {
    let id = identidade_teste();
    assert!(id.webfinger("acct:bia@probe.local").is_none());
    assert!(id.webfinger("https://probe.local/users/alice").is_none());
}

#[test]
fn documento_ator_tem_chave_e_rotas() {
    let id = identidade_teste();
    let ator = id.documento_ator();
    assert_eq!(ator["id"], ATOR_ALICE);
    assert_eq!(ator["type"], "Person");
    assert_eq!(ator["preferredUsername"], "alice");
    assert_eq!(ator["inbox"], format!("{}/inbox", ATOR_ALICE));
    assert_eq!(ator["outbox"], format!("{}/outbox", ATOR_ALICE));
    assert_eq!(ator["followers"], format!("{}/followers", ATOR_ALICE));
    assert_eq!(ator["publicKey"]["id"], format!("{}#main-key", ATOR_ALICE));
    assert_eq!(
        ator["publicKey"]["publicKeyPem"],
        chave_publica_alice().trim()
    );
    assert_eq!(ator["publicKey"]["owner"], ATOR_ALICE);
    assert!(!ator["name"].as_str().unwrap().is_empty());
    assert!(!ator["summary"].as_str().unwrap().is_empty());
    assert_eq!(ator["icon"]["type"], "Image");
    assert_eq!(ator["icon"]["url"], "https://probe.local/avatar.png");
}
