# Internationalization (i18n) Guide

The app runs in **English (`en`, the development language)** and **Simplified Chinese (`zh-Hans`)**.
It follows the device language, or the per-app language in iOS Settings. A device set to any other
language gets English.

## Where things are

```
arcana-ios/
├── Sources/ArcanaCore/Localization/LocalizedString.swift   # LocalizedKey type + L10n keys
└── Resources/Localizations/
    ├── en.lproj/       Localizable.strings, Localizable.stringsdict (plurals)
    └── zh-Hans.lproj/  Localizable.strings, Localizable.stringsdict (plurals)
```

`arcana-ios/` is an Xcode synchronized folder, so both tables are copied into the app target
without a project edit.

## Using a string

```swift
Text(L10n.Main.manageUsers.localized)
Button(L10n.Common.cancel.localized, role: .cancel) { }
.accessibilityLabel(L10n.UserList.addUser.localized)

// With arguments: %@ for text, %lld for Int
Text(L10n.UserList.deleteConfirmMessage.localized(user.fullName))
Text(L10n.UserList.pageProgressValue.localized(currentPage, totalPages))
```

An `L10n` constant is a `LocalizedKey`, not a `String`: `Text(L10n.Main.title)` without
`.localized` does not compile, so a raw key cannot reach the screen.

### Numbers and dates

- A number on its own: `count.formatted()`.
- Dates: `DateFormatter` / `RelativeDateTimeFormatter` with a style, never a fixed `dateFormat`.
  They use the current locale. Put the result into a key with `%@` (see `L10n.UserList.cardCreated`);
  do not join text with `+`, because word order differs between languages.

### Plurals

A string with a count goes into `Localizable.stringsdict`, not `Localizable.strings`. English needs
`one` and `other`; Chinese needs only `other`. The call looks like any other:

```swift
Text(L10n.Sync.pendingChanges.localized(count))   // "1 change pending" / "3 changes pending" / "3 个更改待同步"
```

### Errors

`AppError` has two texts:

| Property | Language | For |
|---|---|---|
| `userMessage`, `localizedDescription`, `recoverySuggestion` | localized | the UI |
| `message`, `description` | English, may hold a raw server response | logs and analytics |

`userMessage` is looked up by error code: every `ErrorCode` case has a key
`error.<case name>`, e.g. `error.E1000_NO_CONNECTION`. A new case needs that key in both tables.
Form field errors come from `UserValidator.ValidationError.userMessage`.

Analytics event names and parameters stay in one language; do not pass a localized string to them.

## Adding a string

1. Declare the key in `L10n`:
   ```swift
   enum MyFeature {
       static let title: LocalizedKey = "my_feature.title"
   }
   ```
2. Add `"my_feature.title"` to **both** `Localizable.strings` files.
3. Use `L10n.MyFeature.title.localized`.

`tools/new-feature.sh` does this for the screens it generates. It leaves the feature name in English
inside the `zh-Hans` texts; translate it.

## What the tests check

| Test | Fails when |
|---|---|
| `arcana-iosTests/Core/LocalizationTests.swift` | a table is not in the built app; a key declared in `L10n` or needed by an `ErrorCode` is missing from either table; a key written by hand anywhere in `Sources/` (`LocalizedKey("…")`, `NSLocalizedString`, `String(localized:)`) is missing from either table; a table has a key no code declares; the two languages use different format specifiers; a `zh-Hans` text is the same as the English one (three keys, such as the app name, are listed as exceptions); a plural form is wrong |
| `arcana-iosTests/Presentation/HardcodedStringGuardTests.swift` | a file in `ArcanaPresentation/` or the `@main` App file has a string literal with letters in it, or shows `AppError.message` |
| `arcana-iosUITests/LocalizationUITests.swift` | the running app, launched once per language, does not show the expected texts on the main, settings, list, form and detail screens, or in a field error and an error alert. It starts the app with `-UseMockAPI` (Debug builds only), so it needs no network |

The literal check reports everything it does not recognise as invisible. It ignores symbol names
(`systemName:`, `systemImage:`, `icon:`), `Color(hex:)`, `accessibilityIdentifier`, `print`, analytics
calls, `AppError` diagnostics, `id` / `analyticsName` properties, comments and `#Preview` blocks. It
does not look at Core, Domain or Data; the texts those layers give to the UI are the errors above.

## Trying a language by hand

- Xcode: Edit Scheme → Run → Options → App Language.
- Simulator, app already installed:
  ```bash
  xcrun simctl launch booted com.arcana.example -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN
  ```

## Adding a language

1. Copy `en.lproj` to `<code>.lproj` next to it and translate both files. Use the plural categories
   of that language in `Localizable.stringsdict`.
2. Add the code to `knownRegions` in the Xcode project (Project → Info → Localizations).
3. Add the code to `LocalizationTests.languages`, and a test for it to `LocalizationUITests`.

## Not localized

- The name under the app icon, which is the target name (there is no `InfoPlist.strings`).
- User data: names are shown as "first last" in both languages.
