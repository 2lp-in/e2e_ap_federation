//! HTTP Signatures draft-cavage, como o fediverso real assina e
//! confere: `rsa-sha256` sobre `(request-target) host date
//! digest`, com o `Digest` SHA-256 do corpo exato. Peças puras —
//! a busca da chave do ator remoto entra por um resolver injetado.
//!
//! `hs2019` é aceito como nome de algoritmo: na prática do
//! fediverso ele quer dizer "o algoritmo da chave referenciada",
//! e a chave é RSA. Algoritmo nomeando outra criptografia é
//! recusado, não adivinhado.

use crate::inbox::PedidoCru;
use crate::tempo;
use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use rsa::pkcs1::{DecodeRsaPrivateKey, DecodeRsaPublicKey};
use rsa::pkcs1v15::{Signature, SigningKey, VerifyingKey};
use rsa::pkcs8::{DecodePrivateKey, DecodePublicKey, EncodePublicKey, LineEnding};
use rsa::signature::{SignatureEncoding, Signer, Verifier};
use rsa::{RsaPrivateKey, RsaPublicKey};
use sha2::{Digest, Sha256};

/// Janela de data aceita, em segundos: além disto é replay ou
/// relógio torto, não entrega nova.
pub const JANELA_DATA_SEGUNDOS: i64 = 300;

/// Cabeçalhos que uma assinatura de POST no inbox precisa cobrir.
/// Menos que isto é assinatura decorativa.
pub const CABECALHOS_OBRIGATORIOS: [&str; 4] = ["(request-target)", "host", "date", "digest"];

/// Cada causa de rejeição da verificação, com código estável —
/// o vocabulário fechado de `docs/agente-validador.md`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ErroVerificacao {
    AssinaturaAusente,
    AssinaturaMalformada(String),
    AlgoritmoNaoSuportado(String),
    CabecalhoNaoAssinado(String),
    DigestDivergente,
    DataAusente,
    DataMalformada(String),
    DataForaDaJanela,
    AtorDesconhecido(String),
    AssinaturaInvalida,
    CorpoInvalido,
}

impl ErroVerificacao {
    pub fn codigo(&self) -> &'static str {
        match self {
            ErroVerificacao::AssinaturaAusente => "ASSINATURA_AUSENTE",
            ErroVerificacao::AssinaturaMalformada(_) => "ASSINATURA_MALFORMADA",
            ErroVerificacao::AlgoritmoNaoSuportado(_) => "ALGORITMO_NAO_SUPORTADO",
            ErroVerificacao::CabecalhoNaoAssinado(_) => "CABECALHO_NAO_ASSINADO",
            ErroVerificacao::DigestDivergente => "DIGEST_DIVERGENTE",
            ErroVerificacao::DataAusente => "DATA_AUSENTE",
            ErroVerificacao::DataMalformada(_) => "DATA_MALFORMADA",
            ErroVerificacao::DataForaDaJanela => "DATA_FORA_DA_JANELA",
            ErroVerificacao::AtorDesconhecido(_) => "ATOR_DESCONHECIDO",
            ErroVerificacao::AssinaturaInvalida => "ASSINATURA_INVALIDA",
            ErroVerificacao::CorpoInvalido => "CORPO_INVALIDO",
        }
    }
}

impl std::fmt::Display for ErroVerificacao {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ErroVerificacao::AssinaturaAusente => write!(f, "sem cabeçalho Signature"),
            ErroVerificacao::AssinaturaMalformada(d) => {
                write!(f, "cabeçalho Signature ilegível: {}", d)
            }
            ErroVerificacao::AlgoritmoNaoSuportado(a) => {
                write!(f, "algoritmo não suportado: {}", a)
            }
            ErroVerificacao::CabecalhoNaoAssinado(c) => {
                write!(f, "cabeçalho obrigatório fora da assinatura: {}", c)
            }
            ErroVerificacao::DigestDivergente => {
                write!(f, "Digest não confere com o corpo")
            }
            ErroVerificacao::DataAusente => write!(f, "sem cabeçalho Date"),
            ErroVerificacao::DataMalformada(d) => write!(f, "Date ilegível: {}", d),
            ErroVerificacao::DataForaDaJanela => {
                write!(f, "Date fora da janela de {} s", JANELA_DATA_SEGUNDOS)
            }
            ErroVerificacao::AtorDesconhecido(k) => {
                write!(f, "ator do keyId não resolvido: {}", k)
            }
            ErroVerificacao::AssinaturaInvalida => {
                write!(f, "a verificação RSA-SHA256 falhou")
            }
            ErroVerificacao::CorpoInvalido => {
                write!(f, "o corpo não é um objeto JSON")
            }
        }
    }
}

impl std::error::Error for ErroVerificacao {}

/// Valor do cabeçalho `Digest` pro corpo exato.
pub fn digest_sha256(corpo: &[u8]) -> String {
    format!("SHA-256={}", BASE64.encode(Sha256::digest(corpo)))
}

/// O cabeçalho `Digest` recebido confere com o corpo? Pode trazer
/// vários algoritmos; basta o SHA-256 conferir — e presente
/// errado é divergência, não ausência desculpável.
pub fn digest_confere(cabecalho: &str, corpo: &[u8]) -> bool {
    let esperado = BASE64.encode(Sha256::digest(corpo));
    for parte in cabecalho.split(',') {
        let Some((algo, valor)) = parte.trim().split_once('=') else {
            continue;
        };
        if algo.trim().eq_ignore_ascii_case("sha-256") {
            return valor.trim() == esperado;
        }
    }
    false
}

/// O cabeçalho `Signature` destrinchado.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CabecalhoAssinatura {
    pub key_id: Option<String>,
    pub algoritmo: Option<String>,
    /// Nomes assinados, em minúsculas e na ordem assinada.
    pub cabecalhos: Vec<String>,
    pub assinatura: Option<String>,
}

/// Analisa `keyId="...",algorithm="rsa-sha256",headers="...",
/// signature="..."`. Vírgula dentro de aspas não separa parâmetro.
pub fn analisar_cabecalho_assinatura(valor: &str) -> CabecalhoAssinatura {
    let mut analisado = CabecalhoAssinatura {
        key_id: None,
        algoritmo: None,
        cabecalhos: Vec::new(),
        assinatura: None,
    };
    for parte in dividir_parametros(valor) {
        let Some((nome, bruto)) = parte.split_once('=') else {
            continue;
        };
        let bruto = bruto.trim();
        let valor = bruto
            .strip_prefix('"')
            .and_then(|r| r.strip_suffix('"'))
            .unwrap_or(bruto)
            .to_string();
        match nome.trim().to_ascii_lowercase().as_str() {
            "keyid" => analisado.key_id = Some(valor),
            "algorithm" => analisado.algoritmo = Some(valor.to_ascii_lowercase()),
            "headers" => {
                analisado.cabecalhos = valor
                    .split_whitespace()
                    .map(|n| n.to_ascii_lowercase())
                    .collect()
            }
            "signature" => analisado.assinatura = Some(valor),
            _ => {}
        }
    }
    analisado
}

fn dividir_parametros(valor: &str) -> Vec<String> {
    let mut partes = Vec::new();
    let mut corrente = String::new();
    let mut aspas = false;
    for c in valor.chars() {
        match c {
            '"' => {
                aspas = !aspas;
                corrente.push(c);
            }
            ',' if !aspas => partes.push(std::mem::take(&mut corrente)),
            _ => corrente.push(c),
        }
    }
    if !corrente.trim().is_empty() {
        partes.push(corrente);
    }
    partes
}

/// Monta o texto assinado: uma linha `nome: valor` por cabeçalho
/// assinado, na ordem; `(request-target)` sai do método e do
/// caminho. Cabeçalho nomeado sem valor presente é erro nomeado.
pub fn texto_para_assinar(
    metodo: &str,
    caminho: &str,
    cabecalhos: &[(String, String)],
    nomes: &[String],
) -> Result<String, ErroVerificacao> {
    let mut linhas = Vec::with_capacity(nomes.len());
    for nome in nomes {
        if nome == "(request-target)" {
            linhas.push(format!(
                "(request-target): {} {}",
                metodo.to_ascii_lowercase(),
                caminho
            ));
            continue;
        }
        let valor = cabecalhos
            .iter()
            .find(|(n, _)| n.eq_ignore_ascii_case(nome))
            .map(|(_, v)| v.trim())
            .ok_or_else(|| ErroVerificacao::CabecalhoNaoAssinado(nome.clone()))?;
        linhas.push(format!("{}: {}", nome, valor));
    }
    Ok(linhas.join("\n"))
}

/// Verifica `assinatura_b64` sobre `texto` com a chave pública PEM
/// (SPKI; PKCS#1 aceito como reserva, como no fediverso antigo).
pub fn verificar_assinatura_rsa(
    texto: &str,
    assinatura_b64: &str,
    chave_publica_pem: &str,
) -> Result<(), ErroVerificacao> {
    let bytes = BASE64
        .decode(assinatura_b64.trim())
        .map_err(|_| ErroVerificacao::AssinaturaInvalida)?;
    let assinatura =
        Signature::try_from(bytes.as_slice()).map_err(|_| ErroVerificacao::AssinaturaInvalida)?;
    let publica = RsaPublicKey::from_public_key_pem(chave_publica_pem)
        .ok()
        .or_else(|| RsaPublicKey::from_pkcs1_pem(chave_publica_pem).ok())
        .ok_or(ErroVerificacao::AssinaturaInvalida)?;
    VerifyingKey::<Sha256>::new(publica)
        .verify(texto.as_bytes(), &assinatura)
        .map_err(|_| ErroVerificacao::AssinaturaInvalida)
}

/// Assina `texto` com a chave privada PEM (PKCS#8; PKCS#1 como
/// reserva) e devolve a assinatura em base64.
pub fn assinar_texto(texto: &str, chave_privada_pem: &str) -> Result<String, ErroVerificacao> {
    let privada = RsaPrivateKey::from_pkcs8_pem(chave_privada_pem)
        .ok()
        .or_else(|| RsaPrivateKey::from_pkcs1_pem(chave_privada_pem).ok())
        .ok_or_else(|| {
            ErroVerificacao::AssinaturaMalformada("chave privada ilegível".to_string())
        })?;
    let assinatura = SigningKey::<Sha256>::new(privada).sign(texto.as_bytes());
    Ok(BASE64.encode(assinatura.to_bytes()))
}

/// A chave pública SPKI (PEM) correspondente a uma chave privada
/// PEM — é dela que o documento de ator é montado na subida.
pub fn chave_publica_da_privada(chave_privada_pem: &str) -> Result<String, ErroVerificacao> {
    let privada = RsaPrivateKey::from_pkcs8_pem(chave_privada_pem)
        .ok()
        .or_else(|| RsaPrivateKey::from_pkcs1_pem(chave_privada_pem).ok())
        .ok_or_else(|| {
            ErroVerificacao::AssinaturaMalformada("chave privada ilegível".to_string())
        })?;
    RsaPublicKey::from(&privada)
        .to_public_key_pem(LineEnding::LF)
        .map_err(|e| ErroVerificacao::AssinaturaMalformada(e.to_string()))
}

/// Verifica uma entrega de inbox por inteiro, na ordem do
/// documento da peça. `resolver` devolve o PEM da chave pública
/// dado o `keyId`. Devolve o ator (o `keyId` sem o fragmento).
pub fn verificar_entrega(
    pedido: &PedidoCru,
    agora: i64,
    resolver: &dyn Fn(&str) -> Option<String>,
) -> Result<String, ErroVerificacao> {
    let bruto = pedido
        .cabecalho("signature")
        .ok_or(ErroVerificacao::AssinaturaAusente)?;
    let analisado = analisar_cabecalho_assinatura(bruto);
    let (Some(key_id), Some(assinatura_b64)) = (&analisado.key_id, &analisado.assinatura) else {
        return Err(ErroVerificacao::AssinaturaMalformada(
            "sem keyId ou sem signature".to_string(),
        ));
    };
    if let Some(algo) = &analisado.algoritmo {
        if algo != "rsa-sha256" && algo != "hs2019" {
            return Err(ErroVerificacao::AlgoritmoNaoSuportado(algo.clone()));
        }
    }
    for obrigatorio in CABECALHOS_OBRIGATORIOS {
        if !analisado.cabecalhos.iter().any(|c| c == obrigatorio) {
            return Err(ErroVerificacao::CabecalhoNaoAssinado(
                obrigatorio.to_string(),
            ));
        }
    }
    match pedido.cabecalho("digest") {
        Some(d) if digest_confere(d, &pedido.corpo) => {}
        _ => return Err(ErroVerificacao::DigestDivergente),
    }
    let data_bruta = pedido
        .cabecalho("date")
        .ok_or(ErroVerificacao::DataAusente)?;
    let data = tempo::analisar_data_http(data_bruta)
        .ok_or_else(|| ErroVerificacao::DataMalformada(data_bruta.to_string()))?;
    if (agora - data).abs() > JANELA_DATA_SEGUNDOS {
        return Err(ErroVerificacao::DataForaDaJanela);
    }
    let texto = texto_para_assinar(
        &pedido.metodo,
        &pedido.caminho,
        &pedido.cabecalhos,
        &analisado.cabecalhos,
    )?;
    let pem = resolver(key_id).ok_or_else(|| ErroVerificacao::AtorDesconhecido(key_id.clone()))?;
    verificar_assinatura_rsa(&texto, assinatura_b64, &pem)?;
    Ok(key_id.split('#').next().unwrap_or(key_id).to_string())
}

/// Os cabeçalhos de uma entrega assinada (POST de atividade):
/// `host`, `date`, `digest`, `content-type` e `signature`.
pub fn cabecalhos_de_entrega(
    chave_privada_pem: &str,
    key_id: &str,
    metodo: &str,
    url: &str,
    corpo: &[u8],
    agora: i64,
) -> Result<Vec<(String, String)>, ErroVerificacao> {
    let (host, caminho) = dividir_url(url)
        .ok_or_else(|| ErroVerificacao::AssinaturaMalformada(format!("URL ilegível: {}", url)))?;
    let digest = digest_sha256(corpo);
    let data = tempo::formatar_data_http(agora);
    let base: Vec<(String, String)> = vec![
        ("host".to_string(), host),
        ("date".to_string(), data),
        ("digest".to_string(), digest),
    ];
    let nomes: Vec<String> = CABECALHOS_OBRIGATORIOS
        .iter()
        .map(|s| s.to_string())
        .collect();
    let texto = texto_para_assinar(metodo, &caminho, &base, &nomes)?;
    let assinatura = assinar_texto(&texto, chave_privada_pem)?;
    let mut cabecalhos = base;
    cabecalhos.push((
        "content-type".to_string(),
        "application/activity+json".to_string(),
    ));
    cabecalhos.push((
        "signature".to_string(),
        format!(
            "keyId=\"{}\",algorithm=\"rsa-sha256\",headers=\"(request-target) host date digest\",signature=\"{}\"",
            key_id, assinatura
        ),
    ));
    Ok(cabecalhos)
}

/// Divide uma URL absoluta em (host[:porta], caminho[?query]).
fn dividir_url(url: &str) -> Option<(String, String)> {
    let resto = url.split("://").nth(1)?;
    match resto.find('/') {
        Some(i) => Some((resto[..i].to_string(), resto[i..].to_string())),
        None => Some((resto.to_string(), "/".to_string())),
    }
}
