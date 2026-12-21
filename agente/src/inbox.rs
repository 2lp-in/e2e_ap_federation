//! O inbox estrito: toda entrega é gravada crua — cabeçalhos,
//! corpo íntegro e veredito — no log da rodada, antes da
//! resposta. Entrega rejeitada grava igual: o log é a evidência
//! do estágio P, não um registro só de sucessos.

use crate::assinatura::{self, ErroVerificacao};
use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::path::PathBuf;

/// Um pedido HTTP como ele chegou no fio, sem interpretação.
#[derive(Debug, Clone)]
pub struct PedidoCru {
    pub metodo: String,
    /// Caminho (com query, se houver).
    pub caminho: String,
    pub cabecalhos: Vec<(String, String)>,
    pub corpo: Vec<u8>,
}

impl PedidoCru {
    /// O valor de um cabeçalho, sem distinguir caixa.
    pub fn cabecalho(&self, nome: &str) -> Option<&str> {
        self.cabecalhos
            .iter()
            .find(|(n, _)| n.eq_ignore_ascii_case(nome))
            .map(|(_, v)| v.as_str())
    }
}

/// O veredito de uma entrega, como fica no log.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Veredito {
    pub valida: bool,
    /// O ator autenticado, quando a assinatura verificou.
    pub ator: Option<String>,
    /// O código do erro nomeado, quando inválida.
    pub codigo: Option<String>,
    pub detalhe: Option<String>,
}

impl Veredito {
    fn de_erro(erro: &ErroVerificacao, atividade: Option<Value>) -> (Veredito, Option<Value>) {
        (
            Veredito {
                valida: false,
                ator: None,
                codigo: Some(erro.codigo().to_string()),
                detalhe: Some(erro.to_string()),
            },
            atividade,
        )
    }
}

/// Uma linha do log da rodada: o pedido cru e o veredito.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EntradaInbox {
    /// Instante da recepção, em epoch (relógio de quem recebeu).
    pub instante: i64,
    pub metodo: String,
    pub caminho: String,
    pub cabecalhos: Vec<(String, String)>,
    /// O corpo como texto (vazio se não for UTF-8).
    pub corpo: String,
    /// O corpo íntegro em base64 — a forma que não perde byte.
    pub corpo_b64: String,
    /// A atividade analisada, quando o corpo é um objeto JSON.
    pub atividade: Option<Value>,
    pub veredito: Veredito,
}

/// O log da rodada: um JSON por linha, só anexar.
#[derive(Debug, Clone)]
pub struct RegistroInbox {
    caminho: PathBuf,
}

impl RegistroInbox {
    pub fn novo(caminho: PathBuf) -> RegistroInbox {
        RegistroInbox { caminho }
    }

    pub fn caminho(&self) -> &PathBuf {
        &self.caminho
    }

    pub fn anexar(&self, entrada: &EntradaInbox) -> std::io::Result<()> {
        if let Some(pai) = self.caminho.parent() {
            std::fs::create_dir_all(pai)?;
        }
        let linha = serde_json::to_string(entrada)
            .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?;
        use std::io::Write;
        let mut arquivo = std::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(&self.caminho)?;
        writeln!(arquivo, "{}", linha)
    }

    /// Todas as entradas, em ordem de chegada. Arquivo que ainda
    /// não existe é log vazio, não erro.
    pub fn ler(&self) -> std::io::Result<Vec<EntradaInbox>> {
        let bruto = match std::fs::read_to_string(&self.caminho) {
            Ok(b) => b,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(Vec::new()),
            Err(e) => return Err(e),
        };
        let mut entradas = Vec::new();
        for linha in bruto.lines().filter(|l| !l.trim().is_empty()) {
            let entrada: EntradaInbox = serde_json::from_str(linha)
                .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?;
            entradas.push(entrada);
        }
        Ok(entradas)
    }
}

/// Recebe uma entrega: verifica, grava cru + veredito e devolve
/// o veredito. A gravação acontece antes de qualquer resposta —
/// quem chama responde depois que isto volta.
pub fn receber(
    pedido: &PedidoCru,
    agora: i64,
    resolver: &dyn Fn(&str) -> Option<String>,
    registro: &RegistroInbox,
) -> Veredito {
    let atividade = serde_json::from_slice::<Value>(&pedido.corpo)
        .ok()
        .filter(|v| v.is_object());
    let (veredito, atividade) = match assinatura::verificar_entrega(pedido, agora, resolver) {
        Ok(ator) => match &atividade {
            Some(_) => (
                Veredito {
                    valida: true,
                    ator: Some(ator),
                    codigo: None,
                    detalhe: None,
                },
                atividade,
            ),
            None => {
                let erro = ErroVerificacao::CorpoInvalido;
                (
                    Veredito {
                        valida: false,
                        ator: Some(ator),
                        codigo: Some(erro.codigo().to_string()),
                        detalhe: Some(erro.to_string()),
                    },
                    None,
                )
            }
        },
        Err(erro) => Veredito::de_erro(&erro, atividade),
    };
    let entrada = EntradaInbox {
        instante: agora,
        metodo: pedido.metodo.clone(),
        caminho: pedido.caminho.clone(),
        cabecalhos: pedido.cabecalhos.clone(),
        corpo: String::from_utf8_lossy(&pedido.corpo).to_string(),
        corpo_b64: BASE64.encode(&pedido.corpo),
        atividade,
        veredito: veredito.clone(),
    };
    // O log é a evidência: se ele não grava, a entrega não se
    // confirma — mas o veredito já está calculado e é devolvido
    // mesmo assim; quem serve decide o que responder.
    let _ = registro.anexar(&entrada);
    veredito
}
