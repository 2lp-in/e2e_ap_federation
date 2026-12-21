//! Datas HTTP: known-answers independentes e ida-e-volta — a
//! aritmética civil é onde mutante sobrevive sem teste dedicado.

use agente::tempo;

#[test]
fn formata_epoch_zero() {
    assert_eq!(
        tempo::formatar_data_http(0),
        "Thu, 01 Jan 1970 00:00:00 GMT"
    );
}

#[test]
fn formata_o_instante_do_vetor() {
    assert_eq!(
        tempo::formatar_data_http(1_797_768_000),
        "Sun, 20 Dec 2026 12:00:00 GMT"
    );
}

#[test]
fn formata_ano_bissexto() {
    // 2024-02-29 foi uma quinta-feira.
    assert_eq!(
        tempo::formatar_data_http(1_709_164_800),
        "Thu, 29 Feb 2024 00:00:00 GMT"
    );
}

#[test]
fn analisa_datas_conhecidas() {
    assert_eq!(
        tempo::analisar_data_http("Sun, 20 Dec 2026 12:00:00 GMT"),
        Some(1_797_768_000)
    );
    assert_eq!(
        tempo::analisar_data_http("Thu, 01 Jan 1970 00:00:00 GMT"),
        Some(0)
    );
    assert_eq!(
        tempo::analisar_data_http("Thu, 29 Feb 2024 23:59:59 GMT"),
        Some(1_709_251_199)
    );
}

#[test]
fn ida_e_volta_em_varios_instantes() {
    for epoch in [
        0,
        1,
        86_399,
        86_400,
        1_709_164_800,
        1_797_768_000,
        1_767_225_600, // 2026-01-01
        4_102_444_800, // 2100-01-01
    ] {
        let texto = tempo::formatar_data_http(epoch);
        assert_eq!(
            tempo::analisar_data_http(&texto),
            Some(epoch),
            "ida e volta de {} ({})",
            epoch,
            texto
        );
    }
}

#[test]
fn analisa_rejeita_formato_errado() {
    assert_eq!(tempo::analisar_data_http("lixo"), None);
    assert_eq!(
        tempo::analisar_data_http("Sun, 20 Xxx 2026 12:00:00 GMT"),
        None
    );
    assert_eq!(tempo::analisar_data_http("Sun, 20 Dec 2026 12:00:00"), None);
    assert_eq!(
        tempo::analisar_data_http("Sun, 32 Dec 2026 12:00:00 GMT"),
        None
    );
    assert_eq!(
        tempo::analisar_data_http("Sun, 20 Dec 2026 25:00:00 GMT"),
        None
    );
    assert_eq!(
        tempo::analisar_data_http("Sun, 20 Dec 2026 12:60:00 GMT"),
        None
    );
}

#[test]
fn analisa_aceita_segundo_bissexto() {
    // Segundo 60 é o bissexto do formato HTTP: aceito, não erro.
    assert_eq!(
        tempo::analisar_data_http("Sun, 20 Dec 2026 12:00:60 GMT"),
        Some(1_797_768_060)
    );
    // E 61 já é fora de qualquer calendário:
    assert_eq!(
        tempo::analisar_data_http("Sun, 20 Dec 2026 12:00:61 GMT"),
        None
    );
}

#[test]
fn fronteira_de_era_2000_02_29() {
    // Último dia da era de 400 anos do algoritmo civil: é onde o
    // termo doe/146096 vale 1, e só nele.
    assert_eq!(
        tempo::formatar_data_http(951_782_400),
        "Tue, 29 Feb 2000 00:00:00 GMT"
    );
    assert_eq!(
        tempo::analisar_data_http("Tue, 29 Feb 2000 00:00:00 GMT"),
        Some(951_782_400)
    );
}

#[test]
fn data_antiga_1870_03_01() {
    // 1870 não foi bissexto: esta data discrimina o termo
    // doe/36524 da conversão (o mutante dela inventa um 29 de
    // fevereiro em 1870).
    assert_eq!(
        tempo::formatar_data_http(-3_150_576_000),
        "Tue, 01 Mar 1870 00:00:00 GMT"
    );
    assert_eq!(
        tempo::analisar_data_http("Tue, 01 Mar 1870 00:00:00 GMT"),
        Some(-3_150_576_000)
    );
}

#[test]
fn agora_epoch_esta_no_presente() {
    let agora = tempo::agora_epoch();
    // Maior que 2023-11-14 e não no futuro: constante 0/1/-1 de
    // mutante não passa.
    assert!(agora > 1_700_000_000, "agora implausível: {}", agora);
    let teto = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_secs() as i64;
    assert!(agora <= teto + 5);
}
