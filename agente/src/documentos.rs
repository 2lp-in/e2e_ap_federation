//! A identidade pública da alice: documento de ator e WebFinger,
//! como valores JSON puros — quem serve é o módulo `servidor`.

use serde_json::{json, Value};

/// Nome e bio fixos da usuária padrão do test server.
pub const NOME_ALICE: &str = "Alice Bancada";
pub const BIO_ALICE: &str = "Usuária padrão do test server da bancada E2E de federação \
(ActivityPub). Conta descartável de teste do estágio P: valida protocolo, não é uma pessoa.";

/// A identidade do agente numa base pública dada.
#[derive(Debug, Clone)]
pub struct Identidade {
    /// Base pública sem barra final, ex.: `https://probe.local`.
    pub base: String,
    /// Nome local da usuária (`alice`).
    pub usuaria: String,
    /// Chave pública SPKI em PEM (a que o documento de ator publica).
    pub chave_publica_pem: String,
}

impl Identidade {
    /// A identidade padrão da alice sobre a base dada.
    pub fn da_alice(base: String, chave_publica_pem: String) -> Identidade {
        Identidade {
            base: base.trim_end_matches('/').to_string(),
            usuaria: "alice".to_string(),
            chave_publica_pem: chave_publica_pem.trim().to_string(),
        }
    }

    pub fn dominio(&self) -> &str {
        self.base
            .split("://")
            .nth(1)
            .unwrap_or(&self.base)
            .split('/')
            .next()
            .unwrap_or("")
            .split(':')
            .next()
            .unwrap_or("")
    }

    pub fn ator_url(&self) -> String {
        format!("{}/users/{}", self.base, self.usuaria)
    }

    pub fn key_id(&self) -> String {
        format!("{}#main-key", self.ator_url())
    }

    pub fn inbox_url(&self) -> String {
        format!("{}/inbox", self.ator_url())
    }

    pub fn outbox_url(&self) -> String {
        format!("{}/outbox", self.ator_url())
    }

    pub fn seguidores_url(&self) -> String {
        format!("{}/followers", self.ator_url())
    }

    /// O documento de ator (Person) com a chave pública embutida.
    pub fn documento_ator(&self) -> Value {
        let ator = self.ator_url();
        json!({
            "@context": [
                "https://www.w3.org/ns/activitystreams",
                "https://w3id.org/security/v1"
            ],
            "id": ator,
            "type": "Person",
            "preferredUsername": self.usuaria,
            "name": NOME_ALICE,
            "summary": BIO_ALICE,
            "inbox": self.inbox_url(),
            "outbox": self.outbox_url(),
            "followers": self.seguidores_url(),
            "publicKey": {
                "id": self.key_id(),
                "owner": ator,
                "publicKeyPem": self.chave_publica_pem,
            },
            "icon": {
                "type": "Image",
                "mediaType": "image/png",
                "url": format!("{}/avatar.png", self.base),
            },
            "manuallyApprovesFollowers": false,
        })
    }

    /// O JRD do WebFinger pro recurso `acct:<usuaria>@<domínio>` —
    /// e só pra ele: outro recurso é `None` (o servidor dá 404).
    pub fn webfinger(&self, recurso: &str) -> Option<Value> {
        let esperado = format!("acct:{}@{}", self.usuaria, self.dominio());
        if recurso != esperado {
            return None;
        }
        Some(json!({
            "subject": esperado,
            "aliases": [self.ator_url()],
            "links": [{
                "rel": "self",
                "type": "application/activity+json",
                "href": self.ator_url(),
            }],
        }))
    }
}
