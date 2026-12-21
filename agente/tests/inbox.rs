//! O inbox estrito: grava cru antes de responder, com veredito —
//! inclusive (e principalmente) a entrega rejeitada.

mod comum;

use agente::inbox::{self, RegistroInbox};
use comum::*;

fn registro(nome: &str) -> RegistroInbox {
    RegistroInbox::novo(dir_temporario(nome).join("inbox.jsonl"))
}

#[test]
fn entrega_valida_e_gravada_crua_com_veredito() {
    let reg = registro("valida");
    let veredito = inbox::receber(&pedido_vetor(), AGORA_VETOR, &resolver_bia, &reg);
    assert!(veredito.valida, "veredito: {:?}", veredito);
    assert_eq!(veredito.ator.as_deref(), Some(ATOR_BIA));

    let entradas = reg.ler().unwrap();
    assert_eq!(entradas.len(), 1);
    let entrada = &entradas[0];
    // O corpo cru está no log byte a byte, não uma reinterpretação.
    assert_eq!(entrada.corpo, CORPO_VETOR);
    assert_eq!(entrada.metodo, "POST");
    assert_eq!(entrada.caminho, "/users/alice/inbox");
    assert!(entrada
        .cabecalhos
        .iter()
        .any(|(n, _)| n.eq_ignore_ascii_case("signature")));
    let atividade = entrada.atividade.as_ref().expect("atividade analisada");
    assert_eq!(atividade["type"], "Follow");
}

#[test]
fn entrega_invalida_tambem_e_gravada() {
    let reg = registro("invalida");
    let mut pedido = pedido_vetor();
    trocar_cabecalho(
        &mut pedido,
        "signature",
        &format!(
            "keyId=\"{}\",algorithm=\"rsa-sha256\",headers=\"(request-target) host date digest\",signature=\"{}\"",
            KEY_ID_BIA, ASSINATURA_ALICE
        ),
    );
    let veredito = inbox::receber(&pedido, AGORA_VETOR, &resolver_bia, &reg);
    assert!(!veredito.valida);
    assert_eq!(veredito.codigo.as_deref(), Some("ASSINATURA_INVALIDA"));

    // Rejeitada não é descartada: está no log, com o corpo cru.
    let entradas = reg.ler().unwrap();
    assert_eq!(entradas.len(), 1);
    assert_eq!(entradas[0].corpo, CORPO_VETOR);
    assert!(!entradas[0].veredito.valida);
}

#[test]
fn ler_registro_inexistente_e_log_vazio() {
    let reg = RegistroInbox::novo(dir_temporario("sem-log").join("nada/inbox.jsonl"));
    assert!(reg.ler().unwrap().is_empty());
}

#[test]
fn ler_registro_com_erro_real_e_erro_nao_vazio() {
    // O caminho é um diretório: a leitura falha com erro que NÃO
    // é "não encontrado" — e erro de leitura não vira log vazio.
    let dir = dir_temporario("log-diretorio");
    let reg = RegistroInbox::novo(dir);
    assert!(reg.ler().is_err());
}

#[test]
fn corpo_nao_json_com_assinatura_valida_e_corpo_invalido() {
    let reg = registro("corpo-invalido");
    let corpo = b"isto nao e json";
    let pedido = pedido_assinado(&chave_privada_bia(), KEY_ID_BIA, corpo, AGORA_VETOR);
    let veredito = inbox::receber(&pedido, AGORA_VETOR, &resolver_bia, &reg);
    assert!(!veredito.valida);
    assert_eq!(veredito.codigo.as_deref(), Some("CORPO_INVALIDO"));
    assert_eq!(reg.ler().unwrap().len(), 1);
}
