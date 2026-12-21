//! As atividades de saída do agente: os comandos que o runner
//! dispara pros passos do test server na coreografia (SPEC-001,
//! passos 3, 5, 7 e 9). As formas das atividades são puras; a
//! entrega assinada passa pelo `cliente`.

use crate::assinatura;
use crate::cliente::{Cliente, ErroRemoto};
use crate::corpus::{self, ItemCorpus};
use crate::documentos::Identidade;
use serde_json::{json, Value};

/// O segmento final de um id (depois da última barra).
fn segmento_final(id: &str) -> &str {
    id.rsplit('/').next().unwrap_or(id)
}

/// Accept do Follow original: o objeto é a atividade Follow
/// inteira, como o fediverso espera.
pub fn atividade_accept(identidade: &Identidade, follow: &Value) -> Value {
    let ator = identidade.ator_url();
    let alvo = follow
        .get("id")
        .and_then(|i| i.as_str())
        .map(segmento_final)
        .unwrap_or("follow");
    json!({
        "@context": "https://www.w3.org/ns/activitystreams",
        "id": format!("{}/activities/accept-{}", ator, alvo),
        "type": "Accept",
        "actor": ator,
        "object": follow,
    })
}

/// Follow da alice de volta pro ator remoto (segunda metade do
/// passo 3).
pub fn atividade_follow(identidade: &Identidade, ator_remoto: &str, id_unico: &str) -> Value {
    let ator = identidade.ator_url();
    json!({
        "@context": "https://www.w3.org/ns/activitystreams",
        "id": format!("{}/activities/follow-{}", ator, id_unico),
        "type": "Follow",
        "actor": ator,
        "object": ator_remoto,
    })
}

pub fn atividade_like(identidade: &Identidade, objeto: &str, id_unico: &str) -> Value {
    atividade_simples(identidade, "Like", objeto, id_unico)
}

pub fn atividade_anuncio(identidade: &Identidade, objeto: &str, id_unico: &str) -> Value {
    atividade_simples(identidade, "Announce", objeto, id_unico)
}

pub fn atividade_block(identidade: &Identidade, ator_remoto: &str, id_unico: &str) -> Value {
    atividade_simples(identidade, "Block", ator_remoto, id_unico)
}

fn atividade_simples(identidade: &Identidade, tipo: &str, objeto: &str, id_unico: &str) -> Value {
    let ator = identidade.ator_url();
    json!({
        "@context": "https://www.w3.org/ns/activitystreams",
        "id": format!(
            "{}/activities/{}-{}",
            ator,
            tipo.to_ascii_lowercase(),
            id_unico
        ),
        "type": tipo,
        "actor": ator,
        "object": objeto,
    })
}

/// A nota de um item do corpus, pronta pra postar: id estável
/// por (item, rodada), conteúdo com o marcador substituído,
/// anexo e aviso de conteúdo quando o item os tem.
pub fn nota_do_item(
    identidade: &Identidade,
    item: &ItemCorpus,
    run_id: &str,
    destinatarios: &[String],
) -> Value {
    let ator = identidade.ator_url();
    let texto = corpus::texto_publicado(item, run_id);
    let mut nota = json!({
        "id": format!(
            "{}/statuses/{}-{}",
            ator,
            item.id.to_ascii_lowercase(),
            run_id
        ),
        "type": "Note",
        "attributedTo": ator,
        "content": format!("<p>{}</p>", escapar_html(&texto)),
        "to": destinatarios,
        "cc": [identidade.seguidores_url()],
    });
    if let Some(cw) = &item.cw {
        nota["summary"] = Value::String(cw.clone());
        nota["sensitive"] = Value::Bool(true);
    }
    if item.foto.is_some() {
        nota["attachment"] = json!([{
            "type": "Document",
            "mediaType": "image/png",
            "url": format!(
                "{}/media/{}.png",
                identidade.base,
                item.id.to_ascii_lowercase()
            ),
            "name": item.alt.clone().unwrap_or_default(),
        }]);
    }
    nota
}

/// O Create que embrulha uma nota da alice.
pub fn atividade_create(identidade: &Identidade, nota: &Value) -> Value {
    let ator = identidade.ator_url();
    let nota_id = nota.get("id").and_then(|i| i.as_str()).unwrap_or("");
    json!({
        "@context": "https://www.w3.org/ns/activitystreams",
        "id": format!("{}/activities/create-{}", ator, segmento_final(nota_id)),
        "type": "Create",
        "actor": ator,
        "to": nota.get("to").cloned().unwrap_or(Value::Null),
        "cc": nota.get("cc").cloned().unwrap_or(Value::Null),
        "object": nota,
    })
}

/// Escapa o mínimo pra embrulhar texto puro em HTML.
fn escapar_html(texto: &str) -> String {
    texto
        .replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
}

/// Entrega uma atividade assinada ao inbox remoto: monta o
/// corpo, assina com a chave da alice e posta pelo cliente.
pub fn entregar_atividade(
    cliente: &Cliente,
    identidade: &Identidade,
    chave_privada_pem: &str,
    inbox_remoto: &str,
    atividade: &Value,
    agora: i64,
) -> Result<(), ErroRemoto> {
    let corpo = serde_json::to_vec(atividade)
        .map_err(|e| ErroRemoto::Estado(format!("atividade ilegível: {}", e)))?;
    let cabecalhos = assinatura::cabecalhos_de_entrega(
        chave_privada_pem,
        &identidade.key_id(),
        "POST",
        inbox_remoto,
        &corpo,
        agora,
    )
    .map_err(|e| ErroRemoto::Estado(format!("assinatura da entrega: {}", e)))?;
    cliente.entregar(inbox_remoto, &cabecalhos, &corpo)
}
