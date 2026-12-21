//! O servidor HTTP do agente, sobre `std::net`: uma conexão por
//! thread, um pedido por conexão. Fala HTTP puro — o TLS da
//! bancada é a borda do Caddy (SPEC-001). As rotas são as do
//! documento da peça; o inbox delega pro módulo `inbox`, que
//! grava cru antes de qualquer resposta sair daqui.

use crate::comandos;
use crate::corpus::Corpus;
use crate::documentos::Identidade;
use crate::inbox::{self, PedidoCru, RegistroInbox};
use crate::tempo;
use serde_json::{json, Value};
use std::io::{Read, Write};
use std::net::TcpListener;
use std::path::PathBuf;
use std::sync::Arc;

/// O resolvedor de chaves: `keyId` → PEM da chave pública.
pub type Resolvedor = Arc<dyn Fn(&str) -> Option<String> + Send + Sync>;

/// A configuração de uma subida do agente.
pub struct Config {
    pub identidade: Identidade,
    /// Diretório de estado da rodada (log do inbox, posts).
    pub estado: PathBuf,
    pub corpus: Corpus,
    pub run_id: String,
    /// O arquivo do avatar fixo da alice.
    pub avatar: PathBuf,
}

impl Config {
    fn registro(&self) -> RegistroInbox {
        RegistroInbox::novo(self.estado.join("inbox.jsonl"))
    }

    /// As atividades Create que o outbox serve: o P1 da rodada
    /// primeiro, depois os posts feitos por comando.
    fn creates_do_outbox(&self) -> Vec<Value> {
        let mut creates = Vec::new();
        if let Ok(item) = self.corpus.item("P1") {
            let nota = comandos::nota_do_item(&self.identidade, &item, &self.run_id, &[]);
            creates.push(comandos::atividade_create(&self.identidade, &nota));
        }
        creates.extend(self.postados());
        creates
    }

    /// Os Create postados por comando, gravados em
    /// `<estado>/postados.jsonl` (um JSON por linha).
    fn postados(&self) -> Vec<Value> {
        let caminho = self.estado.join("postados.jsonl");
        let Ok(bruto) = std::fs::read_to_string(&caminho) else {
            return Vec::new();
        };
        bruto
            .lines()
            .filter(|l| !l.trim().is_empty())
            .filter_map(|l| serde_json::from_str(l).ok())
            .collect()
    }
}

/// Serve até o processo cair. Um erro de aceitação não derruba
/// o laço; erro de escuta, sim.
pub fn servir(cfg: Config, ouvinte: TcpListener, resolvedor: Resolvedor) -> std::io::Result<()> {
    let cfg = Arc::new(cfg);
    for fluxo in ouvinte.incoming() {
        let Ok(fluxo) = fluxo else { continue };
        let cfg = Arc::clone(&cfg);
        let resolvedor = Arc::clone(&resolvedor);
        std::thread::spawn(move || {
            let _ = atender(fluxo, &cfg, &resolvedor);
        });
    }
    Ok(())
}

struct PedidoHttp {
    metodo: String,
    alvo: String,
    cabecalhos: Vec<(String, String)>,
    corpo: Vec<u8>,
}

fn ler_pedido(fluxo: &mut std::net::TcpStream) -> Option<PedidoHttp> {
    let mut bruto: Vec<u8> = Vec::new();
    let mut tampao = [0u8; 8192];
    let fim_cabecalhos = loop {
        if let Some(pos) = encontrar(&bruto, b"\r\n\r\n") {
            break pos + 4;
        }
        let n = fluxo.read(&mut tampao).ok()?;
        if n == 0 {
            return None;
        }
        bruto.extend_from_slice(&tampao[..n]);
        if bruto.len() > 1_048_576 {
            return None;
        }
    };
    let texto = String::from_utf8_lossy(&bruto[..fim_cabecalhos]).to_string();
    let mut linhas = texto.lines();
    let linha_pedido = linhas.next()?;
    let mut partes = linha_pedido.split_whitespace();
    let metodo = partes.next()?.to_string();
    let alvo = partes.next()?.to_string();
    let mut cabecalhos = Vec::new();
    let mut tamanho = 0usize;
    for linha in linhas {
        let Some((nome, valor)) = linha.split_once(':') else {
            continue;
        };
        let nome = nome.trim().to_ascii_lowercase();
        let valor = valor.trim().to_string();
        if nome == "content-length" {
            tamanho = valor.parse().unwrap_or(0);
        }
        cabecalhos.push((nome, valor));
    }
    let mut corpo = bruto[fim_cabecalhos..].to_vec();
    while corpo.len() < tamanho {
        let n = fluxo.read(&mut tampao).ok()?;
        if n == 0 {
            break;
        }
        corpo.extend_from_slice(&tampao[..n]);
    }
    corpo.truncate(tamanho);
    Some(PedidoHttp {
        metodo,
        alvo,
        cabecalhos,
        corpo,
    })
}

fn encontrar(fatia: &[u8], agulha: &[u8]) -> Option<usize> {
    fatia
        .windows(agulha.len())
        .position(|janela| janela == agulha)
}

fn responder(
    fluxo: &mut std::net::TcpStream,
    status: u16,
    motivo: &str,
    tipo_conteudo: &str,
    corpo: &[u8],
) -> std::io::Result<()> {
    let cabecalho = format!(
        "HTTP/1.1 {} {}\r\ncontent-type: {}\r\ncontent-length: {}\r\nconnection: close\r\n\r\n",
        status,
        motivo,
        tipo_conteudo,
        corpo.len()
    );
    fluxo.write_all(cabecalho.as_bytes())?;
    fluxo.write_all(corpo)?;
    fluxo.flush()
}

fn responder_json(
    fluxo: &mut std::net::TcpStream,
    status: u16,
    motivo: &str,
    valor: &Value,
) -> std::io::Result<()> {
    let corpo = serde_json::to_vec(valor).unwrap_or_default();
    responder(fluxo, status, motivo, "application/activity+json", &corpo)
}

/// Decodifica `%XX` e `+` de um valor de query.
fn decodificar_query(valor: &str) -> String {
    let bytes = valor.as_bytes();
    let mut saida: Vec<u8> = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'+' => {
                saida.push(b' ');
                i += 1;
            }
            b'%' if i + 2 < bytes.len() => {
                let hex = std::str::from_utf8(&bytes[i + 1..i + 3]).unwrap_or("");
                match u8::from_str_radix(hex, 16) {
                    Ok(b) => {
                        saida.push(b);
                        i += 3;
                    }
                    Err(_) => {
                        saida.push(bytes[i]);
                        i += 1;
                    }
                }
            }
            b => {
                saida.push(b);
                i += 1;
            }
        }
    }
    String::from_utf8_lossy(&saida).to_string()
}

fn parametro_query(alvo: &str, nome: &str) -> Option<String> {
    let consulta = alvo.split_once('?')?.1;
    for par in consulta.split('&') {
        let (chave, valor) = par.split_once('=').unwrap_or((par, ""));
        if decodificar_query(chave) == nome {
            return Some(decodificar_query(valor));
        }
    }
    None
}

fn atender(
    mut fluxo: std::net::TcpStream,
    cfg: &Config,
    resolvedor: &Resolvedor,
) -> std::io::Result<()> {
    let Some(pedido) = ler_pedido(&mut fluxo) else {
        return Ok(());
    };
    let caminho = pedido.alvo.split('?').next().unwrap_or("/").to_string();
    let id = &cfg.identidade;
    let prefixo_usuaria = format!("/users/{}", id.usuaria);

    match (pedido.metodo.as_str(), caminho.as_str()) {
        ("GET", "/.well-known/webfinger") => {
            let recurso = parametro_query(&pedido.alvo, "resource").unwrap_or_default();
            match id.webfinger(&recurso) {
                Some(jrd) => {
                    let corpo = serde_json::to_vec(&jrd).unwrap_or_default();
                    responder(&mut fluxo, 200, "OK", "application/jrd+json", &corpo)
                }
                None => responder_json(
                    &mut fluxo,
                    404,
                    "Not Found",
                    &json!({"erro": "recurso desconhecido"}),
                ),
            }
        }
        ("GET", c) if c == prefixo_usuaria => {
            responder_json(&mut fluxo, 200, "OK", &id.documento_ator())
        }
        ("GET", c) if c == format!("{}/outbox", prefixo_usuaria) => {
            let creates = cfg.creates_do_outbox();
            if parametro_query(&pedido.alvo, "page").is_some() {
                responder_json(
                    &mut fluxo,
                    200,
                    "OK",
                    &json!({
                        "@context": "https://www.w3.org/ns/activitystreams",
                        "id": format!("{}?page=true", id.outbox_url()),
                        "type": "OrderedCollectionPage",
                        "partOf": id.outbox_url(),
                        "orderedItems": creates,
                    }),
                )
            } else {
                responder_json(
                    &mut fluxo,
                    200,
                    "OK",
                    &json!({
                        "@context": "https://www.w3.org/ns/activitystreams",
                        "id": id.outbox_url(),
                        "type": "OrderedCollection",
                        "totalItems": creates.len(),
                        "first": format!("{}?page=true", id.outbox_url()),
                    }),
                )
            }
        }
        ("GET", c) if c.starts_with(&format!("{}/statuses/", prefixo_usuaria)) => {
            let slug = c.rsplit('/').next().unwrap_or("");
            let alvo = format!("{}/statuses/{}", id.ator_url(), slug);
            let nota = cfg
                .creates_do_outbox()
                .iter()
                .find_map(|create| {
                    let objeto = create.get("object")?;
                    (objeto.get("id").and_then(|i| i.as_str()) == Some(alvo.as_str()))
                        .then(|| objeto.clone())
                });
            match nota {
                Some(nota) => responder_json(&mut fluxo, 200, "OK", &nota),
                None => responder_json(
                    &mut fluxo,
                    404,
                    "Not Found",
                    &json!({"erro": "nota desconhecida"}),
                ),
            }
        }
        ("GET", c) if c.starts_with(&format!("{}/activities/", prefixo_usuaria)) => {
            let slug = c.rsplit('/').next().unwrap_or("");
            let alvo = format!("{}/activities/{}", id.ator_url(), slug);
            let atividade = cfg
                .creates_do_outbox()
                .into_iter()
                .find(|create| create.get("id").and_then(|i| i.as_str()) == Some(alvo.as_str()));
            match atividade {
                Some(atividade) => responder_json(&mut fluxo, 200, "OK", &atividade),
                None => responder_json(
                    &mut fluxo,
                    404,
                    "Not Found",
                    &json!({"erro": "atividade desconhecida"}),
                ),
            }
        }
        ("GET", "/avatar.png") => {
            match std::fs::read(&cfg.avatar) {
                Ok(bytes) => responder(&mut fluxo, 200, "OK", "image/png", &bytes),
                Err(_) => responder_json(
                    &mut fluxo,
                    404,
                    "Not Found",
                    &json!({"erro": "avatar ausente"}),
                ),
            }
        }
        ("GET", c) if c.starts_with("/media/") && c.ends_with(".png") => {
            let nome = c.trim_start_matches("/media/");
            let arquivo = format!(
                "{}.png",
                nome.strip_suffix(".png").unwrap_or(nome).to_ascii_uppercase()
            );
            match std::fs::read(cfg.corpus.diretorio().join(arquivo)) {
                Ok(bytes) => responder(&mut fluxo, 200, "OK", "image/png", &bytes),
                Err(_) => responder_json(
                    &mut fluxo,
                    404,
                    "Not Found",
                    &json!({"erro": "mídia desconhecida"}),
                ),
            }
        }
        ("POST", c) if c == format!("{}/inbox", prefixo_usuaria) || c == "/inbox" => {
            let cru = PedidoCru {
                metodo: pedido.metodo.clone(),
                caminho: caminho.clone(),
                cabecalhos: pedido.cabecalhos.clone(),
                corpo: pedido.corpo.clone(),
            };
            // Grava cru e verifica ANTES de responder: é o
            // contrato do inbox estrito.
            let veredito = inbox::receber(&cru, tempo::agora_epoch(), resolvedor.as_ref(), &cfg.registro());
            if veredito.valida {
                responder_json(&mut fluxo, 202, "Accepted", &json!({"veredito": "valida"}))
            } else {
                let codigo = veredito.codigo.clone().unwrap_or_default();
                let status = if codigo == "CORPO_INVALIDO" { 400 } else { 401 };
                let motivo = if status == 400 {
                    "Bad Request"
                } else {
                    "Unauthorized"
                };
                responder_json(&mut fluxo, status, motivo, &json!({"erro": codigo}))
            }
        }
        _ => responder_json(
            &mut fluxo,
            404,
            "Not Found",
            &json!({"erro": "rota desconhecida"}),
        ),
    }
}
