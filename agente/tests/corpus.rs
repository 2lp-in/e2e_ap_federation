//! O corpus versionado: forma dos quatro itens, substituição do
//! marcador da rodada e normalização na comparação.

mod comum;

use agente::corpus::{self, Corpus, ErroCorpus};
use comum::*;

fn corpus() -> Corpus {
    Corpus::carregar(&dir_corpus()).expect("o corpus versionado carrega")
}

#[test]
fn carrega_os_quatro_itens() {
    let c = corpus();
    for id in ["P1", "P2", "P3", "P4"] {
        let item = c.item(id).unwrap_or_else(|e| panic!("{}: {}", id, e));
        assert_eq!(item.id, id);
        assert!(!item.texto.is_empty(), "{} sem texto", id);
    }
}

#[test]
fn p1_publica_com_run_id_substituido() {
    let item = corpus().item("P1").unwrap();
    let publicado = corpus::texto_publicado(&item, "rodada-42");
    assert!(publicado.contains("rodada-42"));
    assert!(!publicado.contains("{{run_id}}"));
}

#[test]
fn conteudo_confere_com_html_e_run_id() {
    let item = corpus().item("P1").unwrap();
    // Como um SUT real entrega: HTML com o run_id já substituído.
    let recebido = "<p>Post P1 da rodada rodada-42: texto puro de bancada, sem menção, sem hashtag e sem mídia. Serve de referência de conteúdo na coreografia.</p>";
    assert!(corpus::conteudo_confere(recebido, &item, "rodada-42"));
}

#[test]
fn conteudo_diferente_nao_confere() {
    let item = corpus().item("P1").unwrap();
    assert!(!corpus::conteudo_confere(
        "outro texto qualquer",
        &item,
        "rodada-42"
    ));
    // O marcador de OUTRA rodada também não confere.
    let de_outra = corpus::texto_publicado(&item, "rodada-99");
    assert!(!corpus::conteudo_confere(&de_outra, &item, "rodada-42"));
}

#[test]
fn p4_tem_cw_e_corpo_separado() {
    let item = corpus().item("P4").unwrap();
    let cw = item.cw.expect("P4 tem aviso de conteúdo");
    assert!(!cw.is_empty());
    assert!(!cw.starts_with("CW:"), "o prefixo não faz parte do aviso");
    assert!(!item.texto.contains(&cw), "o corpo não repete o aviso");
    assert!(item.texto.contains("{{run_id}}"));
}

#[test]
fn p3_tem_alt_e_foto() {
    let item = corpus().item("P3").unwrap();
    let alt = item.alt.expect("P3 tem texto alternativo");
    assert!(!alt.is_empty());
    let foto = item.foto.expect("P3 tem foto");
    assert!(foto.exists(), "a foto do P3 existe no corpus");
}

#[test]
fn p2_tem_mencao_hashtag_e_emoji() {
    let item = corpus().item("P2").unwrap();
    assert!(item.texto.contains("@bia@tested.local"), "menção à bia");
    assert!(item.texto.contains("#bancada"), "hashtag");
    assert!(
        item.texto.chars().any(|c| (c as u32) > 0x2500),
        "algum emoji"
    );
}

#[test]
fn id_malformado_e_erro_nomeado() {
    let c = corpus();
    assert_eq!(
        c.item("X9").unwrap_err(),
        ErroCorpus::IdMalformado("X9".to_string())
    );
    assert_eq!(
        c.item("P9").unwrap_err(),
        ErroCorpus::Inexistente("P9".to_string())
    );
    // As duas metades da validação: sem número é malformado, e
    // número com letra também — nenhum dos dois vira "inexistente".
    assert_eq!(
        c.item("P").unwrap_err(),
        ErroCorpus::IdMalformado("P".to_string())
    );
    assert_eq!(
        c.item("P1a").unwrap_err(),
        ErroCorpus::IdMalformado("P1a".to_string())
    );
}

#[test]
fn erros_se_descrevem_com_o_id() {
    assert!(format!("{}", ErroCorpus::Inexistente("P9".to_string())).contains("P9"));
    assert!(format!("{}", ErroCorpus::IdMalformado("XX".to_string())).contains("XX"));
    assert!(!format!("{}", ErroCorpus::Leitura("disco".to_string())).is_empty());
}
