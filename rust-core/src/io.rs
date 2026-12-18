use std::collections::{HashMap, HashSet};
use std::fs;
use std::io::{Cursor, Read};
use std::path::Path;

use chrono::Utc;
use regex::Regex;
use rusqlite::Connection;
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::error::{CoreError, Result};
use crate::models::{
    default_difficulty, default_ease, default_interval, default_user_id, ApkgImportOptions,
    CardLayer, Deck, ExportResult, Flashcard, ImportPreview, ImportRequest,
};

const MAX_APKG_COLLECTION_BYTES: usize = 128 * 1024 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum IoFormat {
    Json,
    Csv,
    Anki,
    Markdown,
}

impl IoFormat {
    pub fn parse(raw: &str) -> Result<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "json" => Ok(Self::Json),
            "csv" => Ok(Self::Csv),
            "anki" | "tsv" | "txt" => Ok(Self::Anki),
            "md" | "markdown" => Ok(Self::Markdown),
            other => Err(CoreError::Validation(format!(
                "unsupported format {other:?}: must be json, csv, anki, or md"
            ))),
        }
    }
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ExportBundle {
    version: String,
    exported_at: String,
    deck: Deck,
    cards: Vec<Flashcard>,
}

pub struct ParsedImport {
    pub deck: Option<Deck>,
    pub detected_title: Option<String>,
    pub detected_category: Option<String>,
    pub cards: Vec<Flashcard>,
}

pub fn export_deck(deck: &Deck, cards: &[Flashcard], format: IoFormat) -> Result<ExportResult> {
    let slug = slugify_filename(&deck.title);
    match format {
        IoFormat::Json => {
            let bundle = ExportBundle {
                version: "2.0".to_string(),
                exported_at: Utc::now().to_rfc3339(),
                deck: deck.clone(),
                cards: cards.to_vec(),
            };
            let content = serde_json::to_string_pretty(&bundle)?;
            Ok(ExportResult {
                filename: format!("{slug}.json"),
                content,
                mime_type: "application/json".to_string(),
            })
        }
        IoFormat::Csv => Ok(ExportResult {
            filename: format!("{slug}.csv"),
            content: export_csv(deck, cards)?,
            mime_type: "text/csv; charset=utf-8".to_string(),
        }),
        IoFormat::Anki => Ok(ExportResult {
            filename: format!("{slug}-anki.txt"),
            content: export_anki_tsv(cards),
            mime_type: "text/plain; charset=utf-8".to_string(),
        }),
        IoFormat::Markdown => Ok(ExportResult {
            filename: format!("{slug}.md"),
            content: export_markdown(deck, cards),
            mime_type: "text/markdown; charset=utf-8".to_string(),
        }),
    }
}

fn export_csv(deck: &Deck, cards: &[Flashcard]) -> Result<String> {
    let mut wtr = csv::Writer::from_writer(Vec::new());
    wtr.write_record([
        "Front",
        "Back",
        "Layers",
        "Category",
        "Difficulty",
        "Topic",
        "Tags",
        "Explanation",
        "CardType",
    ])
    .map_err(|e| CoreError::Validation(format!("csv write error: {e}")))?;

    for c in cards {
        let layers_str = c
            .layers
            .iter()
            .map(|l| format!("{}:::{}", l.title, l.content))
            .collect::<Vec<_>>()
            .join("|||");
        wtr.write_record([
            c.front.as_str(),
            c.back.as_str(),
            layers_str.as_str(),
            deck.category.as_str(),
            c.difficulty.as_str(),
            c.topic.as_str(),
            c.tags.join(";").as_str(),
            c.explanation.as_str(),
            c.card_type.as_str(),
        ])
        .map_err(|e| CoreError::Validation(format!("csv row error: {e}")))?;
    }

    let bytes = wtr
        .into_inner()
        .map_err(|e| CoreError::Validation(format!("csv flush error: {e}")))?;
    Ok(String::from_utf8_lossy(&bytes).trim_end_matches('\n').to_string())
}

fn export_anki_tsv(cards: &[Flashcard]) -> String {
    cards
        .iter()
        .map(|c| {
            let f = c.front.replace("\r\n", "\n").replace('\n', "<br>").replace('\t', " ");
            let b = c.back.replace("\r\n", "\n").replace('\n', "<br>").replace('\t', " ");
            let tags = c.tags.join(" ").replace('\t', " ");
            format!("{f}\t{b}\t{tags}")
        })
        .collect::<Vec<_>>()
        .join("\n")
}

fn export_markdown(deck: &Deck, cards: &[Flashcard]) -> String {
    let mut out = format!("# {}\n\n", deck.title);
    if !deck.description.is_empty() {
        out.push_str(&format!("{}\n\n", deck.description));
    }
    for (idx, c) in cards.iter().enumerate() {
        if idx > 0 {
            out.push_str("\n---\n\n");
        }
        out.push_str(&format!("## {}\n\n", c.front.trim()));
        for (li, layer) in c.layers.iter().enumerate() {
            let title = if layer.title.is_empty() {
                format!("Step {}", li + 1)
            } else {
                layer.title.clone()
            };
            out.push_str(&format!("### {title}\n\n{}\n\n", layer.content.trim()));
        }
        out.push_str(&format!("{}\n", c.back.trim()));
        if !c.explanation.trim().is_empty() {
            out.push_str(&format!("\n> Notes: {}\n", c.explanation.trim()));
        }
    }
    out
}

pub fn parse_import(req: &ImportRequest) -> Result<ParsedImport> {
    let clean_content = req.content.trim_start_matches('\u{feff}');
    if clean_content.trim().is_empty() {
        return Err(CoreError::Validation("import content cannot be empty".to_string()));
    }
    let normalized_req;
    let effective_req = if clean_content.len() != req.content.len() {
        normalized_req = ImportRequest {
            format: req.format.clone(),
            content: clean_content.to_string(),
            target_deck_id: req.target_deck_id.clone(),
            new_deck_title: req.new_deck_title.clone(),
            category: req.category.clone(),
            target_topic: req.target_topic.clone(),
        };
        &normalized_req
    } else {
        req
    };
    let fmt = IoFormat::parse(&effective_req.format)?;
    match fmt {
        IoFormat::Json => import_json(effective_req),
        IoFormat::Csv => import_csv(effective_req),
        IoFormat::Anki => import_anki_tsv(effective_req),
        IoFormat::Markdown => import_markdown(effective_req),
    }
}

pub fn preview_import(req: &ImportRequest) -> Result<ImportPreview> {
    let preview_req = ImportRequest {
        format: req.format.clone(),
        content: req.content.clone(),
        target_deck_id: None,
        new_deck_title: None,
        category: None,
        target_topic: req.target_topic.clone(),
    };
    let parsed = parse_import(&preview_req)?;
    Ok(build_import_preview(&parsed))
}

pub fn preview_apkg_bytes(data: &[u8], opts: &ApkgImportOptions) -> Result<ImportPreview> {
    let preview_opts = ApkgImportOptions {
        deck_id: None,
        deck_name: None,
        skip_duplicates: opts.skip_duplicates,
        category: None,
        target_topic: opts.target_topic.clone(),
    };
    let parsed = import_apkg_bytes(data, &preview_opts)?;
    Ok(build_import_preview(&parsed))
}

fn build_import_preview(parsed: &ParsedImport) -> ImportPreview {
    let card_count = parsed.cards.len();
    let mut seen_fronts: HashSet<String> = HashSet::with_capacity(card_count);
    for card in &parsed.cards {
        seen_fronts.insert(card.front.trim().to_ascii_lowercase());
    }
    let unique_card_count = seen_fronts.len();
    let duplicate_count = card_count.saturating_sub(unique_card_count);

    let mut chapters: Vec<String> = Vec::new();
    let mut seen_chapters: HashSet<String> = HashSet::new();
    if let Some(deck) = &parsed.deck {
        for ch in &deck.chapters {
            let trimmed = ch.trim();
            if !trimmed.is_empty()
                && trimmed != "__uncategorized__"
                && seen_chapters.insert(trimmed.to_string())
            {
                chapters.push(trimmed.to_string());
            }
        }
    }
    for card in &parsed.cards {
        let trimmed = card.topic.trim();
        if !trimmed.is_empty()
            && trimmed != "__uncategorized__"
            && seen_chapters.insert(trimmed.to_string())
        {
            chapters.push(trimmed.to_string());
        }
    }

    let layered_card_count = parsed.cards.iter().filter(|c| !c.layers.is_empty()).count();
    let tagged_card_count = parsed.cards.iter().filter(|c| !c.tags.is_empty()).count();

    ImportPreview {
        detected_deck_title: parsed.detected_title.clone(),
        detected_description: parsed
            .deck
            .as_ref()
            .map(|d| d.description.clone())
            .unwrap_or_default(),
        detected_category: parsed.detected_category.clone(),
        card_count,
        unique_card_count,
        duplicate_count,
        chapters,
        layered_card_count,
        tagged_card_count,
    }
}

fn import_json(req: &ImportRequest) -> Result<ParsedImport> {
    let bundle: ExportBundle = serde_json::from_str(&req.content)
        .map_err(|e| CoreError::Validation(format!("malformed JSON: {e}")))?;
    if bundle.cards.is_empty() {
        return Err(CoreError::Validation("JSON bundle contains no cards".to_string()));
    }
    let detected_title = {
        let t = bundle.deck.title.trim();
        (!t.is_empty()).then(|| t.to_string())
    };
    let detected_category = {
        let c = bundle.deck.category.trim();
        (!c.is_empty()).then(|| c.to_string())
    };
    let target_deck_id = req.target_deck_id.clone().unwrap_or_default();
    let parsed_deck = if target_deck_id.is_empty() {
        let mut d = bundle.deck;
        d.id.clear();
        if let Some(title) = req.new_deck_title.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
            d.title = title.to_string();
        }
        if d.title.trim().is_empty() {
            d.title = "Imported Deck".to_string();
        }
        if let Some(cat) = req.category.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
            d.category = cat.to_string();
        }
        Some(d)
    } else {
        None
    };

    let mut cards = Vec::with_capacity(bundle.cards.len());
    for (i, mut c) in bundle.cards.into_iter().enumerate() {
        if c.front.trim().is_empty() || c.back.trim().is_empty() {
            return Err(CoreError::Validation(format!(
                "card {} is missing front or back",
                i + 1
            )));
        }
        c.id = new_id("card");
        c.deck_id = target_deck_id.clone();
        if c.topic.is_empty() {
            if let Some(t) = &req.target_topic {
                c.topic = t.trim().to_string();
            }
        }
        if c.difficulty.is_empty() {
            c.difficulty = default_difficulty();
        }
        for l in &mut c.layers {
            l.id = new_id("layer");
        }
        cards.push(c);
    }
    Ok(ParsedImport {
        deck: parsed_deck,
        detected_title,
        detected_category,
        cards,
    })
}

fn import_csv(req: &ImportRequest) -> Result<ParsedImport> {
    let mut rdr = csv::ReaderBuilder::new()
        .has_headers(false)
        .flexible(true)
        .from_reader(req.content.as_bytes());
    let rows: Vec<csv::StringRecord> = rdr
        .records()
        .collect::<std::result::Result<Vec<_>, _>>()
        .map_err(|e| CoreError::Validation(format!("malformed CSV: {e}")))?;

    if rows.is_empty() {
        return Err(CoreError::Validation("empty CSV".to_string()));
    }

    let first = &rows[0];
    let mut col_map: HashMap<String, usize> = HashMap::new();
    let has_header = first.iter().any(|cell| {
        let lower = cell.trim().to_ascii_lowercase();
        lower == "front" || lower == "back" || lower == "domanda" || lower == "risposta"
    });
    if has_header {
        for (idx, cell) in first.iter().enumerate() {
            col_map.insert(cell.trim().to_ascii_lowercase(), idx);
        }
    }

    let data_rows = if has_header { &rows[1..] } else { &rows[..] };
    let target_deck_id = req.target_deck_id.clone().unwrap_or_default();
    let mut detected_cat = String::new();
    let mut detected_title: Option<String> = None;
    let deck_col_idx = if has_header {
        ["deck", "decktitle", "deck_title"]
            .iter()
            .find_map(|key| col_map.get(*key).copied())
    } else {
        None
    };
    let mut cards = Vec::new();

    for row in data_rows {
        if row.iter().all(|c| c.trim().is_empty()) || row.len() < 2 {
            continue;
        }
        if detected_title.is_none() {
            if let Some(idx) = deck_col_idx {
                if let Some(val) = row.get(idx).map(str::trim).filter(|s| !s.is_empty()) {
                    detected_title = Some(val.to_string());
                }
            }
        }
        let get_col = |name: &str, fallback_idx: usize| -> String {
            if has_header {
                col_map
                    .get(name)
                    .and_then(|&i| row.get(i))
                    .unwrap_or("")
                    .trim()
                    .to_string()
            } else {
                row.get(fallback_idx).unwrap_or("").trim().to_string()
            }
        };

        let front = get_col("front", 0);
        let back = get_col("back", 1);
        if front.is_empty() || back.is_empty() {
            continue;
        }
        let layers_raw = get_col("layers", 2);
        let cat_raw = get_col("category", 3);
        let diff_raw = get_col("difficulty", 4);
        let topic_raw = get_col("topic", 5);
        let tags_raw = get_col("tags", 6);
        let explanation = get_col("explanation", 7);
        let card_type = get_col("cardtype", 8);

        if detected_cat.is_empty() && !cat_raw.is_empty() {
            detected_cat = cat_raw;
        }

        let layers = parse_layers_cell(&layers_raw);
        let tags = tags_raw
            .split([';', ','])
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string)
            .collect();

        let topic = if !topic_raw.is_empty() {
            topic_raw
        } else {
            req.target_topic.clone().unwrap_or_default()
        };

        cards.push(new_imported_card(
            &target_deck_id,
            front,
            back,
            layers,
            tags,
            topic,
            card_type,
            if diff_raw.is_empty() {
                default_difficulty()
            } else {
                diff_raw.to_ascii_lowercase()
            },
            explanation,
        ));
    }

    if cards.is_empty() {
        return Err(CoreError::Validation("no valid cards found in CSV".to_string()));
    }

    let detected_category = (!detected_cat.is_empty()).then(|| detected_cat.clone());
    let parsed_deck = build_import_deck(req, detected_title.as_deref(), String::new(), detected_cat);
    Ok(ParsedImport {
        deck: parsed_deck,
        detected_title,
        detected_category,
        cards,
    })
}

fn import_anki_tsv(req: &ImportRequest) -> Result<ParsedImport> {
    let target_deck_id = req.target_deck_id.clone().unwrap_or_default();
    let mut detected_title: Option<String> = None;
    let mut cards = Vec::new();
    for line in req.content.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        if trimmed.starts_with('#') {
            if cards.is_empty() && detected_title.is_none() {
                let lower = trimmed.to_ascii_lowercase();
                let prefix_len = if lower.starts_with("#deckname:") {
                    Some("#deckname:".len())
                } else if lower.starts_with("#deck:") {
                    Some("#deck:".len())
                } else {
                    None
                };
                if let Some(len) = prefix_len {
                    let val = trimmed[len..].trim();
                    if !val.is_empty() {
                        detected_title = Some(val.to_string());
                    }
                }
            }
            continue;
        }
        let parts: Vec<&str> = line.split('\t').collect();
        if parts.len() < 2 {
            continue;
        }
        let front = clean_anki_html(parts[0]);
        let back = clean_anki_html(parts[1]);
        if front.is_empty() || back.is_empty() {
            continue;
        }
        let tags = parts
            .get(2)
            .map(|s| s.split_whitespace().map(str::to_string).collect())
            .unwrap_or_default();
        cards.push(new_imported_card(
            &target_deck_id,
            front,
            back,
            Vec::new(),
            tags,
            req.target_topic.clone().unwrap_or_default(),
            String::new(),
            default_difficulty(),
            String::new(),
        ));
    }

    if cards.is_empty() {
        return Err(CoreError::Validation(
            "no valid cards found in Anki TSV".to_string(),
        ));
    }

    let parsed_deck = build_import_deck(req, detected_title.as_deref(), String::new(), String::new());
    Ok(ParsedImport {
        deck: parsed_deck,
        detected_title,
        detected_category: None,
        cards,
    })
}

fn import_markdown(req: &ImportRequest) -> Result<ParsedImport> {
    let target_deck_id = req.target_deck_id.clone().unwrap_or_default();
    let normalized = req.content.replace("\r\n", "\n");
    let blocks: Vec<&str> = normalized.split("\n---\n").collect();
    let mut detected_title: Option<String> = None;
    let mut intro_lines: Vec<String> = Vec::new();
    let mut cards = Vec::new();

    for block in blocks {
        let lines: Vec<&str> = block.lines().collect();
        let mut front = String::new();
        let mut back_lines: Vec<String> = Vec::new();
        let mut layers: Vec<CardLayer> = Vec::new();
        let mut cur_layer: Option<(String, Vec<String>)> = None;

        for line in lines {
            let trimmed = line.trim();
            if cards.is_empty() && front.is_empty() {
                if let Some(rest) = trimmed.strip_prefix("# ") {
                    let heading = rest.trim();
                    if detected_title.is_none() && !heading.is_empty() {
                        detected_title = Some(heading.to_string());
                    }
                    continue;
                }
            }
            if let Some(rest) = trimmed.strip_prefix("## ") {
                if front.is_empty() {
                    front = rest.trim().to_string();
                    continue;
                }
            }
            if let Some(rest) = trimmed.strip_prefix("### ") {
                if let Some((lt, lc)) = cur_layer.take() {
                    layers.push(CardLayer {
                        id: new_id("layer"),
                        title: lt,
                        content: lc.join("\n").trim().to_string(),
                    });
                }
                cur_layer = Some((rest.trim().to_string(), Vec::new()));
                continue;
            }
            if let Some((_, ref mut lc)) = cur_layer {
                lc.push(line.to_string());
            } else if !front.is_empty() {
                back_lines.push(line.to_string());
            } else if cards.is_empty() && detected_title.is_some() && !trimmed.is_empty() {
                intro_lines.push(trimmed.to_string());
            }
        }
        if let Some((lt, lc)) = cur_layer.take() {
            layers.push(CardLayer {
                id: new_id("layer"),
                title: lt,
                content: lc.join("\n").trim().to_string(),
            });
        }
        let back = back_lines.join("\n").trim().to_string();
        if !front.is_empty() && !back.is_empty() {
            cards.push(new_imported_card(
                &target_deck_id,
                front,
                back,
                layers,
                Vec::new(),
                req.target_topic.clone().unwrap_or_default(),
                String::new(),
                default_difficulty(),
                String::new(),
            ));
        }
    }

    if cards.is_empty() {
        return Err(CoreError::Validation(
            "no valid cards found in Markdown".to_string(),
        ));
    }

    let detected_description = intro_lines.join("\n").trim().to_string();
    let parsed_deck = build_import_deck(
        req,
        detected_title.as_deref(),
        detected_description,
        String::new(),
    );
    Ok(ParsedImport {
        deck: parsed_deck,
        detected_title,
        detected_category: None,
        cards,
    })
}

pub fn import_apkg_bytes(data: &[u8], opts: &ApkgImportOptions) -> Result<ParsedImport> {
    if data.is_empty() {
        return Err(CoreError::Validation("empty .apkg archive".to_string()));
    }
    let reader = Cursor::new(data);
    let mut archive = zip::ZipArchive::new(reader)
        .map_err(|e| CoreError::Validation(format!("invalid .apkg zip archive: {e}")))?;

    let anki21_bytes = read_zip_entry(&mut archive, "collection.anki21")?;
    let anki2_bytes = read_zip_entry(&mut archive, "collection.anki2")?;
    let has_21b = has_zip_entry(&archive, "collection.anki21b");

    if anki21_bytes.is_none() && anki2_bytes.is_none() {
        if has_21b {
            return Err(CoreError::Validation(
                "unsupported .apkg format (collection.anki21b); export with legacy compatibility enabled in Anki".to_string(),
            ));
        }
        return Err(CoreError::Validation(
            ".apkg archive does not contain collection.anki21 or collection.anki2".to_string(),
        ));
    }

    if let Some(bytes) = anki21_bytes {
        if let Ok(parsed) = parse_anki_sqlite(&bytes, opts, true) {
            if !parsed.cards.is_empty() {
                return Ok(parsed);
            }
        }
    }

    if let Some(bytes) = anki2_bytes {
        let skip_stub = has_zip_entry(&archive, "collection.anki21");
        return parse_anki_sqlite(&bytes, opts, skip_stub);
    }

    Err(CoreError::Validation(
        "no valid cards found in .apkg archive".to_string(),
    ))
}

fn has_zip_entry(archive: &zip::ZipArchive<Cursor<&[u8]>>, target: &str) -> bool {
    (0..archive.len()).any(|i| {
        archive
            .name_for_index(i)
            .map(|n| n == target || Path::new(n).file_name().and_then(|s| s.to_str()) == Some(target))
            .unwrap_or(false)
    })
}

fn read_zip_entry(
    archive: &mut zip::ZipArchive<Cursor<&[u8]>>,
    target: &str,
) -> Result<Option<Vec<u8>>> {
    let mut found_idx = None;
    for i in 0..archive.len() {
        if let Some(name) = archive.name_for_index(i) {
            if name == target
                || Path::new(name).file_name().and_then(|s| s.to_str()) == Some(target)
            {
                found_idx = Some(i);
                break;
            }
        }
    }
    let Some(idx) = found_idx else {
        return Ok(None);
    };
    let file = archive
        .by_index(idx)
        .map_err(|e| CoreError::Validation(format!("read .apkg entry {target}: {e}")))?;
    let mut buf = Vec::new();
    file.take((MAX_APKG_COLLECTION_BYTES + 1) as u64)
        .read_to_end(&mut buf)?;
    if buf.len() > MAX_APKG_COLLECTION_BYTES {
        return Err(CoreError::Validation(format!(
            "collection database exceeds {MAX_APKG_COLLECTION_BYTES} bytes"
        )));
    }
    Ok(Some(buf))
}

fn parse_anki_sqlite(
    db_bytes: &[u8],
    opts: &ApkgImportOptions,
    skip_stub: bool,
) -> Result<ParsedImport> {
    if db_bytes.len() < 100 || !db_bytes.starts_with(b"SQLite format 3\0") {
        return Err(CoreError::Validation(
            ".apkg collection is not a valid SQLite database".to_string(),
        ));
    }

    let tmp_path = std::env::temp_dir().join(format!("lunar-apkg-{}.sqlite", Uuid::new_v4()));
    fs::write(&tmp_path, db_bytes)?;
    let res = parse_anki_sqlite_file(&tmp_path, opts, skip_stub);
    let _ = fs::remove_file(&tmp_path);
    res
}

fn parse_anki_sqlite_file(
    path: &Path,
    opts: &ApkgImportOptions,
    skip_stub: bool,
) -> Result<ParsedImport> {
    let conn = Connection::open(path)?;

    let mut decks_map: HashMap<String, String> = HashMap::new();
    let mut cloze_mids: HashSet<i64> = HashSet::new();

    if let Ok((decks_json, models_json)) = conn.query_row::<(Option<String>, Option<String>), _, _>(
        "SELECT decks, models FROM col LIMIT 1",
        [],
        |row| Ok((row.get(0)?, row.get(1)?)),
    ) {
        if let Some(dj) = decks_json {
            if let Ok(val) = serde_json::from_str::<serde_json::Value>(&dj) {
                if let Some(obj) = val.as_object() {
                    for (k, v) in obj {
                        if let Some(name) = v.get("name").and_then(|n| n.as_str()) {
                            decks_map.insert(k.clone(), name.to_string());
                        }
                    }
                }
            }
        }
        if let Some(mj) = models_json {
            if let Ok(val) = serde_json::from_str::<serde_json::Value>(&mj) {
                if let Some(obj) = val.as_object() {
                    for (k, v) in obj {
                        if v.get("type").and_then(|t| t.as_i64()) == Some(1) {
                            if let Ok(mid) = k.parse::<i64>() {
                                cloze_mids.insert(mid);
                            }
                        }
                    }
                }
            }
        }
    }

    let mut note_deck: HashMap<i64, i64> = HashMap::new();
    if let Ok(mut stmt) = conn.prepare("SELECT nid, did FROM cards ORDER BY id ASC") {
        if let Ok(rows) = stmt.query_map([], |row| Ok((row.get::<_, i64>(0)?, row.get::<_, i64>(1)?))) {
            for item in rows.flatten() {
                note_deck.entry(item.0).or_insert(item.1);
            }
        }
    }

    let mut stmt = conn
        .prepare("SELECT id, mid, tags, flds FROM notes ORDER BY id ASC")
        .map_err(|e| CoreError::Validation(format!("query apkg notes: {e}")))?;

    let rows = stmt.query_map([], |row| {
        Ok((
            row.get::<_, i64>(0)?,
            row.get::<_, i64>(1)?,
            row.get::<_, Option<String>>(2)?.unwrap_or_default(),
            row.get::<_, Option<String>>(3)?.unwrap_or_default(),
        ))
    })?;

    let cloze_re = Regex::new(r"\{\{c\d+::([\s\S]*?)(?:::[\s\S]*?)?\}\}").unwrap();
    let target_deck_id = opts.deck_id.clone().unwrap_or_default();
    let mut did_counts: HashMap<i64, usize> = HashMap::new();
    let mut cards = Vec::new();

    for row in rows {
        let (nid, mid, tags_str, flds) = row?;
        let raw_fields: Vec<&str> = flds.split('\x1f').collect();
        if raw_fields.is_empty() {
            continue;
        }
        let front = clean_anki_html(raw_fields[0]);
        let lower_front = front.to_ascii_lowercase();
        if skip_stub
            && (lower_front.contains("please update to the latest anki version")
                || lower_front.contains("import the .colpkg/.apkg file again"))
        {
            continue;
        }

        let mut back = raw_fields[1..]
            .iter()
            .map(|f| clean_anki_html(f))
            .filter(|s| !s.is_empty())
            .collect::<Vec<_>>()
            .join("\n\n");

        let is_cloze = cloze_re.is_match(&front) || cloze_mids.contains(&mid);
        if back.is_empty() && is_cloze {
            let answers: Vec<String> = cloze_re
                .captures_iter(&front)
                .filter_map(|cap| cap.get(1).map(|m| m.as_str().trim().to_string()))
                .filter(|s| !s.is_empty())
                .collect();
            if !answers.is_empty() {
                back = answers.join("; ");
            }
        }

        if front.is_empty() || back.is_empty() {
            continue;
        }

        let tags = tags_str.split_whitespace().map(str::to_string).collect();
        let did = note_deck.get(&nid).copied().unwrap_or(0);
        if did != 0 {
            *did_counts.entry(did).or_insert(0) += 1;
        }

        let mut topic = opts.target_topic.clone().unwrap_or_default().trim().to_string();
        if topic.is_empty() && did != 0 {
            if let Some(name) = decks_map.get(&did.to_string()) {
                if let Some((_, sub)) = name.split_once("::") {
                    topic = sub.trim().to_string();
                }
            }
        }

        cards.push(new_imported_card(
            &target_deck_id,
            front,
            back,
            Vec::new(),
            tags,
            topic,
            String::new(),
            default_difficulty(),
            String::new(),
        ));
    }

    if cards.is_empty() {
        return Err(CoreError::Validation(
            "no valid notes found in .apkg collection".to_string(),
        ));
    }

    let resolved_name = resolve_primary_anki_deck_name(&decks_map, &did_counts);
    let detected_title = (!resolved_name.is_empty()).then_some(resolved_name.clone());

    let deck = if target_deck_id.is_empty() {
        let mut title = opts
            .deck_name
            .as_deref()
            .map(str::trim)
            .unwrap_or("")
            .to_string();
        if title.is_empty() {
            title = resolved_name;
        }
        if title.is_empty() {
            title = "Imported Anki Deck".to_string();
        }
        Some(Deck {
            id: String::new(),
            user_id: default_user_id(),
            title,
            description: String::new(),
            category: opts
                .category
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .unwrap_or("General")
                .to_string(),
            difficulty: default_difficulty(),
            color: "slate".to_string(),
            card_count: 0,
            due_count: 0,
            chapters: Vec::new(),
            created_at: String::new(),
            updated_at: String::new(),
        })
    } else {
        None
    };

    Ok(ParsedImport {
        deck,
        detected_title,
        detected_category: None,
        cards,
    })
}

fn resolve_primary_anki_deck_name(
    decks_map: &HashMap<String, String>,
    did_counts: &HashMap<i64, usize>,
) -> String {
    let mut best = String::new();
    let mut best_count = 0usize;
    for (&did, &count) in did_counts {
        if let Some(raw_name) = decks_map.get(&did.to_string()) {
            let root = raw_name.split("::").next().unwrap_or("").trim();
            if !root.is_empty() && !root.eq_ignore_ascii_case("Default") && count > best_count {
                best_count = count;
                best = root.to_string();
            }
        }
    }
    if !best.is_empty() {
        return best;
    }
    for raw_name in decks_map.values() {
        let root = raw_name.split("::").next().unwrap_or("").trim();
        if !root.is_empty() && !root.eq_ignore_ascii_case("Default") {
            return root.to_string();
        }
    }
    String::new()
}

pub fn clean_anki_html(raw: &str) -> String {
    if raw.trim().is_empty() {
        return String::new();
    }
    let mut working = raw.replace("\r\n", "\n");
    let br_re = Regex::new(r"(?i)<br\s*/?>").unwrap();
    let block_re = Regex::new(r"(?i)</?(?:div|p|li|tr|h[1-6]|blockquote|hr)\b[^>]*>").unwrap();
    let tag_re = Regex::new(r"(?s)<[^>]+>").unwrap();
    let multi_nl = Regex::new(r"\n{3,}").unwrap();

    working = br_re.replace_all(&working, "\n").into_owned();
    working = block_re.replace_all(&working, "\n").into_owned();
    working = tag_re.replace_all(&working, "").into_owned();
    working = working
        .replace("&nbsp;", " ")
        .replace('\u{00a0}', " ")
        .replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'");

    let lines: Vec<&str> = working.lines().map(str::trim).collect();
    let joined = lines.join("\n");
    multi_nl.replace_all(&joined, "\n\n").trim().to_string()
}

fn parse_layers_cell(raw: &str) -> Vec<CardLayer> {
    if raw.trim().is_empty() {
        return Vec::new();
    }
    raw.split("|||")
        .filter_map(|part| {
            let trimmed = part.trim();
            if trimmed.is_empty() {
                return None;
            }
            if let Some((title, content)) = trimmed.split_once(":::") {
                Some(CardLayer {
                    id: new_id("layer"),
                    title: title.trim().to_string(),
                    content: content.trim().to_string(),
                })
            } else {
                Some(CardLayer {
                    id: new_id("layer"),
                    title: "Hint".to_string(),
                    content: trimmed.to_string(),
                })
            }
        })
        .collect()
}

fn build_import_deck(
    req: &ImportRequest,
    detected_title: Option<&str>,
    detected_description: String,
    detected_cat: String,
) -> Option<Deck> {
    if req.target_deck_id.as_deref().map(str::trim).unwrap_or("") != "" {
        return None;
    }
    let title = req
        .new_deck_title
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .or_else(|| detected_title.map(str::trim).filter(|s| !s.is_empty()))
        .unwrap_or("Imported Deck")
        .to_string();
    let category = req
        .category
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .or_else(|| (!detected_cat.is_empty()).then_some(detected_cat))
        .unwrap_or_else(|| "General".to_string());

    Some(Deck {
        id: String::new(),
        user_id: default_user_id(),
        title,
        description: detected_description,
        category,
        difficulty: default_difficulty(),
        color: "slate".to_string(),
        card_count: 0,
        due_count: 0,
        chapters: Vec::new(),
        created_at: String::new(),
        updated_at: String::new(),
    })
}

#[allow(clippy::too_many_arguments)]
fn new_imported_card(
    deck_id: &str,
    front: String,
    back: String,
    layers: Vec<CardLayer>,
    tags: Vec<String>,
    topic: String,
    card_type: String,
    difficulty: String,
    explanation: String,
) -> Flashcard {
    let now = Utc::now().to_rfc3339();
    Flashcard {
        id: new_id("card"),
        deck_id: deck_id.to_string(),
        user_id: default_user_id(),
        topic,
        order: 0,
        card_type,
        front,
        back,
        layers,
        explanation,
        difficulty,
        tags,
        repetition: 0,
        interval_days: default_interval(),
        ease_factor: default_ease(),
        next_review_date: now.clone(),
        last_reviewed: String::new(),
        total_reviews: 0,
        correct_count: 0,
        incorrect_count: 0,
        history: Vec::new(),
        created_at: now.clone(),
        updated_at: now,
    }
}

fn new_id(prefix: &str) -> String {
    format!("{prefix}-{}", Uuid::new_v4())
}

fn slugify_filename(raw: &str) -> String {
    let out: String = raw
        .trim()
        .to_ascii_lowercase()
        .chars()
        .map(|ch| if ch.is_ascii_alphanumeric() { ch } else { '-' })
        .collect();
    let trimmed = out.trim_matches('-');
    if trimmed.is_empty() {
        "lunar-deck".to_string()
    } else {
        trimmed.to_string()
    }
}
