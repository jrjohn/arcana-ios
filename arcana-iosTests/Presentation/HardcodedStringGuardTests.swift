//
//  HardcodedStringGuardTests.swift
//  arcana-iosTests
//
//  Fails when a view or view-model gets a literal string instead of an L10n key.
//

import Testing
import Foundation

struct HardcodedStringGuardTests {

    @Test("views and view-models hold no literal user-visible string")
    func testNoHardcodedStrings() throws {
        let files = try ProjectSource.swiftFiles(in: "Sources/ArcanaPresentation") + entryPoint()
        try #require(files.count > 10, "presentation sources not found: \(files)")

        for file in files {
            let source = try ProjectSource.read(file)
            for literal in HardcodedStringScanner.violations(in: source) {
                Issue.record("\(file):\(literal.line): \"\(literal.text)\" is not localized — add an L10n key (I18N_GUIDE.md)")
            }
            #expect(!source.contains(#/\b(?:e|appE)rror\.message\b/#),
                    "\(file) shows AppError.message (English, for logs) — use userMessage")
        }
    }

    /// The @main App file sits next to Sources/.
    private func entryPoint() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: ProjectSource.appFolder.path())
            .filter { $0.hasSuffix("App.swift") }
    }

    // MARK: - The scanner itself

    @Test("the scanner reports literals a user would see", arguments: [
        #"Text("Hello")"#,
        #"Text("hello")"#,
        #"Text(verbatim: "Hello")"#,
        #"Button("Save", role: .cancel) { }"#,
        #"Button { } label: { Label("Delete", systemImage: "trash") }"#,
        #"view.navigationTitle("Users")"#,
        #"view.accessibilityLabel("Add User")"#,
        #"FormField(title: "Email", text: $text)"#,
        #"Text("Loaded: \(count) users")"#,
        #"Text("\(count == 1 ? "item" : "")")"#,
        #"var title: String { return "Home" }"#,
        #"Text(isOn ? "On" : L10n.Common.ok.localized)"#,
        #"Text("用户")"#,
        "Text(\"\"\"\nHello\n\"\"\")"
    ])
    func testScannerFindsLiterals(source: String) {
        #expect(HardcodedStringScanner.violations(in: source).count == 1)
    }

    @Test("the scanner ignores identifiers, symbols, analytics, logs, comments and previews", arguments: [
        #"Text(L10n.Common.ok.localized)"#,
        #"Text("✨")"#,
        #"Text("\(count)")"#,
        #"Image(systemName: isOn ? "wifi" : "wifi.slash")"#,
        #"view.accessibilityIdentifier("SubmitButton")"#,
        #"Color(hex: "FFB800")"#,
        #"tracker.trackEvent(.pageLoaded, params: ["screen": "user_list"])"#,
        #"print("Edit tapped \(user.name)")"#,
        #"throw AppError.unknownError(.E9000_UNKNOWN, message: "for logs", underlyingError: nil)"#,
        #"var analyticsName: String { switch self { case .main: return "main_screen" } }"#,
        "// Text(\"Hello\")\n/* Text(\"Hello\") */",
        "#Preview(\"Card\") {\n    Text(\"Hello\")\n}"
    ])
    func testScannerIgnoresOthers(source: String) {
        #expect(HardcodedStringScanner.violations(in: source).isEmpty)
    }

    @Test("the scanner reports the line of the literal")
    func testScannerLine() {
        #expect(HardcodedStringScanner.violations(in: "// one\n\nText(\"Hello\")").map(\.line) == [3])
    }
}

/// Finds string literals that contain letters. Everything is reported unless its position in the
/// code says it is not shown to a user, so a UI call nobody thought of is caught too.
struct HardcodedStringScanner {
    struct Literal {
        let text: String
        let line: Int
    }

    /// Calls whose string arguments are never shown (dictionaries inside them included).
    private static let ignoredCalls: Set<String> = [
        "accessibilityIdentifier", "Color", "print", "#Preview",
        "trackScreen", "trackEvent", "trackError", "trackAppError"
    ]
    /// Argument labels that take a symbol name, a colour or a field id.
    private static let ignoredLabels: Set<String> = ["systemName", "systemImage", "icon", "hex", "field"]
    /// Bodies whose strings are ids or preview data.
    private static let ignoredBody = #/^\s*(?:#Preview\b|var (?:id|analyticsName): String )/#

    static func violations(in source: String) -> [Literal] {
        var scanner = HardcodedStringScanner(source)
        scanner.scanCode(untilInterpolationEnds: false)
        return scanner.found
    }

    private struct Frame {
        let opener: Character
        /// Call name for "(", the start of the line for "{"
        let header: String
        /// Where the current argument starts
        var argumentStart: Int
    }

    private let chars: [Character]
    private var index = 0
    private var line = 1
    private var frames: [Frame] = []
    private var found: [Literal] = []

    private init(_ source: String) {
        chars = Array(source)
    }

    private mutating func advance(_ count: Int = 1) {
        for _ in 0..<count where index < chars.count {
            if chars[index].isNewline { line += 1 }
            index += 1
        }
    }

    private func at(_ text: String) -> Bool {
        chars[index...].starts(with: text)
    }

    private mutating func scanCode(untilInterpolationEnds: Bool) {
        let depth = frames.count
        while index < chars.count {
            if at("//") {
                while index < chars.count, !chars[index].isNewline { advance() }
            } else if at("/*") {
                while index < chars.count, !at("*/") { advance() }
                advance(2)
            } else if at("\"") || at("#\"") {
                scanLiteral()
            } else {
                switch chars[index] {
                case "(", "[", "{":
                    push(chars[index])
                case ")", "]", "}":
                    if untilInterpolationEnds, frames.count == depth { return }
                    _ = frames.popLast()
                case ",":
                    if !frames.isEmpty { frames[frames.count - 1].argumentStart = index + 1 }
                default:
                    break
                }
                advance()
            }
        }
    }

    private mutating func push(_ opener: Character) {
        var start = index
        if opener == "{" {
            while start > 0, !chars[start - 1].isNewline { start -= 1 }
        } else {
            while start > 0, chars[start - 1].isLetter || chars[start - 1].isNumber || "_.#".contains(chars[start - 1]) {
                start -= 1
            }
        }
        frames.append(Frame(opener: opener, header: String(chars[start..<index]), argumentStart: index + 1))
    }

    private mutating func scanLiteral() {
        let startLine = line
        let isIgnored = isIgnoredPosition()
        let raw = chars[index] == "#"
        if raw { advance() }
        let quote = at("\"\"\"") ? "\"\"\"" : "\""
        let end = quote + (raw ? "#" : "")
        let interpolation = raw ? "\\#(" : "\\("
        advance(quote.count)

        var text = ""
        while index < chars.count, !at(end) {
            if at(interpolation) {
                advance(interpolation.count)
                scanCode(untilInterpolationEnds: true)
                advance()
            } else if !raw, chars[index] == "\\" {
                advance(2)
            } else {
                text.append(chars[index])
                advance()
            }
        }
        advance(end.count)

        if !isIgnored, text.contains(where: \.isLetter) {
            found.append(Literal(text: text, line: startLine))
        }
    }

    private func isIgnoredPosition() -> Bool {
        if frames.contains(where: { $0.opener == "{" && $0.header.contains(Self.ignoredBody) }) { return true }

        if let argumentStart = frames.last?.argumentStart {
            let argument = String(chars[argumentStart..<index])
            if let label = argument.prefixMatch(of: #/\s*(\w+)\s*:/#)?.1, Self.ignoredLabels.contains(String(label)) {
                return true
            }
        }

        // Enclosing calls, up to the nearest closure or body
        for frame in frames.reversed() {
            if frame.opener == "{" { return false }
            let name = frame.header.split(separator: ".").last.map(String.init) ?? ""
            if Self.ignoredCalls.contains(name) || frame.header.hasPrefix("AppError.") { return true }
        }
        return false
    }
}
