//
//  LocalizedString.swift
//  arcana-ios
//
//  Type-safe keys for every string the user can see. See I18N_GUIDE.md.
//

import Foundation

/// A key into Localizable.strings / Localizable.stringsdict.
///
/// It is its own type, not a `String`, so passing a key straight to `Text` or `Button`
/// (and showing the raw key on screen) does not compile: `.localized` is the only way out.
nonisolated struct LocalizedKey: Hashable, Sendable, ExpressibleByStringLiteral {
    let rawValue: String

    init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    init(stringLiteral value: String) {
        self.init(value)
    }

    /// The text in the language the app is running in.
    var localized: String {
        text(in: .main)
    }

    /// The text with its format specifiers (`%@`, `%lld`) filled in. Plural variants come from
    /// Localizable.stringsdict; numbers are formatted for the current locale.
    func localized(_ args: CVarArg...) -> String {
        String(format: text(in: .main), locale: .current, arguments: args)
    }

    /// The raw table entry of `bundle`. A key missing from the table comes back as the key.
    func text(in bundle: Bundle) -> String {
        bundle.localizedString(forKey: rawValue, value: nil, table: nil)
    }
}

/// Centralized localization keys. LocalizationTests checks that every key declared here is in
/// both the `en` and the `zh-Hans` table, and that the tables hold no key that is not declared.
nonisolated enum L10n {
    // MARK: - Common
    enum Common {
        static let ok: LocalizedKey = "common.ok"
        static let cancel: LocalizedKey = "common.cancel"
        static let save: LocalizedKey = "common.save"
        static let delete: LocalizedKey = "common.delete"
        static let edit: LocalizedKey = "common.edit"
        static let create: LocalizedKey = "common.create"
        static let refresh: LocalizedKey = "common.refresh"
        static let error: LocalizedKey = "common.error"
        static let retry: LocalizedKey = "common.retry"
        static let notAvailable: LocalizedKey = "common.not_available"
    }

    // MARK: - Main Screen
    enum Main {
        static let home: LocalizedKey = "main.home"
        static let title: LocalizedKey = "main.title"
        static let subtitle: LocalizedKey = "main.subtitle"
        static let manageUsers: LocalizedKey = "main.manage_users"
        static let totalUsers: LocalizedKey = "main.total_users"
        /// Plural, one argument: user count
        static let loadedUsers: LocalizedKey = "main.loaded_users"
        static let loadCountFailed: LocalizedKey = "main.load_count_failed"
    }

    // MARK: - User List
    enum UserList {
        static let title: LocalizedKey = "user_list.title"
        static let addUser: LocalizedKey = "user_list.add_user"
        static let searchPlaceholder: LocalizedKey = "user_list.search_placeholder"
        static let clearSearch: LocalizedKey = "user_list.clear_search"
        static let loading: LocalizedKey = "user_list.loading"
        static let empty: LocalizedKey = "user_list.empty"
        /// Argument: search text
        static let emptySearch: LocalizedKey = "user_list.empty_search"
        static let deleteConfirmTitle: LocalizedKey = "user_list.delete_confirm_title"
        /// Argument: full name
        static let deleteConfirmMessage: LocalizedKey = "user_list.delete_confirm_message"
        static let totalLoaded: LocalizedKey = "user_list.total_loaded"
        static let pageProgress: LocalizedKey = "user_list.page_progress"
        /// Arguments: current page, total pages
        static let pageProgressValue: LocalizedKey = "user_list.page_progress_value"
        static let refreshed: LocalizedKey = "user_list.refreshed"
        static let deleted: LocalizedKey = "user_list.deleted"
        static let synced: LocalizedKey = "user_list.synced"
        /// Argument: relative date
        static let cardCreated: LocalizedKey = "user_list.card_created"
    }

    // MARK: - Sync Banner
    enum Sync {
        static let offline: LocalizedKey = "sync.offline"
        static let syncing: LocalizedKey = "sync.syncing"
        static let connected: LocalizedKey = "sync.connected"
        static let action: LocalizedKey = "sync.action"
        /// Plural, one argument: number of pending changes
        static let pendingChanges: LocalizedKey = "sync.pending_changes"
        static let refusedTitle: LocalizedKey = "sync.refused_title"
        static let refusedHint: LocalizedKey = "sync.refused_hint"
        /// Arguments: user name, reason such as "HTTP 422"
        static let refusedCreate: LocalizedKey = "sync.refused_create"
        static let refusedUpdate: LocalizedKey = "sync.refused_update"
        static let refusedDelete: LocalizedKey = "sync.refused_delete"
        static let resend: LocalizedKey = "sync.resend"
        static let discard: LocalizedKey = "sync.discard"
    }

    // MARK: - User Detail
    enum UserDetail {
        static let title: LocalizedKey = "user_detail.title"
        /// Argument: user id
        static let userID: LocalizedKey = "user_detail.user_id"
        static let personalInformation: LocalizedKey = "user_detail.personal_information"
        static let additionalInformation: LocalizedKey = "user_detail.additional_information"
        static let avatarURL: LocalizedKey = "user_detail.avatar_url"
        static let noAvatar: LocalizedKey = "user_detail.no_avatar"
        static let created: LocalizedKey = "user_detail.created"
        static let updated: LocalizedKey = "user_detail.updated"
        static let viewFullAvatar: LocalizedKey = "user_detail.view_full_avatar"
    }

    // MARK: - User Form
    enum UserForm {
        static let createTitle: LocalizedKey = "user_form.create_title"
        static let editTitle: LocalizedKey = "user_form.edit_title"
        static let firstNameLabel: LocalizedKey = "user_form.first_name_label"
        static let firstNamePlaceholder: LocalizedKey = "user_form.first_name_placeholder"
        static let firstNameInitial: LocalizedKey = "user_form.first_name_initial"
        static let lastNameLabel: LocalizedKey = "user_form.last_name_label"
        static let lastNamePlaceholder: LocalizedKey = "user_form.last_name_placeholder"
        static let lastNameInitial: LocalizedKey = "user_form.last_name_initial"
        static let emailLabel: LocalizedKey = "user_form.email_label"
        static let emailPlaceholder: LocalizedKey = "user_form.email_placeholder"
        static let avatarLabel: LocalizedKey = "user_form.avatar_label"
        static let avatarPlaceholder: LocalizedKey = "user_form.avatar_placeholder"
    }

    // MARK: - Settings
    enum Settings {
        static let title: LocalizedKey = "settings.title"
        static let about: LocalizedKey = "settings.about"
        static let version: LocalizedKey = "settings.version"
    }

    // MARK: - Validation Errors
    enum Validation {
        static let required: LocalizedKey = "validation.required"
        static let invalidEmail: LocalizedKey = "validation.invalid_email"
        static let invalidName: LocalizedKey = "validation.invalid_name"
        /// Plural, one argument: maximum length
        static let tooLong: LocalizedKey = "validation.too_long"
        /// Plural, one argument: minimum length
        static let tooShort: LocalizedKey = "validation.too_short"
    }

    // MARK: - Error Recovery
    // The error texts themselves are keyed by ErrorCode.localizationKey ("error.<code name>").
    enum Recovery {
        static let checkConnection: LocalizedKey = "recovery.check_connection"
        static let correctFields: LocalizedKey = "recovery.correct_fields"
        static let signInAgain: LocalizedKey = "recovery.sign_in_again"
        static let tryAgain: LocalizedKey = "recovery.try_again"
    }
}
