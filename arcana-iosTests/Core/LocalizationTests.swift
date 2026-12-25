//
//  LocalizationTests.swift
//  arcana-iosTests
//
//  Guards the string tables: both languages are in the app bundle, complete and consistent.
//

import Testing
import Foundation
@testable import arcana_ios

@MainActor
struct LocalizationTests {

    static let languages = ["en", "zh-Hans"]

    /// Keys whose text is the same in both languages on purpose.
    private static let languageNeutralKeys: Set<String> = [
        "main.title", "user_form.avatar_placeholder", "user_list.page_progress_value"
    ]

    // MARK: - Helpers

    /// The language folder inside the built app (the test host), so a table that is in the
    /// repository but not in the app target fails here.
    private func languageBundle(_ language: String) throws -> Bundle {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"),
                                "\(language).lproj is not in the app bundle")
        return try #require(Bundle(path: path))
    }

    private func table(_ language: String, _ fileExtension: String) throws -> [String: Any] {
        let bundle = try languageBundle(language)
        let url = try #require(bundle.url(forResource: "Localizable", withExtension: fileExtension),
                               "Localizable.\(fileExtension) (\(language)) is not in the app bundle")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        return try #require(plist as? [String: Any])
    }

    private func keys(_ language: String) throws -> Set<String> {
        Set(try table(language, "strings").keys).union(try table(language, "stringsdict").keys)
    }

    /// Every `LocalizedKey` declared in L10n, plus the one key per ErrorCode case.
    private func declaredKeys() throws -> Set<String> {
        let source = try ProjectSource.read("Sources/ArcanaCore/Localization/LocalizedString.swift")
        let l10n = source.matches(of: #/: LocalizedKey = "([^"]+)"/#).map { String($0.1) }
        try #require(l10n.count > 50, "L10n declarations not found: only \(l10n.count)")
        #expect(Set(l10n).count == l10n.count, "two L10n constants share one key")
        return Set(l10n).union(ErrorCode.allCases.map(\.localizationKey.rawValue))
    }

    /// Keys written as a literal anywhere in the app's code, with the file that uses them.
    /// L10n constants are checked by the compiler; a key made by hand is not.
    private func literalKeys() throws -> [String: String] {
        let files = try ProjectSource.swiftFiles(in: "Sources")
        try #require(files.count > 30, "app sources not found: \(files.count)")
        var keys: [String: String] = [:]
        for file in files {
            for literal in KeyScanner.keys(in: try ProjectSource.read(file)) {
                keys[literal] = file
            }
        }
        return keys
    }

    private func specifiers(_ text: String) -> [String] {
        text.matches(of: #/%(?:\d+\$)?(?:lld|@|d|f)/#).map { String($0.0) }.sorted()
    }

    // MARK: - Completeness

    @Test("every declared key is in the table, and the table has no undeclared key", arguments: languages)
    func testTableIsComplete(language: String) throws {
        let declared = try declaredKeys()
        let present = try keys(language)
        let missing = declared.subtracting(present).sorted()
        let undeclared = present.subtracting(declared).sorted()

        #expect(missing.isEmpty, "\(language) is missing: \(missing)")
        #expect(undeclared.isEmpty, "\(language) has keys no code declares: \(undeclared)")
    }

    @Test("every key used in the code is in the table", arguments: languages)
    func testUsedKeysAreInTable(language: String) throws {
        let present = try keys(language)
        for (key, file) in try literalKeys().sorted(by: { $0.key < $1.key }) {
            #expect(present.contains(key), "\(file) uses \"\(key)\", which \(language) does not have")
        }
    }

    @Test("the key scanner sees every way to look up a string", arguments: [
        #"static let a: LocalizedKey = "my.key""#,
        #"let a = LocalizedKey("my.key").localized"#,
        #"NSLocalizedString("my.key", comment: "")"#,
        #"String(localized: "my.key")"#,
        #"Text(LocalizedStringKey("my.key"))"#,
        #"Bundle.main.localizedString(forKey: "my.key", value: nil, table: nil)"#
    ])
    func testKeyScanner(source: String) {
        #expect(KeyScanner.keys(in: source) == ["my.key"])
    }

    @Test("en and zh-Hans agree on format specifiers, and zh-Hans is really translated")
    func testTranslationsAreConsistent() throws {
        let english = try #require(try table("en", "strings") as? [String: String])
        let chinese = try #require(try table("zh-Hans", "strings") as? [String: String])

        for (key, text) in english {
            let translation = chinese[key] ?? ""
            #expect(!text.isEmpty && !translation.isEmpty, "empty text: \(key)")
            #expect(specifiers(text) == specifiers(translation), "format specifiers differ: \(key)")
            if !Self.languageNeutralKeys.contains(key) {
                #expect(text != translation, "not translated: \(key)")
            }
        }
    }

    // MARK: - Lookup

    @Test("plural strings pick the right form in each language")
    func testPlurals() throws {
        let en = try languageBundle("en"), zh = try languageBundle("zh-Hans")
        func text(_ key: LocalizedKey, _ bundle: Bundle, _ locale: String, _ count: Int) -> String {
            String(format: key.text(in: bundle), locale: Locale(identifier: locale), count)
        }

        #expect(text(L10n.Sync.pendingChanges, en, "en_US", 1) == "1 change pending")
        #expect(text(L10n.Sync.pendingChanges, en, "en_US", 3) == "3 changes pending")
        #expect(text(L10n.Sync.pendingChanges, zh, "zh-Hans_CN", 1) == "1 个更改待同步")
        #expect(text(L10n.Main.loadedUsers, en, "en_US", 1) == "Loaded: 1 user")
        #expect(text(L10n.Main.loadedUsers, en, "en_US", 0) == "Loaded: 0 users")
        #expect(text(L10n.Main.loadedUsers, zh, "zh-Hans_CN", 5) == "已加载：5 位用户")
        #expect(text(L10n.Validation.tooLong, en, "en_US", 100) == "Maximum 100 characters allowed")
        #expect(text(L10n.Validation.tooShort, zh, "zh-Hans_CN", 1) == "至少需要 1 个字符")
    }

    @Test("a key that is in no table comes back as the key")
    func testUnknownKey() throws {
        #expect(LocalizedKey("no.such_key").text(in: try languageBundle("en")) == "no.such_key")
    }

    // MARK: - Errors shown to the user

    @Test("AppError shows the localized text of its code and keeps the raw message for logs")
    func testAppErrorTexts() {
        let error = AppError.serverError(.E3002_NOT_FOUND, statusCode: 404, message: "raw server body")

        #expect(error.userMessage == LocalizedKey("error.E3002_NOT_FOUND").localized)
        #expect(error.userMessage != "error.E3002_NOT_FOUND")
        #expect(error.localizedDescription == "[E3002] \(error.userMessage)")
        #expect(error.failureReason == error.userMessage)
        #expect(error.message == "raw server body")
        #expect(error.description.contains("raw server body"))
    }

    @Test("form field errors come from the string table")
    func testValidationTexts() {
        #expect(UserValidator.validateEmailField("").errorMessage == L10n.Validation.required.localized)
        #expect(UserValidator.validateEmailField("nope").errorMessage == L10n.Validation.invalidEmail.localized)
        #expect(UserValidator.validateNameField("R2D2").errorMessage == L10n.Validation.invalidName.localized)
        #expect(UserValidator.validateNameField(String(repeating: "a", count: 101)).errorMessage
                == L10n.Validation.tooLong.localized(100))
        #expect(UserValidator.ValidationError.fieldTooShort("name", minLength: 2).userMessage
                == L10n.Validation.tooShort.localized(2))
        #expect(UserValidator.ValidationError.invalidFormat("name", reason: "raw").userMessage
                == ErrorCode.E2006_INVALID_FORMAT.localizationKey.localized)
    }
}

/// Finds localization keys written as string literals. A key with an interpolation, such as
/// ErrorCode.localizationKey, cannot be read from the source; those are checked case by case.
enum KeyScanner {
    static func keys(in source: String) -> [String] {
        let lookup = #/(?:LocalizedKey = |LocalizedKey\(|NSLocalizedString\(|String\(localized: |LocalizedStringKey\(|LocalizedStringResource\(|localizedString\(forKey: )"([^"\\]+)"/#
        return source.matches(of: lookup).map { String($0.1) }
    }
}

/// Reads the app's source files from the checkout the tests were compiled from (the simulator
/// sees the Mac's file system). An unreadable file throws: "could not check" is not a pass.
enum ProjectSource {
    static let appFolder = URL(filePath: #filePath)
        .deletingLastPathComponent()  // Core
        .deletingLastPathComponent()  // arcana-iosTests
        .deletingLastPathComponent()  // repository root
        .appending(path: "arcana-ios")

    static func read(_ relativePath: String) throws -> String {
        try String(contentsOf: appFolder.appending(path: relativePath), encoding: .utf8)
    }

    static func swiftFiles(in relativePath: String) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: appFolder.appending(path: relativePath).path())
            .filter { $0.hasSuffix(".swift") }
            .map { "\(relativePath)/\($0)" }
            .sorted()
    }
}
