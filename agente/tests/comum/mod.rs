//! Apoio comum da suíte do agente: identidade de teste, vetores
//! known-answer de assinatura (gerados com openssl, fora da
//! implementação) e montagem de pedidos assinados.
#![allow(dead_code)]

use agente::assinatura;
use agente::documentos::Identidade;
use agente::inbox::PedidoCru;
use std::path::PathBuf;

/// Instante do vetor known-answer: 2026-12-20 12:00:00 UTC.
pub const AGORA_VETOR: i64 = 1_797_768_000;
pub const DATA_VETOR: &str = "Sun, 20 Dec 2026 12:00:00 GMT";
pub const CORPO_VETOR: &str = "{\"@context\":\"https://www.w3.org/ns/activitystreams\",\"id\":\"https://tested.local/users/bia/activities/follow-1\",\"type\":\"Follow\",\"actor\":\"https://tested.local/users/bia\",\"object\":\"https://probe.local/users/alice\"}";
pub const DIGEST_VETOR: &str = "SHA-256=NjolKNZwyZpZo/Irh4Y9YSU1mtz67OvuNvl+3nF+jqY=";
/// Assinatura do vetor feita com a chave fixture da bia (a certa).
pub const ASSINATURA_BIA: &str = "gHZM9afbpuEialFuqJNi9l7LONwYpUPwMJUQ1aoH0M90KxEUJF3JBhbnYp2YtHLTqfAs1xrNvSR5SrnNBOxDgcN4MfmDhF5kcecyAs4bDUiSS49hiaLIVRxd88Odf50OJHWZ+PojN+YIIWTotSQrxPIRci3dc2dp02CHc/Zqk9YrmDxdBgGWxWNmNL9b/86iZE0m+4y4CzY3JLT0s0bp/dyqznvPh3xsbLPBgHSChZO1fuoUuToPeR8APYYQtPzVsPBydTMeEIjQ/DC35/U/kaBbZa3RU1wUFIyxrS0cdMVUey9KK4AhVbYVR24GP1jJro/CRxQ1X0pIRuis4x0yrg==";
/// Mesma string de assinatura, assinada com a chave da alice (a errada
/// pro keyId da bia): prova de ASSINATURA_INVALIDA.
pub const ASSINATURA_ALICE: &str = "Abz8/DU17kQR5RhmCScpqmLqt9x8i9GqjZJ9isX4suQ+zfQzOpcs7mx2XGFEZauvvfVWnXWeG5jDh96fX8gc9VXM8PxczBXMCM01YL6S/FX+Jh0nrdtcF22AeOHkDEcsRzV3T3PFGY99jkXV0mfJF3hzudFP7vUWfWbvPPolucGr45Da9q4kDOk2LrBnHg8BY4FBdX/BvMj2WpfGhFuv0t6pJG558K7t/3fGv7YHs1Z8YH7Ck1EMJH7K9CcUNCDNX2cpFtbhi05v/6zS0urfYHM3mKu/bIuWJpdfofmRrwXTwYDVvxdcCoxiWh4N2jrLx7a++EktiGqloiLNoBGSaQ==";
pub const KEY_ID_BIA: &str = "https://tested.local/users/bia#main-key";
pub const ATOR_BIA: &str = "https://tested.local/users/bia";
pub const ATOR_ALICE: &str = "https://probe.local/users/alice";

pub fn caminho_fixture(nome: &str) -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("tests/fixtures")
        .join(nome)
}

pub fn chave_publica_bia() -> String {
    std::fs::read_to_string(caminho_fixture("bia.pub.pem")).unwrap()
}

pub fn chave_privada_bia() -> String {
    std::fs::read_to_string(caminho_fixture("bia.priv.pem")).unwrap()
}

pub fn chave_privada_alice() -> String {
    std::fs::read_to_string(
        PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("chaves/alice.priv.pem"),
    )
    .unwrap()
}

pub fn chave_publica_alice() -> String {
    std::fs::read_to_string(
        PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("chaves/alice.pub.pem"),
    )
    .unwrap()
}

pub fn identidade_teste() -> Identidade {
    Identidade::da_alice("https://probe.local".to_string(), chave_publica_alice())
}

/// Resolver de chaves dos testes: só conhece a bia, pela chave fixture.
pub fn resolver_bia(key_id: &str) -> Option<String> {
    if key_id == KEY_ID_BIA {
        Some(chave_publica_bia())
    } else {
        None
    }
}

/// O pedido do vetor known-answer, montado campo a campo.
pub fn pedido_vetor() -> PedidoCru {
    PedidoCru {
        metodo: "POST".to_string(),
        caminho: "/users/alice/inbox".to_string(),
        cabecalhos: vec![
            ("host".to_string(), "probe.local".to_string()),
            ("date".to_string(), DATA_VETOR.to_string()),
            ("digest".to_string(), DIGEST_VETOR.to_string()),
            (
                "content-type".to_string(),
                "application/activity+json".to_string(),
            ),
            (
                "signature".to_string(),
                format!(
                    "keyId=\"{}\",algorithm=\"rsa-sha256\",headers=\"(request-target) host date digest\",signature=\"{}\"",
                    KEY_ID_BIA, ASSINATURA_BIA
                ),
            ),
        ],
        corpo: CORPO_VETOR.as_bytes().to_vec(),
    }
}

/// Troca o valor de um cabeçalho (minúsculo) num pedido.
pub fn trocar_cabecalho(pedido: &mut PedidoCru, nome: &str, valor: &str) {
    for (n, v) in pedido.cabecalhos.iter_mut() {
        if n.eq_ignore_ascii_case(nome) {
            *v = valor.to_string();
        }
    }
}

/// Monta um pedido de inbox assinado com a chave dada, no instante
/// dado — pros testes de comportamento (o known-answer é o vetor).
pub fn pedido_assinado(
    chave_privada_pem: &str,
    key_id: &str,
    corpo: &[u8],
    agora: i64,
) -> PedidoCru {
    let digest = assinatura::digest_sha256(corpo);
    let data = agente::tempo::formatar_data_http(agora);
    let nomes = vec![
        "(request-target)".to_string(),
        "host".to_string(),
        "date".to_string(),
        "digest".to_string(),
    ];
    let cabecalhos_base: Vec<(String, String)> = vec![
        ("host".to_string(), "probe.local".to_string()),
        ("date".to_string(), data.clone()),
        ("digest".to_string(), digest.clone()),
    ];
    let texto = assinatura::texto_para_assinar("POST", "/users/alice/inbox", &cabecalhos_base, &nomes)
        .unwrap();
    let assinatura_b64 = assinatura::assinar_texto(&texto, chave_privada_pem).unwrap();
    let mut cabecalhos = cabecalhos_base;
    cabecalhos.push((
        "signature".to_string(),
        format!(
            "keyId=\"{}\",algorithm=\"rsa-sha256\",headers=\"(request-target) host date digest\",signature=\"{}\"",
            key_id, assinatura_b64
        ),
    ));
    PedidoCru {
        metodo: "POST".to_string(),
        caminho: "/users/alice/inbox".to_string(),
        cabecalhos,
        corpo: corpo.to_vec(),
    }
}

/// Diretório temporário único por teste.
pub fn dir_temporario(nome: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!(
        "agente-teste-{}-{}",
        std::process::id(),
        nome
    ));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

/// Caminho do corpus versionado do repo.
pub fn dir_corpus() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../corpus")
}
