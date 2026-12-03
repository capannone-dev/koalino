//! Specifies exporting a stored meeting summary as a file (#130), with its pictures (#219).

use std::sync::Arc;

use std::io::{Cursor, Read};

use chrono::{Duration, Utc};
use uuid::Uuid;

use super::{
    meeting_summaries::store_summary,
    summary_export_commands::{
        SummaryExportFailure, SummaryExportOptions, export_summary, export_summary_to_file,
    },
};
use crate::{
    adapters::{
        export::{pdf_fonts::PdfFontConfig, summary_export::SummaryExportFormat},
        storage::sqlite_adapter::SqliteNoteRepository,
    },
    application::{
        crypto::voice_encryptor::ephemeral_cipher, meeting_crdt::MeetingCrdtService,
        meeting_document::AutomergeMeetingDocumentCodec,
    },
    domain::{
        llm::MeetingSummary,
        models::{Attachment, MeetingId, MeetingTitle},
    },
    ports::storage::AttachmentRepository,
};

fn repository() -> SqliteNoteRepository {
    SqliteNoteRepository::open_in_memory(ephemeral_cipher())
        .and_then(|repository| {
            repository.with_document_codec(Arc::new(AutomergeMeetingDocumentCodec))
        })
        .unwrap_or_else(|error| panic!("repository must open: {error}"))
}

/// A meeting titled `Budget review`, with a summary when `summary` is given.
fn meeting(repository: &SqliteNoteRepository, summary: Option<&str>) -> MeetingId {
    let meeting_id = MeetingId::new("m-1");
    let title = MeetingTitle::parse("Budget review").unwrap_or_else(|e| panic!("{e}"));
    MeetingCrdtService::new(repository)
        .create_titled_meeting(&meeting_id, &title)
        .unwrap_or_else(|e| panic!("{e}"));
    if let Some(text) = summary {
        let summary = MeetingSummary {
            text: String::from(text),
            connection_label: String::from("Claude Code"),
            model: String::from("test"),
            created_at: Utc::now(),
            prompt: String::new(),
            edited: false,
            truncated: false,
        };
        store_summary(repository, &meeting_id, &summary).unwrap_or_else(|e| panic!("{e}"));
    }
    meeting_id
}

#[test]
fn a_stored_summary_exports_under_the_meeting_title() {
    let repository = repository();
    let meeting_id = meeting(
        &repository,
        Some("## Decisions\n\n- **Budget:** approved\n"),
    );
    let exported = export_summary(
        &repository,
        &meeting_id,
        SummaryExportFormat::Text,
        &SummaryExportOptions::default(),
        &PdfFontConfig::bundled(),
    )
    .unwrap_or_else(|error| panic!("export must succeed: {error}"));
    assert_eq!(exported.file_name, "Budget review - summary.txt");
    assert_eq!(
        String::from_utf8_lossy(&exported.bytes),
        "Budget review\n=============\n\nDecisions\n---------\n\n- Budget: approved\n"
    );
}

#[test]
fn a_meeting_without_a_summary_or_an_unknown_meeting_is_said_so() {
    let repository = repository();
    let meeting_id = meeting(&repository, None);
    let fonts = PdfFontConfig::bundled();
    assert!(matches!(
        export_summary(
            &repository,
            &meeting_id,
            SummaryExportFormat::Pdf,
            &SummaryExportOptions::default(),
            &fonts
        ),
        Err(SummaryExportFailure::NoSummary)
    ));
    assert!(matches!(
        export_summary(
            &repository,
            &MeetingId::new("missing"),
            SummaryExportFormat::Pdf,
            &SummaryExportOptions::default(),
            &fonts
        ),
        Err(SummaryExportFailure::MeetingNotFound)
    ));
    assert_eq!(SummaryExportFailure::NoSummary.code(), "no_summary");
    assert_eq!(
        SummaryExportFailure::MeetingNotFound.code(),
        "meeting_not_found"
    );
}

#[test]
fn the_app_saves_the_export_where_the_owner_chose() {
    let repository = repository();
    let meeting_id = meeting(&repository, Some("Short summary."));
    let folder = std::env::temp_dir().join(format!("summary-export-{}", uuid::Uuid::new_v4()));
    let chosen = folder.join("chosen name.docx");
    let saved = export_summary_to_file(
        &repository,
        &meeting_id,
        SummaryExportFormat::Docx,
        &SummaryExportOptions::default(),
        &chosen,
        &PdfFontConfig::bundled(),
    )
    .unwrap_or_else(|error| panic!("export must succeed: {error}"));
    assert_eq!(saved, chosen);
    let bytes = std::fs::read(&chosen).unwrap_or_else(|e| panic!("{e}"));
    assert!(bytes.starts_with(b"PK"), "a .docx is a zip archive");
    let _ = std::fs::remove_dir_all(&folder);
}

/// Attaches a file with `bytes` to the meeting, taken `minutes_ago` minutes ago.
fn attach(
    repository: &SqliteNoteRepository,
    meeting_id: &MeetingId,
    folder: &std::path::Path,
    (file_name, mime_type, bytes): (&str, &str, &[u8]),
    minutes_ago: i64,
) {
    let path = folder.join(file_name);
    std::fs::write(&path, bytes).unwrap_or_else(|e| panic!("{e}"));
    repository
        .save_attachment(&Attachment::new(
            Uuid::new_v4(),
            Some(meeting_id.clone()),
            path.display().to_string(),
            mime_type,
            Utc::now() - Duration::minutes(minutes_ago),
            "device",
        ))
        .unwrap_or_else(|e| panic!("{e}"));
}

#[test]
fn pictures_are_the_meetings_images_oldest_first() {
    let repository = repository();
    let meeting_id = meeting(&repository, Some("Short summary.\n"));
    let folder = std::env::temp_dir().join(format!("summary-pictures-{}", Uuid::new_v4()));
    std::fs::create_dir_all(&folder).unwrap_or_else(|e| panic!("{e}"));
    attach(
        &repository,
        &meeting_id,
        &folder,
        ("slide.png", "image/png", b"second"),
        5,
    );
    attach(
        &repository,
        &meeting_id,
        &folder,
        ("board.jpg", "image/jpeg", b"first"),
        30,
    );
    attach(
        &repository,
        &meeting_id,
        &folder,
        ("deck.pdf", "application/pdf", b"%PDF"),
        20,
    );

    let exported = export_summary(
        &repository,
        &meeting_id,
        SummaryExportFormat::Markdown,
        &SummaryExportOptions {
            include_pictures: true,
            pictures_heading: Some(String::from("Immagini")),
        },
        &PdfFontConfig::bundled(),
    )
    .unwrap_or_else(|error| panic!("export must succeed: {error}"));

    assert_eq!(exported.file_name, "Budget review - summary.zip");
    let mut archive = zip::ZipArchive::new(Cursor::new(exported.bytes))
        .unwrap_or_else(|error| panic!("a zip: {error}"));
    let mut markdown = String::new();
    archive
        .by_name("Budget review - summary.md")
        .unwrap_or_else(|error| panic!("{error}"))
        .read_to_string(&mut markdown)
        .unwrap_or_else(|error| panic!("{error}"));
    assert!(
        markdown.ends_with(
            "## Immagini\n\n![board.jpg](images/01-board.jpg)\n\n\
             ![slide.png](images/02-slide.png)\n"
        ),
        "{markdown}"
    );
    let mut first = Vec::new();
    archive
        .by_name("images/01-board.jpg")
        .unwrap_or_else(|error| panic!("{error}"))
        .read_to_end(&mut first)
        .unwrap_or_else(|error| panic!("{error}"));
    assert_eq!(first, b"first");
    assert!(
        archive.file_names().all(|name| !name.contains("deck")),
        "only pictures are included"
    );
    let _ = std::fs::remove_dir_all(&folder);
}

#[test]
fn without_the_option_markdown_stays_one_file() {
    let repository = repository();
    let meeting_id = meeting(&repository, Some("Short summary.\n"));
    let folder = std::env::temp_dir().join(format!("summary-pictures-{}", Uuid::new_v4()));
    std::fs::create_dir_all(&folder).unwrap_or_else(|e| panic!("{e}"));
    attach(
        &repository,
        &meeting_id,
        &folder,
        ("board.png", "image/png", b"x"),
        1,
    );
    let exported = export_summary(
        &repository,
        &meeting_id,
        SummaryExportFormat::Markdown,
        &SummaryExportOptions::default(),
        &PdfFontConfig::bundled(),
    )
    .unwrap_or_else(|error| panic!("export must succeed: {error}"));
    assert_eq!(exported.file_name, "Budget review - summary.md");
    assert_eq!(
        String::from_utf8_lossy(&exported.bytes),
        "# Budget review\n\nShort summary.\n"
    );
    let _ = std::fs::remove_dir_all(&folder);
}
