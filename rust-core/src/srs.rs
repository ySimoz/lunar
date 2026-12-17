use chrono::{DateTime, Duration, Local, NaiveTime, TimeZone, Utc};

use crate::error::{CoreError, Result};
use crate::models::{Flashcard, IntervalPrediction, ReviewLog};

const MIN_EASE_FACTOR: f64 = 1.3;

#[derive(Debug, Clone)]
pub struct Sm2Result {
    pub repetition: i64,
    pub interval_days: i64,
    pub ease_factor: f64,
    pub next_review_date: String,
    pub last_reviewed: String,
    pub total_reviews: i64,
    pub correct_count: i64,
    pub incorrect_count: i64,
    pub log: ReviewLog,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MasteryStatus {
    pub status: &'static str,
    pub label: &'static str,
}

pub fn calculate_sm2(
    card: &Flashcard,
    quality: i32,
    duration_ms: Option<i64>,
    now: DateTime<Local>,
) -> Result<Sm2Result> {
    if let Some(d) = duration_ms {
        if d < 0 {
            return Err(CoreError::Validation(
                "durationMs cannot be negative".to_string(),
            ));
        }
    }
    let sm_quality = map_rating_to_sm2(quality)?;
    let next_ease = compute_next_ease(card.ease_factor, sm_quality);
    let (rep, interval) =
        compute_next_schedule(card.repetition, card.interval_days, next_ease, quality);

    // Spaced-repetition day boundary: cards become due at 04:00 local time on the target day.
    let target_date = now.date_naive() + Duration::days(interval);
    let four_am = NaiveTime::from_hms_opt(4, 0, 0).expect("valid 04:00:00");
    let local_naive = target_date.and_time(four_am);
    let next_due_local = Local
        .from_local_datetime(&local_naive)
        .earliest()
        .or_else(|| Local.from_local_datetime(&local_naive).latest())
        .unwrap_or(now + Duration::days(interval));
    let next_due_utc = next_due_local.with_timezone(&Utc);
    let now_iso = now.with_timezone(&Utc).to_rfc3339();

    let (correct, incorrect) = if quality >= 2 {
        (card.correct_count + 1, card.incorrect_count)
    } else {
        (card.correct_count, card.incorrect_count + 1)
    };

    Ok(Sm2Result {
        repetition: rep,
        interval_days: interval,
        ease_factor: (next_ease * 100.0).round() / 100.0,
        next_review_date: next_due_utc.to_rfc3339(),
        last_reviewed: now_iso.clone(),
        total_reviews: card.total_reviews + 1,
        correct_count: correct,
        incorrect_count: incorrect,
        log: ReviewLog {
            timestamp: now_iso,
            rating: quality,
            interval_days: interval,
            duration_ms,
        },
    })
}

pub fn predict_interval(card: &Flashcard, quality: i32) -> Result<IntervalPrediction> {
    let sm_quality = map_rating_to_sm2(quality)?;
    if quality == 1 {
        return Ok(IntervalPrediction {
            days: 1,
            label: "1d".to_string(),
        });
    }
    let next_ease = compute_next_ease(card.ease_factor, sm_quality);
    let (_, interval) =
        compute_next_schedule(card.repetition, card.interval_days, next_ease, quality);
    Ok(IntervalPrediction {
        days: interval,
        label: format_interval_days(interval),
    })
}

pub fn is_card_due(card: &Flashcard, now: DateTime<Utc>) -> bool {
    if card.next_review_date.is_empty() || card.total_reviews == 0 {
        return true;
    }
    match DateTime::parse_from_rfc3339(&card.next_review_date) {
        Ok(due_at) => due_at.with_timezone(&Utc) <= now,
        Err(_) => true,
    }
}

pub fn get_card_mastery_status(card: &Flashcard) -> MasteryStatus {
    if card.total_reviews == 0 {
        return MasteryStatus {
            status: "new",
            label: "New",
        };
    }
    if card.repetition < 2 {
        return MasteryStatus {
            status: "learning",
            label: "Learning",
        };
    }
    let accuracy = card.correct_count as f64 / card.total_reviews.max(1) as f64;
    if card.interval_days >= 21 && accuracy >= 0.8 {
        return MasteryStatus {
            status: "mastered",
            label: "Mastered",
        };
    }
    MasteryStatus {
        status: "review",
        label: "Reviewing",
    }
}

pub fn format_interval_days(days: i64) -> String {
    if days <= 0 {
        return "< 1d".to_string();
    }
    if days == 1 {
        return "1d".to_string();
    }
    if days < 30 {
        return format!("{days}d");
    }
    if days < 365 {
        return format_scaled_unit(days as f64 / 30.0, "mo");
    }
    format_scaled_unit(days as f64 / 365.0, "y")
}

fn format_scaled_unit(value: f64, unit: &str) -> String {
    let rounded = (value * 10.0).round() / 10.0;
    if (rounded % 1.0).abs() < f64::EPSILON {
        format!("{rounded:.0}{unit}")
    } else {
        format!("{rounded:.1}{unit}")
    }
}

fn map_rating_to_sm2(quality: i32) -> Result<i32> {
    match quality {
        1 => Ok(1),
        2 => Ok(3),
        3 => Ok(4),
        4 => Ok(5),
        _ => Err(CoreError::Validation(format!(
            "invalid rating {quality}: must be between 1 and 4"
        ))),
    }
}

fn compute_next_ease(ease: f64, sm_quality: i32) -> f64 {
    let base = if ease <= 0.0 { 2.5 } else { ease };
    let diff = f64::from(5 - sm_quality);
    let delta = 0.1 - diff * (0.08 + diff * 0.02);
    (base + delta).max(MIN_EASE_FACTOR)
}

fn compute_next_schedule(
    rep: i64,
    interval_days: i64,
    ease: f64,
    quality: i32,
) -> (i64, i64) {
    if quality == 1 {
        return (0, 1);
    }

    let next_interval = match rep {
        0 => {
            if quality == 4 {
                4
            } else {
                1
            }
        }
        1 => match quality {
            2 => 3,
            4 => 8,
            _ => 6,
        },
        _ => {
            let mut iv = (interval_days as f64 * ease).round() as i64;
            if quality == 2 {
                iv = (iv as f64 * 0.8).round() as i64;
            } else if quality == 4 {
                iv = (iv as f64 * 1.3).round() as i64;
            }
            iv.max(1)
        }
    };

    (rep + 1, next_interval)
}
