//! A UI package for chess: it draws a position of the chess logic package
//! as a board and picks a move with two taps, the piece and its square.
//!
//! A position is the text Chess-functions.glp prints (programs/gce/chess):
//! `pos([c0, ..., c63], Side, cas(..), EnPassant, HalfMoves, Keys, Plies)`,
//! square 0 = a1 and 63 = h8, a cell 0 or colour*10 + kind (colour 1 white,
//! 2 black; kind 1 pawn .. 6 king).  A move is `mv(From, To, Promotion)`.
//! The view does not judge legality: the contract does, by the logic package.
#![no_std]

use gpm_rt::{text, Out};

struct Pos {
    cells: [i64; 64],
    side: i64,
}

fn ints(s: &str, out: &mut [i64], max: usize) -> usize {
    let b = s.as_bytes();
    let (mut i, mut n) = (0, 0);
    while i < b.len() && n < max {
        let neg = b[i] == b'-';
        let j = if neg { i + 1 } else { i };
        if j < b.len() && b[j].is_ascii_digit() {
            let mut v = 0i64;
            let mut k = j;
            while k < b.len() && b[k].is_ascii_digit() {
                v = v * 10 + (b[k] - b'0') as i64;
                k += 1;
            }
            out[n] = if neg { -v } else { v };
            n += 1;
            i = k;
        } else {
            i += 1;
        }
    }
    n
}

/// The position, or none if the text is not one.
fn parse(s: &str) -> Option<Pos> {
    if !s.starts_with("pos([") {
        return None;
    }
    let close = s.find(']')?;
    let mut cells = [0i64; 64];
    if ints(&s[5..close], &mut cells, 64) != 64 {
        return None;
    }
    let mut side = [0i64; 1];
    if ints(&s[close + 1..], &mut side, 1) != 1 {
        return None;
    }
    Some(Pos { cells, side: side[0] })
}

const LIGHT: &str = "#f0d9b5";
const DARK: &str = "#b58863";
const MARK: &str = "#f6f669";
const INK: &str = "#000000";

/// The filled glyph of a piece's kind; white pieces are drawn white with a
/// black outline, so that both colors read on both squares in any font.
fn glyph(cell: i64) -> &'static str {
    match cell % 10 {
        1 => "♟", 2 => "♞", 3 => "♝", 4 => "♜", 5 => "♛", 6 => "♚",
        _ => "",
    }
}

const PAPER: &str = "#ffffff";

fn selected(sel: &str) -> i64 {
    let mut v = [-1i64; 1];
    if ints(sel, &mut v, 1) == 1 { v[0] } else { -1 }
}

fn side_of(p: &Pos) -> i64 {
    // White moves first and on cell 1; the side is printed as 1 or 2.
    p.side
}

fn rect(o: &mut Out, x: i64, y: i64, w: i64, h: i64, fill: &str) {
    o.push("{\"op\":\"rect\",\"x\":");
    o.int(x);
    o.push(",\"y\":");
    o.int(y);
    o.push(",\"w\":");
    o.int(w);
    o.push(",\"h\":");
    o.int(h);
    o.push(",\"fill\":\"");
    o.push(fill);
    o.push("\"}");
}

fn label(o: &mut Out, x: i64, y: i64, size: i64, t: &str) {
    label_in(o, x, y, size, INK, t)
}

fn label_in(o: &mut Out, x: i64, y: i64, size: i64, fill: &str, t: &str) {
    o.push("{\"op\":\"text\",\"x\":");
    o.int(x);
    o.push(",\"y\":");
    o.int(y);
    o.push(",\"size\":");
    o.int(size);
    o.push(",\"fill\":\"");
    o.push(fill);
    o.push("\",\"text\":\"");
    o.push(t);
    o.push("\"}");
}

/// The board, white at the bottom, the selected square marked.
#[no_mangle]
pub extern "C" fn ui_draw(vp: i32, vl: i32, sp: i32, sl: i32, _cp: i32, _cl: i32, w: i32, h: i32) -> i64 {
    let mut o = Out::new(16384);
    o.push("[");
    let size = (w.min(h) as i64 / 8).max(1);
    match parse(text(vp, vl)) {
        None => label(&mut o, w as i64 / 2, h as i64 / 2, 16, "not a position"),
        Some(p) => {
            let sel = selected(text(sp, sl));
            let mut first = true;
            for sq in 0..64i64 {
                let (file, rank) = (sq % 8, sq / 8);
                let (x, y) = (file * size, (7 - rank) * size);
                if !first {
                    o.push(",");
                }
                first = false;
                let fill = if sq == sel { MARK } else if (file + rank) % 2 == 0 { DARK } else { LIGHT };
                rect(&mut o, x, y, size, size, fill);
                let cell = p.cells[sq as usize];
                let g = glyph(cell);
                if !g.is_empty() {
                    let (cx, cy, fs) = (x + size / 2, y + size / 2, size * 3 / 4);
                    if cell / 10 == 1 {
                        let d = (size / 40).max(1);
                        for (dx, dy) in [(-d, 0), (d, 0), (0, -d), (0, d)] {
                            o.push(",");
                            label(&mut o, cx + dx, cy + dy, fs, g);
                        }
                        o.push(",");
                        label_in(&mut o, cx, cy, fs, PAPER, g);
                    } else {
                        o.push(",");
                        label(&mut o, cx, cy, fs, g);
                    }
                }
            }
        }
    }
    o.push("]");
    o.give()
}

/// A tap: on a piece of the side to move, select it; on another square,
/// with a piece selected, pick the move; on the selected piece, clear.
#[no_mangle]
pub extern "C" fn ui_tap(vp: i32, vl: i32, sp: i32, sl: i32, _cp: i32, _cl: i32, w: i32, h: i32, x: i32, y: i32) -> i64 {
    let mut o = Out::new(64);
    let p = match parse(text(vp, vl)) {
        Some(p) => p,
        None => return o.give(),
    };
    let size = (w.min(h) as i64 / 8).max(1);
    let (file, row) = (x as i64 / size, y as i64 / size);
    if x < 0 || y < 0 || file > 7 || row > 7 {
        return o.give();
    }
    let sq = (7 - row) * 8 + file;
    let own = p.cells[sq as usize] / 10 == side_of(&p);
    let sel = selected(text(sp, sl));
    if sel < 0 || own {
        if sq == sel {
            o.push("sel:");
        } else if own {
            o.push("sel:");
            o.int(sq);
        }
        return o.give();
    }
    let piece = p.cells[sel as usize];
    let last_rank = if side_of(&p) == 1 { 7 } else { 0 };
    let promo = if piece % 10 == 1 && sq / 8 == last_rank { 5 } else { 0 };
    o.push("pick:mv(");
    o.int(sel);
    o.push(", ");
    o.int(sq);
    o.push(", ");
    o.int(promo);
    o.push(")");
    o.give()
}
