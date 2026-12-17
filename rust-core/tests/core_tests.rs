use std::ffi::{CStr, CString};
use std::io::Write;
use std::ptr;

use chrono::{Local, Utc};
use rusqlite::Connection;
use uuid::Uuid;

use lunar_core::models::{
    ActiveSessionState, ConceptMap, Deck, Flashcard, ImportRequest, StudySessionRecord,
    TransferCardsRequest, UserPreferences,
};
use lunar_core::srs::{calculate_sm2, format_interval_days, get_card_mastery_status};
use lunar_core::store::Store;
use lunar_core::{
    handle_call, lunar_free_bytes, lunar_free_string, lunar_store_backup, lunar_store_call,
    lunar_store_close, lunar_store_import_apkg, lunar_store_open, lunar_store_restore,
};

#[test]
fn deck_card_review_and_undo_flow() {
    let store = Store::open(":memory:").expect("open memory store");
    let deck = store
        .create_deck(Deck {
            id: String::new(),
            user_id: "default".into(),
            title: "Diritto Costituzionale".into(),
            description: "Articoli fondamentali".into(),
            category: "Law".into(),
            difficulty: "medium".into(),
            color: "slate".into(),
            card_count: 0,
            due_count: 0,
            chapters: vec!["Principi".into()],
            created_at: String::new(),
            updated_at: String::new(),
        })
        .expect("create deck");
    assert_eq!(deck.category, "Law");

    let card = store
        .create_card(Flashcard {
            id: String::new(),
            deck_id: deck.id.clone(),
            user_id: "default".into(),
            topic: "Principi".into(),
            order: 0,
            card_type: "statute".into(),
            front: "Art. 3 Cost.".into(),
            back: "Uguaglianza formale e sostanziale".into(),
            layers: vec![],
            explanation: String::new(),
            difficulty: "medium".into(),
            tags: vec!["costituzione".into()],
            repetition: 0,
            interval_days: 1,
            ease_factor: 2.5,
            next_review_date: String::new(),
            last_reviewed: String::new(),
            total_reviews: 0,
            correct_count: 0,
            incorrect_count: 0,
            history: vec![],
            created_at: String::new(),
            updated_at: String::new(),
        })
        .expect("create card");

    let reviewed = store
        .review_card(&card.id, 3, Some(1800), Local::now())
        .expect("review card");
    assert_eq!(reviewed.total_reviews, 1);
    assert_eq!(reviewed.repetition, 1);
    assert_eq!(reviewed.history.len(), 1);

    let undone = store.undo_review(&card.id).expect("undo review");
    assert_eq!(undone.total_reviews, 0);
    assert_eq!(undone.repetition, 0);
    assert!(undone.history.is_empty());
}

#[test]
fn sm2_mastery_and_interval_formatting() {
    let mut c = Flashcard {
        id: "c1".into(),
        deck_id: "d1".into(),
        user_id: "default".into(),
        topic: String::new(),
        order: 0,
        card_type: String::new(),
        front: "Q".into(),
        back: "A".into(),
        layers: vec![],
        explanation: String::new(),
        difficulty: "medium".into(),
        tags: vec![],
        repetition: 0,
        interval_days: 1,
        ease_factor: 2.5,
        next_review_date: String::new(),
        last_reviewed: String::new(),
        total_reviews: 0,
        correct_count: 0,
        incorrect_count: 0,
        history: vec![],
        created_at: String::new(),
        updated_at: String::new(),
    };
    assert_eq!(get_card_mastery_status(&c).status, "new");

    let now = Local::now();
    let r1 = calculate_sm2(&c, 4, None, now).unwrap();
    c.repetition = r1.repetition;
    c.interval_days = r1.interval_days;
    c.ease_factor = r1.ease_factor;
    c.total_reviews = r1.total_reviews;
    c.correct_count = r1.correct_count;
    assert_eq!(c.interval_days, 4);
    assert_eq!(get_card_mastery_status(&c).status, "learning");

    assert_eq!(format_interval_days(1), "1d");
    assert_eq!(format_interval_days(45), "1.5mo");
    assert_eq!(format_interval_days(365), "1y");
}

#[test]
fn preferences_language_plugins_and_concept_maps() {
    let store = Store::open(":memory:").unwrap();
    let defaults = store.get_preferences().unwrap();
    assert_eq!(defaults.language, "system");
    assert_eq!(defaults.font_family, "new-york");
    assert!(defaults.enabled_plugins.is_empty());

    let updated = store
        .update_preferences(UserPreferences {
            font_family: "new-york".into(),
            font_size: "base".into(),
            color_mode: "dark".into(),
            language: "it".into(),
            sound_enabled: true,
            haptics_enabled: true,
            auto_reveal_steps: false,
            enabled_plugins: vec!["grapher".into()],
            clock_style: "circular".into(),
        })
        .unwrap();
    assert_eq!(updated.language, "it");
    assert_eq!(store.get_preferences().unwrap().enabled_plugins, vec!["grapher"]);

    let map = store
        .save_concept_map(ConceptMap {
            id: String::new(),
            deck_id: None,
            title: "Fonti del Diritto".into(),
            nodes_json: r#"[{"id":"n1","label":"Costituzione"}]"#.into(),
            edges_json: "[]".into(),
            created_at: String::new(),
            updated_at: String::new(),
        })
        .unwrap();
    assert_eq!(store.list_concept_maps().unwrap().len(), 1);
    store.delete_concept_map(&map.id).unwrap();
    assert!(store.list_concept_maps().unwrap().is_empty());
}

#[test]
fn export_import_transfer_session_and_stats() {
    let store = Store::open(":memory:").unwrap();
    let d1 = store
        .create_deck(Deck {
            id: String::new(),
            user_id: "default".into(),
            title: "Civil Law".into(),
            description: String::new(),
            category: "Law".into(),
            difficulty: "medium".into(),
            color: "slate".into(),
            card_count: 0,
            due_count: 0,
            chapters: vec![],
            created_at: String::new(),
            updated_at: String::new(),
        })
        .unwrap();

    let imported = store
        .import_cards(&ImportRequest {
            format: "csv".into(),
            content: "Front,Back,Topic\nContract,Agreement,Obligations\nTort,Civil wrong,Liability".into(),
            target_deck_id: Some(d1.id.clone()),
            new_deck_title: None,
            category: None,
            target_topic: None,
        })
        .unwrap();
    assert_eq!(imported.imported_count, 2);

    let exported = store.export_deck(&d1.id, "json").unwrap();
    assert!(exported.content.contains("Contract"));

    let d2 = store
        .create_deck(Deck {
            id: String::new(),
            user_id: "default".into(),
            title: "Archive".into(),
            description: String::new(),
            category: "Law".into(),
            difficulty: "easy".into(),
            color: "slate".into(),
            card_count: 0,
            due_count: 0,
            chapters: vec![],
            created_at: String::new(),
            updated_at: String::new(),
        })
        .unwrap();

    let moved = store
        .transfer_cards(&TransferCardsRequest {
            card_ids: vec![imported.cards[0].id.clone()],
            target_deck_id: d2.id.clone(),
            target_topic: Some("Moved".into()),
            target_index: None,
        })
        .unwrap();
    assert_eq!(moved, 1);

    let active = store
        .save_active_session(ActiveSessionState {
            session_id: "s1".into(),
            deck_id: Some(d2.id.clone()),
            deck_ids: vec![d2.id.clone()],
            mode: "standard".into(),
            current_index: 0,
            card_ids: vec![imported.cards[0].id.clone()],
            reviewed_card_ids: vec![],
            correct_count: 0,
            incorrect_count: 0,
            started_at: Utc::now().to_rfc3339(),
        })
        .unwrap();
    assert_eq!(store.get_active_session().unwrap().unwrap().session_id, active.session_id);
    store.clear_active_session().unwrap();
    assert!(store.get_active_session().unwrap().is_none());

    store
        .create_session(StudySessionRecord {
            id: "done-1".into(),
            user_id: "default".into(),
            mode: "standard".into(),
            deck_ids: vec![d2.id.clone()],
            deck_titles: vec![d2.title.clone()],
            cards_reviewed: 1,
            correct_count: 1,
            incorrect_count: 0,
            duration_seconds: 42,
            completed_at: Utc::now().to_rfc3339(),
        })
        .unwrap();

    let stats = store.get_stats(7, Local::now()).unwrap();
    assert_eq!(stats.total_cards, 2);
    assert_eq!(stats.total_study_seconds, 42);
}

#[test]
fn backup_restore_apkg_and_c_ffi_roundtrip() {
    let dir = std::env::temp_dir().join(format!("lunar-ffi-test-{}", Uuid::new_v4()));
    std::fs::create_dir_all(&dir).unwrap();
    let db_path = dir.join("lunar.db");

    unsafe {
        let c_path = CString::new(db_path.to_string_lossy().as_ref()).unwrap();
        let mut err: *mut std::os::raw::c_char = ptr::null_mut();
        let store = lunar_store_open(c_path.as_ptr(), &mut err);
        assert!(err.is_null());
        assert!(!store.is_null());

        let op = CString::new("list_decks").unwrap();
        let res_ptr = lunar_store_call(store, op.as_ptr(), ptr::null(), &mut err);
        assert!(err.is_null());
        let res_str = CStr::from_ptr(res_ptr).to_str().unwrap().to_string();
        assert!(res_str.contains("Diritto Costituzionale"));
        lunar_free_string(res_ptr);

        // Backup
        let mut len: usize = 0;
        let bak_ptr = lunar_store_backup(store, &mut len, &mut err);
        assert!(err.is_null());
        assert!(len > 100);
        let bak_slice = std::slice::from_raw_parts(bak_ptr, len).to_vec();
        lunar_free_bytes(bak_ptr, len);

        // Restore
        let rest_ptr = lunar_store_restore(store, bak_slice.as_ptr(), bak_slice.len(), &mut err);
        assert!(err.is_null());
        let rest_str = CStr::from_ptr(rest_ptr).to_str().unwrap().to_string();
        assert!(rest_str.contains("\"decks\":2"));
        lunar_free_string(rest_ptr);

        // Build synthetic .apkg in memory and import via FFI
        let anki_db_path = dir.join("col.sqlite");
        {
            let aconn = Connection::open(&anki_db_path).unwrap();
            aconn
                .execute_batch(
                    "CREATE TABLE col (decks TEXT, models TEXT);
                     CREATE TABLE notes (id INTEGER PRIMARY KEY, mid INTEGER, tags TEXT, flds TEXT);
                     CREATE TABLE cards (id INTEGER PRIMARY KEY, nid INTEGER, did INTEGER);
                     INSERT INTO col VALUES ('{\"10\":{\"name\":\"Diritto Privato::Obbligazioni\"}}', '{\"1\":{\"type\":0}}');
                     INSERT INTO notes VALUES (1, 1, 'privato', 'Mora del debitore\x1fRitardo imputabile nell''adempimento');
                     INSERT INTO cards VALUES (100, 1, 10);",
                )
                .unwrap();
        }
        let anki_bytes = std::fs::read(&anki_db_path).unwrap();
        let mut zip_buf = Vec::new();
        {
            let mut zw = zip::ZipWriter::new(std::io::Cursor::new(&mut zip_buf));
            zw.start_file("collection.anki21", zip::write::SimpleFileOptions::default())
                .unwrap();
            zw.write_all(&anki_bytes).unwrap();
            zw.finish().unwrap();
        }

        let imp_ptr = lunar_store_import_apkg(
            store,
            zip_buf.as_ptr(),
            zip_buf.len(),
            ptr::null(),
            &mut err,
        );
        assert!(err.is_null());
        let imp_str = CStr::from_ptr(imp_ptr).to_str().unwrap().to_string();
        assert!(imp_str.contains("Mora del debitore"));
        lunar_free_string(imp_ptr);

        lunar_store_close(store);
    }

    let _ = handle_call(&Store::open(":memory:").unwrap(), "health", "{}").unwrap();
    let _ = std::fs::remove_dir_all(&dir);
}
