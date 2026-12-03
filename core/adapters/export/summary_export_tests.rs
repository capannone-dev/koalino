//! Specifies how a meeting summary (Markdown) is exported as PDF, plain text, Word or Markdown
//! (#130), with or without the meeting's pictures (#219).

use std::{
    io::{Cursor, Read},
    path::Path,
};

use super::{
    pdf_fonts::PdfFontConfig,
    summary_export::{
        SummaryBlock, SummaryExportFormat, SummaryPicture, SummaryPictures, SummaryRun,
        parse_summary_blocks, render_summary, summary_file_name,
    },
    tests::page_texts,
};

/// A summary like the ones the models write: headings, bold labels, nested and numbered lists.
const SUMMARY: &str = "## Decisions\n\n\
- **Budget:** approved for Q4 & Q1\n\
- Hiring\n  - two engineers\n\n\
## Next steps\n\n\
1. Ada sends the plan\n\
2. Alan books the room\n\n\
Café meeting closed at 12:00. 项目测试\n";

/// The bundled fonts plus the CJK fixture fonts, nothing from the host.
fn fixture_font_config() -> PdfFontConfig {
    PdfFontConfig::bundled().with_fallback_directories(vec![
        Path::new(env!("CARGO_MANIFEST_DIR")).join("core/adapters/export/test_fonts"),
    ])
}

/// Renders the sample summary in `format`.
fn rendered(format: SummaryExportFormat) -> Vec<u8> {
    render_summary(format, "Weekly sync", SUMMARY, None, &fixture_font_config())
        .unwrap_or_else(|error| panic!("{format:?} export must render: {error}"))
}

/// Plain runs.
fn plain(text: &str) -> Vec<SummaryRun> {
    vec![SummaryRun::plain(text)]
}

/// Reads one part of a Word package.
fn docx_part(docx_bytes: &[u8], part_name: &str) -> String {
    let mut archive = zip::ZipArchive::new(Cursor::new(docx_bytes))
        .unwrap_or_else(|error| panic!("a .docx must be a zip archive: {error}"));
    let mut part = archive
        .by_name(part_name)
        .unwrap_or_else(|error| panic!("{part_name} must exist: {error}"));
    let mut text = String::new();
    part.read_to_string(&mut text)
        .unwrap_or_else(|error| panic!("{part_name} must be UTF-8: {error}"));
    text
}

#[test]
fn markdown_becomes_headings_paragraphs_and_list_items() {
    let blocks = parse_summary_blocks(SUMMARY);
    assert_eq!(
        blocks,
        vec![
            SummaryBlock::Heading {
                level: 2,
                runs: plain("Decisions")
            },
            SummaryBlock::ListItem {
                depth: 0,
                marker: String::from("•"),
                runs: vec![
                    SummaryRun::bold("Budget:"),
                    SummaryRun::plain(" approved for Q4 & Q1"),
                ],
            },
            SummaryBlock::ListItem {
                depth: 0,
                marker: String::from("•"),
                runs: plain("Hiring"),
            },
            SummaryBlock::ListItem {
                depth: 1,
                marker: String::from("•"),
                runs: plain("two engineers"),
            },
            SummaryBlock::Heading {
                level: 2,
                runs: plain("Next steps")
            },
            SummaryBlock::ListItem {
                depth: 0,
                marker: String::from("1."),
                runs: plain("Ada sends the plan"),
            },
            SummaryBlock::ListItem {
                depth: 0,
                marker: String::from("2."),
                runs: plain("Alan books the room"),
            },
            SummaryBlock::Paragraph {
                runs: plain("Café meeting closed at 12:00. 项目测试")
            },
        ]
    );
}

#[test]
fn loose_lists_tables_and_line_breaks_keep_their_words() {
    let blocks = parse_summary_blocks(
        "- first\n\n- second\n  continued\n\n| Who | What |\n| --- | --- |\n| Ada | plan |\n",
    );
    assert_eq!(
        blocks,
        vec![
            SummaryBlock::ListItem {
                depth: 0,
                marker: String::from("•"),
                runs: plain("first"),
            },
            SummaryBlock::ListItem {
                depth: 0,
                marker: String::from("•"),
                runs: plain("second continued"),
            },
            SummaryBlock::Paragraph {
                runs: vec![SummaryRun::bold("Who | What")]
            },
            SummaryBlock::Paragraph {
                runs: plain("Ada | plan")
            },
        ]
    );
}

#[test]
fn markdown_export_is_the_summary_under_the_meeting_title() {
    let markdown = String::from_utf8(rendered(SummaryExportFormat::Markdown))
        .unwrap_or_else(|error| panic!("Markdown must be UTF-8: {error}"));
    assert_eq!(markdown, format!("# Weekly sync\n\n{SUMMARY}"));
}

#[test]
fn text_export_drops_the_markup_and_keeps_the_structure() {
    let text = String::from_utf8(rendered(SummaryExportFormat::Text))
        .unwrap_or_else(|error| panic!("text must be UTF-8: {error}"));
    assert_eq!(
        text,
        "Weekly sync\n===========\n\n\
         Decisions\n---------\n\n\
         - Budget: approved for Q4 & Q1\n\
         - Hiring\n  - two engineers\n\n\
         Next steps\n----------\n\n\
         1. Ada sends the plan\n\
         2. Alan books the room\n\n\
         Café meeting closed at 12:00. 项目测试\n"
    );
}

#[test]
fn word_export_is_a_document_with_heading_styles_and_bold_runs() {
    let docx_bytes = rendered(SummaryExportFormat::Docx);
    let content_types = docx_part(&docx_bytes, "[Content_Types].xml");
    assert!(content_types.contains("wordprocessingml.document.main+xml"));
    assert!(docx_part(&docx_bytes, "_rels/.rels").contains("word/document.xml"));
    let styles = docx_part(&docx_bytes, "word/styles.xml");
    assert!(styles.contains(r#"w:styleId="Heading2""#));
    let document = docx_part(&docx_bytes, "word/document.xml");
    assert!(document.contains(r#"<w:pStyle w:val="Title"/>"#));
    assert!(document.contains("Weekly sync"));
    assert!(document.contains(r#"<w:pStyle w:val="Heading2"/>"#));
    assert!(document.contains("<w:b/>"), "the bold label stays bold");
    assert!(
        document.contains("approved for Q4 &amp; Q1"),
        "text is escaped"
    );
    assert!(document.contains("项目测试"));
    assert!(document.contains("2."), "numbered items keep their numbers");
}

#[test]
fn pdf_export_draws_title_headings_list_items_and_any_script() {
    let pdf_bytes = rendered(SummaryExportFormat::Pdf);
    let pdf_document = lopdf::Document::load_mem(&pdf_bytes)
        .unwrap_or_else(|error| panic!("the PDF must parse: {error}"));
    let text = page_texts(&pdf_document).concat();
    for expected in [
        "Weekly sync",
        "Decisions",
        "• Budget: approved for Q4 & Q1",
        "• two engineers",
        "1. Ada sends the plan",
        "Café meeting closed at 12:00. 项目测试",
    ] {
        assert!(text.contains(expected), "missing {expected:?} in {text:?}");
    }
}

#[test]
fn a_long_summary_continues_on_more_pages() {
    let long_summary = "- a point to discuss at length\n".repeat(200);
    let pdf_bytes = render_summary(
        SummaryExportFormat::Pdf,
        "Long",
        &long_summary,
        None,
        &PdfFontConfig::bundled(),
    )
    .unwrap_or_else(|error| panic!("PDF must render: {error}"));
    let pdf_document = lopdf::Document::load_mem(&pdf_bytes)
        .unwrap_or_else(|error| panic!("the PDF must parse: {error}"));
    assert!(pdf_document.get_pages().len() > 2);
}

#[test]
fn format_names_cover_what_people_ask_for() {
    for (name, format) in [
        ("pdf", SummaryExportFormat::Pdf),
        ("txt", SummaryExportFormat::Text),
        ("text", SummaryExportFormat::Text),
        ("docx", SummaryExportFormat::Docx),
        ("doc", SummaryExportFormat::Docx),
        ("word", SummaryExportFormat::Docx),
        ("md", SummaryExportFormat::Markdown),
        ("Markdown", SummaryExportFormat::Markdown),
    ] {
        assert_eq!(
            name.parse::<SummaryExportFormat>().ok(),
            Some(format),
            "{name}"
        );
    }
    assert!("rtf".parse::<SummaryExportFormat>().is_err());
    assert_eq!(SummaryExportFormat::Docx.file_extension(), "docx");
    assert_eq!(SummaryExportFormat::Text.file_extension(), "txt");
    assert_eq!(
        SummaryExportFormat::Docx.content_type(),
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    );
}

#[test]
fn the_file_is_named_after_the_meeting() {
    assert_eq!(
        summary_file_name("Sync: plans/Q4", SummaryExportFormat::Pdf, false),
        "Sync- plans-Q4 - summary.pdf"
    );
    assert_eq!(
        summary_file_name("  ", SummaryExportFormat::Markdown, false),
        "Meeting - summary.md"
    );
    assert_eq!(
        summary_file_name("Sync", SummaryExportFormat::Markdown, true),
        "Sync - summary.zip",
        "Markdown with pictures is a zip"
    );
    assert_eq!(
        summary_file_name("Sync", SummaryExportFormat::Pdf, true),
        "Sync - summary.pdf"
    );
}

/// A small PNG of `width` × `height` pixels, all one colour.
fn png_picture(width: u32, height: u32) -> Vec<u8> {
    let image = printpdf::image_crate::RgbImage::from_pixel(
        width,
        height,
        printpdf::image_crate::Rgb([200, 30, 30]),
    );
    let mut bytes = Cursor::new(Vec::new());
    printpdf::image_crate::DynamicImage::ImageRgb8(image)
        .write_to(&mut bytes, printpdf::image_crate::ImageOutputFormat::Png)
        .unwrap_or_else(|error| panic!("the fixture must encode: {error}"));
    bytes.into_inner()
}

/// Two pictures, the second of which is not an image any decoder reads.
fn two_pictures() -> SummaryPictures {
    SummaryPictures {
        heading: String::from("Immagini"),
        pictures: vec![
            SummaryPicture {
                name: String::from("lavagna 1.png"),
                bytes: png_picture(300, 150),
            },
            SummaryPicture {
                name: String::from("broken.jpg"),
                bytes: b"not a picture".to_vec(),
            },
        ],
    }
}

/// Renders the sample summary in `format` with `two_pictures`.
fn rendered_with_pictures(format: SummaryExportFormat) -> Vec<u8> {
    render_summary(
        format,
        "Weekly sync",
        SUMMARY,
        Some(&two_pictures()),
        &fixture_font_config(),
    )
    .unwrap_or_else(|error| panic!("{format:?} export with pictures must render: {error}"))
}

/// The names of a zip archive's entries.
fn zip_entry_names(zip_bytes: &[u8]) -> Vec<String> {
    let archive = zip::ZipArchive::new(Cursor::new(zip_bytes))
        .unwrap_or_else(|error| panic!("the export must be a zip archive: {error}"));
    archive.file_names().map(String::from).collect()
}

/// Reads one entry of a zip archive as bytes.
fn zip_entry(zip_bytes: &[u8], entry_name: &str) -> Vec<u8> {
    let mut archive = zip::ZipArchive::new(Cursor::new(zip_bytes))
        .unwrap_or_else(|error| panic!("the export must be a zip archive: {error}"));
    let mut entry = archive
        .by_name(entry_name)
        .unwrap_or_else(|error| panic!("{entry_name} must exist: {error}"));
    let mut bytes = Vec::new();
    entry
        .read_to_end(&mut bytes)
        .unwrap_or_else(|error| panic!("{entry_name} must read: {error}"));
    bytes
}

#[test]
fn markdown_with_pictures_is_a_zip_of_the_summary_and_an_images_folder() {
    let zip_bytes = rendered_with_pictures(SummaryExportFormat::Markdown);
    let mut names = zip_entry_names(&zip_bytes);
    names.sort();
    assert_eq!(
        names,
        vec![
            "Weekly sync - summary.md",
            "images/01-lavagna-1.png",
            "images/02-broken.jpg",
        ]
    );
    let markdown = String::from_utf8(zip_entry(&zip_bytes, "Weekly sync - summary.md"))
        .unwrap_or_else(|error| panic!("Markdown must be UTF-8: {error}"));
    assert_eq!(
        markdown,
        format!(
            "# Weekly sync\n\n{SUMMARY}\n## Immagini\n\n\
             ![lavagna 1.png](images/01-lavagna-1.png)\n\n\
             ![broken.jpg](images/02-broken.jpg)\n"
        )
    );
    assert_eq!(
        zip_entry(&zip_bytes, "images/01-lavagna-1.png"),
        png_picture(300, 150),
        "pictures are kept as they are"
    );
}

#[test]
fn word_with_pictures_embeds_each_readable_picture_with_its_name() {
    let docx_bytes = rendered_with_pictures(SummaryExportFormat::Docx);
    let names = zip_entry_names(&docx_bytes);
    assert!(
        names.iter().any(|name| name == "word/media/image1.png"),
        "{names:?}"
    );
    assert_eq!(
        names
            .iter()
            .filter(|name| name.starts_with("word/media/"))
            .count(),
        1,
        "an unreadable picture is not embedded"
    );
    assert!(docx_part(&docx_bytes, "[Content_Types].xml").contains(r#"Extension="png""#));
    let relationships = docx_part(&docx_bytes, "word/_rels/document.xml.rels");
    assert!(relationships.contains(r#"Target="media/image1.png""#));
    let document = docx_part(&docx_bytes, "word/document.xml");
    assert!(document.contains(r#"<w:pStyle w:val="Heading1"/>"#));
    assert!(document.contains("Immagini"));
    assert!(document.contains("<w:drawing>"));
    assert!(document.contains(r#"r:embed="rIdPicture1""#));
    // 300 × 150 pixels at 150 dpi: 2 × 1 inches, 914400 EMU per inch.
    assert!(document.contains(r#"<wp:extent cx="1828800" cy="914400"/>"#));
    assert!(document.contains("lavagna 1.png"));
    assert!(
        document.contains("broken.jpg"),
        "the unreadable one is named"
    );
}

#[test]
fn pdf_with_pictures_draws_them_after_the_summary_under_a_heading() {
    let pdf_bytes = rendered_with_pictures(SummaryExportFormat::Pdf);
    let pdf_document = lopdf::Document::load_mem(&pdf_bytes)
        .unwrap_or_else(|error| panic!("the PDF must parse: {error}"));
    let image_count = pdf_document
        .objects
        .values()
        .filter(|pdf_object| {
            matches!(pdf_object, lopdf::Object::Stream(stream)
                if stream.dict.get(b"Subtype").and_then(lopdf::Object::as_name).ok()
                    == Some(b"Image".as_slice()))
        })
        .count();
    assert_eq!(image_count, 1, "only the readable picture is drawn");
    let text = page_texts(&pdf_document).concat();
    for expected in [
        "Weekly sync",
        "Decisions",
        "Immagini",
        "lavagna 1.png",
        "broken.jpg",
    ] {
        assert!(text.contains(expected), "missing {expected:?} in {text:?}");
    }
    let summary_at = text.find("Decisions").unwrap_or(usize::MAX);
    let pictures_at = text.find("Immagini").unwrap_or(0);
    assert!(summary_at < pictures_at, "pictures come after the summary");
}

#[test]
fn plain_text_has_no_pictures_and_no_pictures_leave_the_export_unchanged() {
    assert_eq!(
        rendered_with_pictures(SummaryExportFormat::Text),
        rendered(SummaryExportFormat::Text)
    );
    let empty = SummaryPictures {
        heading: String::from("Pictures"),
        pictures: Vec::new(),
    };
    let markdown = render_summary(
        SummaryExportFormat::Markdown,
        "Weekly sync",
        SUMMARY,
        Some(&empty),
        &fixture_font_config(),
    )
    .unwrap_or_else(|error| panic!("{error}"));
    let names = zip_entry_names(&markdown);
    assert_eq!(
        names,
        vec!["Weekly sync - summary.md"],
        "the file stays a zip, as its name says, with no images folder"
    );
}

#[test]
fn markdown_with_pictures_is_sent_as_a_zip() {
    assert_eq!(
        SummaryExportFormat::Markdown.exported_extension(true),
        "zip"
    );
    assert_eq!(
        SummaryExportFormat::Markdown.exported_content_type(true),
        "application/zip"
    );
    assert_eq!(
        SummaryExportFormat::Markdown.exported_extension(false),
        "md"
    );
    assert_eq!(SummaryExportFormat::Docx.exported_extension(true), "docx");
    assert_eq!(
        SummaryExportFormat::Pdf.exported_content_type(true),
        "application/pdf"
    );
}
