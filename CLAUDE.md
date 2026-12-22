# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

DebtsBook is an iOS app (SwiftUI + SwiftData) for tracking shared expenses with friends and personal spending with group budgets. All data lives on-device in SwiftData first — no account is required to use the app. An optional Supabase backend layered on top lets a user sign in to back up and sync all of their data (friends, groups, budgets, expenses, activity) to their account, and link up with one other person per friend to keep a shared expense history in sync between both of their devices.

Signed out, the app is personal only: the Friends tab shows a sign-in card and new expenses are "Just me". Friends, shared expenses and shared budgets need an account. Signing out backs up first, then removes friend data from the device (`AccountOwnership.removeFriendData`, no tombstones); signing back in brings it back. A fresh install opens the welcome setup (`OnboardingView`: profile, budgets, Apple Pay Import, friends); Settings › Setup guide reruns it, and Reset App starts it again.

## Commands

Build and test via `xcodebuild` (no CocoaPods/SPM CLI workflow beyond what Xcode resolves automatically):

```sh
# Build for testing
xcodebuild build-for-testing -scheme DebtsBook -project DebtsBook.xcodeproj -destination 'platform=iOS Simulator,name=<device>'

# Run the full test suite
xcodebuild test-without-building -scheme DebtsBook -project DebtsBook.xcodeproj -destination 'platform=iOS Simulator,name=<device>'

# Run a single test (Swift Testing syntax)
xcodebuild test-without-building -scheme DebtsBook -project DebtsBook.xcodeproj -destination 'platform=iOS Simulator,name=<device>' -only-testing:DebtsBookTests/ExpenseModelTests/splitEquallyOwesHalf
```

Pick an available simulator name with `xcrun xctrace list devices`. Tests use the **Swift Testing** framework (`import Testing`, `@Test`, `#expect`), not XCTest — see `DebtsBookTests/`.

In practice it's usually faster to open `DebtsBook.xcodeproj` in Xcode and use ⌘B / ⌘U.

### Data writes go through DataStore

Views change data only through `DataStore` (`DebtsBook/DebtsBook/Services/DataStore.swift`): `DataStore.insert`, `DataStore.delete`, and `DataStore.commit` after editing properties. It schedules a sync, which saves (logging the change as dirty/tombstone via `SyncChangeTracker`) and uploads. CI runs `scripts/check-data-store.sh`, which fails on `modelContext.insert/delete` in views.

### CI

GitHub CI (`.github/workflows/ios.yml`) builds and tests on PRs into `main`, with the Xcode on `macos-latest`, which can be older than the local one. A view with a plain `private var` stored property (no property wrapper) gets a private synthesized initializer; newer Xcode lets `#Preview` use it, CI's doesn't. Give such views an explicit initializer.

### TestFlight

`.github/workflows/testflight.yml` archives the Release build and uploads it to TestFlight. It only runs by hand (Actions › TestFlight › Run workflow) from `main` or `epic/apple-pay-logging`, after the repo owner approves the `testflight` environment. Secrets: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (App Store Connect API key, Admin role for cloud signing), `SUPABASE_PROD_URL`, `SUPABASE_PROD_ANON_KEY` (written into `Secrets.swift` for the run). The build number is the run number; bump `MARKETING_VERSION` in a PR as before. Apply production migrations before running it.

### App Store listing

`.github/workflows/app-store.yml` (Actions › App Store › Run workflow, from `main`, same `testflight` approval) updates the listing with fastlane `deliver`: text from `fastlane/metadata/en-AU/` and `review_information/`, screenshots from `fastlane/screenshots/en-AU/` (iPhone 6.9" and iPad 13", sample data only; the repo is public). Inputs: version, TestFlight build number, and Submit for review (off by default). Releases are phased and manual after approval. App Privacy labels can only be changed in App Store Connect.

### UI test rules

UI tests (`DebtsBookUITests/`, launched with `-uiTesting`) must stay stable on slow CI runners:
- Never use fixed timers, in tests or in test-only hooks in the app. Wait for something visible (`waitForExistence(timeout: 15)`).
- The test drives triggers (a tap, backgrounding and reopening the app); the app must not change state on its own clock in test mode.
- Put logic in unit tests; keep UI tests to checking that screens are wired up.
- The welcome setup never opens under tests; a UI test opts in with the `-showOnboarding` launch argument.
- CI retries a failing test once (`-retry-tests-on-failure`) and uploads `TestResults.xcresult` on failure. Open it for screenshots before guessing.

### Buttons

- Add Expense lives only in the round glass + beside the tab bar (`MainTabBar`, a custom bar; the system one is hidden). UI tests tap tabs by identifier (`tab.friends`, `tab.expenses`, `tab.settings`, `tab.addExpense`). Don't add floating buttons over content. A screen that should pre-pick a friend uses `.addExpensePicksFriend(friend)`. Each tab root owns a typed `NavigationStack(path:)` with value-based first-level links, and clears it on `tabReselectCount` so tapping the selected tab again pops back to its first screen.
- Full-width form actions (Create, Sign In, Confirm) use `.buttonStyle(.borderedProminent)` with `.controlSize(.large)`.
- Don't hand-roll button padding or font sizes.
- Secondary actions use `.dbSecondaryButton()`; filled destructive actions tint with `.dbDestructive`.

### Keyboard

Every screen with a text field must let people hide the keyboard: a Done button above it (`.keyboardDoneButton()`, or a `ToolbarItemGroup(placement: .keyboard)` that clears focus). Don't focus a field programmatically when a screen opens; SwiftUI then skips the keyboard toolbar.

### Design system (Swiss Blue)

Tokens and components live in `DebtsBook/Views/DesignSystem/` (`Theme.swift`, `Components.swift`).
- Neutral and money colors come from the `DB*` asset colors (light and dark): `.dbBackground`, `.dbSurface`, `.dbInk`, `.dbMuted`, `.dbSeparator`, `.dbPositive` (you're owed), `.dbNegative` (you owe, red text), `.dbDestructive` (filled red buttons).
- Brand colors follow the accent the user picks (`Personalization`, device-only `UserDefaults`, in `DesignSystem/Personalization.swift`): `.dbAccent`, `.dbBrand`, `.dbBrandDeep`, `.dbBrandTint`. Never use `Color.accentColor` or hard-code `.blue`, `.green`, `.red` or system background colors. Group colors (`GroupStyle`) are the exception, and also color the `SettingsIcon` tiles.
- Amounts use the user's currency (`AppCurrency.code`). `Expense.amount` is always in it: an expense paid in another currency (migration 0026) is converted once when saved (`CurrencyConversion.homeAmount`: amount × rate × (1 + fee%)) and keeps `foreignAmount` / `foreignCurrency` / `exchangeRate` / `feePercent` for display only. A budget's `currencyCode` / `feePercent` only picks the currency new expenses in it start in.
- Every button has an icon (`Button(title, systemImage:)`; inside Lists add `.labelStyle(.titleAndIcon)`, which `.dbSecondaryButton()` already does). Destructive rows use `DestructiveLabel` so they stay red whatever the accent.
- Settings rows use `SettingsRowLabel` (colored tile, title, optional caption).
- Sizes come from `DBMetrics` (22pt cards, 12pt avatar tiles, field and small radii). Icons and avatars are rounded squares (`RoundedRectangle.dbTile(size:)`), not circles.
- Lists and forms: `.dbScreenBackground()` on the List/Form, `.dbCardRow()` on each Section (or row), `SectionLabel("…")` as the section header. Non-list sheets add `.presentationBackground(Color.dbBackground)`.
- Money: `AmountText` for amounts in rows, `.dbNumberStyle()` on any other currency `Text`, `SummaryCard` for the big brand card at the top of a screen, `Chip` for status on it, `IconTile` for the big symbol on sign-in/lock/invite screens.
- `DBAppearance.apply()` (called at launch) styles UIKit chrome SwiftUI can't: large titles and segmented controls.

### Local setup

Supabase-backed features (auth, friend linking, sync) require `DebtsBook/DebtsBook/Secrets.swift`, copied from `Secrets.swift.example` and filled in with each Supabase project's URL/anon key. This file is git-ignored.

There are two Supabase projects: **staging** (Debug builds: Xcode, simulators) and **production** (Release builds: TestFlight, App Store). Apply new migrations and deploy Edge Functions to staging first, test there, then repeat on production. Each project has its own `WEBHOOK_SECRET` and database webhook. Without it, sync-related code won't have valid credentials — the rest of the app (adding friends/expenses/groups/budgets locally) doesn't depend on it.

## Architecture

### Local-first data model (SwiftData)

All domain models live in `DebtsBook/Models/` as `@Model` classes: `Friend`, `Expense`, `ExpenseGroup`, `Budget`, `Activity`, `PendingExpense`, plus `SyncTombstone` (a local delete waiting to be pushed). The single `ModelContainer` is created once in `DebtsBookApp.swift` (`AppModelContainer`) and injected via `.modelContainer(container)`; views read/write it through `@Environment(\.modelContext)` and `@Query`.

Key relationships and rules:
- `Expense.friend` / `Expense.group` and `Budget.group` are `@Relationship(deleteRule: .nullify)` — deleting a friend or group must not leave a dangling reference. `DataIntegrityService.repairDanglingRelationships` runs once at launch (only on the real on-disk store, not in tests) to fix up any data saved before this rule existed; don't remove it without understanding that history.
- Labels (`BudgetLabel`, migration 0027) split one budget into parts (Clothes, Fun…). An expense has at most one label, always from its own budget: `SyncChangeTracker` clears it when the expense moves to another budget. Labels never change a limit; `labelBreakdown` in `BudgetPlan.swift` computes the split. Synced as `budget_labels`, `personal_expenses.label_id` and, for shared expenses, your own `shared_expense_groups.label_id`. Shared budgets have no labels.
- `Expense.isPersonal` (no `friend`) means no debt exists — budgets only ever count personal expenses, never friend-shared ones (see `exceededBudgetWarnings` in `BudgetModel.swift`).
- Budgets are one limit per group (`BudgetPlan.swift`). `setGroupLimit` writes a converted `Budget` row for each of week, month and year, so the stored shape and sync are unchanged; `groupLimit` reads the row for a period (or converts another). The total budget is the sum of group limits; an overall (`group == nil`) budget is only a fallback when no group has a limit. Which rhythm a limit was typed in (`BudgetRhythm`) and the budget order (`BudgetOrder`) are device-only `UserDefaults`. `budgetOverview` / `budgetForecast` / `budgetInsights` power the Expenses tab and Insights (fixed budgets' spending shows under the card's bar, never in its total; bar colours come from `BudgetBarLevel`); keep that logic there, unit-tested, not in views.
- `owedAmount` / `signedAmount` / `loggedAmount` on `Expense` encode the splitting logic (`.equally` halves the amount, `.fullAmount` doesn't) and are the source of truth for balances — read these before changing split behavior instead of recomputing it elsewhere.
- `Activity` is an append-only log of expense actions (created/updated/deleted/paid/settledUp) rendered in the Activity tab; its `performedByMe` flag flips the wording between "You added…" and "`<friend>` added…" for entries pulled from a linked friend's side.

### Test host and in-memory container

`TestSupport.swift` detects the XCTest bundle host (`XCTestConfigurationFilePath` env var) and both the app and tests share one in-memory `ModelContainer` (`TestModelContainer.shared`) — SwiftData traps if two containers for the same `@Model` types are alive in one process. All containers (app, tests, UI tests, previews) build their schema from `AppModelContainer.modelTypes`; when adding a new `@Model` type, add it there.

### Optional Supabase sync layer

Everything under `DebtsBook/DebtsBook/Services/` (note: nested one level deeper than `Models`/`Views`) is the sync layer, built on `supabase-swift`:

- `SupabaseManager` — holds the single `SupabaseClient`, built from `Secrets.swift`.
- `AuthService` — magic link (OTP), Sign in with Apple, session restore/URL-callback handling (`debtsbook://login-callback`), and account deletion (calls the `delete-account` Edge Function).
- `AccountOwnership` — the local store belongs to one account at a time (`dataOwnerUserID`). Nothing syncs until the signed-in account is confirmed as the owner; a different account with local data gets `AccountSwitchView` first, since syncing another account's store would delete its shared expenses locally.
- `SyncCoordinator` — runs the whole sync (`syncAll`): save, owner push, pull friends, pull each linked friend's expenses/activities, owner pull. Never overlaps (a request mid-sync queues one more run). `scheduleSync` debounces edits (2s); also runs on sign-in, network reconnect, and background refresh.
- `SyncChangeTracker` — observes saves and marks changed `SyncedModel` rows `isDirty`, and records deletes of synced rows as `SyncTombstone`s. `Expense.syncTable` moves between `personal_expenses` (no linked friend) and the connection-shared `expenses`.
- `OwnerSyncService` — syncs everything not shared through a connection (friends, groups, budgets, personal/unlinked expenses and activity) to the owner-only tables from migrations 0010/0011: pushes dirty rows and tombstones (`deleted_at`), pulls with a per-table since-cursor. Talks to the server through the `SyncBackend` protocol (faked in tests).
- `SyncStatus` — observable state for the Settings `SyncStatusRow` and `SyncIcon`: syncing/failed, last synced, pending change count, online (via `NWPathMonitor`).
- `NotificationService`: push permission and this device's row in `device_tokens`, including its per-type switches (`notify_expense_changes`, `notify_paid`, `notify_settled_up`, and since 0024 `notify_friend_requests`, `notify_reminders`, `notify_budgets`). Pushes are sent and filtered server-side by the `notify-activity` Edge Function.
- `ReviewReminder`: the weekly local notification while Apple Pay payments sit in Pending (after 3 days, 6 pm, at most one a week). `ReviewReminderPlan` works out the dates (unit-tested); it is rescheduled on every save, and needs Allow Notifications plus its own switch (`notifyPendingReview`, device-only). Works signed out, so Settings › Notifications always shows and hides the friend switches without an account.
- `PaymentNotification`: optional local notification after each captured payment (`notifyEachPayment`, off by default), sent only when the shop has a usual budget or friend and isn't logged automatically (`AutoLog.willLog`, which `ReviewReminder` skips too). Its buttons (Log to…, Split with…, Later) run in the background from `NotificationService`'s delegate, find the payment by merchant, amount and date, and do exactly what the button said or leave it pending. Each pair of titles is its own notification category.
- `ProfileService`: your display name and photo (migration 0022, `set_display_name` / `set_avatar`), and connected friends' photos. Photos live in the private `avatars` storage bucket at `<user id>/avatar.jpg`.
- `ExchangeRateService`: today's rate per currency pair from Frankfurter (free, no key; only the two codes are sent), cached in `UserDefaults` for offline use. Currencies outside `CurrencyConversion.liveCodes` take a typed rate.
- `SharedBudgetService`: shared budgets with one connected friend (migration 0023). Server-first: they live in `shared_budgets` (RLS: the two members only) with a per-account device cache in `UserDefaults`, not in SwiftData. `Expense.sharedBudgetID` tags a shared expense (synced as `shared_budget_id`; the full amount counts). A server trigger logs `budgetCreated` / `budgetUpdated` / `budgetDeleted` activities. Refreshed by `syncAll`, cleared on sign out. They show on the friend's page only, not the Expenses tab, whose budgets are your own (Add budget there makes personal ones).
- `ConnectService` — creates a shared `connections` row plus a redeemable invite code per friend; `redeemInvite` calls a Postgres RPC. A connection has at most two members (`user_a`/`user_b`).
- `FriendRequestService` — friend requests by @username only (migrations 0017 to 0020); emails are never used to find anyone or shown to anyone. Usernames are set through `set_username` (profiles stay read-only for clients). `send_friend_request_to_username` needs your own username and enforces: not already connected, 20 sends a day, no re-asking someone who declined you within 30 days, blocked after 5 declines in 30 days. `search_usernames` autocompletes (prefix from 3 characters, 5 results, opt-out via `discoverable`, 60 searches an hour, connected people marked). Accepting reaches the same end state as `redeem_invite`. Also sends `reminders` (push to a connected friend, once a day, enforced by RLS). `notify-activity` handles INSERT webhooks on `activities`, `reminders` and `friend_requests`.
- `FriendSyncService` — pushes/pulls `Friend` rows keyed by `remoteID`, and resolves `linkedUserID` once an invite is redeemed.
- `ExpenseSyncService` — pushes/pulls `Expense` rows for a linked friend's connection; server is authoritative for anything previously synced (a synced expense missing from a fresh pull gets deleted locally).
- `ActivitySyncService` — same pattern for `Activity`.
- `DataIntegrityService` — the launch-time repair pass described above.
- `BackupService` — local JSON export/import of the whole SwiftData store (independent of Supabase).

The sync flow has a specific ordering that matters when touching this code:
1. History (expenses/activity) is **not** pushed to a newly-created invite — the other person's real user ID doesn't exist yet, so a "friend paid" expense couldn't resolve a payer.
2. Once the invite is redeemed, the next `FriendSyncService.pullFriends` notices `linkedUserID` resolving for the first time and re-pushes that friend's full expense/activity history in one go.
3. `push(expense:)` / sync methods across these services guard on `friend.linkedUserID != nil`, not just `connectionID`, for this reason — don't relax that guard without preserving the ordering.
4. Disconnecting a friend clears `connectionID`/`linkedUserID` and nulls out `remoteID` on that friend's expenses/activities (their Supabase rows cascade-delete via `connections`), while keeping the local copy each side has already synced.
5. `ExpenseSyncService` tracks in-flight `remoteID`s (`pendingPushIDs`) so a pull racing an unfinished push can't delete the local row out from under it.
6. Owner tables soft-delete (`deleted_at` tombstones), but the connection-shared `expenses`/`activities` still use hard deletes plus reconcile on pull, until builds that don't understand `deleted_at` are gone.
7. A shared expense or activity sets `needsSharedPush` before each upload and clears it only when the server confirms. `syncAll` retries those first (`pushPending`), and pulls neither delete nor overwrite them. Shared deletes keep their `SyncTombstone` until a hard delete succeeds (`SyncBackend.hardDelete`), and pulls don't re-insert a row with a pending tombstone. This is what keeps offline changes from being lost or coming back.

Edge Functions live in `supabase/functions/`: `notify-activity` (APNs pushes, triggered by the database webhook) and `delete-account` (deletes the calling user, letting foreign keys cascade all of their data, and revokes Sign in with Apple tokens first, best effort). Their secrets are set with `supabase secrets set`, never committed.

RLS policies backing all of this live in `supabase/migrations/`, applied in numeric order — the SQL comments there call out ordering hazards (e.g. `0002_shared_expenses.sql` is destructive and only safe to run once on a fresh project). When changing sync behavior, check whether the corresponding policy/columns need a new migration file rather than editing an already-applied one.

### View structure

Views are grouped by feature under `DebtsBook/Views/` (`Friends/`, `Groups/`, `Expenses/`, `Activity/`, `Settings/`), each typically with `...View` (list), `...DetailView`, `...NewView`, `...EditView`. `RootView` gates the UI on session restore → optional Face ID lock (`AppLock` in `Settings/SecurityView.swift`: `requireFaceID`, a lock delay, and `PrivacyShield`, a brand cover in its own window while the app isn't active) → `MainTabView`, and, once sign-in flips true and `AccountOwnership` is confirmed, triggers `SyncCoordinator.syncAll`. Auth/account screens (`AuthView`, `AccountSwitchView`, `DeleteAccountView`, `SignInRequiredView`, invite flows) live directly under `DebtsBook/DebtsBook/Views/` rather than the feature-grouped `DebtsBook/Views/` tree — check both locations when looking for a view.
