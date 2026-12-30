import Foundation

/// The pictures a class can have. The server keeps the short name, so what draws it can change.
struct ClassIcon: Identifiable, Hashable {
    let id: String, symbol: String, name: String
    /// Beginnings of words that suggest it. One ending in a period has to be the whole word.
    let words: [String]

    static let groups: [(name: String, icons: [ClassIcon])] = [
        ("Science", [
            .init("flask", "flask.fill", "Flask", "chem orgo ochem"), .init("atom", "atom", "Atom", "physics phys. phscs. quantum nuclear"), .init("microbe", "microbe.fill", "Microbe", "microbio mmbio virol immun"),
            .init("leaf", "leaf.fill", "Leaf", "bio biol ecolog botan plant environ sustain"), .init("paw", "pawprint.fill", "Paw print", "zoo animal veterin"), .init("brain", "brain.head.profile.fill", "Brain", "psych neuro cognit"),
            .init("stethoscope", "stethoscope", "Stethoscope", "nurs medic anatom physiol clinic health"), .init("pills", "pills.fill", "Pills", "pharm"), .init("fossil", "fossil.shell.fill", "Fossil", "geolog paleo evolution"),
            .init("mountain", "mountain.2.fill", "Mountain", "earth outdoor"), .init("weather", "cloud.sun.fill", "Weather", "meteor climat weather atmosph"), .init("stars", "moon.stars.fill", "Night sky", "astro space cosmo"),
        ]),
        ("Math and technology", [
            .init("function", "function", "Function", "math calc algebra precalc differential"), .init("sum", "sum", "Sum", "discrete analysis number"), .init("angle", "angle", "Angle", "geometr trig"),
            .init("chart", "chart.bar.fill", "Bar chart", "stat. stats. statist data probab"), .init("laptop", "laptopcomputer", "Laptop", "comput informat cyber"), .init("code", "chevron.left.forwardslash.chevron.right", "Code", "program software cs. web coding develop"),
            .init("chip", "cpu.fill", "Chip", "electric circuit ece. digital"), .init("network", "network", "Network", "network systems"), .init("gears", "gearshape.2.fill", "Gears", "engineer mechan robot"),
            .init("tools", "wrench.and.screwdriver.fill", "Tools", "shop manufactur construct"), .init("drafting", "pencil.and.ruler.fill", "Pencil and ruler", "design architect draft"), .init("cube", "cube.fill", "Cube", "material model"),
        ]),
        ("People and society", [
            .init("columns", "building.columns.fill", "Columns", "histor civiliz politic govern classic poli. hist."), .init("scroll", "scroll.fill", "Scroll", "ancient constitution heritage"), .init("globe", "globe.americas.fill", "Globe", "geograph world global internat"),
            .init("scales", "scalemass.fill", "Scales", "law. legal justice ethic crimin"), .init("people", "person.3.fill", "People", "sociol anthrop social family"), .init("teaching", "graduationcap.fill", "Graduation cap", "educat teach seminar college student"),
            .init("briefcase", "briefcase.fill", "Briefcase", "business manage career leader entrepren"), .init("money", "banknote.fill", "Money", "financ account tax"), .init("trend", "chart.line.uptrend.xyaxis", "Trend line", "econ macro micro invest market"),
            .init("megaphone", "megaphone.fill", "Megaphone", "advertis public relations"), .init("idea", "lightbulb.fill", "Light bulb", "philos logic innovat think"), .init("hands", "hands.and.sparkles.fill", "Hands", "relig theolog bible scriptur book-of-mormon rel."),
        ]),
        ("Language and arts", [
            .init("pencil", "pencil.line", "Pencil", "writ wrtg. composition essay"), .init("book", "book.fill", "Open book", "english literat reading engl."), .init("books", "books.vertical.fill", "Books", "library research humanit"),
            .init("letters", "character.book.closed.fill", "Dictionary", "spanish french german latin greek chinese japanese korean russian arabic italian portuguese linguist language"), .init("talk", "bubble.left.and.bubble.right.fill", "Speech bubbles", "speech communic comms. debate"), .init("masks", "theatermasks.fill", "Theater masks", "theat drama acting"),
            .init("palette", "paintpalette.fill", "Paint palette", "art. arts. paint draw ceramic"), .init("camera", "camera.fill", "Camera", "photo"), .init("film", "film.fill", "Film", "film media cinema tma."),
            .init("music", "music.note", "Music note", "music choir song band orchestr"), .init("piano", "pianokeys", "Piano", "piano"), .init("guitar", "guitars.fill", "Guitar", "guitar"),
        ]),
        ("Everything else", [
            .init("run", "figure.run", "Runner", "exercise fitness running kinesi pe. wellness"), .init("weights", "dumbbell.fill", "Dumbbell", "weight strength"), .init("ball", "basketball.fill", "Basketball", "basketball sport"),
            .init("food", "fork.knife", "Fork and knife", "nutrit food culin cook diet"), .init("plane", "airplane", "Airplane", "aviat aero flight travel"), .init("water", "drop.fill", "Water drop", "water ocean marine swim"),
            .init("tree", "tree.fill", "Tree", "forest landscap"), .init("heart", "heart.fill", "Heart", "relationship marriage"), .init("puzzle", "puzzlepiece.fill", "Puzzle piece", "special elective"),
            .init("star", "star.fill", "Star", ""), .init("flag", "flag.fill", "Flag", "american rotc militar"), .init("closed", "text.book.closed.fill", "Textbook", ""),
        ]),
    ]
    static let all = groups.flatMap(\.icons)

    private init(_ id: String, _ symbol: String, _ name: String, _ words: String) { self.id = id; self.symbol = symbol; self.name = name; self.words = words.split(separator: " ").map(String.init) }

    /// The one chosen for a class, or else the best guess from its name, code and nicknames.
    static func of(_ k: ClassInfo) -> ClassIcon { all.first { $0.id == k.icon } ?? guess(name: k.name, code: k.class_number, nicknames: k.nicknames) }

    static func guess(name: String, code: String? = nil, nicknames: String? = nil) -> ClassIcon {
        func split(_ s: String?) -> [String] { (s ?? "").lowercased().folding(options: .diacriticInsensitive, locale: nil).split { !$0.isLetter }.map(String.init) }
        // The longest match wins, so "microbiology" isn't economics' "micro". The name counts before the code.
        for part in [split(name), split(code), split(nicknames)] {
            var best: (ClassIcon, Int)?
            for i in all { for w in i.words {
                let whole = w.hasSuffix("."), stem = whole ? String(w.dropLast()) : w
                if part.contains(where: { whole ? $0 == stem : $0.hasPrefix(stem) }), stem.count > best?.1 ?? 0 { best = (i, stem.count) }
            } }
            if let best { return best.0 }
        }
        return all.first { $0.id == "closed" }!
    }
}
