pub mod error;
pub mod io;
pub mod models;
pub mod srs;
pub mod stats;
pub mod store;

use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::panic::catch_unwind;
use std::ptr;

use chrono::{Local, Utc};
use serde::Deserialize;
use serde_json::{json, Value};

use crate::error::CoreError;
use crate::models::{
    ActiveSessionState, ApkgImportOptions, ConceptMap, Deck, Flashcard, ImportRequest,
    StudySessionRecord, TransferCardsRequest, UserPreferences,
};
use crate::store::Store;

pub struct LunarStore {
    inner: Store,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct IdPayload {
    id: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct UpdateDeckPayload {
    id: String,
    deck: Deck,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ReorderDecksPayload {
    deck_ids: Vec<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ListCardsPayload {
    #[serde(default)]
    deck_id: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct UpdateCardPayload {
    id: String,
    card: Flashcard,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ReorderCardsPayload {
    deck_id: String,
    card_ids: Vec<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ReviewCardPayload {
    id: String,
    rating: i32,
    #[serde(default)]
    duration_ms: Option<i64>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ExportDeckPayload {
    deck_id: String,
    format: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct StatsPayload {
    #[serde(default = "default_days")]
    days: i64,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct BeginUndoGroupPayload {
    action: String,
}

fn default_days() -> i64 {
    30
}

pub fn handle_call(store: &Store, op: &str, payload_json: &str) -> crate::error::Result<String> {
    let payload_str = if payload_json.trim().is_empty() {
        "{}"
    } else {
        payload_json
    };

    let val: Value = match op {
        "health" => json!({ "status": "ok" }),
        "list_decks" => serde_json::to_value(store.list_decks(Utc::now())?)?,
        "create_deck" => {
            let deck: Deck = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.create_deck(deck)?)?
        }
        "update_deck" => {
            let p: UpdateDeckPayload = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.update_deck(&p.id, p.deck)?)?
        }
        "delete_deck" => {
            let p: IdPayload = serde_json::from_str(payload_str)?;
            store.delete_deck(&p.id)?;
            json!({ "deleted": true })
        }
        "reorder_decks" => {
            let p: ReorderDecksPayload = serde_json::from_str(payload_str)?;
            store.reorder_decks(&p.deck_ids)?;
            json!({ "reordered": true })
        }
        "list_cards" => {
            let p: ListCardsPayload = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.list_cards(p.deck_id.as_deref())?)?
        }
        "create_card" => {
            let card: Flashcard = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.create_card(card)?)?
        }
        "update_card" => {
            let p: UpdateCardPayload = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.update_card(&p.id, p.card)?)?
        }
        "delete_card" => {
            let p: IdPayload = serde_json::from_str(payload_str)?;
            store.delete_card(&p.id)?;
            json!({ "deleted": true })
        }
        "reorder_cards" => {
            let p: ReorderCardsPayload = serde_json::from_str(payload_str)?;
            store.reorder_cards(&p.deck_id, &p.card_ids)?;
            json!({ "reordered": true })
        }
        "transfer_cards" => {
            let req: TransferCardsRequest = serde_json::from_str(payload_str)?;
            let moved = store.transfer_cards(&req)?;
            json!({ "moved": moved })
        }
        "review_card" => {
            let p: ReviewCardPayload = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.review_card(&p.id, p.rating, p.duration_ms, Local::now())?)?
        }
        "undo_review" => {
            let p: IdPayload = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.undo_review(&p.id)?)?
        }
        "predict_card" => {
            let p: IdPayload = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.predict_card(&p.id)?)?
        }
        "list_sessions" => serde_json::to_value(store.list_sessions()?)?,
        "create_session" => {
            let sess: StudySessionRecord = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.create_session(sess)?)?
        }
        "get_active_session" => serde_json::to_value(store.get_active_session()?)?,
        "save_active_session" => {
            let st: ActiveSessionState = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.save_active_session(st)?)?
        }
        "clear_active_session" => {
            store.clear_active_session()?;
            json!({ "cleared": true })
        }
        "get_preferences" => serde_json::to_value(store.get_preferences()?)?,
        "update_preferences" => {
            let prefs: UserPreferences = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.update_preferences(prefs)?)?
        }
        "get_stats" => {
            let p: StatsPayload = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.get_stats(p.days, Local::now())?)?
        }
        "export_deck" => {
            let p: ExportDeckPayload = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.export_deck(&p.deck_id, &p.format)?)?
        }
        "import_cards" => {
            let req: ImportRequest = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.import_cards(&req)?)?
        }
        "preview_import" => {
            let req: ImportRequest = serde_json::from_str(payload_str)?;
            serde_json::to_value(crate::io::preview_import(&req)?)?
        }
        "list_maps" => serde_json::to_value(store.list_concept_maps()?)?,
        "save_map" => {
            let map: ConceptMap = serde_json::from_str(payload_str)?;
            serde_json::to_value(store.save_concept_map(map)?)?
        }
        "delete_map" => {
            let p: IdPayload = serde_json::from_str(payload_str)?;
            store.delete_concept_map(&p.id)?;
            json!({ "deleted": true })
        }
        "begin_undo_group" => {
            let p: BeginUndoGroupPayload = serde_json::from_str(payload_str)?;
            store.begin_undo_group(&p.action)?;
            json!({ "ok": true })
        }
        "end_undo_group" => serde_json::to_value(store.end_undo_group()?)?,
        "get_undo_state" => serde_json::to_value(store.get_undo_state()?)?,
        "undo" => serde_json::to_value(store.undo()?)?,
        "redo" => serde_json::to_value(store.redo()?)?,
        unknown => {
            return Err(CoreError::Validation(format!(
                "unknown lunar-core operation: {unknown}"
            )))
        }
    };

    Ok(serde_json::to_string(&val)?)
}

// MARK: - C-FFI Surface

unsafe fn set_err(err_out: *mut *mut c_char, msg: &str) {
    if err_out.is_null() {
        return;
    }
    let clean = msg.replace('\0', " ");
    if let Ok(cs) = CString::new(clean) {
        *err_out = cs.into_raw();
    }
}

unsafe fn read_cstr<'a>(ptr: *const c_char, label: &str) -> Result<&'a str, String> {
    if ptr.is_null() {
        return Err(format!("{label} pointer is null"));
    }
    CStr::from_ptr(ptr)
        .to_str()
        .map_err(|e| format!("invalid UTF-8 in {label}: {e}"))
}

fn to_cstring_raw(s: String) -> *mut c_char {
    CString::new(s.replace('\0', " "))
        .map(CString::into_raw)
        .unwrap_or(ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn lunar_store_open(
    db_path: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut LunarStore {
    if !err_out.is_null() {
        *err_out = ptr::null_mut();
    }
    let res = catch_unwind(|| -> Result<*mut LunarStore, String> {
        let path = read_cstr(db_path, "db_path")?;
        let store = Store::open(path).map_err(|e| e.to_string())?;
        Ok(Box::into_raw(Box::new(LunarStore { inner: store })))
    });
    match res {
        Ok(Ok(ptr)) => ptr,
        Ok(Err(msg)) => {
            set_err(err_out, &msg);
            ptr::null_mut()
        }
        Err(_) => {
            set_err(err_out, "panic in lunar_store_open");
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lunar_store_close(store: *mut LunarStore) {
    if !store.is_null() {
        let _ = catch_unwind(|| {
            drop(Box::from_raw(store));
        });
    }
}

#[no_mangle]
pub unsafe extern "C" fn lunar_store_call(
    store: *mut LunarStore,
    op: *const c_char,
    payload_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    if !err_out.is_null() {
        *err_out = ptr::null_mut();
    }
    let res = catch_unwind(|| -> Result<String, String> {
        if store.is_null() {
            return Err("store pointer is null".to_string());
        }
        let op_str = read_cstr(op, "op")?;
        let payload = if payload_json.is_null() {
            "{}"
        } else {
            read_cstr(payload_json, "payload_json")?
        };
        handle_call(&(*store).inner, op_str, payload).map_err(|e| e.to_string())
    });
    match res {
        Ok(Ok(json_str)) => to_cstring_raw(json_str),
        Ok(Err(msg)) => {
            set_err(err_out, &msg);
            ptr::null_mut()
        }
        Err(_) => {
            set_err(err_out, "panic in lunar_store_call");
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lunar_store_backup(
    store: *mut LunarStore,
    len_out: *mut usize,
    err_out: *mut *mut c_char,
) -> *mut u8 {
    if !err_out.is_null() {
        *err_out = ptr::null_mut();
    }
    if !len_out.is_null() {
        *len_out = 0;
    }
    let res = catch_unwind(|| -> Result<Vec<u8>, String> {
        if store.is_null() {
            return Err("store pointer is null".to_string());
        }
        (*store).inner.backup().map_err(|e| e.to_string())
    });
    match res {
        Ok(Ok(bytes)) => {
            let len = bytes.len();
            let mut boxed = bytes.into_boxed_slice();
            let ptr = boxed.as_mut_ptr();
            std::mem::forget(boxed);
            if !len_out.is_null() {
                *len_out = len;
            }
            ptr
        }
        Ok(Err(msg)) => {
            set_err(err_out, &msg);
            ptr::null_mut()
        }
        Err(_) => {
            set_err(err_out, "panic in lunar_store_backup");
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lunar_store_restore(
    store: *mut LunarStore,
    data: *const u8,
    len: usize,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    if !err_out.is_null() {
        *err_out = ptr::null_mut();
    }
    let res = catch_unwind(|| -> Result<String, String> {
        if store.is_null() {
            return Err("store pointer is null".to_string());
        }
        if data.is_null() || len == 0 {
            return Err("backup payload is empty".to_string());
        }
        let slice = std::slice::from_raw_parts(data, len);
        let counts = (*store).inner.restore(slice).map_err(|e| e.to_string())?;
        serde_json::to_string(&counts).map_err(|e| e.to_string())
    });
    match res {
        Ok(Ok(json_str)) => to_cstring_raw(json_str),
        Ok(Err(msg)) => {
            set_err(err_out, &msg);
            ptr::null_mut()
        }
        Err(_) => {
            set_err(err_out, "panic in lunar_store_restore");
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lunar_store_import_apkg(
    store: *mut LunarStore,
    data: *const u8,
    len: usize,
    opts_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    if !err_out.is_null() {
        *err_out = ptr::null_mut();
    }
    let res = catch_unwind(|| -> Result<String, String> {
        if store.is_null() {
            return Err("store pointer is null".to_string());
        }
        if data.is_null() || len == 0 {
            return Err("apkg payload is empty".to_string());
        }
        let slice = std::slice::from_raw_parts(data, len);
        let opts: ApkgImportOptions = if opts_json.is_null() {
            ApkgImportOptions::default()
        } else {
            let raw = read_cstr(opts_json, "opts_json")?;
            if raw.trim().is_empty() {
                ApkgImportOptions::default()
            } else {
                serde_json::from_str(raw).map_err(|e| e.to_string())?
            }
        };
        let result = (*store)
            .inner
            .import_apkg(slice, &opts)
            .map_err(|e| e.to_string())?;
        serde_json::to_string(&result).map_err(|e| e.to_string())
    });
    match res {
        Ok(Ok(json_str)) => to_cstring_raw(json_str),
        Ok(Err(msg)) => {
            set_err(err_out, &msg);
            ptr::null_mut()
        }
        Err(_) => {
            set_err(err_out, "panic in lunar_store_import_apkg");
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lunar_store_preview_apkg(
    store: *mut LunarStore,
    data: *const u8,
    len: usize,
    opts_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    if !err_out.is_null() {
        *err_out = ptr::null_mut();
    }
    let res = catch_unwind(|| -> Result<String, String> {
        if store.is_null() {
            return Err("store pointer is null".to_string());
        }
        if data.is_null() || len == 0 {
            return Err("apkg payload is empty".to_string());
        }
        let slice = std::slice::from_raw_parts(data, len);
        let opts: ApkgImportOptions = if opts_json.is_null() {
            ApkgImportOptions::default()
        } else {
            let raw = read_cstr(opts_json, "opts_json")?;
            if raw.trim().is_empty() {
                ApkgImportOptions::default()
            } else {
                serde_json::from_str(raw).map_err(|e| e.to_string())?
            }
        };
        let preview = crate::io::preview_apkg_bytes(slice, &opts).map_err(|e| e.to_string())?;
        serde_json::to_string(&preview).map_err(|e| e.to_string())
    });
    match res {
        Ok(Ok(json_str)) => to_cstring_raw(json_str),
        Ok(Err(msg)) => {
            set_err(err_out, &msg);
            ptr::null_mut()
        }
        Err(_) => {
            set_err(err_out, "panic in lunar_store_preview_apkg");
            ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lunar_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        let _ = CString::from_raw(ptr);
    }
}

#[no_mangle]
pub unsafe extern "C" fn lunar_free_bytes(ptr: *mut u8, len: usize) {
    if !ptr.is_null() && len > 0 {
        let slice = std::slice::from_raw_parts_mut(ptr, len);
        drop(Box::from_raw(slice));
    }
}
