//! A superfície de observação do agente: consultas sobre o
//! inbox cru, que são as sondas do wait trigger da SPEC-001.
//! Só entrada com veredito **válido** confirma fato — entrega
//! com assinatura quebrada não confirma passo nenhum.

use crate::corpus::{self, ItemCorpus};
use crate::inbox::RegistroInbox;
use serde_json::Value;

/// Uma consulta de observação.
#[derive(Debug, Clone)]
pub enum Consulta {
    /// Um Follow válido daquele ator chegou.
    FollowDe(String),
    /// Um Create válido com conteúdo igual ao item do corpus
    /// (normalizado pro run_id dado) chegou.
    CreateComConteudo(ItemCorpus, String),
    /// Um Create válido com `inReplyTo` = objeto chegou.
    CreateRespostaA(String),
    /// Um Like válido sobre o objeto chegou.
    LikeA(String),
    /// Um Announce válido sobre o objeto chegou.
    AnuncioDe(String),
    /// Um Delete válido do objeto chegou.
    DeleteDe(String),
}

/// O id de um objeto ActivityPub, venha ele como string ou como
/// objeto embutido com `id`.
fn objeto_id(valor: &Value) -> Option<&str> {
    match valor {
        Value::String(s) => Some(s),
        Value::Object(_) => valor.get("id").and_then(|i| i.as_str()),
        _ => None,
    }
}

/// Responde a consulta sobre o log: `true` se o fato é
/// observável, `false` se não chegou (ainda). Erro de leitura
/// do log é erro, não "não achou" — sonda que erra não é sonda
/// que não achou.
pub fn consultar(registro: &RegistroInbox, consulta: &Consulta) -> std::io::Result<bool> {
    let entradas = registro.ler()?;
    for entrada in &entradas {
        if !entrada.veredito.valida {
            continue;
        }
        let Some(atividade) = &entrada.atividade else {
            continue;
        };
        let tipo = atividade.get("type").and_then(|t| t.as_str()).unwrap_or("");
        let ator = atividade
            .get("actor")
            .and_then(|a| a.as_str())
            .unwrap_or("");
        let objeto = atividade.get("object").cloned().unwrap_or(Value::Null);
        let achou = match consulta {
            Consulta::FollowDe(ator_esperado) => tipo == "Follow" && ator == ator_esperado,
            Consulta::CreateComConteudo(item, run_id) => {
                tipo == "Create"
                    && objeto.get("type").and_then(|t| t.as_str()) == Some("Note")
                    && objeto
                        .get("content")
                        .and_then(|c| c.as_str())
                        .map(|conteudo| corpus::conteudo_confere(conteudo, item, run_id))
                        .unwrap_or(false)
            }
            Consulta::CreateRespostaA(alvo) => {
                tipo == "Create"
                    && objeto.get("inReplyTo").and_then(|r| r.as_str()) == Some(alvo.as_str())
            }
            Consulta::LikeA(alvo) => tipo == "Like" && objeto_id(&objeto) == Some(alvo.as_str()),
            Consulta::AnuncioDe(alvo) => {
                tipo == "Announce" && objeto_id(&objeto) == Some(alvo.as_str())
            }
            Consulta::DeleteDe(alvo) => {
                tipo == "Delete" && objeto_id(&objeto) == Some(alvo.as_str())
            }
        };
        if achou {
            return Ok(true);
        }
    }
    Ok(false)
}
