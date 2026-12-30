import CoreText
import SwiftUI

/// Draws a formula written the usual way (LaTeX, as in Obsidian): `\frac{1}{2}`, `x^2`, `\sqrt{x}`.
/// It covers what class notes need. Anything it doesn't know is shown as typed, so nothing is ever lost.
enum MathText {
    struct Drawing { var image: NativeImage; var width: CGFloat, up: CGFloat, down: CGFloat }

    private final class Kept { let d: Drawing; init(_ d: Drawing) { self.d = d } }
    nonisolated(unsafe) private static let kept: NSCache<NSString, Kept> = { let c = NSCache<NSString, Kept>(); c.countLimit = 400; return c }()

    /// Nil when there's nothing to draw. `widest`: shrinks a long formula to fit its column.
    static func draw(_ source: String, size: CGFloat, color: NativeColor, widest: CGFloat = .infinity) -> Drawing? {
        let key = "\(size)|\(widest)|\(color.hash)|\(source)" as NSString
        if let k = kept.object(forKey: key) { return k.d }
        var p = Parser(source)
        let box = Layout.row(p.all(), size)
        guard box.w > 0.5 else { return nil }
        let pad: CGFloat = 1.5, k = min(1, max(0.4, (widest - pad * 2) / box.w)), up = ceil(box.up * k + pad), down = ceil(box.down * k + pad), w = ceil(box.w * k + pad * 2)
        func paint(_ c: CGContext) { c.textMatrix = .identity; c.translateBy(x: pad, y: down); c.scaleBy(x: k, y: k); box.draw(c, .zero) }
        #if os(macOS)
        let image = NSImage(size: NSSize(width: w, height: up + down), flipped: false) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            color.setFill(); color.setStroke(); paint(c)
            return true
        }
        image.cacheMode = .never // so it follows light and dark
        image.accessibilityDescription = source
        #else
        // Drawn in black and used as a stencil, so it takes the color of the words around it.
        let image = UIGraphicsImageRenderer(size: CGSize(width: w, height: up + down)).image { r in
            let c = r.cgContext; UIColor.black.setFill(); UIColor.black.setStroke()
            c.translateBy(x: 0, y: up + down); c.scaleBy(x: 1, y: -1); paint(c)
        }.withRenderingMode(.alwaysTemplate)
        image.accessibilityLabel = source
        #endif
        let d = Drawing(image: image, width: w, up: up, down: down)
        kept.setObject(Kept(d), forKey: key)
        return d
    }

    // MARK: reading

    enum Kind { case ord, bin, rel, open, close, punct, fn }
    indirect enum Node {
        case sym(String, Kind)
        case row([Node])
        case frac(Node, Node, line: Bool)
        case root(Node, Node?)
        case script(Node, sub: Node?, sup: Node?)
        /// Limits go above and below.
        case big(String, scale: CGFloat, limits: Bool)
        case accent(String, Node)
        case bar(Node, over: Bool)
        case fence(String, Node, String)
        case grid([[Node]], open: String, close: String, left: Bool)
        case text(String, bold: Bool)
        case space(CGFloat)
    }

    static let symbols: [String: (String, Kind)] = {
        var m: [String: (String, Kind)] = [:]
        func add(_ k: Kind, _ s: String) { for p in s.split(separator: " ") { let x = p.split(separator: "="); m[String(x[0])] = (String(x[1]), k) } }
        add(.ord, "alpha=𝛼 beta=𝛽 gamma=𝛾 delta=𝛿 epsilon=𝜖 varepsilon=𝜀 zeta=𝜁 eta=𝜂 theta=𝜃 vartheta=𝜗 iota=𝜄 kappa=𝜅 lambda=𝜆 mu=𝜇 nu=𝜈 xi=𝜉 pi=𝜋 rho=𝜌 sigma=𝜎 tau=𝜏 upsilon=𝜐 phi=𝜙 varphi=𝜑 chi=𝜒 psi=𝜓 omega=𝜔")
        add(.ord, "Gamma=Γ Delta=Δ Theta=Θ Lambda=Λ Xi=Ξ Pi=Π Sigma=Σ Upsilon=Υ Phi=Φ Psi=Ψ Omega=Ω infty=∞ partial=∂ nabla=∇ hbar=ℏ ell=ℓ Re=ℜ Im=ℑ aleph=ℵ emptyset=∅ varnothing=∅ forall=∀ exists=∃ nexists=∄ neg=¬ lnot=¬ angle=∠ degree=° circ=∘ prime=′ dots=… ldots=… cdots=⋯ vdots=⋮ ddots=⋱ top=⊤ bot=⊥ triangle=△ square=□ checkmark=✓ dagger=†")
        add(.bin, "times=× cdot=⋅ div=÷ pm=± mp=∓ ast=∗ star=⋆ cap=∩ cup=∪ setminus=∖ wedge=∧ land=∧ vee=∨ lor=∨ oplus=⊕ otimes=⊗ bullet=∙")
        add(.rel, "le=≤ leq=≤ ge=≥ geq=≥ ne=≠ neq=≠ approx=≈ equiv=≡ sim=∼ simeq=≃ cong=≅ propto=∝ ll=≪ gg=≫ in=∈ notin=∉ ni=∋ subset=⊂ supset=⊃ subseteq=⊆ supseteq=⊇ parallel=∥ perp=⊥ mid=∣ to=→ rightarrow=→ leftarrow=← gets=← leftrightarrow=↔ Rightarrow=⇒ implies=⇒ Leftarrow=⇐ Leftrightarrow=⇔ iff=⇔ mapsto=↦ uparrow=↑ downarrow=↓ longrightarrow=⟶ rightleftharpoons=⇌ therefore=∴ because=∵ vdash=⊢ models=⊨")
        add(.open, "langle=⟨ lfloor=⌊ lceil=⌈ lbrace={"); add(.close, "rangle=⟩ rfloor=⌋ rceil=⌉ rbrace=}")
        return m
    }()
    static let words: Set<String> = ["sin", "cos", "tan", "cot", "sec", "csc", "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh", "ln", "log", "exp", "det", "dim", "ker", "gcd", "deg", "arg", "Pr", "hom"]
    static let limits: Set<String> = ["lim", "max", "min", "sup", "inf", "limsup", "liminf"]
    static let bigs: [String: (String, CGFloat, Bool)] = ["sum": ("∑", 1.45, true), "prod": ("∏", 1.45, true), "coprod": ("∐", 1.45, true), "bigcup": ("⋃", 1.4, true), "bigcap": ("⋂", 1.4, true),
        "int": ("∫", 1.7, false), "iint": ("∬", 1.7, false), "iiint": ("∭", 1.7, false), "oint": ("∮", 1.7, false)]
    static let accents = ["hat": "ˆ", "widehat": "ˆ", "tilde": "˜", "widetilde": "˜", "dot": "˙", "ddot": "¨", "vec": "→", "check": "ˇ", "breve": "˘"]

    struct Parser {
        private let s: [Character]
        private var i = 0, depth = 0
        init(_ t: String) { s = Array(t) }
        private var now: Character? { i < s.count ? s[i] : nil }
        private mutating func blanks() { while let c = now, c.isWhitespace { i += 1 } }

        mutating func all() -> [Node] {
            var out: [Node] = []
            while i < s.count { out += row(until: { _ in false }); if i < s.count { i += 1 } } // a stray } or \right
            return out
        }
        private func ahead(_ w: String) -> Bool { let c = Array(w); return i + c.count <= s.count && Array(s[i..<i + c.count]) == c && !(i + c.count < s.count && c.last!.isLetter && s[i + c.count].isLetter) }

        private mutating func row(until stop: (Parser) -> Bool) -> [Node] {
            var out: [Node] = []
            while let c = now, !stop(self) {
                if c == "}" { break }
                if c.isWhitespace { i += 1; continue }
                if ahead("\\right") || ahead("\\end") { break }
                if c == "^" || c == "_" || c == "'" {
                    var base: Node = .row([]), sub: Node?, sup: Node?
                    if let l = out.popLast() { if case .script(let b, let x, let y) = l { (base, sub, sup) = (b, x, y) } else { base = l } }
                    if c == "'" { i += 1; sup = .row([sup, .sym("′", .ord)].compactMap { $0 }) } else { i += 1; let a = argument(); if c == "^" { sup = .row([sup, a].compactMap { $0 }) } else { sub = .row([sub, a].compactMap { $0 }) } }
                    out.append(.script(base, sub: sub, sup: sup)); continue
                }
                out.append(one())
            }
            return out
        }
        /// What a command or ^ applies to: a group in braces, or the next thing.
        private mutating func argument() -> Node {
            blanks()
            guard let c = now, c != "}" else { return .row([]) }
            return c == "^" || c == "_" ? .row([]) : one()
        }
        private mutating func plain() -> String {
            blanks(); guard now == "{" else { if let c = now, c != "}" { i += 1; return String(c) }; return "" }
            i += 1; var out = "", open = 1
            while let c = now { i += 1; if c == "{" { open += 1 } else if c == "}" { open -= 1; if open == 0 { break } }; out.append(c) }
            return out
        }
        private mutating func one() -> Node {
            guard let c = now else { return .row([]) }
            depth += 1; defer { depth -= 1 }
            if depth > 60 { i = s.count; return .row([]) }
            i += 1
            switch c {
            case "{": let r = row(until: { _ in false }); if now == "}" { i += 1 }; return .row(r)
            case "\\": return command()
            case "0"..."9":
                var n = String(c); while let d = now, d.isNumber || (d == "." || d == ",") && i + 1 < s.count && s[i + 1].isNumber { n.append(d); i += 1 }
                return .sym(n, .ord)
            case "+", "∗", "×", "·", "÷", "±": return .sym(String(c), .bin)
            case "*": return .sym("∗", .bin)
            case "-": if now == ">" { i += 1; return .sym("→", .rel) }; return .sym("−", .bin)
            case "<", ">": if now == "=" { i += 1; return .sym(c == "<" ? "≤" : "≥", .rel) }; return .sym(String(c), .rel)
            case "=": if now == ">" { i += 1; return .sym("⇒", .rel) }; return .sym("=", .rel)
            case "!": if now == "=" { i += 1; return .sym("≠", .rel) }; return .sym("!", .close)
            case ":", "≤", "≥", "≠", "≈", "→": return .sym(String(c), .rel)
            case "(", "[": return .sym(String(c), .open)
            case ")", "]": return .sym(String(c), .close)
            case ",", ";": return .sym(String(c), .punct)
            case "&", "~": return .space(0.3)
            default: return .sym(Self.slanted(c), .ord)
            }
        }
        /// Letters are slanted in formulas.
        private static func slanted(_ c: Character) -> String {
            guard let v = c.unicodeScalars.first?.value, c.unicodeScalars.count == 1 else { return String(c) }
            if c == "h" { return "ℎ" }
            if (65...90).contains(v) { return String(UnicodeScalar(0x1D434 + v - 65)!) }
            if (97...122).contains(v) { return String(UnicodeScalar(0x1D44E + v - 97)!) }
            return String(c)
        }
        private mutating func fence() -> String {
            blanks(); guard let c = now else { return "" }
            i += 1; if c == "." { return "" }; guard c == "\\" else { return c == "<" ? "⟨" : c == ">" ? "⟩" : String(c) }
            if let n = now, !n.isLetter { i += 1; return n == "|" ? "‖" : String(n) }
            let w = name(); return MathText.symbols[w]?.0 ?? (w == "lvert" || w == "rvert" ? "|" : "")
        }
        private mutating func name() -> String { var w = ""; while let c = now, c.isASCII, c.isLetter { w.append(c); i += 1 }; return w }

        private mutating func command() -> Node {
            guard let c = now else { return .sym("\\", .ord) }
            if !(c.isASCII && c.isLetter) {
                i += 1
                switch c {
                case ",": return .space(0.17); case ":", ">": return .space(0.22); case ";", " ": return .space(0.28); case "!": return .space(-0.17)
                case "\\": return .space(0.8); case "|": return .sym("‖", .ord); case "{": return .sym("{", .open); case "}": return .sym("}", .close)
                default: return .sym(String(c), .ord)
                }
            }
            let w = name()
            if let (t, k) = MathText.symbols[w] { return .sym(t, k) }
            if let b = MathText.bigs[w] { return .big(b.0, scale: b.1, limits: b.2) }
            if MathText.words.contains(w) { return .sym(w, .fn) }
            if MathText.limits.contains(w) { return .big(w, scale: 1, limits: true) }
            if let a = MathText.accents[w] { return .accent(a, argument()) }
            switch w {
            case "frac", "dfrac", "tfrac", "cfrac": let a = argument(); return .frac(a, argument(), line: true)
            case "binom": let a = argument(); return .fence("(", .frac(a, argument(), line: false), ")")
            case "sqrt":
                blanks(); var n: Node?
                if now == "[" { i += 1; n = .row(row(until: { $0.now == "]" })); if now == "]" { i += 1 } }
                return .root(argument(), n)
            case "text", "mathrm", "textrm", "operatorname", "mbox": return .text(plain(), bold: false)
            case "mathbf", "textbf", "boldsymbol", "bm": return .text(plain(), bold: true)
            case "mathbb":
                let sets: [Character: String] = ["C": "ℂ", "H": "ℍ", "N": "ℕ", "P": "ℙ", "Q": "ℚ", "R": "ℝ", "Z": "ℤ"]
                return .sym(plain().map { sets[$0] ?? String($0) }.joined(), .ord)
            case "bar", "overline": return .bar(argument(), over: true)
            case "underline": return .bar(argument(), over: false)
            case "quad": return .space(1); case "qquad": return .space(2)
            case "displaystyle", "textstyle", "limits", "nolimits", "big", "Big", "bigg", "Bigg": return .row([])
            case "left":
                let a = fence(), r = row(until: { _ in false }); var z = ""
                if ahead("\\right") { i += 6; z = fence() }
                return .fence(a, .row(r), z)
            case "begin":
                let kind = plain(); var rows: [[Node]] = [[]]
                while i < s.count {
                    let cell = row(until: { $0.now == "&" || $0.ahead("\\\\") }); rows[rows.count - 1].append(.row(cell))
                    if now == "&" { i += 1 } else if ahead("\\\\") { i += 2; rows.append([]) } else { break }
                }
                if ahead("\\end") { i += 4; _ = plain() }
                if rows.count > 1, let l = rows.last, l.count == 1, case .row(let r) = l[0], r.isEmpty { rows.removeLast() }
                let ends = ["pmatrix": ("(", ")"), "bmatrix": ("[", "]"), "vmatrix": ("|", "|"), "Bmatrix": ("{", "}"), "cases": ("{", "")][kind] ?? ("", "")
                return .grid(rows, open: ends.0, close: ends.1, left: ["cases", "aligned", "align", "align*"].contains(kind))
            default: return .text("\\" + w, bold: false)
            }
        }
    }

    // MARK: placing

    /// A drawn piece, measured from its baseline.
    struct Box { var w: CGFloat = 0, up: CGFloat = 0, down: CGFloat = 0; var draw: (CGContext, CGPoint) -> Void = { _, _ in } }

    enum Layout {
        private static func font(_ size: CGFloat, bold: Bool = false) -> CTFont {
            CTFontCreateWithName((bold ? "STIXTwoText-Bold" : "STIXTwoMath-Regular") as CFString, size, nil)
        }
        static func glyphs(_ t: String, _ size: CGFloat, bold: Bool = false) -> Box {
            guard !t.isEmpty else { return Box() }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.init(kCTFontAttributeName as String): font(size, bold: bold), .init(kCTForegroundColorFromContextAttributeName as String): true]))
            let w = CTLineGetTypographicBounds(line, nil, nil, nil), b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            return Box(w: max(CGFloat(w), b.maxX), up: max(0, b.maxY), down: max(0, -b.minY)) { c, p in c.textPosition = p; CTLineDraw(line, c) }
        }
        private static func rule(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) { c.fill(CGRect(x: x, y: y - h / 2, width: w, height: h)) }

        static func row(_ nodes: [Node], _ size: CGFloat, small: Bool = false) -> Box {
            var parts: [(Box, CGFloat)] = [], x: CGFloat = 0, last: Kind?, out = Box()
            for n in nodes {
                var k = kind(n)
                if k == .bin, last == nil || last == .bin || last == .rel || last == .open || last == .punct || last == .fn { k = .ord } // a minus sign, not a subtraction
                if let l = last, let k {
                    let gap: CGFloat = l == .rel || k == .rel ? (l == k ? 0 : 0.28) : l == .bin || k == .bin ? 0.22 : l == .punct ? 0.17 : (l == .fn && k != .open && k != .close && k != .punct) || (k == .fn && l != .open) ? 0.17 : 0
                    if !small || gap == 0.17 { x += gap * size }
                }
                let b = node(n, size, small: small)
                parts.append((b, x)); x += b.w
                if let k { last = k }
                out.up = max(out.up, b.up); out.down = max(out.down, b.down)
            }
            out.w = max(0, x); out.draw = { c, p in for (b, dx) in parts { b.draw(c, CGPoint(x: p.x + dx, y: p.y)) } }
            return out
        }
        private static func kind(_ n: Node) -> Kind? {
            switch n {
            case .sym(_, let k): k
            case .script(let b, _, _): kind(b) ?? .ord
            case .big: .fn
            case .space: nil
            case .row(let r) where r.isEmpty: nil
            default: .ord
            }
        }

        static func node(_ n: Node, _ size: CGFloat, small: Bool) -> Box {
            let axis = size * 0.26, thick = max(0.8, size * 0.052), little = max(7, size * 0.7)
            switch n {
            case .sym(let t, _): return glyphs(t, size)
            case .text(let t, let bold): return glyphs(t, size, bold: bold)
            case .space(let w): return Box(w: w * size)
            case .row(let r): return row(r, size, small: small)
            case .big(let t, let scale, _):
                if t.count > 1 { return glyphs(t, size) }
                let g = glyphs(t, size * (small ? 1.1 : scale)), shift = axis - (g.up - g.down) / 2
                return Box(w: g.w, up: g.up + shift, down: max(0, g.down - shift)) { c, p in g.draw(c, CGPoint(x: p.x, y: p.y + shift)) }
            case .frac(let a, let b, let line):
                let s = small ? little : size * 0.86, x = row([a], s, small: small), y = row([b], s, small: small), gap = size * 0.16, w = max(x.w, y.w) + size * 0.24
                let top = axis + thick / 2 + gap + x.down, low = axis - thick / 2 - gap - y.up
                return Box(w: w + size * 0.1, up: top + x.up, down: max(0, y.down - low)) { c, p in
                    x.draw(c, CGPoint(x: p.x + size * 0.05 + (w - x.w) / 2, y: p.y + top)); y.draw(c, CGPoint(x: p.x + size * 0.05 + (w - y.w) / 2, y: p.y + low))
                    if line { rule(c, p.x + size * 0.05, p.y + axis, w, thick) }
                }
            case .root(let a, let n):
                let b = row([a], size, small: small), up = max(b.up, size * 0.5) + size * 0.16, down = b.down + size * 0.06, hook = size * 0.52
                let i = n.map { row([$0], max(6, size * 0.55), small: true) }, lead = max(0, (i?.w ?? 0) - hook * 0.55)
                return Box(w: lead + hook + b.w + size * 0.1, up: max(up + thick, (i.map { $0.up + up * 0.55 }) ?? 0), down: down) { c, p in
                    let x = p.x + lead, y = p.y
                    c.saveGState(); c.setLineWidth(thick); c.setLineJoin(.miter); c.beginPath()
                    c.move(to: CGPoint(x: x + hook * 0.06, y: y + (up - down) * 0.42)); c.addLine(to: CGPoint(x: x + hook * 0.24, y: y + (up - down) * 0.5)); c.addLine(to: CGPoint(x: x + hook * 0.52, y: y - down + thick))
                    c.addLine(to: CGPoint(x: x + hook * 0.92, y: y + up)); c.addLine(to: CGPoint(x: x + hook + b.w + size * 0.08, y: y + up)); c.strokePath(); c.restoreGState()
                    b.draw(c, CGPoint(x: x + hook, y: y)); i?.draw(c, CGPoint(x: p.x, y: y + up * 0.55))
                }
            case .script(let base, let sub, let sup):
                let b = node(base, size, small: small), s = little, lower = sub.map { row([$0], s, small: true) }, upper = sup.map { row([$0], s, small: true) }
                if case .big(_, _, true) = base, !small {
                    let gap = size * 0.14, w = max(b.w, lower?.w ?? 0, upper?.w ?? 0), hi = b.up + gap + (upper?.down ?? 0), lo = b.down + gap + (lower?.up ?? 0)
                    return Box(w: w, up: upper.map { hi + $0.up } ?? b.up, down: lower.map { lo + $0.down } ?? b.down) { c, p in
                        b.draw(c, CGPoint(x: p.x + (w - b.w) / 2, y: p.y)); upper?.draw(c, CGPoint(x: p.x + (w - upper!.w) / 2, y: p.y + hi)); lower?.draw(c, CGPoint(x: p.x + (w - lower!.w) / 2, y: p.y - lo))
                    }
                }
                var hi = max(size * 0.38, b.up - s * 0.42), lo = max(size * 0.18, b.down + s * 0.12)
                if let u = upper { hi = max(hi, u.down + size * 0.22) }
                if let u = upper, let l = lower { let short = size * 0.16 - ((hi - u.down) - (l.up - lo)); if short > 0 { hi += short / 2; lo += short / 2 } }
                let dx = b.w + size * 0.04, tuck: CGFloat = { if case .big(_, _, false) = base { size * 0.28 } else { 0 } }() // under an integral's slant
                return Box(w: dx + max((upper?.w ?? 0), (lower?.w ?? 0) - tuck) + size * 0.03, up: max(b.up, upper.map { hi + $0.up } ?? 0), down: max(b.down, lower.map { lo + $0.down } ?? 0)) { c, p in
                    b.draw(c, p); upper?.draw(c, CGPoint(x: p.x + dx, y: p.y + hi)); lower?.draw(c, CGPoint(x: p.x + dx - tuck, y: p.y - lo))
                }
            case .accent(let mark, let a):
                let b = row([a], size, small: small), g = glyphs(mark, mark == "→" ? size * 0.62 : size), y = b.up + size * 0.08 + (mark == "→" ? g.down : -(g.up - size * 0.16))
                let arrow = mark == "→" ? size * 0.02 : 0, w = max(b.w, g.w)
                return Box(w: w, up: max(b.up, y + arrow + g.up), down: b.down) { c, p in b.draw(c, CGPoint(x: p.x + (w - b.w) / 2, y: p.y)); g.draw(c, CGPoint(x: p.x + (w - g.w) / 2 + size * 0.04, y: p.y + y + arrow)) }
            case .bar(let a, let over):
                let b = row([a], size, small: small), y = over ? b.up + size * 0.14 : -b.down - size * 0.14
                return Box(w: b.w, up: over ? y + thick : b.up, down: over ? b.down : -y + thick) { c, p in b.draw(c, p); rule(c, p.x + size * 0.03, p.y + y, b.w - size * 0.03, thick) }
            case .fence(let l, let a, let r): return fenced(l, row([a], size, small: small), r, size)
            case .grid(let rows, let l, let r, let left):
                let cells = rows.map { $0.map { row([$0], size, small: small) } }, cols = cells.map(\.count).max() ?? 0
                guard cols > 0 else { return Box() }
                let widths = (0..<cols).map { c in cells.compactMap { c < $0.count ? $0[c].w : nil }.max() ?? 0 }, gapX = size * (left ? 0.5 : 0.9), gapY = size * 0.36
                let ups = cells.map { max(size * 0.7, $0.map(\.up).max() ?? 0) }, downs = cells.map { max(size * 0.2, $0.map(\.down).max() ?? 0) }
                let total = ups.reduce(0, +) + downs.reduce(0, +) + gapY * CGFloat(cells.count - 1), top = axis + total / 2
                let inner = Box(w: widths.reduce(0, +) + gapX * CGFloat(cols - 1), up: top, down: total - top) { c, p in
                    var y = p.y + top
                    for (i, line) in cells.enumerated() {
                        y -= ups[i]; var x = p.x
                        for (j, b) in line.enumerated() { b.draw(c, CGPoint(x: x + (left ? 0 : (widths[j] - b.w) / 2), y: y)); x += widths[j] + gapX }
                        y -= downs[i] + gapY
                    }
                }
                return l.isEmpty && r.isEmpty ? inner : fenced(l, inner, r, size)
            }
        }
        /// Brackets stretched to the height of what's inside.
        private static func fenced(_ l: String, _ b: Box, _ r: String, _ size: CGFloat) -> Box {
            let axis = size * 0.26, half = max(size * 0.5, max(b.up - axis, b.down + axis) + size * 0.05)
            func end(_ t: String) -> Box {
                guard !t.isEmpty else { return Box(w: size * 0.08) }
                let g = glyphs(t, size), h = g.up + g.down, k = max(1, half * 2 / max(1, h)), wide = min(1.35, 1 + (k - 1) * 0.16), mid = (g.up - g.down) / 2
                return Box(w: g.w * wide, up: axis + h * k / 2, down: h * k / 2 - axis) { c, p in
                    c.saveGState(); c.translateBy(x: p.x, y: p.y + axis); c.scaleBy(x: wide, y: k); g.draw(c, CGPoint(x: 0, y: -mid)); c.restoreGState()
                }
            }
            let a = end(l), z = end(r)
            return Box(w: a.w + b.w + z.w, up: max(a.up, b.up, z.up), down: max(a.down, b.down, z.down)) { c, p in
                a.draw(c, p); b.draw(c, CGPoint(x: p.x + a.w, y: p.y)); z.draw(c, CGPoint(x: p.x + a.w + b.w, y: p.y))
            }
        }
    }
}
