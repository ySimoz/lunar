use serde::{Deserialize, Serialize};

pub const VALID_DIFFICULTIES: &[&str] = &["easy", "medium", "hard", "master"];

pub fn default_difficulty() -> String {
    "medium".to_string()
}

pub fn default_category() -> String {
    "General".to_string()
}

pub fn default_ease() -> f64 {
    2.5
}

pub fn default_interval() -> i64 {
    1
}

pub fn default_user_id() -> String {
    "default".to_string()
}

pub fn default_color() -> String {
    "slate".to_string()
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CardLayer {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub content: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReviewLog {
    pub timestamp: String,
    pub rating: i32,
    pub interval_days: i64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub duration_ms: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Deck {
    #[serde(default)]
    pub id: String,
    #[serde(default = "default_user_id")]
    pub user_id: String,
    pub title: String,
    #[serde(default)]
    pub description: String,
    #[serde(default = "default_category")]
    pub category: String,
    #[serde(default = "default_difficulty")]
    pub difficulty: String,
    #[serde(default = "default_color")]
    pub color: String,
    #[serde(default)]
    pub card_count: i64,
    #[serde(default)]
    pub due_count: i64,
    #[serde(default)]
    pub chapters: Vec<String>,
    #[serde(default)]
    pub created_at: String,
    #[serde(default)]
    pub updated_at: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Flashcard {
    #[serde(default)]
    pub id: String,
    pub deck_id: String,
    #[serde(default = "default_user_id")]
    pub user_id: String,
    #[serde(default)]
    pub topic: String,
    #[serde(default)]
    pub order: i64,
    #[serde(default)]
    pub card_type: String,
    pub front: String,
    pub back: String,
    #[serde(default)]
    pub layers: Vec<CardLayer>,
    #[serde(default)]
    pub explanation: String,
    #[serde(default = "default_difficulty")]
    pub difficulty: String,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub repetition: i64,
    #[serde(default = "default_interval")]
    pub interval_days: i64,
    #[serde(default = "default_ease")]
    pub ease_factor: f64,
    #[serde(default)]
    pub next_review_date: String,
    #[serde(default)]
    pub last_reviewed: String,
    #[serde(default)]
    pub total_reviews: i64,
    #[serde(default)]
    pub correct_count: i64,
    #[serde(default)]
    pub incorrect_count: i64,
    #[serde(default)]
    pub history: Vec<ReviewLog>,
    #[serde(default)]
    pub created_at: String,
    #[serde(default)]
    pub updated_at: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StudySessionRecord {
    #[serde(default)]
    pub id: String,
    #[serde(default = "default_user_id")]
    pub user_id: String,
    #[serde(default = "default_study_mode")]
    pub mode: String,
    #[serde(default)]
    pub deck_ids: Vec<String>,
    #[serde(default)]
    pub deck_titles: Vec<String>,
    #[serde(default)]
    pub cards_reviewed: i64,
    #[serde(default)]
    pub correct_count: i64,
    #[serde(default)]
    pub incorrect_count: i64,
    #[serde(default)]
    pub duration_seconds: i64,
    #[serde(default)]
    pub completed_at: String,
}

fn default_study_mode() -> String {
    "standard".to_string()
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ActiveSessionState {
    pub session_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub deck_id: Option<String>,
    #[serde(default)]
    pub deck_ids: Vec<String>,
    #[serde(default = "default_study_mode")]
    pub mode: String,
    #[serde(default)]
    pub current_index: i64,
    #[serde(default)]
    pub card_ids: Vec<String>,
    #[serde(default)]
    pub reviewed_card_ids: Vec<String>,
    #[serde(default)]
    pub correct_count: i64,
    #[serde(default)]
    pub incorrect_count: i64,
    #[serde(default)]
    pub started_at: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UserPreferences {
    #[serde(default = "default_font_family")]
    pub font_family: String,
    #[serde(default = "default_font_size")]
    pub font_size: String,
    #[serde(default = "default_color_mode")]
    pub color_mode: String,
    #[serde(default = "default_language")]
    pub language: String,
    #[serde(default = "default_true")]
    pub sound_enabled: bool,
    #[serde(default = "default_true")]
    pub haptics_enabled: bool,
    #[serde(default)]
    pub auto_reveal_steps: bool,
    #[serde(default)]
    pub enabled_plugins: Vec<String>,
    #[serde(default = "default_clock_style")]
    pub clock_style: String,
}

fn default_font_family() -> String {
    "new-york".to_string()
}
fn default_font_size() -> String {
    "base".to_string()
}
fn default_color_mode() -> String {
    "dark".to_string()
}
fn default_language() -> String {
    "system".to_string()
}
fn default_true() -> bool {
    true
}
fn default_clock_style() -> String {
    "circular".to_string()
}

impl Default for UserPreferences {
    fn default() -> Self {
        Self {
            font_family: default_font_family(),
            font_size: default_font_size(),
            color_mode: default_color_mode(),
            language: default_language(),
            sound_enabled: true,
            haptics_enabled: true,
            auto_reveal_steps: false,
            enabled_plugins: Vec::new(),
            clock_style: default_clock_style(),
        }
    }
}

/// Future-ready spatial concept/mind map record linked optionally to a deck.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConceptMap {
    #[serde(default)]
    pub id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub deck_id: Option<String>,
    pub title: String,
    #[serde(default = "default_json_array")]
    pub nodes_json: String,
    #[serde(default = "default_json_array")]
    pub edges_json: String,
    #[serde(default)]
    pub created_at: String,
    #[serde(default)]
    pub updated_at: String,
}

fn default_json_array() -> String {
    "[]".to_string()
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TransferCardsRequest {
    pub card_ids: Vec<String>,
    pub target_deck_id: String,
    #[serde(default)]
    pub target_topic: Option<String>,
    #[serde(default)]
    pub target_index: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IntervalPrediction {
    pub days: i64,
    pub label: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RestoreCounts {
    pub decks: i64,
    pub cards: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExportResult {
    pub filename: String,
    pub content: String,
    pub mime_type: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ImportRequest {
    pub format: String,
    pub content: String,
    #[serde(default)]
    pub target_deck_id: Option<String>,
    #[serde(default)]
    pub new_deck_title: Option<String>,
    #[serde(default)]
    pub category: Option<String>,
    #[serde(default)]
    pub target_topic: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct ApkgImportOptions {
    #[serde(default)]
    pub deck_id: Option<String>,
    #[serde(default)]
    pub deck_name: Option<String>,
    #[serde(default = "default_true")]
    pub skip_duplicates: bool,
    #[serde(default)]
    pub category: Option<String>,
    #[serde(default)]
    pub target_topic: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ImportResult {
    pub deck: Deck,
    pub imported_count: usize,
    pub cards: Vec<Flashcard>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ImportPreview {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub detected_deck_title: Option<String>,
    #[serde(default)]
    pub detected_description: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub detected_category: Option<String>,
    pub card_count: usize,
    pub unique_card_count: usize,
    pub duplicate_count: usize,
    pub chapters: Vec<String>,
    pub layered_card_count: usize,
    pub tagged_card_count: usize,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct MasteryPipeline {
    pub new_count: i64,
    pub learning_count: i64,
    pub review_count: i64,
    pub mastered_count: i64,
    pub mastered_percent: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DeckBreakdown {
    pub deck_id: String,
    pub title: String,
    pub total_cards: i64,
    pub due_cards: i64,
    pub mastered_cards: i64,
    pub mastered_percent: i64,
    pub average_ease: f64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DailyActivity {
    pub date: String,
    pub reviews: i64,
    pub correct: i64,
    pub study_seconds: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StatsSummary {
    pub total_cards: i64,
    pub due_cards: i64,
    pub total_reviews: i64,
    pub total_correct: i64,
    pub retention_rate: i64,
    pub total_study_seconds: i64,
    pub current_streak_days: i64,
    pub longest_streak_days: i64,
    pub mastery_pipeline: MasteryPipeline,
    pub deck_breakdown: Vec<DeckBreakdown>,
    pub daily_activity: Vec<DailyActivity>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UndoState {
    pub can_undo: bool,
    pub can_redo: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub undo_action: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub redo_action: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UndoResult {
    pub action: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub restored_deck_id: Option<String>,
    pub state: UndoState,
}
