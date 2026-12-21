//! O corpus versionado do repo (`corpus/`), no formato da
//! SPEC-001: `P1.txt`, `P2.txt`, `P3.txt` + `P3.alt.txt` +
//! `P3.png`, `P4.txt` com a primeira linha `CW: <aviso>`, uma
//! linha em branco e o corpo.
//!
//! A comparação de conteúdo normaliza o marcador da rodada: o
//! texto recebido, com o run_id substituído de volta por
//! `{{run_id}}`, tem que ser igual ao template — o resto compara
//! exato (aparadas as bordas e desfeito o HTML com que os SUTs
//! embrulham o conteúdo).

use std::path::{Path, PathBuf};

/// Um item do corpus já lido.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ItemCorpus {
    pub id: String,
    /// O texto do post (o corpo, no item com CW), com o marcador
    /// `{{run_id}}` ainda por substituir.
    pub texto: String,
    pub cw: Option<String>,
    pub alt: Option<String>,
    pub foto: Option<PathBuf>,
}

/// Erros de leitura do corpus, nomeados.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ErroCorpus {
    IdMalformado(String),
    Inexistente(String),
    Leitura(String),
}

impl std::fmt::Display for ErroCorpus {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ErroCorpus::IdMalformado(id) => write!(f, "corpus_id malformado: {}", id),
            ErroCorpus::Inexistente(id) => write!(f, "item do corpus inexistente: {}", id),
            ErroCorpus::Leitura(d) => write!(f, "falha de leitura do corpus: {}", d),
        }
    }
}

impl std::error::Error for ErroCorpus {}

/// O corpus num diretório. A leitura dos itens é sob demanda.
#[derive(Debug, Clone)]
pub struct Corpus {
    dir: PathBuf,
}

impl Corpus {
    pub fn carregar(dir: &Path) -> Result<Corpus, ErroCorpus> {
        if !dir.is_dir() {
            return Err(ErroCorpus::Leitura(format!(
                "diretório não encontrado: {}",
                dir.display()
            )));
        }
        Ok(Corpus {
            dir: dir.to_path_buf(),
        })
    }

    pub fn diretorio(&self) -> &Path {
        &self.dir
    }

    /// Lê um item (`P1`–`P4` e seguintes). Id fora do formato
    /// `P<numero>` é `IdMalformado`; formato certo sem arquivo é
    /// `Inexistente` — a distinção do contrato de driver.
    pub fn item(&self, id: &str) -> Result<ItemCorpus, ErroCorpus> {
        let numero = id
            .strip_prefix('P')
            .filter(|r| !r.is_empty() && r.chars().all(|c| c.is_ascii_digit()))
            .ok_or_else(|| ErroCorpus::IdMalformado(id.to_string()))?;
        let _ = numero;
        let caminho = self.dir.join(format!("{}.txt", id));
        let bruto = std::fs::read_to_string(&caminho)
            .map_err(|_| ErroCorpus::Inexistente(id.to_string()))?;
        let (cw, corpo) = separar_cw(&bruto);
        let alt = std::fs::read_to_string(self.dir.join(format!("{}.alt.txt", id)))
            .ok()
            .map(|a| a.trim().to_string());
        let foto_caminho = self.dir.join(format!("{}.png", id));
        let foto = foto_caminho.exists().then_some(foto_caminho);
        Ok(ItemCorpus {
            id: id.to_string(),
            texto: corpo.trim().to_string(),
            cw,
            alt,
            foto,
        })
    }
}

/// Separa o aviso de conteúdo do corpo: primeira linha
/// `CW: <aviso>`, linha em branco, corpo. Sem o prefixo, o item
/// inteiro é corpo e não há aviso.
fn separar_cw(bruto: &str) -> (Option<String>, String) {
    let mut linhas = bruto.lines();
    let primeira = linhas.next().unwrap_or("");
    if let Some(aviso) = primeira.strip_prefix("CW:") {
        let resto: Vec<&str> = linhas.collect();
        let corpo = resto.join("\n");
        let corpo = corpo.trim_start_matches('\n').to_string();
        return (Some(aviso.trim().to_string()), corpo);
    }
    (None, bruto.to_string())
}

/// O texto do item como ele é publicado: marcador substituído
/// pelo run_id da rodada.
pub fn texto_publicado(item: &ItemCorpus, run_id: &str) -> String {
    item.texto.replace("{{run_id}}", run_id)
}

/// O conteúdo recebido confere com o item? Desfaz o HTML do
/// embrulho, normaliza o marcador ao contrário (run_id →
/// `{{run_id}}`) e compara com o template.
pub fn conteudo_confere(recebido: &str, item: &ItemCorpus, run_id: &str) -> bool {
    let texto = extrair_texto(recebido);
    let normalizado = texto.replace(run_id, "{{run_id}}");
    normalizado.trim() == item.texto.trim()
}

/// Extrai o texto de um conteúdo ActivityPub em HTML: tira as
/// tags e desfaz as entidades básicas. Menção e hashtag são
/// links no HTML dos SUTs, mas o texto delas sobrevive.
pub fn extrair_texto(html: &str) -> String {
    let mut saida = String::with_capacity(html.len());
    let mut dentro_tag = false;
    for c in html.chars() {
        match c {
            '<' => dentro_tag = true,
            '>' => dentro_tag = false,
            _ if !dentro_tag => saida.push(c),
            _ => {}
        }
    }
    saida
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&apos;", "'")
        .replace("&amp;", "&")
}
