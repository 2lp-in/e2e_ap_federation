//! A CLI do agente validador: `servir`, `comando` e `observar`,
//! configurada só por ambiente (ver `docs/agente-validador.md`).
//! Erro de uso sai 2 com `ERR_AGENTE_INTERFACE`; erro de comando
//! sai 2 com o código nomeado da peça que falhou.

use agente::assinatura;
use agente::cliente::{Cliente, ErroRemoto};
use agente::comandos;
use agente::consultas::{self, Consulta};
use agente::corpus::Corpus;
use agente::documentos::Identidade;
use agente::inbox::RegistroInbox;
use agente::servidor::{self, Config};
use agente::tempo;
use serde_json::Value;
use std::collections::HashMap;
use std::net::TcpListener;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};

struct Ambiente {
    base: String,
    usuaria: String,
    estado: PathBuf,
    corpus_dir: PathBuf,
    chave_privada: PathBuf,
    ca_pem: Option<PathBuf>,
    run_id: String,
}

impl Ambiente {
    fn ler() -> Ambiente {
        let var = |nome: &str, padrao: &str| {
            std::env::var(nome).unwrap_or_else(|_| padrao.to_string())
        };
        Ambiente {
            base: var("AGENTE_BASE", "https://probe.local"),
            usuaria: var("AGENTE_USUARIA", "alice"),
            estado: PathBuf::from(var("AGENTE_ESTADO", "./estado-agente")),
            corpus_dir: PathBuf::from(var("AGENTE_CORPUS_DIR", "corpus")),
            chave_privada: PathBuf::from(var(
                "AGENTE_CHAVE_PRIVADA",
                "agente/chaves/alice.priv.pem",
            )),
            ca_pem: std::env::var("AGENTE_CA_PEM").ok().map(PathBuf::from),
            run_id: var("E2E_RUN_ID", "dev"),
        }
    }

    fn identidade(&self) -> Result<(Identidade, String), String> {
        let privada = std::fs::read_to_string(&self.chave_privada)
            .map_err(|e| format!("chave privada ilegível: {}", e))?;
        let publica = assinatura::chave_publica_da_privada(&privada)
            .map_err(|e| format!("chave privada inválida: {}", e))?;
        let mut identidade = Identidade::da_alice(self.base.clone(), publica);
        identidade.usuaria = self.usuaria.clone();
        Ok((identidade, privada))
    }

    fn cliente(&self) -> Result<Cliente, ErroRemoto> {
        Cliente::novo(self.ca_pem.as_deref())
    }

    fn registro(&self) -> RegistroInbox {
        RegistroInbox::novo(self.estado.join("inbox.jsonl"))
    }
}

fn erro_interface(detalhe: &str) -> ! {
    eprintln!("ERR_AGENTE_INTERFACE: {}", detalhe);
    std::process::exit(2);
}

fn erro_remoto(erro: ErroRemoto) -> ! {
    eprintln!("{}: {}", erro.codigo(), erro);
    std::process::exit(2);
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let ambiente = Ambiente::ler();
    match args.first().map(|s| s.as_str()) {
        Some("servir") => servir(&ambiente, &args[1..]),
        Some("comando") => comando(&ambiente, &args[1..]),
        Some("observar") => observar(&ambiente, &args[1..]),
        _ => erro_interface(
            "uso: agente <servir|comando|observar> — desenho em docs/agente-validador.md",
        ),
    }
}

fn servir(ambiente: &Ambiente, args: &[String]) {
    let mut endereco = "0.0.0.0:8080".to_string();
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--endereco" => {
                i += 1;
                endereco = args
                    .get(i)
                    .cloned()
                    .unwrap_or_else(|| erro_interface("--endereco pede um valor"));
            }
            outro => erro_interface(&format!("argumento desconhecido: {}", outro)),
        }
        i += 1;
    }
    let (identidade, _) = ambiente
        .identidade()
        .unwrap_or_else(|e| erro_interface(&e));
    let corpus = Corpus::carregar(&ambiente.corpus_dir)
        .unwrap_or_else(|e| erro_interface(&format!("corpus: {}", e)));
    let cliente = ambiente.cliente().unwrap_or_else(|e| erro_remoto(e));
    let resolvedor = resolvedor_com_cache(cliente);
    let ouvinte = TcpListener::bind(&endereco)
        .unwrap_or_else(|e| erro_interface(&format!("escuta em {}: {}", endereco, e)));
    eprintln!(
        "agente no ar: {} (ator {}), estado em {}",
        endereco,
        identidade.ator_url(),
        ambiente.estado.display()
    );
    let cfg = Config {
        identidade,
        estado: ambiente.estado.clone(),
        corpus,
        run_id: ambiente.run_id.clone(),
        avatar: PathBuf::from("agente/avatar.png"),
    };
    if let Err(e) = servidor::servir(cfg, ouvinte, resolvedor) {
        eprintln!("ERR_AGENTE_ESTADO: {}", e);
        std::process::exit(2);
    }
}

/// O resolvedor de chaves do servidor: busca o documento do ator
/// do `keyId` uma vez e cacheia o PEM da chave pública.
fn resolvedor_com_cache(cliente: Cliente) -> servidor::Resolvedor {
    let cliente = Arc::new(cliente);
    let cache: Arc<Mutex<HashMap<String, Option<String>>>> =
        Arc::new(Mutex::new(HashMap::new()));
    Arc::new(move |key_id: &str| {
        if let Some(cached) = cache.lock().unwrap().get(key_id) {
            return cached.clone();
        }
        let documento_url = key_id.split('#').next().unwrap_or(key_id);
        let pem = cliente.documento(documento_url).ok().and_then(|doc| {
            let chave = &doc["publicKey"];
            // A chave tem que ser a do keyId pedido, não outra
            // qualquer do documento.
            if chave["id"].as_str() != Some(key_id) {
                return None;
            }
            chave["publicKeyPem"].as_str().map(|s| s.to_string())
        });
        cache.lock().unwrap().insert(key_id.to_string(), pem.clone());
        pem
    })
}

/// O inbox de um ator remoto, pelo documento dele.
fn inbox_remoto(cliente: &Cliente, ator: &str) -> Result<String, ErroRemoto> {
    let doc = cliente.documento(ator)?;
    doc["inbox"]
        .as_str()
        .map(|s| s.to_string())
        .ok_or_else(|| ErroRemoto::Estado(format!("ator sem inbox: {}", ator)))
}

/// O par da rodada: o ator do Follow válido mais recente no log
/// — é com ele que a alice está federando.
fn par_da_rodada(ambiente: &Ambiente) -> Result<String, ErroRemoto> {
    let entradas = ambiente
        .registro()
        .ler()
        .map_err(|e| ErroRemoto::Estado(format!("log do inbox ilegível: {}", e)))?;
    entradas
        .iter()
        .rev()
        .filter(|e| e.veredito.valida)
        .filter_map(|e| e.atividade.as_ref())
        .find(|a| a["type"] == "Follow")
        .and_then(|a| a["actor"].as_str().map(|s| s.to_string()))
        .ok_or_else(|| {
            ErroRemoto::Estado("nenhum Follow válido no log: sem par conhecido".to_string())
        })
}

fn id_unico(ambiente: &Ambiente) -> String {
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    format!("{}-{}", ambiente.run_id, nanos)
}

fn comando(ambiente: &Ambiente, args: &[String]) {
    let (identidade, privada) = ambiente
        .identidade()
        .unwrap_or_else(|e| erro_interface(&e));
    let cliente = ambiente.cliente().unwrap_or_else(|e| erro_remoto(e));
    let agora = tempo::agora_epoch();
    let acao = args.first().map(|s| s.as_str());
    let alvo = args.get(1).map(|s| s.as_str());
    let entregar = |inbox: &str, atividade: &Value| {
        comandos::entregar_atividade(&cliente, &identidade, &privada, inbox, atividade, agora)
            .unwrap_or_else(|e| erro_remoto(e));
    };
    match (acao, alvo) {
        (Some("aceitar-e-seguir"), Some(ator_remoto)) => {
            let entradas = ambiente
                .registro()
                .ler()
                .unwrap_or_else(|e| erro_remoto(ErroRemoto::Estado(e.to_string())));
            let follow = entradas
                .iter()
                .rev()
                .filter(|e| e.veredito.valida)
                .filter_map(|e| e.atividade.as_ref())
                .find(|a| a["type"] == "Follow" && a["actor"] == ator_remoto)
                .cloned()
                .unwrap_or_else(|| {
                    erro_remoto(ErroRemoto::Estado(format!(
                        "nenhum Follow válido de {} no log",
                        ator_remoto
                    )))
                });
            let inbox = inbox_remoto(&cliente, ator_remoto).unwrap_or_else(|e| erro_remoto(e));
            entregar(&inbox, &comandos::atividade_accept(&identidade, &follow));
            entregar(
                &inbox,
                &comandos::atividade_follow(&identidade, ator_remoto, &id_unico(ambiente)),
            );
        }
        (Some("curtir"), Some(objeto)) => {
            let par = par_da_rodada(ambiente).unwrap_or_else(|e| erro_remoto(e));
            let inbox = inbox_remoto(&cliente, &par).unwrap_or_else(|e| erro_remoto(e));
            entregar(
                &inbox,
                &comandos::atividade_like(&identidade, objeto, &id_unico(ambiente)),
            );
        }
        (Some("anunciar"), Some(objeto)) => {
            let par = par_da_rodada(ambiente).unwrap_or_else(|e| erro_remoto(e));
            let inbox = inbox_remoto(&cliente, &par).unwrap_or_else(|e| erro_remoto(e));
            entregar(
                &inbox,
                &comandos::atividade_anuncio(&identidade, objeto, &id_unico(ambiente)),
            );
        }
        (Some("bloquear"), Some(ator_remoto)) => {
            let inbox = inbox_remoto(&cliente, ator_remoto).unwrap_or_else(|e| erro_remoto(e));
            entregar(
                &inbox,
                &comandos::atividade_block(&identidade, ator_remoto, &id_unico(ambiente)),
            );
        }
        (Some("postar"), Some(corpus_id)) => {
            let corpus = Corpus::carregar(&ambiente.corpus_dir)
                .unwrap_or_else(|e| erro_interface(&format!("corpus: {}", e)));
            let item = corpus
                .item(corpus_id)
                .unwrap_or_else(|e| erro_interface(&format!("corpus: {}", e)));
            let par = par_da_rodada(ambiente).unwrap_or_else(|e| erro_remoto(e));
            let nota = comandos::nota_do_item(
                &identidade,
                &item,
                &ambiente.run_id,
                std::slice::from_ref(&par),
            );
            let create = comandos::atividade_create(&identidade, &nota);
            let inbox = inbox_remoto(&cliente, &par).unwrap_or_else(|e| erro_remoto(e));
            entregar(&inbox, &create);
            // Publicado é fato do outbox: grava pros próximos
            // pedidos do servidor servirem a atividade.
            let caminho = ambiente.estado.join("postados.jsonl");
            if let Some(pai) = caminho.parent() {
                let _ = std::fs::create_dir_all(pai);
            }
            let linha = serde_json::to_string(&create).unwrap_or_default();
            use std::io::Write;
            let gravou = std::fs::OpenOptions::new()
                .create(true)
                .append(true)
                .open(&caminho)
                .and_then(|mut f| writeln!(f, "{}", linha));
            if let Err(e) = gravou {
                erro_remoto(ErroRemoto::Estado(format!(
                    "post entregue, mas o registro em postados.jsonl falhou: {}",
                    e
                )));
            }
            println!("{}", nota["id"].as_str().unwrap_or_default());
        }
        _ => erro_interface(
            "uso: agente comando <aceitar-e-seguir|curtir|postar|anunciar|bloquear> <alvo>",
        ),
    }
}

fn observar(ambiente: &Ambiente, args: &[String]) {
    let registro = ambiente.registro();
    let tipo = args.first().map(|s| s.as_str());
    let alvo = args.get(1).map(|s| s.as_str());
    let consulta = match (tipo, alvo) {
        (Some("follow"), Some(ator)) => Consulta::FollowDe(ator.to_string()),
        (Some("create"), Some(corpus_id)) => {
            let corpus = Corpus::carregar(&ambiente.corpus_dir)
                .unwrap_or_else(|e| erro_interface(&format!("corpus: {}", e)));
            let item = corpus
                .item(corpus_id)
                .unwrap_or_else(|e| erro_interface(&format!("corpus: {}", e)));
            Consulta::CreateComConteudo(item, ambiente.run_id.clone())
        }
        (Some("resposta"), Some(objeto)) => Consulta::CreateRespostaA(objeto.to_string()),
        (Some("like"), Some(objeto)) => Consulta::LikeA(objeto.to_string()),
        (Some("anuncio"), Some(objeto)) => Consulta::AnuncioDe(objeto.to_string()),
        (Some("delete"), Some(objeto)) => Consulta::DeleteDe(objeto.to_string()),
        _ => erro_interface(
            "uso: agente observar <follow|create|resposta|like|anuncio|delete> <alvo>",
        ),
    };
    match consultas::consultar(&registro, &consulta) {
        Ok(true) => std::process::exit(0),
        Ok(false) => std::process::exit(1),
        Err(e) => {
            eprintln!("ERR_AGENTE_ESTADO: log do inbox ilegível: {}", e);
            std::process::exit(2);
        }
    }
}
