import AppKit

// Formulas: every kind draws, sizes make sense, and nothing typed halfway can break it.
var failed = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok   " : "FAIL ", name); if !ok { failed += 1 } }
func draw(_ s: String, widest: CGFloat = .infinity) -> MathText.Drawing? { MathText.draw(s, size: 17, color: .black, widest: widest) }
func height(_ s: String) -> CGFloat { draw(s).map { $0.up + $0.down } ?? 0 }
func ink(_ d: MathText.Drawing) -> Int {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(d.width), pixelsHigh: Int(d.up + d.down), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); d.image.draw(in: NSRect(x: 0, y: 0, width: d.width, height: d.up + d.down)); NSGraphicsContext.restoreGraphicsState()
    return (0..<r.pixelsHigh).reduce(0) { n, y in n + (0..<r.pixelsWide).filter { (r.colorAt(x: $0, y: y)?.alphaComponent ?? 0) > 0.3 }.count }
}
let samples = [#"x^2 + y^2 = z^2"#, #"\frac{-b \pm \sqrt{b^2 - 4ac}}{2a}"#, #"\int_0^\infty e^{-x^2} dx = \frac{\sqrt{\pi}}{2}"#, #"\sum_{n=1}^{\infty} \frac{1}{n^2} = \frac{\pi^2}{6}"#,
    #"\lim_{x \to 0} \frac{\sin x}{x} = 1"#, #"\begin{bmatrix} 1 & 2 \\ 3 & 4 \end{bmatrix} \vec{v} = \lambda \vec{v}"#, #"f(x) = \begin{cases} x^2 & x \ge 0 \\ -x & x < 0 \end{cases}"#,
    #"\left( \frac{a}{b} \right)^n"#, #"\text{CH}_3\text{OH} \rightleftharpoons A^{+} + B_2"#, #"\hat{x}, \bar{y}, \dot{z}, \overline{AB}"#, #"\sqrt[3]{x+1} \le \binom{n}{k}"#, #"P(A|B) = \frac{P(B|A)P(A)}{P(B)}"#, #"f'(x) \cdot \nabla \times \vec{F}"#, #"x_1^2 + x_{ij}"#]
for s in samples { check("draws \(s)", draw(s).map { $0.width > 8 && ink($0) > 20 } ?? false) }
check("a fraction is taller than a letter", height(#"\frac{a}{b}"#) > height("a") + 8)
check("a power is taller than its base", height("x^2") > height("x"))
check("brackets grow with what's inside", height(#"\left(\frac{a}{b}\right)"#) >= height(#"\frac{a}{b}"#))
check("a minus sign sits closer than a subtraction", draw("-x")!.width < draw("a-x")!.width - draw("a")!.width + 2)
check("typed shortcuts work", draw("a<=b")?.width == draw(#"a \le b"#)?.width && draw("a->b")?.width == draw(#"a \to b"#)?.width)
check("a long formula shrinks to fit", draw(samples[2], widest: 80)!.width <= 81)
check("nothing in, nothing out", draw("") == nil && draw("  ") == nil && draw("{}") == nil)
check("an unknown command shows as typed", draw(#"\nonsense x"#)!.width > draw("x")!.width + 30)
for s in ["{", "}", "^", "_", "x^", "x_{", #"\"#, #"\frac"#, #"\frac{1}"#, #"\sqrt["#, #"\left("#, #"\right)"#, #"\begin{pmatrix} 1 & "#, #"\begin"#, #"\end{x}"#, "x^^2", "x__2", "a}b", #"\text{"#, "'", "é漢👍", String(repeating: "{", count: 500), String(repeating: "x^{", count: 300)] { _ = draw(s) }
check("half-typed formulas are safe", true)
if CommandLine.arguments.count > 1 {
    let all = samples.compactMap { MathText.draw($0, size: 26, color: .black) }, h = all.reduce(0) { $0 + $1.up + $1.down + 22 }
    let i = NSImage(size: NSSize(width: 560, height: h), flipped: true) { r in NSColor.white.setFill(); r.fill(); var y: CGFloat = 10; for d in all { d.image.draw(in: NSRect(x: 16, y: y, width: d.width, height: d.up + d.down), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil); y += d.up + d.down + 22 }; return true }
    try! NSBitmapImageRep(data: i.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
if failed > 0 { print("\(failed) failed"); exit(1) }
