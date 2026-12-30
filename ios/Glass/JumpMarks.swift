import SwiftUI

extension Jump {
    /// The server puts [brackets] around the words it found. They show in bold instead.
    static func marked(_ s: String) -> Text {
        var out = AttributedString(), rest = Substring(s.replacingOccurrences(of: "\n", with: " "))
        while let a = rest.firstIndex(of: "["), let b = rest[a...].firstIndex(of: "]") {
            out += AttributedString(rest[..<a]); var hit = AttributedString(rest[rest.index(after: a)..<b]); hit.inlinePresentationIntent = .stronglyEmphasized; hit.foregroundColor = Ink.ink; out += hit; rest = rest[rest.index(after: b)...]
        }
        return Text(out + AttributedString(rest))
    }
}
