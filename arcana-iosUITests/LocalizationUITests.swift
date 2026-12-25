//
//  LocalizationUITests.swift
//  arcana-iosUITests
//
//  Runs the same walk through the app in English and in Simplified Chinese.
//

import XCTest

final class LocalizationUITests: XCTestCase {

    /// What each screen must show. The texts are written out here, not read from the string
    /// tables, so a view that loses its key or a table that is not bundled fails the test.
    private struct Expected {
        let language: String
        let locale: String
        let subtitle: String
        let manageUsers: String
        let totalUsers: String
        let settings: String
        let about: String
        let version: String
        let users: String
        let addUser: String
        let refresh: String
        let searchPlaceholder: String
        let clearSearch: String
        let actionBar: [String]
        let createTitle: String
        let formLabels: [String]
        let emailPlaceholder: String
        let submit: String
        let cancel: String
        let invalidEmail: String
        let error: String
        let duplicate: String
        let ok: String
        let emptySearch: String
        let created: String
        let detailTitle: String
        let detailTexts: [String]
        let editUser: String
        let save: String
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testEnglish() throws {
        try walkThroughApp(Expected(
            language: "en", locale: "en_US",
            subtitle: "Mystical User Management", manageUsers: "Manage Users", totalUsers: "Total Users",
            settings: "Settings", about: "About", version: "Version",
            users: "Users", addUser: "Add User", refresh: "Refresh", searchPlaceholder: "Search users...", clearSearch: "Clear Search",
            actionBar: ["Create", "Refresh", "Edit", "Delete"],
            createTitle: "Create User",
            formLabels: ["First Name", "Last Name", "Email", "Avatar URL (Optional)"],
            emailPlaceholder: "Enter email address", submit: "Create", cancel: "Cancel",
            invalidEmail: "Invalid email address format",
            error: "Error", duplicate: "[E5002] Duplicate entry detected", ok: "OK",
            emptySearch: "No users found matching 'zzqx'",
            created: "Created ", detailTitle: "User Details",
            detailTexts: ["Personal Information", "Additional Information", "Email", "First Name", "Last Name", "Created", "Updated"],
            editUser: "Edit User", save: "Save"
        ))
    }

    @MainActor
    func testSimplifiedChinese() throws {
        try walkThroughApp(Expected(
            language: "zh-Hans", locale: "zh_CN",
            subtitle: "神秘用户管理", manageUsers: "管理用户", totalUsers: "用户总数",
            settings: "设置", about: "关于", version: "版本",
            users: "用户", addUser: "添加用户", refresh: "刷新", searchPlaceholder: "搜索用户...", clearSearch: "清除搜索",
            actionBar: ["创建", "刷新", "编辑", "删除"],
            createTitle: "创建用户",
            formLabels: ["名字", "姓氏", "电子邮件", "头像网址（可选）"],
            emailPlaceholder: "输入电子邮件地址", submit: "创建", cancel: "取消",
            invalidEmail: "电子邮件地址格式无效",
            error: "错误", duplicate: "[E5002] 检测到重复的条目", ok: "确定",
            emptySearch: "未找到与“zzqx”匹配的用户",
            created: "创建于", detailTitle: "用户详情",
            detailTexts: ["个人信息", "其他信息", "电子邮件", "名字", "姓氏", "创建时间", "更新时间"],
            editUser: "编辑用户", save: "保存"
        ))
    }

    // MARK: - Walk

    @MainActor
    private func walkThroughApp(_ expected: Expected) throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UseMockAPI", "-AppleLanguages", "(\(expected.language))", "-AppleLocale", expected.locale]
        app.launch()

        checkMainAndSettings(app, expected)
        openUserList(app, expected)
        createUser(app, expected)
        checkSearch(app, expected)
        checkDetail(app, expected)
    }

    @MainActor
    private func checkMainAndSettings(_ app: XCUIApplication, _ expected: Expected) {
        let manageUsers = app.buttons[expected.manageUsers]
        let enabled = expectation(for: NSPredicate(format: "exists == true AND enabled == true"), evaluatedWith: manageUsers)
        wait(for: [enabled], timeout: 30)
        assertTexts(app, ["Arcana", expected.subtitle, expected.totalUsers])
        attach(app, "\(expected.language) 1 main")

        XCTAssertEqual(app.buttons["SettingsButton"].label, expected.settings)
        app.buttons["SettingsButton"].tap()
        XCTAssertTrue(app.navigationBars[expected.settings].waitForExistence(timeout: 10))
        assertTexts(app, [expected.about, expected.version])
        attach(app, "\(expected.language) 2 settings")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(manageUsers.waitForExistence(timeout: 10))
    }

    @MainActor
    private func openUserList(_ app: XCUIApplication, _ expected: Expected) {
        let manageUsers = app.buttons[expected.manageUsers]
        let enabled = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: manageUsers)
        wait(for: [enabled], timeout: 30)
        manageUsers.tap()

        XCTAssertTrue(app.navigationBars[expected.users].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["AddUserButton"].label, expected.addUser)
        XCTAssertEqual(app.buttons["RefreshButton"].label, expected.refresh)
        XCTAssertEqual(app.textFields.firstMatch.placeholderValue, expected.searchPlaceholder)
        for title in expected.actionBar {
            XCTAssertTrue(app.buttons[title].firstMatch.exists, "action bar should show \(title)")
        }
    }

    /// Goes through a field error, a server error and a success. The mock API already has Alice.
    @MainActor
    private func createUser(_ app: XCUIApplication, _ expected: Expected) {
        app.buttons["AddUserButton"].tap()
        XCTAssertTrue(app.navigationBars[expected.createTitle].waitForExistence(timeout: 10))
        assertTexts(app, expected.formLabels)
        XCTAssertEqual(app.buttons["CancelButton"].label, expected.cancel)
        XCTAssertEqual(app.buttons["SubmitButton"].label, expected.submit)

        let email = app.textFields["EmailField"]
        XCTAssertEqual(email.placeholderValue, expected.emailPlaceholder)
        type("Lingua", into: app.textFields["FirstNameField"])
        type("Test", into: app.textFields["LastNameField"])
        type("alice.smith", into: email)
        assertTexts(app, [expected.invalidEmail])
        attach(app, "\(expected.language) 3 form with validation error")

        type("@reqres.in", into: email)
        submitForm(app)
        XCTAssertTrue(app.alerts[expected.error].waitForExistence(timeout: 15))
        assertTexts(app, [expected.duplicate])
        attach(app, "\(expected.language) 4 server error")
        app.alerts.buttons[expected.ok].tap()

        // One more letter makes it a new, valid address
        type("g", into: email)
        submitForm(app)
        XCTAssertTrue(app.navigationBars[expected.users].waitForExistence(timeout: 30))
    }

    @MainActor
    private func submitForm(_ app: XCUIApplication) {
        let submit = app.buttons["SubmitButton"]
        let enabled = expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: submit)
        wait(for: [enabled], timeout: 10)
        submit.tap()
    }

    @MainActor
    private func checkSearch(_ app: XCUIApplication, _ expected: Expected) {
        let search = app.textFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        type("zzqx", into: search)
        assertTexts(app, [expected.emptySearch])
        attach(app, "\(expected.language) 5 empty search")

        app.buttons[expected.clearSearch].tap()
        type("lingua", into: search)
        search.typeText("\n")  // closes the keyboard
    }

    @MainActor
    private func checkDetail(_ app: XCUIApplication, _ expected: Expected) {
        let created = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", expected.created)).firstMatch
        XCTAssertTrue(created.waitForExistence(timeout: 15), "user card should show its creation date")
        attach(app, "\(expected.language) 6 user list")
        app.staticTexts["Lingua Test"].firstMatch.tap()

        XCTAssertTrue(app.navigationBars[expected.detailTitle].waitForExistence(timeout: 10))
        assertTexts(app, expected.detailTexts)
        attach(app, "\(expected.language) 7 detail")

        let edit = app.buttons["EditUserButton"]
        XCTAssertEqual(edit.label, expected.editUser)
        if !edit.isHittable { app.swipeUp() }
        edit.tap()
        XCTAssertTrue(app.navigationBars[expected.editUser].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["SubmitButton"].label, expected.save)
    }

    // MARK: - Helpers

    @MainActor
    private func type(_ text: String, into field: XCUIElement) {
        field.tap()  // scrolls the field above the keyboard
        // At the right edge the cursor lands behind text that is already there
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        // One character at a time: the fields write back through a Task, and a fast burst of
        // keys can lose one.
        for character in text {
            field.typeText(String(character))
        }
    }

    @MainActor
    private func assertTexts(_ app: XCUIApplication, _ texts: [String], file: StaticString = #filePath, line: UInt = #line) {
        for text in texts {
            XCTAssertTrue(app.staticTexts[text].firstMatch.waitForExistence(timeout: 10),
                          "should show \"\(text)\"", file: file, line: line)
        }
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
