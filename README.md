# Arcana iOS

> A modern iOS application demonstrating **Clean Architecture**, **Offline-First** design, and **Analytics Tracking** with SwiftUI.

[![Swift](.github/badges/swift-5-9-orange-svg-ed9a4a77.svg)](https://swift.org)
[![SwiftUI](.github/badges/swiftui-latest-blue-svg-6cfa63c9.svg)](https://developer.apple.com/xcode/swiftui/)
[![Architecture](.github/badges/architecture-clean-green-svg-dcc90edb.svg)](https://blog.cleancoder.com/uncle-bob/2012/08/13/the-clean-architecture.html)
[![License](.github/badges/license-mit-yellow-svg-7a4eb7dd.svg)](#-license)

<!-- agent-managed badges START -->
<p align="center">
  <a href="https://arcana.boo/sonarqube/dashboard?id=ios-app"><img src=".github/badges/quality-gate-ok-brightgreen-7365c32e.svg" alt="Quality Gate"></a>
  <a href="https://arcana.boo/jenkins/job/ios-app-mb/job/main/"><img src=".github/badges/build-passing-brightgreen-f2a434e1.svg" alt="Build"></a>
</p>
<!-- agent-managed badges END -->
<!-- arch-rank START -->
<p align="center">
  <img src=".github/badges/arch-qube-100-100-blue-2f391344.svg" alt="arch-qube">
  <img src=".github/badges/grade-a-brightgreen-1f1e6c73.svg" alt="Grade">
  <img src=".github/badges/arch-gate-pass-brightgreen-887cab17.svg" alt="Architecture Gate">
</p>
<!-- arch-rank END -->

---

## Start here

| Task | Command / rule |
|---|---|
| AI coding agents (Claude Code, Codex, Cursor, Copilot, Gemini) | Read [`AGENTS.md`](AGENTS.md) first — it is the single source of the layering rules. A task is not done until `tools/arch-check.sh` exits 0. |
| New product | `[BUNDLE_ID=com.acme.x] tools/new-app.sh <app-name> <dest-dir>` — copies the full layered skeleton + `AGENTS.md` + checks and installs the git hooks. Do **not** copy individual folders into a new project: the rules and checks would not come along. |
| New feature | `tools/new-feature.sh <FeatureName>` |
| Fresh clone of this repo | Run `tools/install-hooks.sh` once (git does not install hooks on clone). |
| Architecture check | `tools/arch-check.sh` — needs Docker only; pulls the pinned arch-qube image (version in `tools/arch-qube.version`, kept current by Renovate) from public ghcr.io, no login. No Docker: use the `pipx` command in `AGENTS.md`. |
| No CI server needed | Run `tools/arch-check.sh` before every commit/PR (AI agents must run it before reporting done). If you do have CI, wire the same script in. |

## 📋 Table of Contents

- [Highlights](#-highlights)
- [Features](#-features)
- [Architecture](#-architecture)
  - [High-Level Architecture](#high-level-architecture)
  - [Key Architectural Patterns](#key-architectural-patterns)
  - [View Architecture Diagrams](#-view-architecture-diagrams)
- [Input Validation](#-input-validation)
- [Technology Stack](#-technology-stack)
- [Getting Started](#-getting-started)
- [Documentation](#-documentation)
- [Project Structure](#-project-structure)
- [Building](#-building)
- [Testing](#-testing)
- [Analytics](#-analytics)
- [Contributing](#-contributing)
- [License](#-license)

---

## 🎯 Highlights

### 🚀 Latest Features

- **📊 Pagination with Lazy Loading** - Infinite scroll; page size from `Pagination.DefaultPageSize` in `Config.plist` (default 6)
- **📱 Real-time Statistics Banner** - Shows total users loaded and page progress
- **🔍 Swift Concurrency** - async/await from the ViewModels down to the Alamofire API client (Swift 5 language mode; no custom actors, strict Swift 6 checking is not enabled)
- **📝 Swift Package Manager** - Alamofire, LRUCache and swift-dependencies are resolved with SPM
- **✅ SwiftUI Observation API** - ViewModels use the @Observable macro
- **🎨 Modern Arcana Theme** - Purple gradient palette (`ArcanaTheme`, #667eea → #764ba2) shared by all views

---

## ✨ Features

### Core Functionality
- ✅ **User Management** - Create, Read, Update, Delete operations
- ✅ **Offline-First** - Lists, creates, edits and deletes users without a connection; [exact rules and limits](#offline-changes)
- ✅ **Auto-Sync** - Unsent changes are kept on the device and sent when the network is restored, at app start and on a timer; changes the server refuses are listed with Send again and Discard
- ✅ **Smart Caching** - In-memory LRU cache in front of SwiftData and the API
- ✅ **Real-time Updates** - Reactive UI with SwiftUI Observation

### Advanced Features
- 📊 **Analytics Tracking** - Screen, action and error events persisted locally with SwiftData
- ✅ **Input Validation** - Real-time form validation with user-friendly errors
- 🎯 **Type-Safe Navigation** - SwiftUI NavigationStack
- 💾 **Persistent Storage** - SwiftData framework
- 🌐 **RESTful API** - Alamofire + async/await
- 🔍 **Network Logging** - Configurable request/response logging with JSON formatting
- 🏗️ **MVVM + UDF** - Unidirectional Data Flow with Input/Output/Effect pattern
- 🌍 **Internationalization** - UI in English and Simplified Chinese, following the device or per-app language; every view reads its text through `L10n` keys, including errors, plurals and accessibility labels
- ⚙️ **Configuration Management** - Environment-specific configs with .plist files
- 🏗️ **Architecture Compliance** - Every CI build runs arch-qube (`--framework ios`) and fails below its gate; `tools/arch-check.sh` runs the same check locally
- 📝 **Documentation** - Architecture diagrams (Mermaid sources in `docs/architecture/`, PNGs in `docs/diagrams/`)

---

## 🏗 Architecture

This application follows **Clean Architecture** principles with clear separation of concerns across three main layers:

### High-Level Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                     Presentation Layer                      │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐       │
│  │    SwiftUI   │→ │  ViewModels  │→ │  UI States   │       │
│  │     Views    │  │    (MVVM)    │  │              │       │
│  └──────┬───────┘  └──────────────┘  └──────────────┘       │
│         ↓                                                   │
│  ┌──────────────┐                                           │
│  │  Validation  │                                           │
│  │  & Components│                                           │
│  └──────────────┘                                           │
└────────────────────────┬────────────────────────────────────┘
                         ↓
┌─────────────────────────────────────────────────────────────┐
│                      Domain Layer                           │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐       │
│  │   Services   │→ │Business Logic│→ │Domain Models │       │
│  │              │  │              │  │              │       │
│  └──────────────┘  └──────────────┘  └──────────────┘       │
└────────────────────────┬────────────────────────────────────┘
                         ↓
┌─────────────────────────────────────────────────────────────┐
│                       Data Layer                            │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐       │
│  │ Repository   │→ │  SwiftData   │  │  Remote API  │       │
│  │(Offline-1st) │  │   (Local)    │  │  (Alamofire) │       │
│  └──────────────┘  └──────────────┘  └──────────────┘       │
└─────────────────────────────────────────────────────────────┘
```

### Key Architectural Patterns

#### 1. **Offline-First Strategy**
```
User Action
    → SwiftData: user + queued change (one save) → UI
        ├─ Online  → Send Queue → API → Update Local → Cache
        └─ Offline → Next Send (reconnect, app start, list refresh, timer)
```

##### Offline changes

| Situation | What happens |
|-----------|--------------|
| Create, edit or delete a user | The change is stored with every editable field (first name, last name, email, avatar) and sent immediately. Several unsent changes of one user are sent as one. |
| No connection, timeout, HTTP 5xx, 408, 425 or 429 | The change stays queued, however often it fails. It is sent again when the network is restored, at app start, before the first page of the list is loaded, with the next change, with the Sync button, and on a timer (30 s, doubling up to 5 min) while the app runs. |
| Any other HTTP status, or an answer the app cannot read | The change is kept but not sent again by itself. The user list shows it with the reason and offers **Send again** and **Discard**. A newer edit of the same user replaces it. A deletion answered with 404 or 410 counts as done. |
| Fresh data arrives for a user with an unsent change | The local version stays. |
| Someone else changed the same user meanwhile | The unsent change overwrites the server's fields when it is sent (last writer wins). The API has no version or timestamp, so this cannot be detected. |
| A creation whose answer was lost | It is sent again and **can create the user twice**: the API documents no idempotency key. |
| App closed or suspended | Nothing is sent; there is no background task. |
| List without a connection | Shows the users stored on the device: the pages loaded since the last refresh and unsent changes. |
| Update from version 1.4.0 or earlier | Queued changes are kept. |

The default API (`reqres.in`) is a demo that accepts writes but does not store them, so the old values come back with the next refresh. Point the app at a real backend to keep changes.

#### 2. **Unidirectional Data Flow + Effect Management**

This app implements **Unidirectional Data Flow (UDF)** architecture with explicit effect management, ensuring predictable state changes and clear separation of concerns.

**Architectural Principles:**
```
UI Events → ViewModel → State Update → UI Render
   ↓           ↓            ↓            ↓
(User      (Process)   (Mutate)    (Display)
 Action)

Side Effects (Navigation, Alerts, Analytics)
     ↓
Handled separately from state
```

**Implementation: Input/Output/Effect Pattern**

We use the **Input/Output/Effect** pattern as our concrete implementation of UDF + Effect Management:

```swift
@MainActor
@Observable
final class UserListViewModel {

    // Input - User actions from the View
    enum Input {
        case loadInitial
        case loadNextPage
        case refresh
        case selectUser(User)
        case deleteUser(User)
    }

    // Output - Observable state for UI rendering
    struct Output {
        var users: [User] = []
        var isLoading: Bool = false
        var currentPage: Int = 1
        var totalPages: Int = 1
        var hasMorePages: Bool = false
    }

    // Effect - Side effects (Navigation, Alerts, etc.)
    enum Effect {
        case showError(AppError)
        case showSuccess(String)
        case navigateToDetail(User)
    }

    // Observable state accessible to View
    private(set) var output = Output()

    // Single entry point - processes input actions
    func input(_ action: Input) async -> Effect? {
        switch action {
        case .loadInitial:
            return await loadUsers()
        case .selectUser(let user):
            return .navigateToDetail(user)
        }
    }
}

// View usage
Button("Load") {
    Task {
        if let effect = await viewModel.input(.loadInitial) {
            handleEffect(effect)  // Handle navigation, alerts, etc.
        }
    }
}
Text("\(viewModel.output.users.count) users")
```

**Key Benefits:**
- ✅ **Consistent** - All ViewModels follow the same Input/Output/Effect shape
- ✅ **Perfect Encapsulation** - State wrapped in Output struct
- ✅ **Clear Naming** - `input()` and `output` communicate purpose
- ✅ **Enforced Effect Handling** - Effects returned, not published
- ✅ **Type-Safe** - Compiler-enforced action and effect types
- ✅ **Testable** - Easy to snapshot state and verify effects
- ✅ **Modern Swift** - @Observable, async/await, swift-dependencies

**Alternative Implementations:** Redux/TCA, MVI, Elm Architecture all implement the same UDF + Effect Management principles with different APIs.

#### 3. **Pagination with Lazy Loading**
```swift
// Trigger pagination when last item appears
.onAppear {
    if user.id == viewModel.displayedUsers.last?.id {
        Task { await viewModel.input(.loadNextPage) }
    }
}

// Statistics Banner
UserStatisticsBanner(
    totalUsersLoaded: viewModel.output.users.count,
    currentPage: viewModel.output.currentPage,
    ...
)
```

#### 4. **Analytics Tracking**
```swift
@MainActor
@Observable
final class ViewModel {
    @Dependency(\.analyticsTracker) var analyticsTracker

    func loadData() async {
        analyticsTracker.trackEvent(.screenUserListViewed, params: [
            "page": currentPage
        ])
    }
}
```

#### 5. **Cache Management**
- **LRU Cache** (nicklockwood/LRUCache) in front of SwiftData and the API
- **Thread-safe** cache access (provided by LRUCache)
- **Eviction** of least-recently-used entries

#### 6. **Arcana UI Theme**
- **Purple Gradient** backgrounds with mystical aesthetic
- **Gold & Violet Accents** for interactive elements
- **Custom Typography** with SF Pro (rounded design)

### 📊 View Architecture Diagrams

Comprehensive architecture diagrams are available below:

#### 1. Overall Architecture

![Overall Architecture](docs/diagrams/01-overall-architecture.png)

*[View Mermaid Source](docs/architecture/01-overall-architecture.mmd)*

---

#### 2. Clean Architecture Layers

![Clean Architecture Layers](docs/diagrams/02-clean-architecture-layers.png)

*[View Mermaid Source](docs/architecture/02-clean-architecture-layers.mmd)*

---

#### 3. Pagination System

![Pagination System](docs/diagrams/03-pagination-system.png)

*[View Mermaid Source](docs/architecture/03-pagination-system.mmd)*

---

#### 4. Data Flow

![Data Flow](docs/diagrams/04-data-flow.png)

*[View Mermaid Source](docs/architecture/04-data-flow.mmd)*

---

#### 5. Offline-First Sync

![Offline-First Sync](docs/diagrams/05-offline-first-sync.png)

*[View Mermaid Source](docs/architecture/05-offline-first-sync.mmd)*

---

#### 6. Dependency Graph

![Dependency Graph](docs/diagrams/06-dependency-graph.png)

*[View Mermaid Source](docs/architecture/06-dependency-graph.mmd)*

---

#### 🔧 Regenerate Diagrams

To regenerate PNG diagrams from Mermaid source files:

```bash
# Install mermaid-cli (if not already installed)
npm install -g @mermaid-js/mermaid-cli

# Generate all diagrams
for file in docs/architecture/*.mmd; do
  filename=$(basename "$file" .mmd)
  mmdc -i "$file" -o "docs/diagrams/${filename}.png" -b transparent -w 1200
done
```

#### Detailed Documentation
📖 Read the complete [Architecture Documentation](docs/ARCHITECTURE.md)

---

## ✅ Input Validation

This application implements **production-ready input validation** following Apple's SwiftUI best practices:

### Key Features

- **Real-time validation** - every edit goes through `UserFormViewModel` → `UserValidator`; no manual trigger
- **Inline errors** - an invalid field gets a red outline and its message below it; an untouched empty form shows no errors
- **Save gating** - Save stays disabled until first name, last name and email are filled in and valid

#### 🔒 Validation Rules

| Field | Rules | Error Messages |
|-------|-------|----------------|
| **First Name / Last Name** | Required, 1–100 chars, letters, spaces, `-` and `'` only | "This field is required"<br>"Maximum 100 characters allowed"<br>"Invalid name format" |
| **Email** | Required, max 255 chars, `name@domain.tld` format, no consecutive dots | "This field is required"<br>"Maximum 255 characters allowed"<br>"Invalid email address format" |

The avatar URL field is optional and not validated.

### Implementation Pattern

```swift
@MainActor
@Observable
final class UserFormViewModel {
    enum Input {
        case updateFirstName(String)
        case updateEmail(String)
        case submit
        case validateAll
    }

    struct Output {
        var firstName: String = ""
        var email: String = ""
        var firstNameError: String?
        var emailError: String?
        var isValid: Bool = false
    }

    private(set) var state = Output()

    func input(_ action: Input) async -> Effect? {
        switch action {
        case .updateFirstName(let value):
            state.firstName = value
            validateFirstName()

        case .validateAll:
            validateAll()

        case .submit:
            if state.isValid {
                createUser()
            }
        }
    }

    private func validateFirstName() {
        if case .failure(let error) = UserValidator.validateName(state.firstName) {
            state.firstNameError = error.message
        } else {
            state.firstNameError = nil
        }
        updateFormValidity()
    }
}
```

### SwiftUI Integration

```swift
struct UserFormView: View {
    @State private var viewModel: UserFormViewModel

    var body: some View {
        Form {
            TextField("First Name", text: Binding(
                get: { viewModel.state.firstName },
                set: { viewModel.send(.updateFirstName($0)) }
            ))
            .textFieldStyle(.roundedBorder)
            if let error = viewModel.state.firstNameError {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
            }

            Button("Create User") {
                viewModel.send(.submit)
            }
            .disabled(!viewModel.state.isValid)
        }
    }
}
```

### Apple Best Practices Followed

- ✅ **Validate as the user types** - Real-time validation with @Observable
- ✅ **Separate validation state from UI** - Validation logic in ViewModel
- ✅ **Use native TextField features** - Error messages and visual feedback
- ✅ **Track user interaction** - Validation after first interaction
- ✅ **Accessibility identifiers** - every form field has one, used by the UI tests

---

## 🛠 Technology Stack

### Core Technologies
| Category | Technology | Purpose |
|----------|-----------|---------|
| **Language** | Swift 5.9+ | Modern, safe, performant |
| **UI Framework** | SwiftUI | Declarative UI |
| **Architecture** | Clean Architecture + MVVM | Maintainable, testable |
| **Async** | async/await | Concurrency |
| **DI** | swift-dependencies | Dependency injection |

### Data Layer
| Category | Technology | Purpose |
|----------|-----------|---------|
| **Local DB** | SwiftData | Modern persistence |
| **HTTP Client** | Alamofire | Networking |
| **Serialization** | Codable | JSON parsing |
| **Caching** | LRUCache | Performance optimization |

### Infrastructure
| Category | Technology | Purpose |
|----------|-----------|---------|
| **Network Monitoring** | NWPathMonitor | Connectivity detection |
| **Network Logging** | Alamofire EventMonitor | Request/response logging |
| **Navigation** | NavigationStack | Type-safe navigation |
| **Analytics** | SwiftData | Event tracking |
| **Package Manager** | SPM | Dependency management |

### Testing
| Category | Technology | Purpose |
|----------|-----------|---------|
| **Unit Tests** | XCTest | Test framework |
| **Unit Tests (new)** | Swift Testing (`@Test`) | Test framework |
| **UI Tests** | XCUITest | View testing |
| **Async Testing** | XCTest async | Concurrency testing |

### Documentation
| Category | Technology | Purpose |
|----------|-----------|---------|
| **API Docs** | DocC | Swift documentation |
| **Diagrams** | Mermaid | Architecture diagrams |
| **Build** | Xcode | Build automation |

---

## 🚀 Getting Started

### Prerequisites

- **Xcode** 26.1 or later
- **iOS** 26.1+ (deployment target)
- **Swift** 5.9+
- **CocoaPods** or **Swift Package Manager**

### Quick Start

1. **Clone the repository**
   ```bash
   git clone https://github.com/jrjohn/arcana-ios.git
   cd arcana-ios
   ```

2. **Open in Xcode**
   ```bash
   open arcana-ios.xcodeproj
   ```

3. **Install dependencies**
   ```bash
   # SPM dependencies are resolved automatically
   # Or manually: File → Packages → Resolve Package Versions
   ```

4. **Run the app**
   - Select target: `arcana-ios`
   - Select simulator: iPhone 17
   - Press `⌘ + R`

5. **Run tests**
   ```bash
   xcodebuild -project arcana-ios.xcodeproj -scheme arcana-ios -destination 'platform=iOS Simulator,name=iPhone 17' test
   # or
   # Press ⌘ + U in Xcode
   ```

### Configuration

The app uses environment-specific configuration files for all settings including API, logging, analytics, and feature flags.

#### Environment Configuration Files

- **Config.plist** - Base configuration (shared settings)
- **Config-Development.plist** - Development environment (verbose logging enabled)
- **Config-Staging.plist** - Settings for a staging environment (info-level logging); no build configuration selects it yet
- **Config-Production.plist** - Production environment (logging disabled)

#### Network Logging

The app includes a **NetworkLogger** that integrates with Alamofire to log all HTTP requests and responses. Logging can be controlled via configuration:

```xml
<!-- Config-Development.plist -->
<key>Logging</key>
<dict>
    <key>Enabled</key>
    <true/>
    <key>LogHeaders</key>
    <true/>
    <key>LogBody</key>
    <true/>
    <key>LogLevel</key>
    <string>verbose</string>
</dict>
```

**Features:**
- Logs request URL, method, headers, and JSON body
- Logs response status, headers, body, and duration
- Pretty-prints JSON for readability
- Automatically redacts sensitive headers (Authorization, API keys, cookies)
- Supports multiple log levels: verbose, info, error, none
- Environment-specific settings (enabled in dev, disabled in production)
- Uses OSLog for system integration

**Example Output:**
```
🚀 REQUEST
├─ URL: https://reqres.in/api/users?page=1
├─ Method: GET
├─ Headers:
│  ├─ Content-Type: application/json
│  ├─ x-api-key: ***REDACTED***
└─ Body: None

📥 RESPONSE ✅
├─ URL: https://reqres.in/api/users?page=1
├─ Status Code: 200 ✅
├─ Duration: 0.342s
└─ Body:
{
  "page": 1,
  "per_page": 6,
  "data": [...]
}
```

See `arcana-ios/Sources/ArcanaCore/Network/NetworkLogger.swift` for implementation details.

---

## 📚 Documentation

### Generated Documentation

All documentation is **automatically generated** and available in the `docs/` directory:

#### API Documentation
```bash
# Generate API docs:
xcodebuild docbuild -scheme arcana-ios -destination 'platform=iOS Simulator,name=iPhone 17'

# View API docs:
open .build/documentation/index.html
```

#### Architecture Diagrams
```bash
# Generate PNG diagrams:
npm run generate-diagrams

# View diagrams:
open docs/diagrams/
```

### Manual Documentation

- 📖 [Architecture Guide](docs/ARCHITECTURE.md) - Comprehensive architecture documentation
- 🎨 [Mermaid Diagrams](docs/architecture/) - Source diagrams
- ⚙️ [Configuration Guide](CONFIGURATION_GUIDE.md) - Environment-specific configuration management
- 🌍 [Internationalization Guide](I18N_GUIDE.md) - Localized strings in `en` and `zh-Hans`, and the tests that guard them
- 🏗️ [Architecture Compliance](ARCHITECTURE_COMPLIANCE.md) - Earlier hand-written compliance notes; the enforced check is arch-qube in CI
- 📝 [Configuration Migration](CONFIGURATION_MIGRATION.md) - Hardcoded values migration report
- ♿ [Accessibility Identifiers](ACCESSIBILITY_IDENTIFIERS.md) - UI testing accessibility guide
- 🎯 [Architecture Evaluation](ARCHITECTURE_EVALUATION.md) - Comprehensive pros/cons analysis of the architecture

---

## 📁 Project Structure

```
arcana-ios/
├── arcana-ios/
│   └── Sources/
│       ├── ArcanaCore/                # Core framework
│       │   ├── DI/                   # Dependency injection
│       │   ├── Network/              # Network monitoring
│       │   └── Remote/               # API services
│       │
│       ├── ArcanaDomain/             # Business logic
│       │   ├── Model/                # Domain models
│       │   ├── Service/              # Domain services
│       │   └── Validation/           # Input validators
│       │
│       ├── ArcanaData/               # Data layer
│       │   ├── Local/                # SwiftData entities
│       │   ├── Remote/               # API data sources
│       │   └── Repository/           # Repository implementations
│       │
│       └── ArcanaPresentation/       # UI layer
│           ├── Screens/              # Views + ViewModels
│           ├── Components/           # Reusable components
│           └── Theme/                # UI theming
│
├── docs/                             # Documentation
│   ├── api/                          # API documentation
│   ├── architecture/                 # Mermaid diagram sources
│   ├── diagrams/                     # Generated PNG diagrams
│   └── ARCHITECTURE.md               # Architecture guide
│
├── arcana-ios.xcodeproj/            # Xcode project
└── README.md                         # This file
```

### Key Directories Explained

| Directory | Purpose |
|-----------|---------|
| `ArcanaCore/` | Core framework with DI and networking |
| `ArcanaDomain/` | Business logic (zero UIKit/SwiftUI dependencies) |
| `ArcanaData/` | Data layer with repositories and data sources |
| `ArcanaPresentation/` | SwiftUI views and ViewModels |
| `docs/` | Auto-generated documentation and diagrams |

---

## 🔨 Building

### Build Variants

```bash
# Debug build (with logging)
xcodebuild -project arcana-ios.xcodeproj -scheme arcana-ios -configuration Debug

# Release build (optimized)
xcodebuild -project arcana-ios.xcodeproj -scheme arcana-ios -configuration Release
```

### Build Outputs

| Task | Output Location |
|------|----------------|
| Debug Build | `build/Debug-iphonesimulator/arcana-ios.app` |
| Release Build | `build/Release-iphoneos/arcana-ios.app` |
| Test Results | `build/Logs/Test/` |

### Xcode Tasks

```bash
# Clean build
xcodebuild clean -project arcana-ios.xcodeproj -scheme arcana-ios

# Build
xcodebuild build -project arcana-ios.xcodeproj -scheme arcana-ios

# Test
xcodebuild test -project arcana-ios.xcodeproj -scheme arcana-ios \
  -destination 'platform=iOS Simulator,name=iPhone 17'

# Archive
xcodebuild archive -project arcana-ios.xcodeproj -scheme arcana-ios \
  -archivePath build/arcana-ios.xcarchive
```

---

## 🧪 Testing

### Automated Testing & Coverage

📊 **[View Interactive Test Coverage Report](docs/test-coverage.html)** | 📄 **[Detailed Coverage Analysis](COVERAGE_ANALYSIS.md)** | 📋 **[Testing Guide](TESTING.md)**

The project includes **automated test execution and coverage report generation** with a simple Makefile:

#### Quick Start

```bash
# Run all tests with coverage and auto-generate HTML report
make test

# Run only unit tests
make test-unit

# Run only UI tests
make test-ui

# Generate coverage report from latest test run
make coverage
```

After running tests, an **interactive HTML coverage report** is automatically generated at `docs/test-coverage.html` with:
- 🎨 Color-coded coverage visualization
- 📊 File-by-file breakdown
- 📈 Overall statistics
- 🔍 Sortable tables

#### Coverage Summary

Measured 2026-12-26 (`xcodebuild test -only-testing:arcana-iosTests`, iPhone 17 simulator, Xcode 27.3):

- **Unit tests**: 362 tests in 40 suites, all passing (2 tests were added on 2026-12-28, after this measurement)
- **App target (`arcana-ios.app`) line coverage from unit tests**: 45.75% (3,784 / 8,271 lines) — SwiftUI views are mostly exercised by the UI tests, not counted here
- CI (Jenkins) runs the full scheme, unit + UI tests, on every build and publishes coverage to SonarQube

### Test Structure

```
arcana-iosTests/
├── Core/          AppError, Analytics, PersistentAnalyticsTracker, ApiService, NetworkLogger, Extensions
├── Domain/        User, UserValidator, UserServiceImpl
├── Presentation/  MainViewModel, UserListViewModel, UserFormViewModel, ArcanaTheme
├── Mocks/         Mock DAOs, repository and analytics tracker
├── Offline/       offline changes through the real service, SwiftData, Alamofire and URLSession
├── OfflineFirstUserRepositoryTests.swift   cache / local / remote / offline queue + sync
├── AppRouteTests.swift, AppConfigurationTests.swift, ComprehensiveCoverageTests.swift
arcana-iosUITests/  XCUITest end-to-end flows
```

### Testing Highlights

- ✅ **Domain Model Tests** - Comprehensive User model testing (Codable, Hashable, DTO)
- ✅ **Validation Tests** - Email, name, and full user validation with edge cases
- ✅ **Service Tests** - Business logic with analytics tracking verification
- ✅ **Error Handling** - All error types, URLError conversion, HTTP mapping
- ✅ **Mock Implementations** - High-quality test doubles for dependencies
- ✅ **Edge Cases** - Unicode, boundaries, empty values, pagination limits
- ✅ **Async Tests** - async/await tests with Swift Testing

---

## 📊 Analytics

This app includes an **on-device analytics system** using SwiftData:

### Features

- ✅ **Event Tracking** - Screen views, user actions, errors
- ✅ **Performance Metrics** - Local database query duration (`database_query_duration`)
- ✅ **Error Tracking** - Comprehensive error logging with context
- ✅ **Offline Support** - Events persisted locally with SwiftData
- ✅ **Session Tracking** - Every event carries a session id; `startNewSession()` rotates it

### Usage Example

```swift
@MainActor
@Observable
final class UserListViewModel {
    @Dependency(\.analyticsTracker) var analyticsTracker

    func send(_ input: Input) {
        switch input {
        case .loadInitial:
            analyticsTracker.trackScreen("User List")
            await loadUsers()

        case .selectUser(let user):
            analyticsTracker.trackEvent(.userSelected, params: [
                "userId": user.id,
                "email": user.email
            ])
        }
    }

    private func loadUsers() async {
        do {
            let users = try await userService.getUsers()
            analyticsTracker.trackEvent(.screenUserListViewed, params: [
                "count": users.count
            ])
        } catch {
            analyticsTracker.trackError(error)
        }
    }
}
```

### Architecture

```
ViewModels
    ↓
PersistentAnalyticsTracker
    ↓
SwiftData (Local Storage)
```

Events are stored on the device only. `markEventsSynced(_:)` exists for a future uploader, but no
upload to an analytics server is implemented.

---

## 🤝 Contributing

Contributions are welcome! Please follow these guidelines:

### Setup Development Environment

1. Fork the repository
2. Create a feature branch: `git checkout -b feature/amazing-feature`
3. Follow the existing code style
4. Write/update tests
5. Update documentation
6. Commit changes: `git commit -m 'Add amazing feature'`
7. Push to branch: `git push origin feature/amazing-feature`
8. Open a Pull Request

### Code Style

- Follow [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/)
- Use meaningful variable/function names
- Add documentation comments for public APIs
- Keep functions small and focused
- Write tests for new features
- Use Swift 6 strict concurrency

### Pull Request Checklist

- [ ] Code follows project style
- [ ] Tests pass
- [ ] New tests added for new features
- [ ] Documentation updated
- [ ] No build warnings

---

## 📄 License

```
MIT License

Copyright (c) 2024 Arcana Project

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

---

## 🙏 Acknowledgments

- **SwiftUI** - Modern declarative UI framework
- **Alamofire** - Elegant HTTP networking in Swift
- **SwiftData** - Modern data persistence
- **swift-dependencies** - Dependency injection framework
- **LRUCache** - High-performance caching
- **Mermaid** - Beautiful diagrams from text

---

## 📞 Contact & Support

- **Issues**: [GitHub Issues](https://github.com/jrjohn/arcana-ios/issues)
- **Discussions**: [GitHub Discussions](https://github.com/jrjohn/arcana-ios/discussions)
- **Documentation**: [Architecture Guide](docs/ARCHITECTURE.md)

---

<div align="center">

**Built with ❤️ using Swift & SwiftUI**

[⬆ Back to Top](#arcana-ios)

</div>
