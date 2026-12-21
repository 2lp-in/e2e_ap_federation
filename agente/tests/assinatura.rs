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

#[test]
fn digest_confere_com_varios_algoritmos_no_cabecalho() {
    // O cabeçalho pode trazer outros algoritmos antes: basta o
    // SHA-256 conferir.
    let composto = format!("SHA-512=mcbag==, {}", DIGEST_VETOR);
    assert!(assinatura::digest_confere(
        &composto,
        CORPO_VETOR.as_bytes()
    ));
    // E um SHA-256 errado no meio de outros é divergência.
    let errado = "SHA-512=mcbag==, SHA-256=AAAA";
    assert!(!assinatura::digest_confere(errado, CORPO_VETOR.as_bytes()));
}

#[test]
fn texto_para_assinar_sem_o_valor_do_cabecalho_e_erro_nomeado() {
    // O nome está na lista assinada, mas o cabeçalho não veio no
    // pedido: não há texto fiel pra assinar.
    let cabecalhos = vec![("host".to_string(), "probe.local".to_string())];
    let nomes: Vec<String> = ["host", "digest"].iter().map(|s| s.to_string()).collect();
    let erro = assinatura::texto_para_assinar("POST", "/users/alice/inbox", &cabecalhos, &nomes)
        .unwrap_err();
    assert_eq!(
        erro,
        ErroVerificacao::CabecalhoNaoAssinado("digest".to_string())
    );
}

/// O caminho de saída inteiro: os cabeçalhos que
/// `cabecalhos_de_entrega` produz, remontados como pedido, têm
/// que verificar na entrada — com o host e o caminho que saíram
/// da URL.
#[test]
fn entrega_assinada_pela_implementacao_verifica() {
    let corpo = CORPO_VETOR.as_bytes();
    let cabecalhos = assinatura::cabecalhos_de_entrega(
        &chave_privada_bia(),
        KEY_ID_BIA,
        "POST",
        "https://tested.local/users/bia/inbox",
        corpo,
        AGORA_VETOR,
    )
    .unwrap();
    let pedido = agente::inbox::PedidoCru {
        metodo: "POST".to_string(),
        caminho: "/users/bia/inbox".to_string(),
        cabecalhos,
        corpo: corpo.to_vec(),
    };
    let ator = assinatura::verificar_entrega(&pedido, AGORA_VETOR, &resolver_bia).unwrap();
    assert_eq!(ator, ATOR_BIA);
}

#[test]
fn entrega_para_url_sem_caminho_assina_a_raiz() {
    let cabecalhos = assinatura::cabecalhos_de_entrega(
        &chave_privada_bia(),
        KEY_ID_BIA,
        "POST",
        "https://tested.local",
        b"{}",
        AGORA_VETOR,
    )
    .unwrap();
    let pedido = agente::inbox::PedidoCru {
        metodo: "POST".to_string(),
        caminho: "/".to_string(),
        cabecalhos,
        corpo: b"{}".to_vec(),
    };
    assinatura::verificar_entrega(&pedido, AGORA_VETOR, &resolver_bia).unwrap();
}

#[test]
fn entrega_para_url_ilegivel_e_erro() {
    let erro = assinatura::cabecalhos_de_entrega(
        &chave_privada_bia(),
        KEY_ID_BIA,
        "POST",
        "sem-esquema-nem-host",
        b"{}",
        AGORA_VETOR,
    )
    .unwrap_err();
    assert!(matches!(erro, ErroVerificacao::AssinaturaMalformada(_)));
}

#[test]
fn janela_de_data_e_inclusiva_em_300_e_fecha_em_301() {
    // A fronteira exata da janela: 300 s de diferença ainda é
    // entrega dentro da janela; 301 é replay.
    assinatura::verificar_entrega(&pedido_vetor(), AGORA_VETOR + 300, &resolver_bia)
        .expect("300 s exatos ainda verificam");
    let erro = assinatura::verificar_entrega(&pedido_vetor(), AGORA_VETOR + 301, &resolver_bia)
        .unwrap_err();
    assert_eq!(erro, ErroVerificacao::DataForaDaJanela);
}

#[test]
fn chave_publica_da_privada_e_a_do_par_versionado() {
    let publica = assinatura::chave_publica_da_privada(&chave_privada_bia()).unwrap();
    assert_eq!(publica.trim(), chave_publica_bia().trim());
}

#[test]
fn analisar_cabecalho_com_virgula_dentro_de_aspas() {
    // Vírgula dentro de aspas não separa parâmetro: a da
    // signature faz parte do valor, e o parâmetro seguinte
    // (algorithm) continua legível depois dela.
    let analisado = assinatura::analisar_cabecalho_assinatura(
        "keyId=\"https://x/ator#main-key\",signature=\"QUJD,REVG\",algorithm=\"rsa-sha256\",headers=\"(request-target) host\"",
    );
    assert_eq!(analisado.key_id.as_deref(), Some("https://x/ator#main-key"));
    assert_eq!(analisado.assinatura.as_deref(), Some("QUJD,REVG"));
    assert_eq!(analisado.algoritmo.as_deref(), Some("rsa-sha256"));
    assert_eq!(analisado.cabecalhos, vec!["(request-target)", "host"]);
}

#[test]
fn erros_se_descrevem() {
    // O Display é o detalhe que vai pro log da rodada: tem que
    // existir e carregar a causa.
    assert!(format!("{}", ErroVerificacao::DigestDivergente).contains("Digest"));
    assert!(format!("{}", ErroVerificacao::AtorDesconhecido("k".to_string())).contains("k"));
    assert!(!format!("{}", ErroVerificacao::AssinaturaAusente).is_empty());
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
