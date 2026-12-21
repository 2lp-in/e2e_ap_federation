//! Agente validador do estágio P (ticket #3): ator ActivityPub
//! mínimo e estrito que ocupa o papel de test server nas rodadas
//! de validação de protocolo da bancada. O desenho permanente da
//! peça — superfície HTTP, inbox estrito com erros nomeados,
//! comandos do runner e superfície de observação — vive em
//! `docs/agente-validador.md`.
//!
//! Organização: o núcleo é puro (documentos, assinatura, corpus,
//! inbox, consultas, comandos como formas); a rede mora só nas
//! bordas (`cliente`, `servidor`), no espírito da GOST-27.

pub mod assinatura;
pub mod cliente;
pub mod comandos;
pub mod consultas;
pub mod corpus;
pub mod documentos;
pub mod inbox;
pub mod servidor;
pub mod tempo;
