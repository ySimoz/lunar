use std::ffi::{CStr, CString};
use std::io::Write;
use std::ptr;

use chrono::{Local, Utc};
use rusqlite::Connection;
use uuid::Uuid;

use lunar_core::models::{
    ActiveSessionState, ApkgImportOptions, ConceptMap, Deck, Flashcard, ImportPreview,
    ImportRequest, StudySessionRecord, TransferCardsRequest, UserPreferences,
};
use lunar_core::srs::{calculate_sm2, format_interval_days, get_card_mastery_status};
use lunar_core::store::Store;
use lunar_core::{
    handle_call, lunar_free_bytes, lunar_free_string, lunar_store_backup, lunar_store_call,
    lunar_store_close, lunar_store_import_apkg, lunar_store_open, lunar_store_preview_apkg,
    lunar_store_restore,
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

fn make_test_deck(title: &str) -> Deck {
    Deck {
        id: String::new(),
        user_id: "default".into(),
        title: title.into(),
        description: "Desc".into(),
        category: "Math".into(),
        difficulty: "medium".into(),
        color: "slate".into(),
        card_count: 0,
        due_count: 0,
        chapters: vec!["Ch1".into()],
        created_at: String::new(),
        updated_at: String::new(),
    }
}

fn make_test_card(deck_id: &str, topic: &str, front: &str, back: &str) -> Flashcard {
    Flashcard {
        id: String::new(),
        deck_id: deck_id.into(),
        user_id: "default".into(),
        topic: topic.into(),
        order: 0,
        card_type: "concept".into(),
        front: front.into(),
        back: back.into(),
        layers: vec![],
        explanation: String::new(),
        difficulty: "medium".into(),
        tags: vec!["tag1".into()],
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
    }
}

#[test]
fn universal_undo_redo_restores_cascaded_card_and_deck_state() {
    let store = Store::open(":memory:").expect("open memory store");
    let d1 = store.create_deck(make_test_deck("Deck One")).unwrap();
    let d2 = store.create_deck(make_test_deck("Deck Two")).unwrap();

    // Link a concept map to d1 to verify ON DELETE SET NULL restoration.
    let map = store
        .save_concept_map(ConceptMap {
            id: String::new(),
            deck_id: Some(d1.id.clone()),
            title: "Map 1".into(),
            nodes_json: "[]".into(),
            edges_json: "[]".into(),
            created_at: String::new(),
            updated_at: String::new(),
        })
        .unwrap();

    let mut c1 = make_test_card(&d1.id, "Ch1", "Front 1", "Back 1");
    c1.layers = vec![lunar_core::models::CardLayer {
        id: "layer-1".into(),
        title: "Step 1".into(),
        content: "Hint".into(),
    }];
    let c1 = store.create_card(c1).unwrap();
    let _c2 = store
        .create_card(make_test_card(&d1.id, "Ch1", "Front 2", "Back 2"))
        .unwrap();

    // Review c1 so it has review_logs + prev_state + SRS progress.
    let reviewed = store.review_card(&c1.id, 4, Some(1200), Local::now()).unwrap();
    assert_eq!(reviewed.total_reviews, 1);
    assert_eq!(reviewed.history.len(), 1);
    // Reviewing clears prior library undo history.
    assert!(!store.get_undo_state().unwrap().can_undo);

    // Delete c1 -> undo restores card, layer, order, SRS, and review_log (including prev_state).
    store.delete_card(&c1.id).unwrap();
    assert_eq!(store.list_cards(Some(&d1.id)).unwrap().len(), 1);
    let state_after_del = store.get_undo_state().unwrap();
    assert!(state_after_del.can_undo);
    assert_eq!(state_after_del.undo_action.as_deref(), Some("delete_card"));

    let undone_card = store.undo().unwrap();
    assert_eq!(undone_card.action, "delete_card");
    assert!(undone_card.state.can_redo);
    let cards = store.list_cards(Some(&d1.id)).unwrap();
    assert_eq!(cards.len(), 2);
    let restored_c1 = cards.iter().find(|c| c.id == c1.id).unwrap();
    assert_eq!(restored_c1.order, 0);
    assert_eq!(restored_c1.layers.len(), 1);
    assert_eq!(restored_c1.layers[0].title, "Step 1");
    assert_eq!(restored_c1.total_reviews, 1);
    assert_eq!(restored_c1.history.len(), 1);
    // Redo deletes c1 again, then undo brings it back.
    let redone = store.redo().unwrap();
    assert_eq!(redone.action, "delete_card");
    assert_eq!(store.list_cards(Some(&d1.id)).unwrap().len(), 1);
    store.undo().unwrap();
    assert_eq!(store.list_cards(Some(&d1.id)).unwrap().len(), 2);

    // Verify prev_state survived the full delete -> undo -> redo -> undo round-trip.
    let after_review_undo = store.undo_review(&c1.id).unwrap();
    assert_eq!(after_review_undo.total_reviews, 0);
    assert!(!store.get_undo_state().unwrap().can_redo);

    // Delete d1 (first in deck_order) -> undo restores d1 at index 0, its cards, and concept_map link.
    store.delete_deck(&d1.id).unwrap();
    assert_eq!(store.list_decks(Utc::now()).unwrap().len(), 1);
    assert_eq!(store.list_concept_maps().unwrap()[0].deck_id, None);

    let undone_deck = store.undo().unwrap();
    assert_eq!(undone_deck.action, "delete_deck");
    assert_eq!(undone_deck.restored_deck_id.as_deref(), Some(d1.id.as_str()));
    let decks = store.list_decks(Utc::now()).unwrap();
    assert_eq!(decks.len(), 2);
    assert_eq!(decks[0].id, d1.id);
    assert_eq!(decks[1].id, d2.id);
    assert_eq!(store.list_cards(Some(&d1.id)).unwrap().len(), 2);
    let maps = store.list_concept_maps().unwrap();
    assert_eq!(maps[0].id, map.id);
    assert_eq!(maps[0].deck_id.as_deref(), Some(d1.id.as_str()));

    store.redo().unwrap();
    assert_eq!(store.list_decks(Utc::now()).unwrap().len(), 1);
    store.undo().unwrap();
    assert_eq!(store.list_decks(Utc::now()).unwrap().len(), 2);
}

#[test]
fn undo_groups_noop_detection_and_depth_cap() {
    let store = Store::open(":memory:").expect("open memory store");
    let mut d1 = store.create_deck(make_test_deck("Alpha")).unwrap();
    let d2 = store.create_deck(make_test_deck("Beta")).unwrap();
    let c1 = store
        .create_card(make_test_card(&d1.id, "Ch1", "Q1", "A1"))
        .unwrap();
    let c2 = store
        .create_card(make_test_card(&d1.id, "Ch1", "Q2", "A2"))
        .unwrap();

    // Group: rename_chapter updates deck + 2 cards, undone in one undo().
    store.begin_undo_group("rename_chapter").unwrap();
    d1.chapters = vec!["RenamedCh".into()];
    store.update_deck(&d1.id, d1.clone()).unwrap();
    let mut u1 = c1.clone();
    u1.topic = "RenamedCh".into();
    store.update_card(&c1.id, u1).unwrap();
    let mut u2 = c2.clone();
    u2.topic = "RenamedCh".into();
    store.update_card(&c2.id, u2).unwrap();
    let group_state = store.end_undo_group().unwrap();
    assert_eq!(group_state.undo_action.as_deref(), Some("rename_chapter"));

    store.undo().unwrap();
    let reverted_deck = store
        .list_decks(Utc::now())
        .unwrap()
        .into_iter()
        .find(|d| d.id == d1.id)
        .unwrap();
    assert_eq!(reverted_deck.chapters, vec!["Ch1".to_string()]);
    assert!(store
        .list_cards(Some(&d1.id))
        .unwrap()
        .iter()
        .all(|c| c.topic == "Ch1"));

    // No-op update / reorder should NOT clear redo stack or push a new undo item.
    assert!(store.get_undo_state().unwrap().can_redo);
    store.update_deck(&d1.id, reverted_deck).unwrap();
    store.reorder_decks(&[d1.id.clone(), d2.id.clone()]).unwrap();
    store
        .reorder_cards(&d1.id, &[c1.id.clone(), c2.id.clone()])
        .unwrap();
    assert!(store.get_undo_state().unwrap().can_redo);

    store.redo().unwrap();
    assert!(store
        .list_cards(Some(&d1.id))
        .unwrap()
        .iter()
        .all(|c| c.topic == "RenamedCh"));

    // Depth cap of 30 entries.
    for i in 0..35 {
        let mut edited = d2.clone();
        edited.title = format!("Beta {i}");
        store.update_deck(&d2.id, edited).unwrap();
    }
    let mut undo_count = 0;
    while store.get_undo_state().unwrap().can_undo {
        store.undo().unwrap();
        undo_count += 1;
    }
    assert_eq!(undo_count, 30);
}

#[test]
fn import_undo_review_clear_open_group_guard_and_dedupe_ids() {
    let store = Store::open(":memory:").expect("open memory store");

    // 1. import_cards into a new deck -> undo removes deck & cards, redo restores both + restored_deck_id.
    let imported_new = store
        .import_cards(&ImportRequest {
            format: "csv".into(),
            content: "Front,Back,Topic\nQ1,A1,ImportedCh".into(),
            target_deck_id: None,
            new_deck_title: Some("Imported Deck".into()),
            category: Some("Science".into()),
            target_topic: None,
        })
        .unwrap();
    let new_deck_id = imported_new.deck.id.clone();
    assert_eq!(imported_new.imported_count, 1);
    assert_eq!(
        store.get_undo_state().unwrap().undo_action.as_deref(),
        Some("import_cards")
    );

    let undone_new = store.undo().unwrap();
    assert_eq!(undone_new.action, "import_cards");
    assert!(store.list_decks(Utc::now()).unwrap().is_empty());

    let redone_new = store.redo().unwrap();
    assert_eq!(redone_new.action, "import_cards");
    assert_eq!(
        redone_new.restored_deck_id.as_deref(),
        Some(new_deck_id.as_str())
    );
    assert_eq!(store.list_decks(Utc::now()).unwrap().len(), 1);
    assert_eq!(store.list_cards(Some(&new_deck_id)).unwrap().len(), 1);

    // 2. import_cards into an existing deck adding a chapter -> undo removes cards + reverts chapters, redo restores both.
    let base_deck = store.create_deck(make_test_deck("Target Deck")).unwrap();
    let base_card = store
        .create_card(make_test_card(&base_deck.id, "Ch1", "Existing Q", "Existing A"))
        .unwrap();
    let imported_existing = store
        .import_cards(&ImportRequest {
            format: "csv".into(),
            content: "Front,Back,Topic\nNew Q,New A,AddedCh".into(),
            target_deck_id: Some(base_deck.id.clone()),
            new_deck_title: None,
            category: None,
            target_topic: None,
        })
        .unwrap();
    assert_eq!(imported_existing.imported_count, 1);
    assert_eq!(
        store
            .list_decks(Utc::now())
            .unwrap()
            .into_iter()
            .find(|d| d.id == base_deck.id)
            .unwrap()
            .chapters,
        vec!["Ch1".to_string(), "AddedCh".to_string()]
    );

    store.undo().unwrap();
    let reverted_base = store
        .list_decks(Utc::now())
        .unwrap()
        .into_iter()
        .find(|d| d.id == base_deck.id)
        .unwrap();
    assert_eq!(reverted_base.chapters, vec!["Ch1".to_string()]);
    assert_eq!(store.list_cards(Some(&base_deck.id)).unwrap().len(), 1);

    store.redo().unwrap();
    assert_eq!(
        store
            .list_decks(Utc::now())
            .unwrap()
            .into_iter()
            .find(|d| d.id == base_deck.id)
            .unwrap()
            .chapters,
        vec!["Ch1".to_string(), "AddedCh".to_string()]
    );
    assert_eq!(store.list_cards(Some(&base_deck.id)).unwrap().len(), 2);

    // 3. Re-importing duplicate via import_apkg with skip_duplicates = true is a no-op that preserves redo_stack.
    let dir = std::env::temp_dir().join(format!("lunar-dup-apkg-{}", Uuid::new_v4()));
    std::fs::create_dir_all(&dir).unwrap();
    let anki_db_path = dir.join("col.sqlite");
    {
        let aconn = Connection::open(&anki_db_path).unwrap();
        aconn
            .execute_batch(
                "CREATE TABLE col (decks TEXT, models TEXT);
                 CREATE TABLE notes (id INTEGER PRIMARY KEY, mid INTEGER, tags TEXT, flds TEXT);
                 CREATE TABLE cards (id INTEGER PRIMARY KEY, nid INTEGER, did INTEGER);
                 INSERT INTO col VALUES ('{\"10\":{\"name\":\"Ignored::Ch1\"}}', '{\"1\":{\"type\":0}}');
                 INSERT INTO notes VALUES (1, 1, '', 'Existing Q\x1fExisting A');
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
    let _ = std::fs::remove_dir_all(&dir);

    store.undo().unwrap();
    assert!(store.get_undo_state().unwrap().can_redo);
    let dup_res = store
        .import_apkg(
            &zip_buf,
            &ApkgImportOptions {
                deck_id: Some(base_deck.id.clone()),
                skip_duplicates: true,
                ..Default::default()
            },
        )
        .unwrap();
    assert_eq!(dup_res.imported_count, 0);
    assert!(store.get_undo_state().unwrap().can_redo);
    assert_eq!(
        store.get_undo_state().unwrap().redo_action.as_deref(),
        Some("import_cards")
    );

    // 4. Open undo group guards get_undo_state().
    store.begin_undo_group("pending").unwrap();
    let open_state = store.get_undo_state().unwrap();
    assert!(!open_state.can_undo);
    assert!(!open_state.can_redo);
    assert_eq!(open_state.undo_action, None);
    assert_eq!(open_state.redo_action, None);
    let _ = store.end_undo_group().unwrap();
    assert!(store.get_undo_state().unwrap().can_undo);

    // 5. Duplicate IDs in reorder_decks / reorder_cards / transfer_cards undo cleanly.
    let second_card = store
        .create_card(make_test_card(&base_deck.id, "Ch1", "Second Q", "Second A"))
        .unwrap();
    store
        .reorder_decks(&[base_deck.id.clone(), new_deck_id.clone(), base_deck.id.clone()])
        .unwrap();
    let reordered_decks = store.list_decks(Utc::now()).unwrap();
    assert_eq!(reordered_decks[0].id, base_deck.id);
    store.undo().unwrap();
    let reverted_decks = store.list_decks(Utc::now()).unwrap();
    assert_eq!(reverted_decks[0].id, new_deck_id);

    store
        .reorder_cards(
            &base_deck.id,
            &[
                second_card.id.clone(),
                base_card.id.clone(),
                second_card.id.clone(),
            ],
        )
        .unwrap();
    assert_eq!(store.list_cards(Some(&base_deck.id)).unwrap()[0].id, second_card.id);
    store.undo().unwrap();
    assert_eq!(store.list_cards(Some(&base_deck.id)).unwrap()[0].id, base_card.id);

    store
        .transfer_cards(&TransferCardsRequest {
            card_ids: vec![second_card.id.clone(), second_card.id.clone()],
            target_deck_id: new_deck_id.clone(),
            target_topic: Some("MovedCh".into()),
            target_index: None,
        })
        .unwrap();
    assert_eq!(store.list_cards(Some(&base_deck.id)).unwrap().len(), 1);
    store.undo().unwrap();
    assert_eq!(store.list_cards(Some(&base_deck.id)).unwrap().len(), 2);

    // 6. undo_review clears workspace UndoState.
    store
        .review_card(&base_card.id, 3, Some(500), Local::now())
        .unwrap();
    let _ = store.create_deck(make_test_deck("After Review")).unwrap();
    assert!(store.get_undo_state().unwrap().can_undo);
    store.undo_review(&base_card.id).unwrap();
    let after_review_undo = store.get_undo_state().unwrap();
    assert!(!after_review_undo.can_undo);
    assert!(!after_review_undo.can_redo);
}

#[test]
fn preview_import_and_apkg_detect_deck_metadata_without_mutation() {
    let store = Store::open(":memory:").expect("open memory store");

    // 1. Markdown preview: detects # Title, intro description, card count, layered count, 0 DB writes.
    let md_payload = "\u{feff}# Analisi Matematica\n\nAppunti di base su limiti e continuità.\n\n## Definizione di limite\n\nPer ogni eps > 0 esiste delta > 0.\n\n### Suggerimento\n\nUsa epsilon e delta.\n\n---\n\n## Teorema di Weierstrass\n\nUna funzione continua su un compatto ammette massimo e minimo.\n";
    let md_req = ImportRequest {
        format: "md".into(),
        content: md_payload.into(),
        target_deck_id: None,
        new_deck_title: None,
        category: None,
        target_topic: None,
    };
    let md_preview_json = handle_call(&store, "preview_import", &serde_json::to_string(&md_req).unwrap()).unwrap();
    let md_preview: ImportPreview = serde_json::from_str(&md_preview_json).unwrap();
    assert_eq!(md_preview.detected_deck_title.as_deref(), Some("Analisi Matematica"));
    assert_eq!(md_preview.detected_description, "Appunti di base su limiti e continuità.");
    assert_eq!(md_preview.card_count, 2);
    assert_eq!(md_preview.unique_card_count, 2);
    assert_eq!(md_preview.duplicate_count, 0);
    assert_eq!(md_preview.layered_card_count, 1);
    assert!(store.list_decks(Utc::now()).unwrap().is_empty());

    // 2. JSON preview: detects title, category, ordered chapters, card count, layered count.
    let json_payload = r#"{
        "version": "2.0",
        "exportedAt": "2026-12-18T10:00:00Z",
        "deck": {
            "title": "Linear Algebra",
            "description": "Vector spaces",
            "category": "Mathematics",
            "chapters": ["Spaces", "Eigenvalues"]
        },
        "cards": [
            {
                "deckId": "",
                "topic": "Spaces",
                "front": "Basis",
                "back": "Linearly independent spanning set",
                "layers": [{"title": "Hint", "content": "Two conditions"}]
            },
            {
                "deckId": "",
                "topic": "Matrices",
                "front": "Rank",
                "back": "Dimension of column space"
            }
        ]
    }"#;
    let json_req = ImportRequest {
        format: "json".into(),
        content: json_payload.into(),
        target_deck_id: None,
        new_deck_title: None,
        category: None,
        target_topic: None,
    };
    let json_preview: ImportPreview = serde_json::from_str(
        &handle_call(&store, "preview_import", &serde_json::to_string(&json_req).unwrap()).unwrap(),
    )
    .unwrap();
    assert_eq!(json_preview.detected_deck_title.as_deref(), Some("Linear Algebra"));
    assert_eq!(json_preview.detected_category.as_deref(), Some("Mathematics"));
    assert_eq!(json_preview.chapters, vec!["Spaces", "Eigenvalues", "Matrices"]);
    assert_eq!(json_preview.card_count, 2);
    assert_eq!(json_preview.layered_card_count, 1);

    // Committing JSON import keeps chapters.
    let committed_json = store.import_cards(&json_req).unwrap();
    assert_eq!(committed_json.deck.title, "Linear Algebra");
    assert_eq!(committed_json.deck.chapters, vec!["Spaces", "Eigenvalues", "Matrices"]);

    // 3. CSV preview: detects chapters & category; title is None when no Deck column, Some when Deck column exists.
    let csv_no_deck = ImportRequest {
        format: "csv".into(),
        content: "Front,Back,Category,Topic\nQ1,A1,Physics,Mechanics\nQ2,A2,Physics,Optics".into(),
        target_deck_id: None,
        new_deck_title: None,
        category: None,
        target_topic: None,
    };
    let csv_no_deck_preview: ImportPreview = serde_json::from_str(
        &handle_call(&store, "preview_import", &serde_json::to_string(&csv_no_deck).unwrap()).unwrap(),
    )
    .unwrap();
    assert_eq!(csv_no_deck_preview.detected_deck_title, None);
    assert_eq!(csv_no_deck_preview.detected_category.as_deref(), Some("Physics"));
    assert_eq!(csv_no_deck_preview.chapters, vec!["Mechanics", "Optics"]);
    assert_eq!(csv_no_deck_preview.card_count, 2);

    let csv_with_deck = ImportRequest {
        format: "csv".into(),
        content: "Deck,Front,Back,Topic\nThermodynamics,Entropy,Disorder,Laws".into(),
        target_deck_id: None,
        new_deck_title: None,
        category: None,
        target_topic: None,
    };
    let csv_with_deck_preview: ImportPreview = serde_json::from_str(
        &handle_call(&store, "preview_import", &serde_json::to_string(&csv_with_deck).unwrap()).unwrap(),
    )
    .unwrap();
    assert_eq!(csv_with_deck_preview.detected_deck_title.as_deref(), Some("Thermodynamics"));
    assert_eq!(csv_with_deck_preview.chapters, vec!["Laws"]);

    // 4. Anki TSV preview: detects #deck: when present, else None.
    let tsv_with_deck = ImportRequest {
        format: "anki".into(),
        content: "#separator:tab\n#deck: Roman Law\nActio\tLegal remedy\ttag1\n".into(),
        target_deck_id: None,
        new_deck_title: None,
        category: None,
        target_topic: None,
    };
    let tsv_preview: ImportPreview = serde_json::from_str(
        &handle_call(&store, "preview_import", &serde_json::to_string(&tsv_with_deck).unwrap()).unwrap(),
    )
    .unwrap();
    assert_eq!(tsv_preview.detected_deck_title.as_deref(), Some("Roman Law"));
    assert_eq!(tsv_preview.card_count, 1);
    assert_eq!(tsv_preview.tagged_card_count, 1);

    let tsv_plain = ImportRequest {
        format: "anki".into(),
        content: "Q1\tA1\n".into(),
        target_deck_id: None,
        new_deck_title: None,
        category: None,
        target_topic: None,
    };
    let tsv_plain_preview: ImportPreview = serde_json::from_str(
        &handle_call(&store, "preview_import", &serde_json::to_string(&tsv_plain).unwrap()).unwrap(),
    )
    .unwrap();
    assert_eq!(tsv_plain_preview.detected_deck_title, None);

    // 5. C FFI lunar_store_preview_apkg: detects deck name, chapters, duplicates without writing DB.
    let dir = std::env::temp_dir().join(format!("lunar-preview-apkg-{}", Uuid::new_v4()));
    std::fs::create_dir_all(&dir).unwrap();
    let db_path = dir.join("lunar.db");
    let anki_db_path = dir.join("col.sqlite");
    {
        let aconn = Connection::open(&anki_db_path).unwrap();
        aconn
            .execute_batch(
                "CREATE TABLE col (decks TEXT, models TEXT);
                 CREATE TABLE notes (id INTEGER PRIMARY KEY, mid INTEGER, tags TEXT, flds TEXT);
                 CREATE TABLE cards (id INTEGER PRIMARY KEY, nid INTEGER, did INTEGER);
                 INSERT INTO col VALUES ('{\"10\":{\"name\":\"Diritto Privato::Obbligazioni\"},\"11\":{\"name\":\"Diritto Privato::Contratti\"}}', '{\"1\":{\"type\":0}}');
                 INSERT INTO notes VALUES (1, 1, 'tag', 'Mora\x1fRitardo');
                 INSERT INTO notes VALUES (2, 1, '', 'Mora\x1fRitardo duplicato');
                 INSERT INTO notes VALUES (3, 1, '', 'Nullità\x1fInvalidità radicale');
                 INSERT INTO cards VALUES (100, 1, 10);
                 INSERT INTO cards VALUES (101, 2, 10);
                 INSERT INTO cards VALUES (102, 3, 11);",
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

    unsafe {
        let c_path = CString::new(db_path.to_string_lossy().as_ref()).unwrap();
        let mut err: *mut std::os::raw::c_char = ptr::null_mut();
        let ffi_store = lunar_store_open(c_path.as_ptr(), &mut err);
        assert!(err.is_null());

        let op = CString::new("list_decks").unwrap();
        let before_ptr = lunar_store_call(ffi_store, op.as_ptr(), ptr::null(), &mut err);
        assert!(err.is_null());
        let before_str = CStr::from_ptr(before_ptr).to_str().unwrap().to_string();
        lunar_free_string(before_ptr);

        let prev_ptr = lunar_store_preview_apkg(
            ffi_store,
            zip_buf.as_ptr(),
            zip_buf.len(),
            ptr::null(),
            &mut err,
        );
        assert!(err.is_null());
        let prev_str = CStr::from_ptr(prev_ptr).to_str().unwrap().to_string();
        lunar_free_string(prev_ptr);
        let apkg_preview: ImportPreview = serde_json::from_str(&prev_str).unwrap();
        assert_eq!(apkg_preview.detected_deck_title.as_deref(), Some("Diritto Privato"));
        assert_eq!(apkg_preview.card_count, 3);
        assert_eq!(apkg_preview.unique_card_count, 2);
        assert_eq!(apkg_preview.duplicate_count, 1);
        assert_eq!(apkg_preview.chapters, vec!["Obbligazioni", "Contratti"]);
        assert_eq!(apkg_preview.tagged_card_count, 1);

        // Verify nothing was written to SQLite by preview.
        let list_ptr = lunar_store_call(ffi_store, op.as_ptr(), ptr::null(), &mut err);
        assert!(err.is_null());
        let list_str = CStr::from_ptr(list_ptr).to_str().unwrap().to_string();
        lunar_free_string(list_ptr);
        assert_eq!(list_str, before_str);
        assert!(!list_str.contains("Diritto Privato"));

        lunar_store_close(ffi_store);
    }

    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn transfer_cards_supports_chapter_indexed_insertion_general_and_undo_redo() {
    let store = Store::open(":memory:").expect("open memory store");
    let mut deck = make_test_deck("Topology");
    deck.chapters = vec!["Ch1".into(), "Ch2".into()];
    let deck = store.create_deck(deck).unwrap();

    let c1 = store.create_card(make_test_card(&deck.id, "Ch1", "Q1", "A1")).unwrap();
    let c2 = store.create_card(make_test_card(&deck.id, "Ch1", "Q2", "A2")).unwrap();
    let c3 = store.create_card(make_test_card(&deck.id, "Ch2", "Q3", "A3")).unwrap();
    let c4 = store.create_card(make_test_card(&deck.id, "Ch2", "Q4", "A4")).unwrap();
    let c5 = store.create_card(make_test_card(&deck.id, "Ch2", "Q5", "A5")).unwrap();

    // 1. Move multiple cards from Ch1 into Ch2 at chapter index 1 (between Q3 and Q4).
    let moved = store
        .transfer_cards(&TransferCardsRequest {
            card_ids: vec![c1.id.clone(), c2.id.clone()],
            target_deck_id: deck.id.clone(),
            target_topic: Some("Ch2".into()),
            target_index: Some(1),
        })
        .unwrap();
    assert_eq!(moved, 2);

    let after_move = store.list_cards(Some(&deck.id)).unwrap();
    let ids: Vec<String> = after_move.iter().map(|c| c.id.clone()).collect();
    assert_eq!(ids, vec![c3.id.clone(), c1.id.clone(), c2.id.clone(), c4.id.clone(), c5.id.clone()]);
    assert!(after_move.iter().all(|c| c.topic == "Ch2"));

    // 2. Single undo restores original topics and order; redo reapplies.
    store.undo().unwrap();
    let after_undo = store.list_cards(Some(&deck.id)).unwrap();
    assert_eq!(
        after_undo.iter().map(|c| (c.id.clone(), c.topic.clone())).collect::<Vec<_>>(),
        vec![
            (c1.id.clone(), "Ch1".to_string()),
            (c2.id.clone(), "Ch1".to_string()),
            (c3.id.clone(), "Ch2".to_string()),
            (c4.id.clone(), "Ch2".to_string()),
            (c5.id.clone(), "Ch2".to_string()),
        ]
    );
    store.redo().unwrap();
    let after_redo = store.list_cards(Some(&deck.id)).unwrap();
    assert_eq!(
        after_redo.iter().map(|c| c.id.clone()).collect::<Vec<_>>(),
        vec![c3.id.clone(), c1.id.clone(), c2.id.clone(), c4.id.clone(), c5.id.clone()]
    );

    // 3. Mixed-chapter selection dropped into Ch2 at chapter index 4 (between Q4 and Q5):
    // Move c3 and c4 to index 5 (end of Ch2) while c1, c2, c5 are also in Ch2 -> tests moved_before adjustment.
    store.undo().unwrap(); // Back to [c1(Ch1), c2(Ch1), c3(Ch2), c4(Ch2), c5(Ch2)]
    // Move mixed selection [c1(Ch1), c3(Ch2)] into Ch2 at target_index 2 (before c5, after c4):
    // Pre-removal Ch2 is [c3(0), c4(1), c5(2)]. c3 is at index 0 < 2 -> moved_before = 1 -> adjusted_idx = 1.
    // Remaining Ch2 is [c4(0), c5(1)], inserting at 1 puts [c1, c3] between c4 and c5.
    store
        .transfer_cards(&TransferCardsRequest {
            card_ids: vec![c1.id.clone(), c3.id.clone()],
            target_deck_id: deck.id.clone(),
            target_topic: Some("Ch2".into()),
            target_index: Some(2),
        })
        .unwrap();
    let after_mixed = store.list_cards(Some(&deck.id)).unwrap();
    let ch2_ids: Vec<String> = after_mixed
        .iter()
        .filter(|c| c.topic == "Ch2")
        .map(|c| c.id.clone())
        .collect();
    assert_eq!(ch2_ids, vec![c4.id.clone(), c1.id.clone(), c3.id.clone(), c5.id.clone()]);

    // 4. Move cards to General (target_topic: Some("")) clears topic in SQLite, and undo restores.
    store
        .transfer_cards(&TransferCardsRequest {
            card_ids: vec![c1.id.clone(), c5.id.clone()],
            target_deck_id: deck.id.clone(),
            target_topic: Some(String::new()),
            target_index: None,
        })
        .unwrap();
    let after_general = store.list_cards(Some(&deck.id)).unwrap();
    assert_eq!(after_general.iter().find(|c| c.id == c1.id).unwrap().topic, "");
    assert_eq!(after_general.iter().find(|c| c.id == c5.id).unwrap().topic, "");

    store.undo().unwrap();
    let restored_from_general = store.list_cards(Some(&deck.id)).unwrap();
    assert_eq!(restored_from_general.iter().find(|c| c.id == c1.id).unwrap().topic, "Ch2");
    assert_eq!(restored_from_general.iter().find(|c| c.id == c5.id).unwrap().topic, "Ch2");
}
