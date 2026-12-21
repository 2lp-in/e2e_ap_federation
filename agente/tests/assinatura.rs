//! Vetores de verificação de HTTP Signatures do inbox: o
//! known-answer assinado com openssl (fora da implementação) e
//! cada causa de rejeição com o seu erro nomeado.

mod comum;

use agente::assinatura::{self, ErroVerificacao};
use comum::*;

/// O vetor known-answer: pedido montado à mão, assinatura feita
/// com openssl sobre a string canônica — a verificação tem que
/// aceitar e devolver o ator do keyId.
#[test]
fn vetor_conhecido_verifica() {
    let ator = assinatura::verificar_entrega(&pedido_vetor(), AGORA_VETOR, &resolver_bia)
        .expect("o vetor known-answer devia verificar");
    assert_eq!(ator, ATOR_BIA);
}

#[test]
fn corpo_adulterado_e_digest_divergente() {
    let mut pedido = pedido_vetor();
    let mut corpo = pedido.corpo.clone();
    corpo[10] ^= 0x01;
    pedido.corpo = corpo;
    let erro = assinatura::verificar_entrega(&pedido, AGORA_VETOR, &resolver_bia).unwrap_err();
    assert_eq!(erro, ErroVerificacao::DigestDivergente);
    assert_eq!(erro.codigo(), "DIGEST_DIVERGENTE");
}

#[test]
fn chave_errada_e_assinatura_invalida() {
    let mut pedido = pedido_vetor();
    trocar_cabecalho(
        &mut pedido,
        "signature",
        &format!(
            "keyId=\"{}\",algorithm=\"rsa-sha256\",headers=\"(request-target) host date digest\",signature=\"{}\"",
            KEY_ID_BIA, ASSINATURA_ALICE
        ),
    );
    let erro = assinatura::verificar_entrega(&pedido, AGORA_VETOR, &resolver_bia).unwrap_err();
    assert_eq!(erro, ErroVerificacao::AssinaturaInvalida);
}

#[test]
fn data_velha_e_fora_da_janela() {
    // O vetor é de 12:00; às 12:10 o mesmo pedido é replay velho.
    let erro = assinatura::verificar_entrega(&pedido_vetor(), AGORA_VETOR + 601, &resolver_bia)
        .unwrap_err();
    assert_eq!(erro, ErroVerificacao::DataForaDaJanela);
}

#[test]
fn digest_fora_da_lista_assinada_e_cabecalho_nao_assinado() {
    let mut pedido = pedido_vetor();
    trocar_cabecalho(
        &mut pedido,
        "signature",
        &format!(
            "keyId=\"{}\",algorithm=\"rsa-sha256\",headers=\"(request-target) host date\",signature=\"{}\"",
            KEY_ID_BIA, ASSINATURA_BIA
        ),
    );
    let erro = assinatura::verificar_entrega(&pedido, AGORA_VETOR, &resolver_bia).unwrap_err();
    assert_eq!(
        erro,
        ErroVerificacao::CabecalhoNaoAssinado("digest".to_string())
    );
}

#[test]
fn algoritmo_ed25519_e_nao_suportado() {
    let mut pedido = pedido_vetor();
    trocar_cabecalho(
        &mut pedido,
        "signature",
        &format!(
            "keyId=\"{}\",algorithm=\"ed25519\",headers=\"(request-target) host date digest\",signature=\"{}\"",
            KEY_ID_BIA, ASSINATURA_BIA
        ),
    );
    let erro = assinatura::verificar_entrega(&pedido, AGORA_VETOR, &resolver_bia).unwrap_err();
    assert_eq!(
        erro,
        ErroVerificacao::AlgoritmoNaoSuportado("ed25519".to_string())
    );
}

#[test]
fn ator_sem_resolucao_e_desconhecido() {
    let erro = assinatura::verificar_entrega(&pedido_vetor(), AGORA_VETOR, &|_| None).unwrap_err();
    assert_eq!(
        erro,
        ErroVerificacao::AtorDesconhecido(KEY_ID_BIA.to_string())
    );
}

#[test]
fn sem_cabecalho_signature_e_ausente() {
    let mut pedido = pedido_vetor();
    pedido.cabecalhos.retain(|(n, _)| n != "signature");
    let erro = assinatura::verificar_entrega(&pedido, AGORA_VETOR, &resolver_bia).unwrap_err();
    assert_eq!(erro, ErroVerificacao::AssinaturaAusente);
}

#[test]
fn signature_ilegivel_e_malformada() {
    let mut pedido = pedido_vetor();
    trocar_cabecalho(&mut pedido, "signature", "lixo sem campos");
    let erro = assinatura::verificar_entrega(&pedido, AGORA_VETOR, &resolver_bia).unwrap_err();
    assert!(matches!(erro, ErroVerificacao::AssinaturaMalformada(_)));
}

#[test]
fn digest_header_casa_com_corpo() {
    assert!(assinatura::digest_confere(
        DIGEST_VETOR,
        CORPO_VETOR.as_bytes()
    ));
    assert!(!assinatura::digest_confere(DIGEST_VETOR, b"{}"));
    assert_eq!(
        assinatura::digest_sha256(CORPO_VETOR.as_bytes()),
        DIGEST_VETOR
    );
}

#[test]
fn texto_para_assinar_monta_linhas_na_ordem() {
    let cabecalhos = vec![
        ("host".to_string(), "probe.local".to_string()),
        ("date".to_string(), DATA_VETOR.to_string()),
        ("digest".to_string(), DIGEST_VETOR.to_string()),
    ];
    let nomes: Vec<String> = ["(request-target)", "host", "date", "digest"]
        .iter()
        .map(|s| s.to_string())
        .collect();
    let texto =
        assinatura::texto_para_assinar("POST", "/users/alice/inbox", &cabecalhos, &nomes).unwrap();
    let esperado = format!(
        "(request-target): post /users/alice/inbox\nhost: probe.local\ndate: {}\ndigest: {}",
        DATA_VETOR, DIGEST_VETOR
    );
    assert_eq!(texto, esperado);
}

/// Ida e volta pela própria implementação: assinar um texto e
/// verificar com a chave pública correspondente. (O known-answer
/// independente é o vetor acima; isto cobre o caminho de saída.)
#[test]
fn assinar_e_verificar_pela_implementacao() {
    let texto = "(request-target): post /inbox\nhost: probe.local";
    let b64 = assinatura::assinar_texto(texto, &chave_privada_bia()).unwrap();
    assinatura::verificar_assinatura_rsa(texto, &b64, &chave_publica_bia()).unwrap();
    let erro =
        assinatura::verificar_assinatura_rsa(texto, &b64, &chave_publica_alice()).unwrap_err();
    assert_eq!(erro, ErroVerificacao::AssinaturaInvalida);
}
