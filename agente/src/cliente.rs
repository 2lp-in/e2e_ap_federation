//! O cliente HTTP(S) do agente: busca documentos de ator e
//! entrega atividades assinadas. É a única peça com rede além
//! do servidor — fina de propósito; a lógica mora nos módulos
//! puros. A CA interna da bancada entra como raiz extra
//! (`AGENTE_CA_PEM`), porque o TLS da bancada é o `tls internal`
//! do Caddy.

use serde_json::Value;
use std::path::Path;
use std::time::Duration;

/// Erros de saída nomeados, no vocabulário do documento da peça.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ErroRemoto {
    /// O outro lado não respondeu (inacessível ou timeout).
    SemResposta(String),
    /// Respondeu, mas o estado contradiz o esperado.
    Estado(String),
}

impl ErroRemoto {
    pub fn codigo(&self) -> &'static str {
        match self {
            ErroRemoto::SemResposta(_) => "ERR_AGENTE_SEM_RESPOSTA",
            ErroRemoto::Estado(_) => "ERR_AGENTE_REMOTO",
        }
    }
}

impl std::fmt::Display for ErroRemoto {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ErroRemoto::SemResposta(d) => write!(f, "sem resposta: {}", d),
            ErroRemoto::Estado(d) => write!(f, "estado inesperado: {}", d),
        }
    }
}

impl std::error::Error for ErroRemoto {}

pub struct Cliente {
    http: reqwest::blocking::Client,
}

impl Cliente {
    /// Cliente com timeout curto de bancada; `ca_pem` é um
    /// certificado raiz extra em arquivo PEM, quando dado.
    pub fn novo(ca_pem: Option<&Path>) -> Result<Cliente, ErroRemoto> {
        let mut construtor = reqwest::blocking::Client::builder()
            .timeout(Duration::from_secs(30))
            .user_agent("agente-validador-bancada/0.1");
        if let Some(caminho) = ca_pem {
            let pem = std::fs::read(caminho)
                .map_err(|e| ErroRemoto::Estado(format!("CA ilegível: {}", e)))?;
            let certificado = reqwest::Certificate::from_pem(&pem)
                .map_err(|e| ErroRemoto::Estado(format!("CA inválida: {}", e)))?;
            construtor = construtor.add_root_certificate(certificado);
        }
        let http = construtor
            .build()
            .map_err(|e| ErroRemoto::Estado(format!("cliente HTTP: {}", e)))?;
        Ok(Cliente { http })
    }

    /// Busca um documento JSON (ator, WebFinger) por GET.
    pub fn documento(&self, url: &str) -> Result<Value, ErroRemoto> {
        let resposta = self
            .http
            .get(url)
            .header(
                "accept",
                "application/activity+json, application/jrd+json, application/json",
            )
            .send()
            .map_err(|e| ErroRemoto::SemResposta(e.to_string()))?;
        if !resposta.status().is_success() {
            return Err(ErroRemoto::Estado(format!(
                "GET {} devolveu {}",
                url,
                resposta.status()
            )));
        }
        let texto = resposta
            .text()
            .map_err(|e| ErroRemoto::SemResposta(e.to_string()))?;
        serde_json::from_str(&texto)
            .map_err(|e| ErroRemoto::Estado(format!("JSON ilegível de {}: {}", url, e)))
    }

    /// Posta um corpo com os cabeçalhos dados (a entrega
    /// assinada). 2xx é aceite; o resto é estado nomeado.
    pub fn entregar(
        &self,
        url: &str,
        cabecalhos: &[(String, String)],
        corpo: &[u8],
    ) -> Result<(), ErroRemoto> {
        let mut pedido = self.http.post(url);
        for (nome, valor) in cabecalhos {
            pedido = pedido.header(nome.as_str(), valor.as_str());
        }
        let resposta = pedido
            .body(corpo.to_vec())
            .send()
            .map_err(|e| ErroRemoto::SemResposta(e.to_string()))?;
        if resposta.status().is_success() {
            Ok(())
        } else {
            Err(ErroRemoto::Estado(format!(
                "POST {} devolveu {}",
                url,
                resposta.status()
            )))
        }
    }
}
