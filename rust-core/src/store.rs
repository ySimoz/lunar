use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::Path;
use std::sync::Mutex;

use chrono::{DateTime, Local, Utc};
use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::error::{CoreError, Result};
use crate::io::{export_deck, import_apkg_bytes, parse_import, IoFormat, ParsedImport};
use crate::models::{
    default_category, default_color, default_difficulty, default_ease, default_interval,
    default_user_id, ActiveSessionState, ApkgImportOptions, CardLayer, ConceptMap, Deck,
    ExportResult, Flashcard, ImportRequest, ImportResult, IntervalPrediction, RestoreCounts,
    ReviewLog, StatsSummary, StudySessionRecord, TransferCardsRequest, UserPreferences,
    VALID_DIFFICULTIES,
};
use crate::srs::{calculate_sm2, is_card_due, predict_interval};
use crate::stats::compute_stats;

const SCHEMA_SQL: &str = r#"
CREATE TABLE IF NOT EXISTS decks (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL DEFAULT 'default',
    title TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    category TEXT NOT NULL,
    difficulty TEXT NOT NULL,
    color TEXT NOT NULL DEFAULT 'slate',
    chapters_json TEXT NOT NULL DEFAULT '[]',
    deck_order INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS cards (
    id TEXT PRIMARY KEY,
    deck_id TEXT NOT NULL REFERENCES decks(id) ON DELETE CASCADE,
    user_id TEXT NOT NULL DEFAULT 'default',
    topic TEXT NOT NULL DEFAULT '',
    card_order INTEGER NOT NULL DEFAULT 0,
    card_type TEXT NOT NULL DEFAULT '',
    front TEXT NOT NULL,
    back TEXT NOT NULL,
    explanation TEXT NOT NULL DEFAULT '',
    difficulty TEXT NOT NULL,
    tags_json TEXT NOT NULL DEFAULT '[]',
    repetition INTEGER NOT NULL DEFAULT 0,
    interval_days INTEGER NOT NULL DEFAULT 1,
    ease_factor REAL NOT NULL DEFAULT 2.5,
    next_review_date TEXT NOT NULL,
    last_reviewed TEXT NOT NULL DEFAULT '',
    total_reviews INTEGER NOT NULL DEFAULT 0,
    correct_count INTEGER NOT NULL DEFAULT 0,
    incorrect_count INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_cards_deck_id ON cards(deck_id, card_order);

CREATE TABLE IF NOT EXISTS card_layers (
    id TEXT PRIMARY KEY,
    card_id TEXT NOT NULL REFERENCES cards(id) ON DELETE CASCADE,
    position INTEGER NOT NULL,
    title TEXT NOT NULL,
    content TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_card_layers_card_id ON card_layers(card_id, position);

CREATE TABLE IF NOT EXISTS review_logs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    card_id TEXT NOT NULL REFERENCES cards(id) ON DELETE CASCADE,
    timestamp TEXT NOT NULL,
    rating INTEGER NOT NULL,
    interval_days INTEGER NOT NULL,
    duration_ms INTEGER,
    prev_state TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS idx_review_logs_card_id ON review_logs(card_id, id);

CREATE TABLE IF NOT EXISTS study_sessions (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL DEFAULT 'default',
    mode TEXT NOT NULL,
    deck_ids_json TEXT NOT NULL DEFAULT '[]',
    deck_titles_json TEXT NOT NULL DEFAULT '[]',
    cards_reviewed INTEGER NOT NULL,
    correct_count INTEGER NOT NULL,
    incorrect_count INTEGER NOT NULL,
    lives_left INTEGER,
    duration_seconds INTEGER NOT NULL,
    completed_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS active_session (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    session_id TEXT NOT NULL,
    deck_id TEXT NOT NULL DEFAULT '',
    deck_ids_json TEXT NOT NULL DEFAULT '[]',
    mode TEXT NOT NULL,
    current_index INTEGER NOT NULL,
    card_ids_json TEXT NOT NULL DEFAULT '[]',
    reviewed_card_ids_json TEXT NOT NULL DEFAULT '[]',
    correct_count INTEGER NOT NULL,
    incorrect_count INTEGER NOT NULL,
    lives_left INTEGER,
    started_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS preferences (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    font_family TEXT NOT NULL,
    font_size TEXT NOT NULL,
    retro_ui_font TEXT NOT NULL DEFAULT '',
    theme TEXT NOT NULL DEFAULT 'lunar',
    color_mode TEXT NOT NULL,
    language TEXT NOT NULL DEFAULT 'system',
    sound_enabled INTEGER NOT NULL,
    haptics_enabled INTEGER NOT NULL DEFAULT 1,
    default_lives INTEGER NOT NULL DEFAULT 0,
    auto_reveal_steps INTEGER NOT NULL,
    show_helper_descriptions INTEGER NOT NULL DEFAULT 0,
    enabled_plugins_json TEXT NOT NULL DEFAULT '[]',
    clock_style TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS concept_maps (
    id TEXT PRIMARY KEY,
    deck_id TEXT REFERENCES decks(id) ON DELETE SET NULL,
    title TEXT NOT NULL,
    nodes_json TEXT NOT NULL DEFAULT '[]',
    edges_json TEXT NOT NULL DEFAULT '[]',
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);
"#;

const SQLITE_MAGIC: &[u8] = b"SQLite format 3\0";

#[derive(Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ReviewPrevState {
    repetition: i64,
    interval_days: i64,
    ease_factor: f64,
    next_review_date: String,
    last_reviewed: String,
    total_reviews: i64,
    correct_count: i64,
    incorrect_count: i64,
    updated_at: String,
}

pub struct Store {
    db_path: String,
    conn: Mutex<Option<Connection>>,
}

impl Store {
    pub fn open(db_path: &str) -> Result<Self> {
        let trimmed = db_path.trim();
        if trimmed.is_empty() {
            return Err(CoreError::Validation("db_path cannot be empty".to_string()));
        }
        if !is_memory_path(trimmed) {
            if let Some(parent) = Path::new(trimmed).parent() {
                if !parent.as_os_str().is_empty() {
                    fs::create_dir_all(parent)?;
                }
            }
        }

        let conn = open_live_connection(trimmed)?;
        migrate_connection(&conn)?;

        if !is_memory_path(trimmed) {
            seed_starter_if_empty(&conn)?;
        }

        Ok(Self {
            db_path: trimmed.to_string(),
            conn: Mutex::new(Some(conn)),
        })
    }

    fn with_conn<T>(&self, f: impl FnOnce(&mut Connection) -> Result<T>) -> Result<T> {
        let mut guard = self
            .conn
            .lock()
            .map_err(|_| CoreError::Conflict("store mutex poisoned".to_string()))?;
        let conn = guard
            .as_mut()
            .ok_or_else(|| CoreError::Conflict("store is closed".to_string()))?;
        f(conn)
    }

    // MARK: - Decks

    pub fn list_decks(&self, now: DateTime<Utc>) -> Result<Vec<Deck>> {
        self.with_conn(|conn| list_decks_conn(conn, now))
    }

    pub fn create_deck(&self, mut deck: Deck) -> Result<Deck> {
        deck.title = deck.title.trim().to_string();
        if deck.title.is_empty() {
            return Err(CoreError::Validation("deck title cannot be empty".to_string()));
        }
        deck.category = normalize_category(&deck.category);
        deck.difficulty = normalize_difficulty(&deck.difficulty)?;
        if deck.user_id.trim().is_empty() {
            deck.user_id = default_user_id();
        }
        if deck.color.trim().is_empty() {
            deck.color = default_color();
        }
        if deck.id.trim().is_empty() {
            deck.id = new_id("deck");
        }
        let now = now_iso();
        if deck.created_at.is_empty() {
            deck.created_at = now.clone();
        }
        deck.updated_at = now;
        deck.chapters = dedupe_nonempty(deck.chapters);

        self.with_conn(|conn| {
            let next_order: i64 = conn
                .query_row("SELECT COALESCE(MAX(deck_order), -1) + 1 FROM decks", [], |r| r.get(0))
                .unwrap_or(0);
            let chapters_json = serde_json::to_string(&deck.chapters)?;
            conn.execute(
                "INSERT INTO decks (id, user_id, title, description, category, difficulty, color, chapters_json, deck_order, created_at, updated_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
                params![
                    deck.id,
                    deck.user_id,
                    deck.title,
                    deck.description.trim(),
                    deck.category,
                    deck.difficulty,
                    deck.color,
                    chapters_json,
                    next_order,
                    deck.created_at,
                    deck.updated_at
                ],
            )?;
            get_deck_conn(conn, &deck.id, Utc::now())
        })
    }

    pub fn update_deck(&self, id: &str, mut deck: Deck) -> Result<Deck> {
        deck.title = deck.title.trim().to_string();
        if deck.title.is_empty() {
            return Err(CoreError::Validation("deck title cannot be empty".to_string()));
        }
        deck.category = normalize_category(&deck.category);
        deck.difficulty = normalize_difficulty(&deck.difficulty)?;
        deck.chapters = dedupe_nonempty(deck.chapters);
        let now = now_iso();

        self.with_conn(|conn| {
            let chapters_json = serde_json::to_string(&deck.chapters)?;
            let changed = conn.execute(
                "UPDATE decks SET title = ?1, description = ?2, category = ?3, difficulty = ?4, color = ?5, chapters_json = ?6, updated_at = ?7
                 WHERE id = ?8",
                params![
                    deck.title,
                    deck.description.trim(),
                    deck.category,
                    deck.difficulty,
                    if deck.color.is_empty() { "slate" } else { deck.color.as_str() },
                    chapters_json,
                    now,
                    id
                ],
            )?;
            if changed == 0 {
                return Err(CoreError::NotFound(format!("deck {id} not found")));
            }
            get_deck_conn(conn, id, Utc::now())
        })
    }

    pub fn delete_deck(&self, id: &str) -> Result<()> {
        self.with_conn(|conn| {
            let changed = conn.execute("DELETE FROM decks WHERE id = ?1", params![id])?;
            if changed == 0 {
                return Err(CoreError::NotFound(format!("deck {id} not found")));
            }
            Ok(())
        })
    }

    pub fn reorder_decks(&self, deck_ids: &[String]) -> Result<()> {
        if deck_ids.is_empty() {
            return Err(CoreError::Validation("deckIds cannot be empty".to_string()));
        }
        self.with_conn(|conn| {
            let tx = conn.transaction()?;
            let now = now_iso();
            for (idx, did) in deck_ids.iter().enumerate() {
                let changed = tx.execute(
                    "UPDATE decks SET deck_order = ?1, updated_at = ?2 WHERE id = ?3",
                    params![idx as i64, now, did],
                )?;
                if changed == 0 {
                    return Err(CoreError::NotFound(format!("deck {did} not found")));
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    // MARK: - Cards

    pub fn list_cards(&self, deck_id: Option<&str>) -> Result<Vec<Flashcard>> {
        self.with_conn(|conn| list_cards_conn(conn, deck_id))
    }

    pub fn create_card(&self, mut card: Flashcard) -> Result<Flashcard> {
        card.front = card.front.trim().to_string();
        card.back = card.back.trim().to_string();
        if card.front.is_empty() || card.back.is_empty() {
            return Err(CoreError::Validation(
                "card front and back cannot be empty".to_string(),
            ));
        }
        if card.deck_id.trim().is_empty() {
            return Err(CoreError::Validation("deckId cannot be empty".to_string()));
        }
        card.difficulty = normalize_difficulty(&card.difficulty)?;
        if card.id.trim().is_empty() {
            card.id = new_id("card");
        }
        if card.user_id.trim().is_empty() {
            card.user_id = default_user_id();
        }
        if card.ease_factor <= 0.0 {
            card.ease_factor = default_ease();
        }
        if card.interval_days <= 0 {
            card.interval_days = default_interval();
        }
        let now = now_iso();
        if card.next_review_date.is_empty() {
            card.next_review_date = now.clone();
        }
        if card.created_at.is_empty() {
            card.created_at = now.clone();
        }
        card.updated_at = now;

        self.with_conn(|conn| {
            let tx = conn.transaction()?;
            require_deck_exists(&tx, &card.deck_id)?;
            let next_order: i64 = tx
                .query_row(
                    "SELECT COALESCE(MAX(card_order), -1) + 1 FROM cards WHERE deck_id = ?1",
                    params![card.deck_id],
                    |r| r.get(0),
                )
                .unwrap_or(0);
            if card.order == 0 && next_order > 0 {
                card.order = next_order;
            }
            insert_card_tx(&tx, &card)?;
            ensure_deck_chapter_tx(&tx, &card.deck_id, &card.topic)?;
            let created = get_card_tx(&tx, &card.id)?;
            tx.commit()?;
            Ok(created)
        })
    }

    pub fn update_card(&self, id: &str, mut card: Flashcard) -> Result<Flashcard> {
        card.front = card.front.trim().to_string();
        card.back = card.back.trim().to_string();
        if card.front.is_empty() || card.back.is_empty() {
            return Err(CoreError::Validation(
                "card front and back cannot be empty".to_string(),
            ));
        }
        card.difficulty = normalize_difficulty(&card.difficulty)?;
        let now = now_iso();

        self.with_conn(|conn| {
            let tx = conn.transaction()?;
            let existing = get_card_tx(&tx, id)?;
            let target_deck = if card.deck_id.trim().is_empty() {
                existing.deck_id
            } else {
                card.deck_id.clone()
            };
            require_deck_exists(&tx, &target_deck)?;
            let tags_json = serde_json::to_string(&card.tags)?;
            tx.execute(
                "UPDATE cards SET deck_id = ?1, topic = ?2, card_type = ?3, front = ?4, back = ?5,
                 explanation = ?6, difficulty = ?7, tags_json = ?8, updated_at = ?9 WHERE id = ?10",
                params![
                    target_deck,
                    card.topic.trim(),
                    card.card_type.trim(),
                    card.front,
                    card.back,
                    card.explanation.trim(),
                    card.difficulty,
                    tags_json,
                    now,
                    id
                ],
            )?;
            replace_layers_tx(&tx, id, &card.layers)?;
            ensure_deck_chapter_tx(&tx, &target_deck, card.topic.trim())?;
            let updated = get_card_tx(&tx, id)?;
            tx.commit()?;
            Ok(updated)
        })
    }

    pub fn delete_card(&self, id: &str) -> Result<()> {
        self.with_conn(|conn| {
            let changed = conn.execute("DELETE FROM cards WHERE id = ?1", params![id])?;
            if changed == 0 {
                return Err(CoreError::NotFound(format!("card {id} not found")));
            }
            Ok(())
        })
    }

    pub fn reorder_cards(&self, deck_id: &str, card_ids: &[String]) -> Result<()> {
        if card_ids.is_empty() {
            return Err(CoreError::Validation("cardIds cannot be empty".to_string()));
        }
        self.with_conn(|conn| {
            let tx = conn.transaction()?;
            require_deck_exists(&tx, deck_id)?;
            let now = now_iso();
            for (idx, cid) in card_ids.iter().enumerate() {
                let changed = tx.execute(
                    "UPDATE cards SET card_order = ?1, updated_at = ?2 WHERE id = ?3 AND deck_id = ?4",
                    params![idx as i64, now, cid, deck_id],
                )?;
                if changed == 0 {
                    return Err(CoreError::Validation(format!(
                        "card {cid} does not belong to deck {deck_id}"
                    )));
                }
            }
            tx.commit()?;
            Ok(())
        })
    }

    pub fn transfer_cards(&self, req: &TransferCardsRequest) -> Result<usize> {
        if req.card_ids.is_empty() {
            return Err(CoreError::Validation("cardIds cannot be empty".to_string()));
        }
        self.with_conn(|conn| {
            let tx = conn.transaction()?;
            require_deck_exists(&tx, &req.target_deck_id)?;
            let max_order: i64 = tx
                .query_row(
                    "SELECT COALESCE(MAX(card_order), -1) + 1 FROM cards WHERE deck_id = ?1",
                    params![req.target_deck_id],
                    |r| r.get(0),
                )
                .unwrap_or(0);
            let base_order = req.target_index.unwrap_or(max_order).max(0);
            let now = now_iso();
            let topic = req.target_topic.as_deref().map(str::trim).unwrap_or("");
            let mut moved = 0usize;

            for (offset, cid) in req.card_ids.iter().enumerate() {
                let changed = if req.target_topic.is_some() {
                    tx.execute(
                        "UPDATE cards SET deck_id = ?1, topic = ?2, card_order = ?3, updated_at = ?4 WHERE id = ?5",
                        params![req.target_deck_id, topic, base_order + offset as i64, now, cid],
                    )?
                } else {
                    tx.execute(
                        "UPDATE cards SET deck_id = ?1, card_order = ?2, updated_at = ?3 WHERE id = ?4",
                        params![req.target_deck_id, base_order + offset as i64, now, cid],
                    )?
                };
                if changed == 0 {
                    return Err(CoreError::NotFound(format!("card {cid} not found")));
                }
                moved += 1;
            }
            if !topic.is_empty() {
                ensure_deck_chapter_tx(&tx, &req.target_deck_id, topic)?;
            }
            tx.commit()?;
            Ok(moved)
        })
    }

    // MARK: - Review & Undo

    pub fn review_card(
        &self,
        id: &str,
        rating: i32,
        duration_ms: Option<i64>,
        now: DateTime<Local>,
    ) -> Result<Flashcard> {
        self.with_conn(|conn| {
            let tx = conn.transaction()?;
            let card = get_card_tx(&tx, id)?;
            let sm2 = calculate_sm2(&card, rating, duration_ms, now)?;
            let updated_iso = now.with_timezone(&Utc).to_rfc3339();

            tx.execute(
                "UPDATE cards SET repetition = ?1, interval_days = ?2, ease_factor = ?3,
                 next_review_date = ?4, last_reviewed = ?5, total_reviews = ?6,
                 correct_count = ?7, incorrect_count = ?8, updated_at = ?9 WHERE id = ?10",
                params![
                    sm2.repetition,
                    sm2.interval_days,
                    sm2.ease_factor,
                    sm2.next_review_date,
                    sm2.last_reviewed,
                    sm2.total_reviews,
                    sm2.correct_count,
                    sm2.incorrect_count,
                    updated_iso,
                    id
                ],
            )?;

            let prev_raw = serde_json::to_string(&ReviewPrevState {
                repetition: card.repetition,
                interval_days: card.interval_days,
                ease_factor: card.ease_factor,
                next_review_date: card.next_review_date,
                last_reviewed: card.last_reviewed,
                total_reviews: card.total_reviews,
                correct_count: card.correct_count,
                incorrect_count: card.incorrect_count,
                updated_at: card.updated_at,
            })?;

            tx.execute(
                "INSERT INTO review_logs (card_id, timestamp, rating, interval_days, duration_ms, prev_state)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![
                    id,
                    sm2.log.timestamp,
                    sm2.log.rating,
                    sm2.log.interval_days,
                    sm2.log.duration_ms,
                    prev_raw
                ],
            )?;

            let updated = get_card_tx(&tx, id)?;
            tx.commit()?;
            Ok(updated)
        })
    }

    pub fn undo_review(&self, id: &str) -> Result<Flashcard> {
        if id.trim().is_empty() {
            return Err(CoreError::Validation("card id cannot be empty".to_string()));
        }
        self.with_conn(|conn| {
            let tx = conn.transaction()?;
            let _ = get_card_tx(&tx, id)?;

            let row: Option<(i64, String)> = tx
                .query_row(
                    "SELECT id, prev_state FROM review_logs WHERE card_id = ?1 ORDER BY id DESC LIMIT 1",
                    params![id],
                    |r| Ok((r.get(0)?, r.get(1)?)),
                )
                .optional()?;

            let Some((log_id, prev_raw)) = row else {
                return Err(CoreError::Conflict(format!("card {id} has no review to undo")));
            };
            if prev_raw.is_empty() {
                return Err(CoreError::Conflict(format!(
                    "review log {log_id} has no previous state snapshot"
                )));
            }
            let prev: ReviewPrevState = serde_json::from_str(&prev_raw)?;
            tx.execute(
                "UPDATE cards SET repetition = ?1, interval_days = ?2, ease_factor = ?3,
                 next_review_date = ?4, last_reviewed = ?5, total_reviews = ?6,
                 correct_count = ?7, incorrect_count = ?8, updated_at = ?9 WHERE id = ?10",
                params![
                    prev.repetition,
                    prev.interval_days,
                    prev.ease_factor,
                    prev.next_review_date,
                    prev.last_reviewed,
                    prev.total_reviews,
                    prev.correct_count,
                    prev.incorrect_count,
                    prev.updated_at,
                    id
                ],
            )?;
            tx.execute("DELETE FROM review_logs WHERE id = ?1", params![log_id])?;
            let restored = get_card_tx(&tx, id)?;
            tx.commit()?;
            Ok(restored)
        })
    }

    pub fn predict_card(&self, id: &str) -> Result<HashMap<String, IntervalPrediction>> {
        self.with_conn(|conn| {
            let card = get_card_tx(conn, id)?;
            let mut out = HashMap::new();
            for q in 1..=4 {
                out.insert(q.to_string(), predict_interval(&card, q)?);
            }
            Ok(out)
        })
    }

    // MARK: - Sessions

    pub fn list_sessions(&self) -> Result<Vec<StudySessionRecord>> {
        self.with_conn(|conn| list_sessions_conn(conn))
    }

    pub fn create_session(&self, mut sess: StudySessionRecord) -> Result<StudySessionRecord> {
        if sess.id.trim().is_empty() {
            sess.id = new_id("session");
        }
        if sess.user_id.trim().is_empty() {
            sess.user_id = default_user_id();
        }
        if sess.completed_at.is_empty() {
            sess.completed_at = now_iso();
        }
        if sess.mode.is_empty() {
            sess.mode = "standard".to_string();
        }
        self.with_conn(|conn| {
            let deck_ids_json = serde_json::to_string(&sess.deck_ids)?;
            let deck_titles_json = serde_json::to_string(&sess.deck_titles)?;
            conn.execute(
                "INSERT INTO study_sessions (id, user_id, mode, deck_ids_json, deck_titles_json, cards_reviewed, correct_count, incorrect_count, lives_left, duration_seconds, completed_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, NULL, ?9, ?10)
                 ON CONFLICT(id) DO UPDATE SET
                   cards_reviewed = excluded.cards_reviewed,
                   correct_count = excluded.correct_count,
                   incorrect_count = excluded.incorrect_count,
                   duration_seconds = excluded.duration_seconds,
                   completed_at = excluded.completed_at",
                params![
                    sess.id,
                    sess.user_id,
                    sess.mode,
                    deck_ids_json,
                    deck_titles_json,
                    sess.cards_reviewed,
                    sess.correct_count,
                    sess.incorrect_count,
                    sess.duration_seconds,
                    sess.completed_at
                ],
            )?;
            Ok(sess)
        })
    }

    pub fn get_active_session(&self) -> Result<Option<ActiveSessionState>> {
        self.with_conn(|conn| {
            let row = conn
                .query_row(
                    "SELECT session_id, deck_id, deck_ids_json, mode, current_index, card_ids_json, reviewed_card_ids_json, correct_count, incorrect_count, started_at
                     FROM active_session WHERE id = 1",
                    [],
                    |r| {
                        Ok((
                            r.get::<_, String>(0)?,
                            r.get::<_, String>(1)?,
                            r.get::<_, String>(2)?,
                            r.get::<_, String>(3)?,
                            r.get::<_, i64>(4)?,
                            r.get::<_, String>(5)?,
                            r.get::<_, String>(6)?,
                            r.get::<_, i64>(7)?,
                            r.get::<_, i64>(8)?,
                            r.get::<_, String>(9)?,
                        ))
                    },
                )
                .optional()?;

            let Some((
                session_id,
                deck_id,
                deck_ids_json,
                mode,
                current_index,
                card_ids_json,
                reviewed_json,
                correct_count,
                incorrect_count,
                started_at,
            )) = row
            else {
                return Ok(None);
            };

            Ok(Some(ActiveSessionState {
                session_id,
                deck_id: (!deck_id.is_empty()).then_some(deck_id),
                deck_ids: serde_json::from_str(&deck_ids_json).unwrap_or_default(),
                mode,
                current_index,
                card_ids: serde_json::from_str(&card_ids_json).unwrap_or_default(),
                reviewed_card_ids: serde_json::from_str(&reviewed_json).unwrap_or_default(),
                correct_count,
                incorrect_count,
                started_at,
            }))
        })
    }

    pub fn save_active_session(&self, mut state: ActiveSessionState) -> Result<ActiveSessionState> {
        if state.session_id.trim().is_empty() {
            state.session_id = new_id("active");
        }
        if state.started_at.is_empty() {
            state.started_at = now_iso();
        }
        if state.mode.is_empty() {
            state.mode = "standard".to_string();
        }
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO active_session (id, session_id, deck_id, deck_ids_json, mode, current_index, card_ids_json, reviewed_card_ids_json, correct_count, incorrect_count, lives_left, started_at)
                 VALUES (1, ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, NULL, ?10)
                 ON CONFLICT(id) DO UPDATE SET
                   session_id = excluded.session_id,
                   deck_id = excluded.deck_id,
                   deck_ids_json = excluded.deck_ids_json,
                   mode = excluded.mode,
                   current_index = excluded.current_index,
                   card_ids_json = excluded.card_ids_json,
                   reviewed_card_ids_json = excluded.reviewed_card_ids_json,
                   correct_count = excluded.correct_count,
                   incorrect_count = excluded.incorrect_count,
                   started_at = excluded.started_at",
                params![
                    state.session_id,
                    state.deck_id.as_deref().unwrap_or(""),
                    serde_json::to_string(&state.deck_ids)?,
                    state.mode,
                    state.current_index,
                    serde_json::to_string(&state.card_ids)?,
                    serde_json::to_string(&state.reviewed_card_ids)?,
                    state.correct_count,
                    state.incorrect_count,
                    state.started_at
                ],
            )?;
            Ok(state)
        })
    }

    pub fn clear_active_session(&self) -> Result<()> {
        self.with_conn(|conn| {
            conn.execute("DELETE FROM active_session WHERE id = 1", [])?;
            Ok(())
        })
    }

    // MARK: - Preferences

    pub fn get_preferences(&self) -> Result<UserPreferences> {
        self.with_conn(|conn| {
            let row = conn
                .query_row(
                    "SELECT font_family, font_size, color_mode, language, sound_enabled, haptics_enabled, auto_reveal_steps, enabled_plugins_json, clock_style
                     FROM preferences WHERE id = 1",
                    [],
                    |r| {
                        let plugins_raw: String = r.get(7)?;
                        Ok(UserPreferences {
                            font_family: r.get(0)?,
                            font_size: r.get(1)?,
                            color_mode: r.get(2)?,
                            language: r.get(3)?,
                            sound_enabled: r.get::<_, i64>(4)? != 0,
                            haptics_enabled: r.get::<_, i64>(5)? != 0,
                            auto_reveal_steps: r.get::<_, i64>(6)? != 0,
                            enabled_plugins: serde_json::from_str(&plugins_raw).unwrap_or_default(),
                            clock_style: r.get(8)?,
                        })
                    },
                )
                .optional()?;
            Ok(row.unwrap_or_default())
        })
    }

    pub fn update_preferences(&self, prefs: UserPreferences) -> Result<UserPreferences> {
        self.with_conn(|conn| {
            let plugins_json = serde_json::to_string(&prefs.enabled_plugins)?;
            conn.execute(
                "INSERT INTO preferences (id, font_family, font_size, retro_ui_font, theme, color_mode, language, sound_enabled, haptics_enabled, default_lives, auto_reveal_steps, show_helper_descriptions, enabled_plugins_json, clock_style)
                 VALUES (1, ?1, ?2, '', 'lunar', ?3, ?4, ?5, ?6, 0, ?7, 0, ?8, ?9)
                 ON CONFLICT(id) DO UPDATE SET
                   font_family = excluded.font_family,
                   font_size = excluded.font_size,
                   color_mode = excluded.color_mode,
                   language = excluded.language,
                   sound_enabled = excluded.sound_enabled,
                   haptics_enabled = excluded.haptics_enabled,
                   auto_reveal_steps = excluded.auto_reveal_steps,
                   enabled_plugins_json = excluded.enabled_plugins_json,
                   clock_style = excluded.clock_style",
                params![
                    prefs.font_family,
                    prefs.font_size,
                    prefs.color_mode,
                    prefs.language,
                    i64::from(prefs.sound_enabled),
                    i64::from(prefs.haptics_enabled),
                    i64::from(prefs.auto_reveal_steps),
                    plugins_json,
                    prefs.clock_style
                ],
            )?;
            Ok(prefs)
        })
    }

    // MARK: - Concept Maps (Future Map Maker readiness)

    pub fn list_concept_maps(&self) -> Result<Vec<ConceptMap>> {
        self.with_conn(|conn| {
            let mut stmt = conn.prepare(
                "SELECT id, deck_id, title, nodes_json, edges_json, created_at, updated_at
                 FROM concept_maps ORDER BY updated_at DESC",
            )?;
            let rows = stmt.query_map([], |r| {
                Ok(ConceptMap {
                    id: r.get(0)?,
                    deck_id: r.get(1)?,
                    title: r.get(2)?,
                    nodes_json: r.get(3)?,
                    edges_json: r.get(4)?,
                    created_at: r.get(5)?,
                    updated_at: r.get(6)?,
                })
            })?;
            rows.collect::<std::result::Result<Vec<_>, _>>().map_err(CoreError::from)
        })
    }

    pub fn save_concept_map(&self, mut map: ConceptMap) -> Result<ConceptMap> {
        map.title = map.title.trim().to_string();
        if map.title.is_empty() {
            return Err(CoreError::Validation("map title cannot be empty".to_string()));
        }
        if map.id.trim().is_empty() {
            map.id = new_id("map");
        }
        let now = now_iso();
        if map.created_at.is_empty() {
            map.created_at = now.clone();
        }
        map.updated_at = now;
        self.with_conn(|conn| {
            conn.execute(
                "INSERT INTO concept_maps (id, deck_id, title, nodes_json, edges_json, created_at, updated_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
                 ON CONFLICT(id) DO UPDATE SET
                   deck_id = excluded.deck_id,
                   title = excluded.title,
                   nodes_json = excluded.nodes_json,
                   edges_json = excluded.edges_json,
                   updated_at = excluded.updated_at",
                params![
                    map.id,
                    map.deck_id,
                    map.title,
                    map.nodes_json,
                    map.edges_json,
                    map.created_at,
                    map.updated_at
                ],
            )?;
            Ok(map)
        })
    }

    pub fn delete_concept_map(&self, id: &str) -> Result<()> {
        self.with_conn(|conn| {
            let changed = conn.execute("DELETE FROM concept_maps WHERE id = ?1", params![id])?;
            if changed == 0 {
                return Err(CoreError::NotFound(format!("concept map {id} not found")));
            }
            Ok(())
        })
    }

    // MARK: - Stats

    pub fn get_stats(&self, days: i64, now: DateTime<Local>) -> Result<StatsSummary> {
        self.with_conn(|conn| {
            let decks = list_decks_conn(conn, now.with_timezone(&Utc))?;
            let cards = list_cards_conn(conn, None)?;
            let sessions = list_sessions_conn(conn)?;
            let logs = list_all_review_logs_conn(conn)?;
            Ok(compute_stats(&decks, &cards, &logs, &sessions, days, now))
        })
    }

    // MARK: - Export & Import

    pub fn export_deck(&self, deck_id: &str, format_raw: &str) -> Result<ExportResult> {
        let fmt = IoFormat::parse(format_raw)?;
        self.with_conn(|conn| {
            let deck = get_deck_conn(conn, deck_id, Utc::now())?;
            let cards = list_cards_conn(conn, Some(deck_id))?;
            export_deck(&deck, &cards, fmt)
        })
    }

    pub fn import_cards(&self, req: &ImportRequest) -> Result<ImportResult> {
        let parsed = parse_import(req)?;
        self.commit_parsed_import(parsed, req.target_deck_id.as_deref(), false)
    }

    pub fn import_apkg(&self, data: &[u8], opts: &ApkgImportOptions) -> Result<ImportResult> {
        let parsed = import_apkg_bytes(data, opts)?;
        self.commit_parsed_import(parsed, opts.deck_id.as_deref(), opts.skip_duplicates)
    }

    fn commit_parsed_import(
        &self,
        parsed: ParsedImport,
        target_deck_id: Option<&str>,
        skip_duplicates: bool,
    ) -> Result<ImportResult> {
        self.with_conn(|conn| {
            let tx = conn.transaction()?;
            let deck_id = match target_deck_id.map(str::trim).filter(|s| !s.is_empty()) {
                Some(existing_id) => {
                    require_deck_exists(&tx, existing_id)?;
                    existing_id.to_string()
                }
                None => {
                    let mut d = parsed.deck.unwrap_or(Deck {
                        id: String::new(),
                        user_id: default_user_id(),
                        title: "Imported Deck".to_string(),
                        description: String::new(),
                        category: default_category(),
                        difficulty: default_difficulty(),
                        color: default_color(),
                        card_count: 0,
                        due_count: 0,
                        chapters: Vec::new(),
                        created_at: String::new(),
                        updated_at: String::new(),
                    });
                    d.id = new_id("deck");
                    let now = now_iso();
                    d.created_at = now.clone();
                    d.updated_at = now.clone();
                    let next_order: i64 = tx
                        .query_row("SELECT COALESCE(MAX(deck_order), -1) + 1 FROM decks", [], |r| r.get(0))
                        .unwrap_or(0);
                    tx.execute(
                        "INSERT INTO decks (id, user_id, title, description, category, difficulty, color, chapters_json, deck_order, created_at, updated_at)
                         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, '[]', ?8, ?9, ?10)",
                        params![
                            d.id,
                            d.user_id,
                            d.title,
                            d.description,
                            normalize_category(&d.category),
                            normalize_difficulty(&d.difficulty)?,
                            d.color,
                            next_order,
                            d.created_at,
                            d.updated_at
                        ],
                    )?;
                    d.id
                }
            };

            let mut existing_fronts: HashSet<String> = HashSet::new();
            if skip_duplicates {
                let mut stmt = tx.prepare("SELECT front FROM cards WHERE deck_id = ?1")?;
                let rows = stmt.query_map(params![deck_id], |r| r.get::<_, String>(0))?;
                for f in rows.flatten() {
                    existing_fronts.insert(f.trim().to_ascii_lowercase());
                }
            }

            let mut next_order: i64 = tx
                .query_row(
                    "SELECT COALESCE(MAX(card_order), -1) + 1 FROM cards WHERE deck_id = ?1",
                    params![deck_id],
                    |r| r.get(0),
                )
                .unwrap_or(0);

            let mut inserted_cards = Vec::new();
            for mut card in parsed.cards {
                if skip_duplicates && !existing_fronts.insert(card.front.trim().to_ascii_lowercase()) {
                    continue;
                }
                card.deck_id = deck_id.clone();
                card.order = next_order;
                next_order += 1;
                insert_card_tx(&tx, &card)?;
                ensure_deck_chapter_tx(&tx, &deck_id, &card.topic)?;
                inserted_cards.push(card);
            }

            let deck = get_deck_conn(&tx, &deck_id, Utc::now())?;
            let count = inserted_cards.len();
            tx.commit()?;
            Ok(ImportResult {
                deck,
                imported_count: count,
                cards: inserted_cards,
            })
        })
    }

    // MARK: - Backup & Restore

    pub fn backup(&self) -> Result<Vec<u8>> {
        self.with_conn(|conn| {
            let tmp_path = std::env::temp_dir().join(format!("lunar-backup-{}.db", Uuid::new_v4()));
            let escaped = tmp_path.to_string_lossy().replace('\'', "''");
            conn.execute_batch(&format!("VACUUM INTO '{escaped}';"))?;
            let data = fs::read(&tmp_path);
            let _ = fs::remove_file(&tmp_path);
            Ok(data?)
        })
    }

    pub fn restore(&self, data: &[u8]) -> Result<RestoreCounts> {
        validate_backup_bytes(data)?;
        if is_memory_path(&self.db_path) {
            return Err(CoreError::Validation(
                "restore is not supported for in-memory databases".to_string(),
            ));
        }

        let mut guard = self
            .conn
            .lock()
            .map_err(|_| CoreError::Conflict("store mutex poisoned".to_string()))?;
        let old_conn = guard
            .take()
            .ok_or_else(|| CoreError::Conflict("store is closed".to_string()))?;

        let _ = old_conn.execute_batch("PRAGMA wal_checkpoint(TRUNCATE);");
        drop(old_conn);

        let path = Path::new(&self.db_path);
        let bak_path = format!("{}.bak", self.db_path);
        let staging_path = format!("{}.restore.tmp", self.db_path);
        let _ = fs::remove_file(&bak_path);
        let _ = fs::remove_file(&staging_path);

        let has_original = path.exists();
        if has_original {
            if let Err(e) = fs::rename(path, &bak_path) {
                if let Ok(reopened) = open_live_connection(&self.db_path) {
                    *guard = Some(reopened);
                }
                return Err(CoreError::Io(e));
            }
        }
        let _ = fs::remove_file(format!("{}-wal", self.db_path));
        let _ = fs::remove_file(format!("{}-shm", self.db_path));

        let rollback = |cause: CoreError, guard: &mut Option<Connection>| -> CoreError {
            let _ = fs::remove_file(&staging_path);
            let _ = fs::remove_file(format!("{}-wal", self.db_path));
            let _ = fs::remove_file(format!("{}-shm", self.db_path));
            let _ = fs::remove_file(path);
            if has_original {
                let _ = fs::rename(&bak_path, path);
            }
            if let Ok(orig) = open_live_connection(&self.db_path) {
                *guard = Some(orig);
            }
            cause
        };

        if let Err(e) = fs::write(&staging_path, data) {
            return Err(rollback(CoreError::Io(e), &mut guard));
        }
        if let Err(e) = fs::rename(&staging_path, path) {
            return Err(rollback(CoreError::Io(e), &mut guard));
        }

        let new_conn = match open_live_connection(&self.db_path) {
            Ok(c) => c,
            Err(e) => return Err(rollback(e, &mut guard)),
        };
        if let Err(e) = migrate_connection(&new_conn) {
            drop(new_conn);
            return Err(rollback(e, &mut guard));
        }

        let decks: i64 = match new_conn.query_row("SELECT COUNT(*) FROM decks", [], |r| r.get(0)) {
            Ok(v) => v,
            Err(e) => {
                drop(new_conn);
                return Err(rollback(CoreError::Sqlite(e), &mut guard));
            }
        };
        let cards: i64 = match new_conn.query_row("SELECT COUNT(*) FROM cards", [], |r| r.get(0)) {
            Ok(v) => v,
            Err(e) => {
                drop(new_conn);
                return Err(rollback(CoreError::Sqlite(e), &mut guard));
            }
        };

        *guard = Some(new_conn);
        if has_original {
            let _ = fs::remove_file(&bak_path);
        }
        Ok(RestoreCounts { decks, cards })
    }
}

// MARK: - Internal SQLite Helpers

fn is_memory_path(path: &str) -> bool {
    path == ":memory:" || path.starts_with("file::memory:")
}

fn open_live_connection(db_path: &str) -> Result<Connection> {
    let conn = if is_memory_path(db_path) {
        Connection::open_in_memory()?
    } else {
        Connection::open(db_path)?
    };
    conn.execute_batch("PRAGMA foreign_keys = ON; PRAGMA busy_timeout = 5000;")?;
    if !is_memory_path(db_path) {
        let _ = conn.execute_batch("PRAGMA journal_mode = WAL;");
    }
    Ok(conn)
}

fn migrate_connection(conn: &Connection) -> Result<()> {
    conn.execute_batch(SCHEMA_SQL)?;
    ensure_column(conn, "decks", "deck_order", "INTEGER NOT NULL DEFAULT 0")?;
    ensure_column(conn, "review_logs", "prev_state", "TEXT NOT NULL DEFAULT ''")?;
    ensure_column(conn, "preferences", "language", "TEXT NOT NULL DEFAULT 'system'")?;
    ensure_column(conn, "preferences", "haptics_enabled", "INTEGER NOT NULL DEFAULT 1")?;
    ensure_column(
        conn,
        "preferences",
        "enabled_plugins_json",
        "TEXT NOT NULL DEFAULT '[]'",
    )?;
    Ok(())
}

fn ensure_column(conn: &Connection, table: &str, column: &str, def: &str) -> Result<()> {
    let mut stmt = conn.prepare(&format!("PRAGMA table_info({table})"))?;
    let cols: Vec<String> = stmt
        .query_map([], |r| r.get::<_, String>(1))?
        .collect::<std::result::Result<Vec<_>, _>>()?;
    if !cols.iter().any(|c| c == column) {
        conn.execute(&format!("ALTER TABLE {table} ADD COLUMN {column} {def}"), [])?;
    }
    Ok(())
}

fn validate_backup_bytes(data: &[u8]) -> Result<()> {
    if data.len() < 100 || !data.starts_with(SQLITE_MAGIC) {
        return Err(CoreError::Validation(
            "file is not a valid SQLite 3 database".to_string(),
        ));
    }
    let tmp_path = std::env::temp_dir().join(format!("lunar-check-{}.db", Uuid::new_v4()));
    fs::write(&tmp_path, data)?;
    let check = validate_sqlite_file(&tmp_path);
    let _ = fs::remove_file(&tmp_path);
    check
}

fn validate_sqlite_file(path: &Path) -> Result<()> {
    let conn = Connection::open(path)?;
    let status: String = conn
        .query_row("PRAGMA quick_check;", [], |r| r.get(0))
        .map_err(|e| CoreError::Validation(format!("SQLite integrity check failed: {e}")))?;
    if status != "ok" {
        return Err(CoreError::Validation(format!(
            "SQLite integrity check returned {status:?}"
        )));
    }
    for tbl in ["decks", "cards", "review_logs"] {
        let found: Option<String> = conn
            .query_row(
                "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?1",
                params![tbl],
                |r| r.get(0),
            )
            .optional()?;
        if found.is_none() {
            return Err(CoreError::Validation(format!(
                "missing required Lunar table {tbl:?}"
            )));
        }
    }
    conn.execute_batch(
        "SELECT id, title, category, difficulty FROM decks LIMIT 0;
         SELECT id, deck_id, front, back FROM cards LIMIT 0;
         SELECT id, card_id, timestamp, rating, interval_days FROM review_logs LIMIT 0;",
    )
    .map_err(|e| CoreError::Validation(format!("incompatible Lunar schema: {e}")))?;
    Ok(())
}

fn list_decks_conn(conn: &Connection, now: DateTime<Utc>) -> Result<Vec<Deck>> {
    let cards = list_cards_conn(conn, None)?;
    let mut card_counts: HashMap<String, (i64, i64)> = HashMap::new();
    for c in &cards {
        let entry = card_counts.entry(c.deck_id.clone()).or_insert((0, 0));
        entry.0 += 1;
        if is_card_due(c, now) {
            entry.1 += 1;
        }
    }

    let mut stmt = conn.prepare(
        "SELECT id, user_id, title, description, category, difficulty, color, chapters_json, created_at, updated_at
         FROM decks ORDER BY deck_order ASC, created_at ASC",
    )?;
    let rows = stmt.query_map([], |r| {
        let chapters_raw: String = r.get(7)?;
        let id: String = r.get(0)?;
        let (cc, dc) = card_counts.get(&id).copied().unwrap_or((0, 0));
        Ok(Deck {
            id,
            user_id: r.get(1)?,
            title: r.get(2)?,
            description: r.get(3)?,
            category: r.get(4)?,
            difficulty: r.get(5)?,
            color: r.get(6)?,
            card_count: cc,
            due_count: dc,
            chapters: serde_json::from_str(&chapters_raw).unwrap_or_default(),
            created_at: r.get(8)?,
            updated_at: r.get(9)?,
        })
    })?;
    rows.collect::<std::result::Result<Vec<_>, _>>().map_err(CoreError::from)
}

fn get_deck_conn(conn: &Connection, id: &str, now: DateTime<Utc>) -> Result<Deck> {
    let decks = list_decks_conn(conn, now)?;
    decks
        .into_iter()
        .find(|d| d.id == id)
        .ok_or_else(|| CoreError::NotFound(format!("deck {id} not found")))
}

fn list_cards_conn(conn: &Connection, deck_id: Option<&str>) -> Result<Vec<Flashcard>> {
    let mut cards: Vec<Flashcard> = if let Some(did) = deck_id {
        let mut stmt = conn.prepare(
            "SELECT id, deck_id, user_id, topic, card_order, card_type, front, back, explanation, difficulty, tags_json,
             repetition, interval_days, ease_factor, next_review_date, last_reviewed, total_reviews, correct_count, incorrect_count, created_at, updated_at
             FROM cards WHERE deck_id = ?1 ORDER BY card_order ASC, created_at ASC",
        )?;
        let rows = stmt.query_map(params![did], scan_card_row)?;
        rows.collect::<std::result::Result<Vec<_>, _>>()?
    } else {
        let mut stmt = conn.prepare(
            "SELECT id, deck_id, user_id, topic, card_order, card_type, front, back, explanation, difficulty, tags_json,
             repetition, interval_days, ease_factor, next_review_date, last_reviewed, total_reviews, correct_count, incorrect_count, created_at, updated_at
             FROM cards ORDER BY card_order ASC, created_at ASC",
        )?;
        let rows = stmt.query_map([], scan_card_row)?;
        rows.collect::<std::result::Result<Vec<_>, _>>()?
    };

    hydrate_cards_conn(conn, &mut cards)?;
    Ok(cards)
}

fn get_card_tx(conn: &Connection, id: &str) -> Result<Flashcard> {
    let mut card = conn
        .query_row(
            "SELECT id, deck_id, user_id, topic, card_order, card_type, front, back, explanation, difficulty, tags_json,
             repetition, interval_days, ease_factor, next_review_date, last_reviewed, total_reviews, correct_count, incorrect_count, created_at, updated_at
             FROM cards WHERE id = ?1",
            params![id],
            scan_card_row,
        )
        .optional()?
        .ok_or_else(|| CoreError::NotFound(format!("card {id} not found")))?;

    let mut slice = [card];
    hydrate_cards_conn(conn, &mut slice)?;
    card = slice.into_iter().next().unwrap();
    Ok(card)
}

fn scan_card_row(r: &rusqlite::Row<'_>) -> rusqlite::Result<Flashcard> {
    let tags_raw: String = r.get(10)?;
    Ok(Flashcard {
        id: r.get(0)?,
        deck_id: r.get(1)?,
        user_id: r.get(2)?,
        topic: r.get(3)?,
        order: r.get(4)?,
        card_type: r.get(5)?,
        front: r.get(6)?,
        back: r.get(7)?,
        layers: Vec::new(),
        explanation: r.get(8)?,
        difficulty: r.get(9)?,
        tags: serde_json::from_str(&tags_raw).unwrap_or_default(),
        repetition: r.get(11)?,
        interval_days: r.get(12)?,
        ease_factor: r.get(13)?,
        next_review_date: r.get(14)?,
        last_reviewed: r.get(15)?,
        total_reviews: r.get(16)?,
        correct_count: r.get(17)?,
        incorrect_count: r.get(18)?,
        history: Vec::new(),
        created_at: r.get(19)?,
        updated_at: r.get(20)?,
    })
}

fn hydrate_cards_conn(conn: &Connection, cards: &mut [Flashcard]) -> Result<()> {
    if cards.is_empty() {
        return Ok(());
    }
    let mut layer_map: HashMap<String, Vec<CardLayer>> = HashMap::new();
    let mut l_stmt = conn.prepare(
        "SELECT id, card_id, title, content FROM card_layers ORDER BY position ASC",
    )?;
    let l_rows = l_stmt.query_map([], |r| {
        Ok((
            r.get::<_, String>(1)?,
            CardLayer {
                id: r.get(0)?,
                title: r.get(2)?,
                content: r.get(3)?,
            },
        ))
    })?;
    for row in l_rows {
        let (cid, layer) = row?;
        layer_map.entry(cid).or_default().push(layer);
    }

    let mut log_map: HashMap<String, Vec<ReviewLog>> = HashMap::new();
    let mut r_stmt = conn.prepare(
        "SELECT card_id, timestamp, rating, interval_days, duration_ms FROM review_logs ORDER BY id ASC",
    )?;
    let r_rows = r_stmt.query_map([], |r| {
        Ok((
            r.get::<_, String>(0)?,
            ReviewLog {
                timestamp: r.get(1)?,
                rating: r.get(2)?,
                interval_days: r.get(3)?,
                duration_ms: r.get(4)?,
            },
        ))
    })?;
    for row in r_rows {
        let (cid, log) = row?;
        log_map.entry(cid).or_default().push(log);
    }

    for c in cards {
        if let Some(layers) = layer_map.remove(&c.id) {
            c.layers = layers;
        }
        if let Some(logs) = log_map.remove(&c.id) {
            c.history = logs;
        }
    }
    Ok(())
}

fn list_sessions_conn(conn: &Connection) -> Result<Vec<StudySessionRecord>> {
    let mut stmt = conn.prepare(
        "SELECT id, user_id, mode, deck_ids_json, deck_titles_json, cards_reviewed, correct_count, incorrect_count, duration_seconds, completed_at
         FROM study_sessions ORDER BY completed_at DESC",
    )?;
    let rows = stmt.query_map([], |r| {
        let dids: String = r.get(3)?;
        let dtitles: String = r.get(4)?;
        Ok(StudySessionRecord {
            id: r.get(0)?,
            user_id: r.get(1)?,
            mode: r.get(2)?,
            deck_ids: serde_json::from_str(&dids).unwrap_or_default(),
            deck_titles: serde_json::from_str(&dtitles).unwrap_or_default(),
            cards_reviewed: r.get(5)?,
            correct_count: r.get(6)?,
            incorrect_count: r.get(7)?,
            duration_seconds: r.get(8)?,
            completed_at: r.get(9)?,
        })
    })?;
    rows.collect::<std::result::Result<Vec<_>, _>>().map_err(CoreError::from)
}

fn list_all_review_logs_conn(conn: &Connection) -> Result<Vec<ReviewLog>> {
    let mut stmt = conn.prepare(
        "SELECT timestamp, rating, interval_days, duration_ms FROM review_logs ORDER BY id ASC",
    )?;
    let rows = stmt.query_map([], |r| {
        Ok(ReviewLog {
            timestamp: r.get(0)?,
            rating: r.get(1)?,
            interval_days: r.get(2)?,
            duration_ms: r.get(3)?,
        })
    })?;
    rows.collect::<std::result::Result<Vec<_>, _>>().map_err(CoreError::from)
}

fn insert_card_tx(conn: &Connection, card: &Flashcard) -> Result<()> {
    let tags_json = serde_json::to_string(&card.tags)?;
    conn.execute(
        "INSERT INTO cards (id, deck_id, user_id, topic, card_order, card_type, front, back, explanation, difficulty, tags_json,
         repetition, interval_days, ease_factor, next_review_date, last_reviewed, total_reviews, correct_count, incorrect_count, created_at, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18, ?19, ?20, ?21)",
        params![
            card.id,
            card.deck_id,
            card.user_id,
            card.topic.trim(),
            card.order,
            card.card_type.trim(),
            card.front,
            card.back,
            card.explanation.trim(),
            card.difficulty,
            tags_json,
            card.repetition,
            card.interval_days,
            card.ease_factor,
            card.next_review_date,
            card.last_reviewed,
            card.total_reviews,
            card.correct_count,
            card.incorrect_count,
            card.created_at,
            card.updated_at
        ],
    )?;
    replace_layers_tx(conn, &card.id, &card.layers)
}

fn replace_layers_tx(conn: &Connection, card_id: &str, layers: &[CardLayer]) -> Result<()> {
    conn.execute("DELETE FROM card_layers WHERE card_id = ?1", params![card_id])?;
    for (pos, layer) in layers.iter().enumerate() {
        let lid = if layer.id.trim().is_empty() {
            new_id("layer")
        } else {
            layer.id.clone()
        };
        conn.execute(
            "INSERT INTO card_layers (id, card_id, position, title, content) VALUES (?1, ?2, ?3, ?4, ?5)",
            params![lid, card_id, pos as i64, layer.title.trim(), layer.content.trim()],
        )?;
    }
    Ok(())
}

fn require_deck_exists(conn: &Connection, deck_id: &str) -> Result<()> {
    let found: Option<i64> = conn
        .query_row("SELECT 1 FROM decks WHERE id = ?1", params![deck_id], |r| r.get(0))
        .optional()?;
    if found.is_none() {
        return Err(CoreError::NotFound(format!("deck {deck_id} not found")));
    }
    Ok(())
}

fn ensure_deck_chapter_tx(conn: &Connection, deck_id: &str, topic: &str) -> Result<()> {
    let t = topic.trim();
    if t.is_empty() {
        return Ok(());
    }
    let raw: String = conn.query_row(
        "SELECT chapters_json FROM decks WHERE id = ?1",
        params![deck_id],
        |r| r.get(0),
    )?;
    let mut chapters: Vec<String> = serde_json::from_str(&raw).unwrap_or_default();
    if !chapters.iter().any(|c| c == t) {
        chapters.push(t.to_string());
        conn.execute(
            "UPDATE decks SET chapters_json = ?1 WHERE id = ?2",
            params![serde_json::to_string(&chapters)?, deck_id],
        )?;
    }
    Ok(())
}

fn normalize_category(raw: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        default_category()
    } else {
        trimmed.to_string()
    }
}

fn normalize_difficulty(raw: &str) -> Result<String> {
    let trimmed = raw.trim().to_ascii_lowercase();
    if trimmed.is_empty() {
        return Ok(default_difficulty());
    }
    if VALID_DIFFICULTIES.contains(&trimmed.as_str()) {
        Ok(trimmed)
    } else {
        Err(CoreError::Validation(format!(
            "invalid difficulty {raw:?}: must be easy, medium, hard, or master"
        )))
    }
}

fn dedupe_nonempty(items: Vec<String>) -> Vec<String> {
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for item in items {
        let t = item.trim().to_string();
        if !t.is_empty() && seen.insert(t.clone()) {
            out.push(t);
        }
    }
    out
}

fn new_id(prefix: &str) -> String {
    format!("{prefix}-{}", Uuid::new_v4())
}

fn now_iso() -> String {
    Utc::now().to_rfc3339()
}

fn seed_starter_if_empty(conn: &Connection) -> Result<()> {
    let count: i64 = conn.query_row("SELECT COUNT(*) FROM decks", [], |r| r.get(0))?;
    if count > 0 {
        return Ok(());
    }
    let now = now_iso();
    let law_deck_id = "deck-starter-constitutional-law";
    let math_deck_id = "deck-starter-real-analysis";

    conn.execute(
        "INSERT INTO decks (id, user_id, title, description, category, difficulty, color, chapters_json, deck_order, created_at, updated_at)
         VALUES (?1, 'default', ?2, ?3, ?4, 'medium', 'slate', ?5, 0, ?6, ?6)",
        params![
            law_deck_id,
            "Diritto Costituzionale",
            "Principi fondamentali, fonti del diritto e giustizia costituzionale.",
            "Law",
            r#"["Principi Fondamentali","Fonti del Diritto"]"#,
            now
        ],
    )?;

    conn.execute(
        "INSERT INTO decks (id, user_id, title, description, category, difficulty, color, chapters_json, deck_order, created_at, updated_at)
         VALUES (?1, 'default', ?2, ?3, ?4, 'hard', 'slate', ?5, 1, ?6, ?6)",
        params![
            math_deck_id,
            "Real Analysis",
            "Convergence, compactness, and integral theorems.",
            "Mathematics",
            r#"["Sequences & Series","Integration"]"#,
            now
        ],
    )?;

    let starter_cards = [
        (
            "card-starter-law-1",
            law_deck_id,
            "Principi Fondamentali",
            0,
            "statute",
            "Distinguere l'uguaglianza formale (art. 3, co. 1 Cost.) dall'uguaglianza sostanziale (art. 3, co. 2 Cost.).",
            "L'uguaglianza **formale** vieta discriminazioni irragionevoli davanti alla legge; l'uguaglianza **sostanziale** impegna la Repubblica a rimuovere gli ostacoli economici e sociali che limitano la libertà e l'eguaglianza dei cittadini.",
            "Indizio 1 · Parametro della Corte",
            "Il comma 1 fonda il giudizio di ragionevolezza: situazioni uguali vanno trattate in modo uguale, situazioni diverse in modo differenziato.",
            now.as_str(),
        ),
        (
            "card-starter-law-2",
            law_deck_id,
            "Fonti del Diritto",
            1,
            "statute",
            "Qual è la differenza tra decreto legislativo (art. 76 Cost.) e decreto-legge (art. 77 Cost.)?",
            "Il **decreto legislativo** richiede una legge delega preventiva con principi, oggetto e termine; il **decreto-legge** è adottato dal Governo in casi straordinari di necessità e urgenza e decade se non convertito entro 60 giorni.",
            "Indizio 1 · Sequenza Parlamento-Governo",
            "Nel decreto legislativo il Parlamento interviene prima (delega); nel decreto-legge interviene dopo (legge di conversione).",
            now.as_str(),
        ),
        (
            "card-starter-math-1",
            math_deck_id,
            "Sequences & Series",
            0,
            "theorem",
            "State the Bolzano–Weierstrass Theorem in $\\mathbb{R}^n$.",
            "Every bounded sequence $(x_k)$ in $\\mathbb{R}^n$ has a convergent subsequence.",
            "Step 1 · Compactness bridge",
            "Since $(x_k)$ is bounded, it lies inside a closed box $[-M, M]^n$, which is sequentially compact.",
            now.as_str(),
        ),
        (
            "card-starter-math-2",
            math_deck_id,
            "Integration",
            1,
            "example",
            "Evaluate the Gaussian integral $$\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx$$",
            "$$\\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}$$",
            "Step 1 · Polar coordinates",
            "Square the integral to write $I^2 = \\int_0^{2\\pi}\\int_0^{\\infty} e^{-r^2} r\\,dr\\,d\\theta = \\pi$.",
            now.as_str(),
        ),
    ];

    for (cid, did, topic, order, ctype, front, back, ltitle, lcontent, ts) in starter_cards {
        conn.execute(
            "INSERT INTO cards (id, deck_id, user_id, topic, card_order, card_type, front, back, explanation, difficulty, tags_json, repetition, interval_days, ease_factor, next_review_date, last_reviewed, total_reviews, correct_count, incorrect_count, created_at, updated_at)
             VALUES (?1, ?2, 'default', ?3, ?4, ?5, ?6, ?7, '', 'medium', '[]', 0, 1, 2.5, ?8, '', 0, 0, 0, ?8, ?8)",
            params![cid, did, topic, order, ctype, front, back, ts],
        )?;
        conn.execute(
            "INSERT INTO card_layers (id, card_id, position, title, content) VALUES (?1, ?2, 0, ?3, ?4)",
            params![format!("layer-{cid}"), cid, ltitle, lcontent],
        )?;
    }
    Ok(())
}
