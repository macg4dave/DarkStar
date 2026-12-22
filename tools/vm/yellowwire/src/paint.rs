//! How the window is drawn: a yellow stripe, grey bevels and plain lists.
use fltk::{
    draw,
    enums::{Align, Color, Font, FrameType},
    frame::Frame,
    prelude::*,
    table::{TableRow, TableRowSelectMode},
};

pub const GREY: Color = Color::from_rgb(212, 208, 200);
const YELLOW: Color = Color::from_rgb(255, 204, 0);
pub const BLUE: Color = Color::from_rgb(10, 36, 106);
const INK: Color = Color::from_rgb(40, 34, 10);
pub const TEXT: i32 = 12;
pub const ROW: i32 = 18;
/// Left, top, width and height.
pub type Place = (i32, i32, i32, i32);

pub fn label(x: i32, y: i32, w: i32, words: &str) -> Frame {
    let mut label = Frame::new(x, y, w, if x == 0 { 26 } else { 20 }, None);
    label.set_label(words);
    label.set_align(Align::Left | Align::Inside);
    label
}

pub fn list((x, y, w, h): Place, columns: &[(&str, i32)]) -> TableRow {
    let mut list = TableRow::new(x, y, w, h, "");
    list.set_type(TableRowSelectMode::Multi);
    // FLTK draws the border again with every changed row, so a filled one would hide the rest.
    list.set_frame(FrameType::DownFrame);
    list.set_color(Color::White);
    list.set_col_header(true);
    list.set_col_header_height(20);
    list.set_col_resize(true);
    list.set_cols(columns.len() as i32);
    for (i, (_, width)) in columns.iter().enumerate() {
        list.set_col_width(i as i32, *width);
    }
    list.set_rows(0);
    list.end();
    list
}

/// The name on a yellow stripe, with a bent piece of wire.
pub fn logo(frame: &mut Frame) {
    frame.draw(|frame| {
        let (x, y, w, h) = (frame.x(), frame.y(), frame.w(), frame.h());
        draw::draw_rect_fill(x, y, w, h, YELLOW);
        draw::set_draw_color(INK);
        draw::set_line_style(draw::LineStyle::Solid, 3);
        for (from, to) in [
            ((12, 30), (24, 14)),
            ((24, 14), (30, 30)),
            ((30, 30), (42, 14)),
        ] {
            draw::draw_line(x + from.0, y + from.1, x + to.0, y + to.1);
        }
        draw::set_line_style(draw::LineStyle::Solid, 0);
        draw::draw_pie(x + 8, y + 27, 8, 8, 0.0, 360.0);
        draw::draw_pie(x + 38, y + 10, 8, 8, 0.0, 360.0);
        draw::set_font(Font::HelveticaBoldItalic, 24);
        draw::draw_text2("YellowWire", x + 56, y, 200, h, Align::Left);
        draw::set_draw_color(Color::from_rgb(150, 120, 0));
        draw::draw_line(x, y + h - 1, x + w, y + h - 1);
    });
}

pub fn heading(words: &str, (x, y, w, h): Place) {
    draw::push_clip(x, y, w, h);
    draw::draw_box(FrameType::ThinUpBox, x, y, w, h, GREY);
    draw::set_draw_color(Color::Black);
    draw::set_font(Font::Helvetica, TEXT);
    draw::draw_text2(words, x + 5, y, w - 6, h, Align::Left);
    draw::pop_clip();
}

pub fn cell(words: &str, (x, y, w, h): Place, right: bool, chosen: bool) {
    draw::push_clip(x, y, w, h);
    let (back, front) = match chosen {
        true => (BLUE, Color::White),
        false => (Color::White, Color::Black),
    };
    draw::draw_rect_fill(x, y, w, h, back);
    draw::set_draw_color(front);
    draw::set_font(Font::Helvetica, TEXT);
    let side = if right { Align::Right } else { Align::Left };
    // FLTK reads @ as the start of a symbol.
    draw::draw_text2(&words.replace('@', "@@"), x + 5, y, w - 10, h, side);
    draw::pop_clip();
}

pub fn bar(percent: u32, (x, y, w, h): Place) {
    draw::push_clip(x, y, w, h);
    draw::draw_rect_fill(x, y, w, h, Color::White);
    draw::draw_box(FrameType::ThinDownBox, x + 3, y + 2, w - 6, h - 4, GREY);
    draw::draw_rect_fill(x + 4, y + 3, (w - 8) * percent as i32 / 100, h - 6, YELLOW);
    draw::set_draw_color(Color::Black);
    draw::set_font(Font::Helvetica, TEXT - 1);
    draw::draw_text2(&format!("{percent}%"), x, y, w, h, Align::Center);
    draw::pop_clip();
}
