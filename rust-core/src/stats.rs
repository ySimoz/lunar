use std::collections::{BTreeSet, HashMap};

use chrono::{DateTime, Duration, Local, NaiveDate, Utc};

use crate::models::{
    DailyActivity, Deck, DeckBreakdown, Flashcard, MasteryPipeline, ReviewLog, StatsSummary,
    StudySessionRecord,
};
use crate::srs::{get_card_mastery_status, is_card_due};

#[derive(Default)]
struct DeckAgg {
    total: i64,
    due: i64,
    mastered: i64,
    sum_ease: f64,
}

pub fn compute_stats(
    decks: &[Deck],
    cards: &[Flashcard],
    logs: &[ReviewLog],
    sessions: &[StudySessionRecord],
    days: i64,
    now_local: DateTime<Local>,
) -> StatsSummary {
    let window_days = if days <= 0 { 30 } else { days };
    let now_utc = now_local.with_timezone(&Utc);

    let mut pipeline = MasteryPipeline::default();
    let mut total_reviews: i64 = 0;
    let mut total_correct: i64 = 0;
    let mut due_cards: i64 = 0;
    let mut per_deck: HashMap<&str, DeckAgg> = HashMap::with_capacity(decks.len());

    for c in cards {
        total_reviews += c.total_reviews;
        total_correct += c.correct_count;

        let due = is_card_due(c, now_utc);
        if due {
            due_cards += 1;
        }

        let stage = get_card_mastery_status(c).status;
        match stage {
            "new" => pipeline.new_count += 1,
            "learning" => pipeline.learning_count += 1,
            "mastered" => pipeline.mastered_count += 1,
            _ => pipeline.review_count += 1,
        }

        let agg = per_deck.entry(c.deck_id.as_str()).or_default();
        agg.total += 1;
        if due {
            agg.due += 1;
        }
        if stage == "mastered" {
            agg.mastered += 1;
        }
        agg.sum_ease += if c.ease_factor <= 0.0 {
            2.5
        } else {
            c.ease_factor
        };
    }

    let total_cards = cards.len() as i64;
    if total_cards > 0 {
        pipeline.mastered_percent =
            ((pipeline.mastered_count as f64 / total_cards as f64) * 100.0).round() as i64;
    }

    let retention_rate = if total_reviews > 0 {
        ((total_correct as f64 / total_reviews as f64) * 100.0).round() as i64
    } else {
        0
    };

    let deck_breakdown = decks
        .iter()
        .map(|d| match per_deck.get(d.id.as_str()) {
            None => DeckBreakdown {
                deck_id: d.id.clone(),
                title: d.title.clone(),
                total_cards: 0,
                due_cards: 0,
                mastered_cards: 0,
                mastered_percent: 0,
                average_ease: 0.0,
            },
            Some(agg) => {
                let (mastered_percent, average_ease) = if agg.total > 0 {
                    (
                        ((agg.mastered as f64 / agg.total as f64) * 100.0).round() as i64,
                        ((agg.sum_ease / agg.total as f64) * 100.0).round() / 100.0,
                    )
                } else {
                    (0, 0.0)
                };
                DeckBreakdown {
                    deck_id: d.id.clone(),
                    title: d.title.clone(),
                    total_cards: agg.total,
                    due_cards: agg.due,
                    mastered_cards: agg.mastered,
                    mastered_percent,
                    average_ease,
                }
            }
        })
        .collect();

    let mut active_days: BTreeSet<NaiveDate> = BTreeSet::new();
    let mut daily_reviews: HashMap<NaiveDate, i64> = HashMap::new();
    let mut daily_correct: HashMap<NaiveDate, i64> = HashMap::new();
    let mut daily_study_sec: HashMap<NaiveDate, i64> = HashMap::new();

    for log in logs {
        if let Ok(ts) = DateTime::parse_from_rfc3339(&log.timestamp) {
            let dk = ts.with_timezone(&Local).date_naive();
            active_days.insert(dk);
            *daily_reviews.entry(dk).or_insert(0) += 1;
            if log.rating >= 2 {
                *daily_correct.entry(dk).or_insert(0) += 1;
            }
        }
    }

    let mut total_study_seconds: i64 = 0;
    for sess in sessions {
        total_study_seconds += sess.duration_seconds;
        if let Ok(ts) = DateTime::parse_from_rfc3339(&sess.completed_at) {
            let dk = ts.with_timezone(&Local).date_naive();
            active_days.insert(dk);
            *daily_study_sec.entry(dk).or_insert(0) += sess.duration_seconds;
        }
    }

    let today = now_local.date_naive();
    let (current_streak_days, longest_streak_days) = compute_streaks(&active_days, today);

    let start = today - Duration::days(window_days - 1);
    let daily_activity = (0..window_days)
        .map(|i| {
            let dk = start + Duration::days(i);
            DailyActivity {
                date: dk.format("%Y-%m-%d").to_string(),
                reviews: *daily_reviews.get(&dk).unwrap_or(&0),
                correct: *daily_correct.get(&dk).unwrap_or(&0),
                study_seconds: *daily_study_sec.get(&dk).unwrap_or(&0),
            }
        })
        .collect();

    StatsSummary {
        total_cards,
        due_cards,
        total_reviews,
        total_correct,
        retention_rate,
        total_study_seconds,
        current_streak_days,
        longest_streak_days,
        mastery_pipeline: pipeline,
        deck_breakdown,
        daily_activity,
    }
}

fn compute_streaks(active: &BTreeSet<NaiveDate>, today: NaiveDate) -> (i64, i64) {
    if active.is_empty() {
        return (0, 0);
    }

    let mut longest: i64 = 1;
    let mut run: i64 = 1;
    let mut prev: Option<NaiveDate> = None;
    for &dk in active {
        if let Some(p) = prev {
            if p + Duration::days(1) == dk {
                run += 1;
                longest = longest.max(run);
            } else {
                run = 1;
            }
        }
        prev = Some(dk);
    }

    let mut cursor = if active.contains(&today) {
        today
    } else {
        let yesterday = today - Duration::days(1);
        if !active.contains(&yesterday) {
            return (0, longest);
        }
        yesterday
    };

    let mut current: i64 = 0;
    while active.contains(&cursor) {
        current += 1;
        cursor -= Duration::days(1);
    }

    (current, longest)
}
