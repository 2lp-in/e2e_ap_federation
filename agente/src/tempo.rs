//! Datas HTTP (IMF-fixdate, RFC 9110) sem dependência de relógio
//! externo: análise e formatação sobre epoch, com o algoritmo de
//! dias civis de Howard Hinnant.

const DIAS_SEMANA: [&str; 7] = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const MESES: [&str; 12] = [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
];

/// O instante corrente em segundos de epoch.
pub fn agora_epoch() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

/// Formata um epoch como data HTTP: `Sun, 20 Dec 2026 12:00:00 GMT`.
pub fn formatar_data_http(epoch: i64) -> String {
    let dias = epoch.div_euclid(86_400);
    let segs = epoch.rem_euclid(86_400);
    let (ano, mes, dia) = civil_de_dias(dias);
    // 1970-01-01 foi quinta-feira (índice 4 com domingo = 0).
    let semana = DIAS_SEMANA[(dias + 4).rem_euclid(7) as usize];
    format!(
        "{}, {:02} {} {} {:02}:{:02}:{:02} GMT",
        semana,
        dia,
        MESES[(mes - 1) as usize],
        ano,
        segs / 3600,
        (segs % 3600) / 60,
        segs % 60
    )
}

/// Analisa uma data HTTP (IMF-fixdate). O dia da semana é ignorado
/// — como fazem os servidores reais; quem confere é o resto.
/// Devolve o epoch, ou `None` se o formato não fecha.
pub fn analisar_data_http(valor: &str) -> Option<i64> {
    // "Sun, 20 Dec 2026 12:00:00 GMT"
    let resto = valor.trim().split_once(", ")?.1;
    let mut partes = resto.split(' ');
    let dia: i64 = partes.next()?.parse().ok()?;
    let mes_nome = partes.next()?;
    let mes = MESES.iter().position(|m| *m == mes_nome)? as i64 + 1;
    let ano: i64 = partes.next()?.parse().ok()?;
    let hora = partes.next()?;
    if partes.next() != Some("GMT") {
        return None;
    }
    let mut hms = hora.split(':');
    let h: i64 = hms.next()?.parse().ok()?;
    let m: i64 = hms.next()?.parse().ok()?;
    let s: i64 = hms.next()?.parse().ok()?;
    if !(1..=31).contains(&dia) || h > 23 || m > 59 || s > 60 {
        return None;
    }
    Some(dias_de_civil(ano, mes, dia) * 86_400 + h * 3600 + m * 60 + s)
}

/// dias desde 1970-01-01 para uma data civil (Hinnant).
fn dias_de_civil(ano: i64, mes: i64, dia: i64) -> i64 {
    let y = if mes <= 2 { ano - 1 } else { ano };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let mp = if mes > 2 { mes - 3 } else { mes + 9 };
    let doy = (153 * mp + 2) / 5 + dia - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

/// Data civil de um dia desde 1970-01-01 (Hinnant, inverso).
fn civil_de_dias(z: i64) -> (i64, i64, i64) {
    let z = z + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    (if m <= 2 { y + 1 } else { y }, m, d)
}
