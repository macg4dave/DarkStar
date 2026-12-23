//! YellowWire, a made-up file-sharing program for the computer in the game. It looks as such
//! programs did in 2002. It shares nothing, and every file in it is a joke. See README.md.
mod download;
mod line;
mod paint;
mod search;

use anyhow::{Context, Result};
use download::Download;
use fltk::{
    app,
    button::Button,
    draw,
    enums::{CallbackTrigger, FrameType},
    frame::Frame,
    input::Input,
    prelude::*,
    table::{TableContext, TableRow},
    window::Window,
};
use line::Line;
use paint::{BLUE, GREY, Place, ROW, TEXT, bar, cell, heading, label, list, logo};
use search::File;
use std::{
    cell::RefCell,
    path::{Path, PathBuf},
    rc::Rc,
};

const FILES: &str = include_str!("../files.txt");
/// Headings and widths of the two lists.
const FOUND: [(&str, i32); 4] = [
    ("Name", 440),
    ("Size", 80),
    ("Type", 70),
    ("Connection", 90),
];
const COMING: [(&str, i32); 5] = [
    ("Name", 290),
    ("Size", 80),
    ("Progress", 130),
    ("Speed", 80),
    ("Time left", 100),
];
/// What the people who share say they have.
const LINES: [&str; 5] = ["Modem", "Modem", "ISDN", "Cable", "T1 (honest)"];

#[derive(Default)]
struct State {
    files: Vec<File>,
    found: Vec<File>,
    coming: Vec<Download>,
    online: bool,
    /// None while demonstrating, as there is no line then.
    line: Option<Line>,
    /// Where arrived files go.
    desktop: Option<PathBuf>,
}

impl State {
    /// Searching while offline dials again, as the window says.
    fn search(&mut self, asked: &str) {
        if !self.online {
            self.line.as_mut().map(Line::dial);
        }
        self.found = match self.online {
            true => search::find(&self.files, asked)
                .into_iter()
                .cloned()
                .collect(),
            false => Vec::new(),
        };
    }

    fn fetch(&mut self, row: usize) {
        let Some(file) = self.found.get(row) else {
            return;
        };
        if self.coming.iter().all(|one| one.file != *file) {
            let seed = number(&file.name);
            self.coming.push(Download::new(file.clone(), seed));
        }
    }

    fn pass(&mut self, seconds: f64) {
        let busy = self.coming.iter().filter(|one| !one.done()).count();
        let sharing = self.online.then_some(busy);
        let mut carried = 0.0;
        for one in &mut self.coming {
            let (before, finished) = (one.got, one.done());
            one.pass(seconds, sharing);
            carried += (one.got - before) * 1024.0;
            let Some(folder) = self.desktop.as_ref().filter(|_| one.done() && !finished) else {
                continue;
            };
            if let Err(reason) = one.keep(folder) {
                eprintln!("YellowWire cannot keep a file: {reason:#}");
            }
        }
        if let Some(line) = &self.line {
            line.carry(carried);
        }
    }
}

fn main() -> Result<()> {
    let state = Rc::new(RefCell::new(State {
        files: search::read(FILES)?,
        line: (!demonstrating()).then(Line::open),
        desktop: std::env::var_os("HOME").map(|home| PathBuf::from(home).join("Desktop")),
        ..State::default()
    }));
    let app = app::App::default();
    let Parts {
        mut window,
        mut asked,
        mut go,
        count,
        mut found,
        mut fetch,
        mut coming,
        mut cancel,
        mut status,
    } = build();
    draw_lists(&state, &mut found, &mut coming);
    let look = searcher(state.clone(), asked.clone(), found.clone(), count);
    let mut again = look.clone();
    asked.set_callback(move |_| again());
    let mut again = look.clone();
    go.set_callback(move |_| again());

    let start = starter(state.clone(), found.clone(), coming.clone());
    let mut again = start.clone();
    fetch.set_callback(move |_| again());
    let mut again = start.clone();
    found.set_callback(move |_| {
        if app::event_clicks() {
            again();
        }
    });
    let (shared, mut rows) = (state.clone(), coming.clone());
    cancel.set_callback(move |_| cancel_chosen(&shared, &mut rows));

    let shared_line = state.clone();
    let mut tick = move |seconds: f64| {
        let mut state = state.borrow_mut();
        state.online = demonstrating() || line::online();
        state.pass(seconds);
        status.set_label(match state.online {
            true => "  Connected to the YellowWire network. Sharing 0 files.",
            false => "  Not connected. Search to dial the Internet again.",
        });
        coming.redraw();
    };
    tick(0.0);
    // It needs the Internet, so it dials when it opens.
    shared_line.borrow_mut().line.as_mut().map(Line::dial);
    if let Some((words, seconds)) = demonstration()? {
        let (mut look, mut start) = (look, start);
        asked.set_value(&words);
        look();
        for row in 0..found.rows().min(4) {
            found.select_row(row, fltk::table::TableRowSelectFlag::Select)?;
        }
        start();
        (0..seconds).for_each(|_| tick(1.0));
        if let Some(path) = std::env::args().nth(4) {
            app::wait_for(0.5)?;
            window.redraw();
            app::wait_for(0.5)?;
            let picture = draw::capture_window(&mut window)?;
            save(&picture, Path::new(&path))?;
            return Ok(());
        }
    }
    app::add_timeout3(1.0, move |handle| {
        tick(1.0);
        app::repeat_timeout3(1.0, handle);
    });
    app.run().context("the window closed badly")
}

/// What the window holds.
struct Parts {
    window: Window,
    asked: Input,
    go: Button,
    count: Frame,
    found: TableRow,
    fetch: Button,
    coming: TableRow,
    cancel: Button,
    status: Frame,
}

/// The look of the time, and the window on the screen.
fn build() -> Parts {
    let (r, g, b) = GREY.to_rgb();
    app::background(r, g, b);
    let (r, g, b) = BLUE.to_rgb();
    app::set_selection_color(r, g, b);
    app::set_font_size(TEXT);
    app::set_visible_focus(false);
    let mut window = Window::new(0, 0, 720, 520, "YellowWire");
    window.set_xclass("YellowWire");
    logo(&mut Frame::new(0, 0, 720, 44, ""));
    let mut asked = Input::new(74, 54, 450, 24, "Search for:");
    asked.set_trigger(CallbackTrigger::EnterKeyAlways);
    let go = Button::new(532, 54, 84, 24, "Search");
    let count = label(624, 54, 88, "");
    let found = list((8, 88, 704, 196), &FOUND);
    let fetch = Button::new(8, 290, 110, 26, "Download");
    label(8, 324, 200, "Downloads");
    let coming = list((8, 344, 704, 110), &COMING);
    let cancel = Button::new(8, 460, 110, 26, "Cancel");
    let mut status = label(0, 494, 720, "");
    status.set_frame(FrameType::ThinDownBox);
    window.resizable(&found);
    window.end();
    window.show();
    Parts {
        window,
        asked,
        go,
        count,
        found,
        fetch,
        coming,
        cancel,
        status,
    }
}

fn draw_lists(state: &Rc<RefCell<State>>, found: &mut TableRow, coming: &mut TableRow) {
    let shared = state.clone();
    found.draw_cell(move |list, context, row, column, x, y, w, h| {
        let at = (row, column, list.row_selected(row));
        found_cell(&shared.borrow(), context, at, (x, y, w, h));
    });
    let shared = state.clone();
    coming.draw_cell(move |list, context, row, column, x, y, w, h| {
        let at = (row, column, list.row_selected(row));
        coming_cell(&shared.borrow(), context, at, (x, y, w, h));
    });
}

/// Searches for what is asked and shows the results.
fn searcher(
    state: Rc<RefCell<State>>,
    asked: Input,
    mut found: TableRow,
    mut count: Frame,
) -> impl FnMut() + Clone {
    move || {
        let mut state = state.borrow_mut();
        state.search(&asked.value());
        let many = state.found.len();
        // A list draws itself when it changes, and that reads the state.
        drop(state);
        found.unset_selection();
        found.set_rows(many as i32);
        found.set_row_height_all(ROW);
        found.redraw();
        count.set_label(&match many {
            0 => "No results".to_owned(),
            1 => "1 result".to_owned(),
            _ => format!("{many} results"),
        });
    }
}

/// Starts downloading the chosen results.
fn starter(
    state: Rc<RefCell<State>>,
    mut found: TableRow,
    mut coming: TableRow,
) -> impl FnMut() + Clone {
    move || {
        let mut state = state.borrow_mut();
        for row in 0..found.rows() {
            if found.row_selected(row) {
                state.fetch(row as usize);
            }
        }
        let many = state.coming.len();
        drop(state);
        coming.set_rows(many as i32);
        coming.set_row_height_all(ROW);
        coming.redraw();
    }
}

/// One cell of the list of results. At holds the row, the column and whether the row is chosen.
fn found_cell(state: &State, context: TableContext, at: (i32, i32, bool), place: Place) {
    let (row, column, chosen) = at;
    match context {
        TableContext::ColHeader => heading(FOUND[column as usize].0, place),
        TableContext::Cell => {
            let Some(file) = state.found.get(row as usize) else {
                return;
            };
            let words = match column {
                0 => file.name.clone(),
                1 => size(f64::from(file.kb)),
                2 => kind(&file.name).to_owned(),
                _ => LINES[number(&file.name) as usize % LINES.len()].to_owned(),
            };
            cell(&words, place, column == 1, chosen);
        }
        _ => {}
    }
}

/// One cell of the list of downloads.
fn coming_cell(state: &State, context: TableContext, at: (i32, i32, bool), place: Place) {
    let (row, column, chosen) = at;
    match context {
        TableContext::ColHeader => heading(COMING[column as usize].0, place),
        TableContext::Cell => {
            let Some(one) = state.coming.get(row as usize) else {
                return;
            };
            let right = column == 1 || column == 3;
            let words = match column {
                0 => one.file.name.clone(),
                1 => size(f64::from(one.file.kb)),
                2 => return bar(one.percent(), place),
                3 if one.done() => "Complete".to_owned(),
                3 => format!("{:.1} KB/s", one.speed),
                _ => one.left(),
            };
            cell(&words, place, right, chosen);
        }
        _ => {}
    }
}

/// Drop the chosen downloads.
fn cancel_chosen(state: &RefCell<State>, rows: &mut TableRow) {
    let mut state = state.borrow_mut();
    let mut row = 0;
    state.coming.retain(|_| {
        row += 1;
        !rows.row_selected(row - 1)
    });
    let many = state.coming.len();
    // A list draws itself when it changes, and that reads the state.
    drop(state);
    rows.unset_selection();
    rows.set_rows(many as i32);
    rows.redraw();
}

/// yellowwire --show WORDS SECONDS [PICTURE.png] searches and downloads at once, to look at it during
/// development. The program in the game does not have it.
fn demonstration() -> Result<Option<(String, u32)>> {
    if !demonstrating() {
        return Ok(None);
    }
    let words = std::env::args().nth(2).context("no words")?;
    let seconds = std::env::args().nth(3).context("no seconds")?.parse()?;
    Ok(Some((words, seconds)))
}

fn demonstrating() -> bool {
    cfg!(debug_assertions) && std::env::args().nth(1).is_some_and(|word| word == "--show")
}

fn size(kb: f64) -> String {
    if kb < 1000.0 {
        return format!("{kb:.0} KB");
    }
    format!("{:.1} MB", kb / 1024.0)
}

/// What a file says it is. The last ending tells the truth, for those who look.
fn kind(name: &str) -> &'static str {
    match name.rsplit('.').next().map(str::to_lowercase).as_deref() {
        Some("mp3" | "wav" | "mid") => "Audio",
        Some("avi" | "mpg" | "rm") => "Video",
        Some("exe" | "scr" | "pif" | "bat" | "com" | "vbs") => "Program",
        Some("jpg") => "Picture",
        Some("zip") => "Archive",
        _ => "Document",
    }
}

/// The same number every time for the same name.
fn number(name: &str) -> u32 {
    name.bytes().fold(2_166_136_261, |sum, byte| {
        (sum ^ u32::from(byte)).wrapping_mul(16_777_619)
    })
}

fn save(picture: &fltk::image::RgbImage, path: &Path) -> Result<()> {
    let file = std::fs::File::create(path).with_context(|| path.display().to_string())?;
    let size = (picture.data_w() as u32, picture.data_h() as u32);
    let mut encoder = png::Encoder::new(std::io::BufWriter::new(file), size.0, size.1);
    encoder.set_color(png::ColorType::Rgb);
    encoder.write_header()?.write_image_data(
        &picture
            .convert(fltk::enums::ColorDepth::Rgb8)?
            .to_rgb_data(),
    )?;
    Ok(())
}
