//! The Grassroots App's own screens, as the standard UI package draws them
//! (programs/gce/ui/design/README.md): a phone with a bar at its foot, Home and
//! the tabs the person keeps (People, Contracts, Activities); Home a summary of
//! her world and what waits for her; a person's page and a contract's page
//! listing their activities; and an activity's page, the contract's own UI,
//! drawn by the host in a slot.  What waits for her comes first in every list.
//!
//! The value is the world the host reads from the super-app's program:
//!   {"kind": "shell", "me": "Alice",
//!    "people": [{"id", "name", "waiting"}],
//!    "contracts": [{"id", "name", "icon", "waiting", "line"}],
//!    "home": {"waiting"},
//!    "about": [lines]}   the About page, its first line its title
//! An activity is, as GSA stands, one installed contract (the gap of the
//! design's README).  The selection is where the person is: the pages from
//! her tab's start, joined by `/` (`people/person:bob/act:chess`).  The
//! settings are the UI style's lines: `TABS ARE People, Contracts.` keeps
//! those tabs (all three by default).
//!
//! Slots: the activity of contract `i` is slot `i`; the super-app's own
//! questions (adding someone, the store) are the slot after the contracts.
//! Picks: `invite:<contract>:<person>`, an invitation to the contract the
//! host asks the super-app's program to send.
use alloc::format;
use alloc::string::{String, ToString};
use alloc::vec::Vec;
use serde_json::{json, Value};

const BG: &str = "#eef0f3";
const SURF: &str = "#ffffff";
const SURF2: &str = "#f3f4f6";
const INK: &str = "#111418";
const MUT: &str = "#6b7280";
const LINE: &str = "#e5e7eb";
const ACC: &str = "#0f8a4a";
const RED: &str = "#ef4444";
const ON_ACC: &str = "#ffffff";

const HEAD: i64 = 64;
const BAR: i64 = 64;
const ROW: i64 = 72;

/// A place on the screen and what a tap there does: `sel:` a new selection,
/// `pick:` a value for the host.
pub struct Hit {
    x: i64,
    y: i64,
    w: i64,
    h: i64,
    does: String,
}

pub struct Shell {
    pub ops: Vec<Value>,
    pub hits: Vec<Hit>,
}

impl Shell {
    pub fn tap(&self, x: i64, y: i64) -> Option<&str> {
        self.hits.iter().rev().find(|h| x >= h.x && x < h.x + h.w && y >= h.y && y < h.y + h.h).map(|h| h.does.as_str())
    }
}

fn tabs_kept(settings: &str) -> Vec<String> {
    for line in settings.lines() {
        let l = line.trim().trim_end_matches('.');
        if let Some(rest) = l.strip_prefix("TABS ARE ") {
            return rest.split(',').map(|t| t.trim().to_lowercase()).filter(|t| !t.is_empty()).collect();
        }
    }
    ["people", "contracts", "activities"].iter().map(|t| t.to_string()).collect()
}

fn n(v: &Value) -> i64 {
    v.as_i64().unwrap_or(0)
}

fn s<'a>(v: &'a Value) -> &'a str {
    v.as_str().unwrap_or("")
}

/// The colour of a name, the same for the same name everywhere.
fn colour(id: &str) -> &'static str {
    const C: [&str; 8] = ["#e76f51", "#2a9d8f", "#6d597a", "#457b9d", "#d08c2f", "#5a8f29", "#b5476b", "#3d5a80"];
    let mut h: u32 = 7;
    for b in id.bytes() {
        h = h.wrapping_mul(31).wrapping_add(b as u32);
    }
    C[(h % 8) as usize]
}

fn initial(name: &str) -> String {
    name.chars().next().map(|c| c.to_uppercase().collect()).unwrap_or_default()
}

fn plural(k: i64, one: &str, many: &str) -> String {
    format!("{} {}", k, if k == 1 { one } else { many })
}

struct Draw {
    ops: Vec<Value>,
    hits: Vec<Hit>,
    w: i64,
}

impl Draw {
    fn rect(&mut self, x: i64, y: i64, w: i64, h: i64, fill: &str) {
        self.ops.push(json!({"op": "rect", "x": x, "y": y, "w": w, "h": h, "fill": fill}));
    }
    fn round(&mut self, x: i64, y: i64, w: i64, h: i64, r: i64, fill: &str) {
        self.ops.push(json!({"op": "rect", "x": x, "y": y, "w": w, "h": h, "r": r, "fill": fill}));
    }
    fn line(&mut self, x1: i64, y1: i64, x2: i64, y2: i64) {
        self.ops.push(json!({"op": "line", "x1": x1, "y1": y1, "x2": x2, "y2": y2, "stroke": LINE, "width": 1}));
    }
    fn circle(&mut self, x: i64, y: i64, r: i64, fill: &str) {
        self.ops.push(json!({"op": "circle", "x": x, "y": y, "r": r, "fill": fill}));
    }
    fn text(&mut self, x: i64, y: i64, size: i64, fill: &str, t: &str) {
        self.ops.push(json!({"op": "text", "x": x, "y": y, "size": size, "fill": fill, "text": t}));
    }
    fn left(&mut self, x: i64, y: i64, size: i64, fill: &str, t: &str) {
        self.ops.push(json!({"op": "text", "x": x, "y": y, "size": size, "fill": fill, "text": t, "align": "left"}));
    }
    fn bold(&mut self, x: i64, y: i64, size: i64, fill: &str, t: &str) {
        self.ops.push(json!({"op": "text", "x": x, "y": y, "size": size, "fill": fill, "text": t, "align": "left", "bold": 1}));
    }
    fn hit(&mut self, x: i64, y: i64, w: i64, h: i64, does: String) {
        self.hits.push(Hit { x, y, w, h, does });
    }
    /// Text over lines no wider than [width], its words kept whole; returns
    /// the y below it.
    fn para(&mut self, x: i64, mut y: i64, width: i64, size: i64, fill: &str, t: &str) -> i64 {
        let per = ((width * 20) / (size * 11)).max(8) as usize;
        let mut line = String::new();
        for word in t.split(' ') {
            if !line.is_empty() && line.chars().count() + 1 + word.chars().count() > per {
                self.left(x, y, size, fill, &line);
                y += size * 3 / 2;
                line.clear();
            }
            if !line.is_empty() {
                line.push(' ');
            }
            line.push_str(word);
        }
        if !line.is_empty() {
            self.left(x, y, size, fill, &line);
            y += size * 3 / 2;
        }
        y
    }
    fn avatar(&mut self, cx: i64, cy: i64, r: i64, name: &str, id: &str) {
        self.circle(cx, cy, r, colour(id));
        self.text(cx, cy, r, ON_ACC, &initial(name));
    }
    fn badge(&mut self, cx: i64, cy: i64, k: i64) {
        if k > 0 {
            self.circle(cx, cy, 11, ACC);
            self.text(cx, cy, 12, ON_ACC, &k.to_string());
        }
    }
    /// A row of a list: its mark, its title, its line, the count waiting.
    fn row(&mut self, y: i64, mark: Mark, title: &str, sub: &str, waiting: i64, does: String) -> i64 {
        let w = self.w;
        self.rect(0, y, w, ROW, SURF);
        match mark {
            Mark::Person(name, id) => self.avatar(40, y + ROW / 2, 22, name, id),
            Mark::Icon(icon, id) => {
                self.round(18, y + ROW / 2 - 22, 44, 44, 12, colour(id));
                self.text(40, y + ROW / 2, 22, ON_ACC, icon);
            }
            Mark::Plus => {
                self.circle(40, y + ROW / 2, 22, SURF2);
                self.text(40, y + ROW / 2, 26, ACC, "+");
            }
        }
        if sub.is_empty() {
            self.bold(76, y + ROW / 2, 16, INK, title);
        } else {
            self.bold(76, y + ROW / 2 - 11, 16, INK, title);
            self.left(76, y + ROW / 2 + 12, 13, if waiting > 0 { ACC } else { MUT }, sub);
        }
        self.badge(w - 30, y + ROW / 2, waiting);
        self.line(76, y + ROW, w, y + ROW);
        self.hit(0, y, w, ROW, does);
        y + ROW
    }
    fn section(&mut self, y: i64, t: &str) -> i64 {
        self.bold(16, y + 22, 13, MUT, &t.to_uppercase());
        y + 36
    }
}

enum Mark<'a> {
    Person(&'a str, &'a str),
    Icon(&'a str, &'a str),
    Plus,
}

fn tab_title(t: &str) -> &'static str {
    match t {
        "people" => "People",
        "contracts" => "Contracts",
        "activities" => "Activities",
        _ => "Home",
    }
}

fn tab_glyph(t: &str) -> &'static str {
    match t {
        "people" => "👥",
        "contracts" => "📄",
        "activities" => "💬",
        _ => "🏠",
    }
}

pub fn layout(world: &Value, sel: &str, settings: &str, w: i64, h: i64) -> Shell {
    let mut d = Draw { ops: Vec::new(), hits: Vec::new(), w };
    let kept = tabs_kept(settings);
    let mut stack: Vec<&str> = sel.split('/').filter(|p| !p.is_empty()).collect();
    if stack.is_empty() || !(stack[0] == "home" || kept.iter().any(|t| t == stack[0])) {
        stack = alloc::vec!["home"];
    }
    let tab = stack[0];
    let page = *stack.last().unwrap();
    let up = stack[..stack.len() - 1].join("/");
    let here = stack.join("/");
    let go = |p: &str| format!("sel:{}/{}", here, p);

    let people = world["people"].as_array().cloned().unwrap_or_default();
    let contracts = world["contracts"].as_array().cloned().unwrap_or_default();
    let me = s(&world["me"]);
    let home_waiting = n(&world["home"]["waiting"]);
    let waiting_all: i64 = contracts.iter().map(|c| n(&c["waiting"])).sum::<i64>() + home_waiting;
    // What waits first, then the rest, each in the order given.
    let mut order: Vec<usize> = (0..contracts.len()).collect();
    order.sort_by_key(|&i| if n(&contracts[i]["waiting"]) > 0 { 0 } else { 1 });

    d.rect(0, 0, w, h, BG);
    let body = HEAD;
    let foot = h - BAR;

    // The page.
    let contract_of = |id: &str| contracts.iter().position(|c| s(&c["id"]) == id);
    let mut y = body;
    let mut title = String::from(tab_title(tab));
    let mut subtitle = String::new();
    let mut mark: Option<(String, String, bool)> = None; // (glyph or name, id, is person)
    let slot = |d: &mut Draw, i: usize, y: i64| {
        d.ops.push(json!({"op": "slot", "index": i, "x": 0, "y": y, "w": w, "h": foot - y}));
    };
    if page == "home" {
        title = String::from(me);
        mark = Some((String::from(me), String::from(me), true));
        d.rect(0, y, w, 8, BG);
        y += 12;
        d.bold(16, y + 16, 22, INK, "Welcome to Grassroots");
        let summary = if people.is_empty() && contracts.is_empty() {
            String::from("Your app is ready. It works with the people you know, directly, with no server in the middle.")
        } else {
            format!(
                "You have {}, {} and {}. {}",
                plural(people.len() as i64, "person", "people"),
                plural(contracts.len() as i64, "contract", "contracts"),
                plural(contracts.len() as i64, "activity", "activities"),
                if waiting_all == 0 { String::from("Nothing waits for you.") } else if waiting_all == 1 { String::from("1 thing waits for you.") } else { format!("{} things wait for you.", waiting_all) }
            )
        };
        y = d.para(16, y + 44, w - 32, 15, MUT, &summary) + 4;
        if people.is_empty() {
            let bw = w - 32;
            d.round(16, y, bw, 48, 24, ACC);
            d.text(16 + bw / 2, y + 24, 16, ON_ACC, "Add someone");
            d.hit(16, y, bw, 48, go("add"));
            y += 60;
        }
        if waiting_all > 0 {
            y = d.section(y, "Waiting for you");
            if home_waiting > 0 {
                y = d.row(y, Mark::Plus, "Your Grassroots", &plural(home_waiting, "request", "requests"), home_waiting, go("add"));
            }
            for &i in order.iter().filter(|&&i| n(&contracts[i]["waiting"]) > 0) {
                let c = &contracts[i];
                y = d.row(y, Mark::Icon(s(&c["icon"]), s(&c["id"])), s(&c["name"]), s(&c["line"]), n(&c["waiting"]), go(&format!("act:{}", s(&c["id"]))));
            }
        }
        y = d.section(y + 8, "Your world");
        let stats = [("people", people.len() as i64, "people"), ("contracts", contracts.len() as i64, "contracts"), ("activities", contracts.len() as i64, "activities")];
        let sw = (w - 32 - 16) / 3;
        for (k, (t, count, label)) in stats.iter().enumerate() {
            let x = 16 + k as i64 * (sw + 8);
            d.round(x, y, sw, 64, 16, SURF2);
            d.bold(x + 12, y + 24, 22, INK, &count.to_string());
            d.left(x + 12, y + 48, 13, MUT, label);
            if kept.iter().any(|kt| kt == t) {
                d.hit(x, y, sw, 64, format!("sel:{}", t));
            }
        }
        y += 76;
        let _ = y;
    } else if page == "people" {
        let mut ps: Vec<&Value> = people.iter().collect();
        ps.sort_by_key(|p| if n(&p["waiting"]) > 0 { 0 } else { 1 });
        for p in ps {
            let name = s(&p["name"]);
            y = d.row(y, Mark::Person(name, s(&p["id"])), name, "", n(&p["waiting"]), go(&format!("person:{}", s(&p["id"]))));
        }
        d.row(y, Mark::Plus, "Add someone", "Show your code, or scan theirs", home_waiting, go("add"));
    } else if page == "contracts" || page == "activities" {
        for &i in &order {
            let c = &contracts[i];
            let sub = if page == "contracts" { String::from("1 activity") } else { String::from(s(&c["line"])) };
            let to = if page == "contracts" { format!("contract:{}", s(&c["id"])) } else { format!("act:{}", s(&c["id"])) };
            y = d.row(y, Mark::Icon(s(&c["icon"]), s(&c["id"])), s(&c["name"]), &sub, n(&c["waiting"]), go(&to));
        }
        if page == "contracts" {
            d.row(y, Mark::Plus, "Get more contracts", "From friends or the store", 0, go("store"));
        }
    } else if let Some(id) = page.strip_prefix("person:") {
        // As GSA stands, which activities are with whom is not known (the design's gap): the page offers to
        // start something with the person, an invitation to each contract, which the super-app's program sends.
        let p = people.iter().find(|p| s(&p["id"]) == id);
        let name = p.map(|p| s(&p["name"])).unwrap_or(id);
        title = String::from(name);
        mark = Some((String::from(name), String::from(id), true));
        y = d.section(y + 4, "Start something");
        for &i in &order {
            let c = &contracts[i];
            y = d.row(y, Mark::Icon(s(&c["icon"]), s(&c["id"])), s(&c["name"]), &format!("Invite {}", name), 0,
                      format!("pick:invite:{}:{}", s(&c["id"]), id));
        }
        let _ = y;
    } else if let Some(id) = page.strip_prefix("contract:") {
        if let Some(i) = contract_of(id) {
            let c = &contracts[i];
            title = String::from(s(&c["name"]));
            subtitle = String::from("contract");
            mark = Some((String::from(s(&c["icon"])), String::from(id), false));
            y = d.section(y + 4, "Activities");
            d.row(y, Mark::Icon(s(&c["icon"]), id), s(&c["name"]), s(&c["line"]), n(&c["waiting"]), go(&format!("act:{}", id)));
        }
    } else if let Some(id) = page.strip_prefix("act:") {
        if let Some(i) = contract_of(id) {
            let c = &contracts[i];
            title = String::from(s(&c["name"]));
            subtitle = String::from(s(&c["line"]));
            mark = Some((String::from(s(&c["icon"])), String::from(id), false));
            slot(&mut d, i, body);
        }
    } else if page == "about" {
        // The app's About page, its lines as the host gives them: the first its title, a line with no full stop
        // a heading, every other a paragraph.
        let lines: Vec<&str> = world["about"].as_array().map(|a| a.iter().map(s).collect()).unwrap_or_default();
        title = String::from(lines.first().copied().unwrap_or("About"));
        y += 8;
        for l in lines.iter().skip(1) {
            if l.trim().is_empty() {
                continue;
            }
            if l.trim_end().ends_with('.') {
                y = d.para(16, y + 4, w - 32, 14, INK, l) + 6;
            } else {
                y = d.section(y, l);
            }
        }
    } else if page == "add" || page == "store" {
        title = String::from(if page == "add" { "Add someone" } else { "Get more contracts" });
        slot(&mut d, contracts.len(), body);
    }

    // The head: on a tab's start, a big title; deeper, a back arrow and what the
    // page is about.
    d.rect(0, 0, w, HEAD, SURF);
    let deeper = stack.len() > 1;
    let mut x = 16;
    if deeper {
        d.text(26, HEAD / 2, 26, INK, "‹");
        d.hit(0, 0, 52, HEAD, format!("sel:{}", up));
        x = 52;
    } else {
        d.line(0, HEAD, w, HEAD);
    }
    if let Some((g, id, person)) = &mark {
        if *person {
            d.avatar(x + 20, HEAD / 2, 19, g, id);
        } else {
            d.round(x, HEAD / 2 - 19, 38, 38, 10, colour(id));
            d.text(x + 19, HEAD / 2, 20, ON_ACC, g);
        }
        x += 50;
    }
    if subtitle.is_empty() {
        d.bold(x, HEAD / 2, if deeper { 19 } else { 24 }, INK, &title);
    } else {
        d.bold(x, HEAD / 2 - 9, 18, INK, &title);
        d.left(x, HEAD / 2 + 13, 13, MUT, &subtitle);
    }
    if deeper {
        d.line(0, HEAD, w, HEAD);
    }
    // On Home, what this app is: its About page.
    if page == "home" && world["about"].is_array() {
        d.circle(w - 30, HEAD / 2, 14, SURF2);
        d.text(w - 30, HEAD / 2, 16, MUT, "i");
        d.hit(w - 52, 0, 52, HEAD, go("about"));
    }

    // The bar at the foot: Home and the tabs kept, the one she is on marked,
    // a dot where something waits.
    d.rect(0, foot, w, BAR, SURF);
    d.line(0, foot, w, foot);
    let all: Vec<&str> = core::iter::once("home").chain(kept.iter().map(|t| t.as_str())).collect();
    let tw = w / all.len() as i64;
    for (k, t) in all.iter().enumerate() {
        let x = k as i64 * tw;
        let on = *t == tab;
        d.text(x + tw / 2, foot + 22, 20, INK, tab_glyph(t));
        d.text(x + tw / 2, foot + 46, 12, if on { ACC } else { MUT }, tab_title(t));
        if *t != "home" && waiting_all > 0 && (*t == "activities" || *t == "contracts") {
            d.circle(x + tw / 2 + 14, foot + 12, 5, RED);
        }
        d.hit(x, foot, tw, BAR, format!("sel:{}", t));
    }
    Shell { ops: d.ops, hits: d.hits }
}
