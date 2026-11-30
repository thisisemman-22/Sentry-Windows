# SENTRY Desktop (`campus_parking_desktop`) — Complete Engineering & Frontend Polish Handover for Codex

> **System:** SENTRY (*Smart Entry, Navigation, Tracking, Recognition, and Yard Management* · BatStateU TNEU Alangilan Campus)  
> **App:** Flutter Windows Desktop Application (Security Guard & ICT Administrator Console)  
> **API Contract:** **Contract Version `1.1.0`** — **All 142 Endpoints Implemented & Verified (Zero Omissions)**  
> **Handover Date:** November 30, 2026  
> **Prepared By:** Antigravity (Gemini 4 Neon) after completing the full Contract `1.1.0` logic/API/test pass  
> **Next Owner:** Codex (Frontend Visual Polish, Layout Refinement & UX Craft Pass)

---

## 1. Git State & Guaranteed Rollback / Retrieval Points

All Contract `1.1.0` work has been verified (`flutter analyze`: **0 issues**, `flutter test`: **76/76 passing across 13 suites**), merged into `main`, and preserved under permanent Git refs so any edit can always be inspected or reverted cleanly:

| Git Ref / Artifact | Commit / Target | Purpose |
| :--- | :--- | :--- |
| **`main` (`origin/main`)** | `0381a70` + handover doc commit | Always-green deployable mainline containing PR #4 (all 142 Contract `1.1.0` endpoints). |
| **Annotated Tag `checkpoint/contract-1.1.0-pre-codex`** | `51048a9` | Immutable pre-Codex snapshot of the exact Contract `1.1.0` 142-endpoint implementation. |
| **Preserved Feature Branch `feat/contract-1-1-0-full-alignment`** | `51048a9` (`origin/feat/contract-1-1-0-full-alignment`) | Full Contract `1.1.0` branch kept intact on GitHub & locally. |
| **Prior Release Baseline (`v1.2.0`)** | `d6cb780` | Pre-Contract-`1.1.0` baseline before PR #4. |
| **Merged PR #4** | `https://github.com/thisisemman-22/Sentry-Windows/pull/4` | Full PR diff and verification record. |

### Safe Git Workflow for Codex
```powershell
# Always branch off main before starting frontend edits:
git checkout main
git pull origin main
git checkout -b feat/codex-frontend-polish

# To inspect or compare against the exact pre-Codex Contract 1.1.0 baseline:
git diff checkpoint/contract-1.1.0-pre-codex..HEAD

# To safely restore any single file back to the verified Contract 1.1.0 state:
git checkout checkpoint/contract-1.1.0-pre-codex -- path/to/file.dart

# To revert the entire merge cleanly without rewriting shared history:
git revert -m 1 0381a70
```

---

## 2. What Has Been Built So Far (Full Context)

We have completed **all backend-integration logic, networking, WebSocket live updates, DTOs, repositories, role-scoped navigation, security invariants, and automated tests** up through **Contract `1.1.0` (142 endpoints)**:

### High-Level Architecture
- **Workspace:** `C:\Users\emman\OneDrive\Documents\SENTRY\campus_parking_desktop`
- **State Management & DI:** `flutter_riverpod` (`lib/app/providers.dart`)
- **HTTP Stack:** `dio` (`lib/core/network/api_client.dart`, `api_envelope.dart`, `phase4_contract.dart`)
  - Default local dev FastAPI URL: `http://127.0.0.1:8765` (all paths prefixed `/api/v1`)
  - Default WebSocket URL: `ws://127.0.0.1:8765/api/v1/ws/updates`
  - **Production-first fail-closed default:** `config/local.example.json` and `AppConfig.fromEnvironment()` default to `APP_ENV=production` and `DATA_SOURCE=real` (zero prefilled mock data or mock badges).
  - **Single-flight token refresh:** `POST /api/v1/auth/refresh` runs single-flight with `0` retry grace; read-only `GET` retries at most once; mutations (`POST`/`PATCH`/`DELETE`) never auto-replay; `401` after refresh failure (including FastAPI local dev server restart with new JWT key) clears tokens and returns cleanly to `LoginScreen`.
  - **Envelope & Error Branching:** Every JSON response uses `{ok, data, error, meta}`. Code ALWAYS branches on `error.code` — and on HTTP `409` / `422` also inspects `error.details[0].code` via `ApiError.primaryDetailCode` / `ApiError.effectiveCode` (NEVER string-match `error.message`). Always surface `meta.request_id` on error banners. On `503 SERVICE_UNAVAILABLE`, treat write outcome as unknown and prompt re-read/retry.
- **WebSocket Live Protocol (`lib/core/network/ws_client.dart`):**
  - Calls `POST /api/v1/me/live-ticket` (Bearer) → receives `{ticket, expires_in, protocol, path}` (one-use, 30s TTL).
  - Connects to `/api/v1/ws/updates` passing `Sec-WebSocket-Protocol: sentry.live.v1, ticket.<ticket>` (NEVER puts bearer token or ticket in URL query params).
  - Dispatches Guard topics (`lot_availability`, `assignment`, `review_queue`, `monitor`, `guest_visits`) and Admin topics (all Guard topics + `admin_dashboard` with `area` + `export_ready`), updating `Live` / `Connecting` / `Polling` indicator with exponential backoff (`1s, 2s, 4s, 8s, 16s` + jitter) and automatic snapshot resync on reconnect.

---

## 3. Complete 142-Endpoint Contract `1.1.0` Repository Map

All 142 endpoints are implemented and tested in `test/contract_1_1_0_test.dart`. Codex should **consume these repositories/providers** rather than inventing new HTTP paths or changing wire keys.

| Feature Repository File | Riverpod Provider | Endpoint Groups Covered | Route Count |
| :--- | :--- | :--- | :---: |
| `lib/features/authentication/data/auth_repository.dart` | `authRepositoryProvider` | `authentication` (3), `profile` (1), `password` (1), `first-login` (2), `member` (2) + Phase 4 Guard activation/reset | **9** |
| `lib/features/guard_ops/data/guard_ops_repository.dart` | `guardOpsRepositoryProvider` | `guard-cases` (8), `guard-guest-code` (5), `access-decisions` (4) | **17** |
| `lib/features/parking_management/data/parking_repository.dart` | `parkingRepositoryProvider` | `parking` (5), `admin-parking` (16) | **21** |
| `lib/features/users/data/admin_users_repository.dart` | `adminUsersRepositoryProvider` | `admin-users` (15), `admin-face` (2), `admin-general-password` (3), `admin-password-resets` (3) | **23** |
| `lib/features/vehicles_rfid/data/admin_vehicles_rfid_repository.dart` | `adminVehiclesRfidRepositoryProvider` | `admin-vehicles` (7), `admin-rfid` (11) | **18** |
| `lib/features/guests/data/admin_guests_repository.dart` | `adminGuestsRepositoryProvider` | `admin-guest-visits` (6), `admin-guests` (5) | **11** |
| `lib/features/monitoring/data/admin_monitoring_repository.dart` | `adminMonitoringRepositoryProvider` | `admin-dashboard` (2), `admin-system` (6), `admin-guards` (8), `admin-reviews` (1), `admin-history` (3) | **20** |
| `lib/features/reports/data/admin_reports_repository.dart` | `adminReportsRepositoryProvider` | `admin-reports` (17: all 9 reports, presets CRUD, async export polling & download, runs) | **17** |
| `lib/features/audit/data/admin_audit_settings_repository.dart` | `adminAuditSettingsRepositoryProvider` | `admin-audit` (3), `admin-settings` (3) | **6** |
| **TOTAL** | **All wired in `lib/app/providers.dart`** | **All 26 Contract `1.1.0` Groups** | **142** |

### Shared Models & State Controllers
- **`lib/shared/models/contract_1_1_0_models.dart`**: All Contract `1.1.0` request/response DTOs, `Contract110Constants.buildOfficial127PlanSlots()` (official 127 slots from `slot_table_B1-B4.csv`), `Contract110Constants.isCameraOnline()` (180s threshold), and `ContractReportType` (9 reports + strict `status` filter sanitizer).
- **`lib/shared/models/auth_models.dart`**: `UserRole` (`student`, `guard`, `administrator`, `faculty`, `staff`, `guest`), `TokenPairData`, `ProfileData`, `FirstLoginRequest`/`FirstLoginTicketData`/`FirstLoginCompleteRequest`/`FirstLoginCompleteData`, `MemberFaceStatusData`, `LiveTicketData`.
- **`lib/shared/models/parking_models.dart`**: `SpaceDto`, `LotSummaryDto`, `ParkingLotZoneMeta`, `kCampusParkingLots` (`B1–B5`), `BuildingPriorityRow`.
- **`lib/shared/models/spec_2026_models.dart`**: Operational models (`SystemHealthDto`, `DeadLetterItemDto`, `GeneralPasswordConfigDto`, `VehicleApprovalRequestDto`, `RfidTagDto`, `GuestVisitRequestDto`, `GuestPassLookupDto`, `ManualGuestEntryDto`, `normalizeGuestPassDigits`/`normalizeGuestPassCode`, `maskIdentifierForReport`).
- **`lib/features/admin_ops/data/desktop_ops_repository.dart`** & **`desktop_ops_controller.dart`**: `DesktopOpsController` (`desktopOpsControllerProvider`) bridging live Contract `1.1.0` endpoints in `real` mode and deterministic offline fixtures in hidden Developer Test Mode.
- **`lib/shared/fixtures/scenario_simulator.dart`** & **`synthetic_fixtures.dart`**: `SentryScenarioController` (`sentryScenarioProvider`) for live/mock gate attempts, reviews, parking spaces, visits, devices, and audit logs.

---

## 4. Current Frontend Screen Inventory & Design System

### Visual Design System (Preserve Brand Identity)
- **Theme Files:** `lib/core/theme/sentry_colors.dart`, `lib/core/theme/sentry_theme.dart`
- **Brand Accent:** BatStateU Crimson `#C8102E` (`SentryColors.crimson`), hover `#B91C1C`, dark accent `#F87171`.
- **Two Themes (`Ctrl+Shift+L`):**
  - **Light Mode:** Background `#F8FAFC`, Card `#FFFFFF`, Subtle `#F1F5F9`, Hairline Border `p.line` (`#E2E8F0`), Text `#0F172A`, Slate `#475569`, Muted `#64748B`.
  - **Pure OLED Dark Mode:** Background `#000000`, Card `#121215`, Subtle `#18181C`, Hairline Border `p.line` (`#24242A`), Text `#FFFFFF`, Slate `#CBD5E1`, Muted `#94A3B8`.
  - *Note:* `SentryPalette.of(context)` exposes `p.line` and `p.cardBorder` (there is NO `p.border` getter).
- **Offline Bundled Typefaces (`assets/fonts/`, SIL OFL 1.1):**
  - `SchibstedGrotesk` (`SentryTheme.display(...)`) — headings & large numerals
  - `AtkinsonHyperlegibleNext` — UI body text
  - `AtkinsonHyperlegibleMono` (`SentryTheme.mono(...)`) — plates, pass codes, UUIDs, clocks, metrics (tabular figures; note `SentryTheme.mono` does NOT take a `height` named param — use `.copyWith(height: ...)`).
- **Shared UI Primitives:** `lib/core/widgets/ui/sentry_ui.dart` (`ScreenScaffold`, `PageIntro`, `SectionHeader`, `SentryCard`, `FrostedSurface`, `SegmentTabs`, `SentryRowTile`, `MonogramAvatar`, `StatusPill`, `Callout`, `EmptyState`, `KeyValueRow`, `InfoHint`, `showDetailsSheet`, `showSentryToast`), `lib/core/motion/motion.dart` (`SentryMotion`, `Reveal`, `BentoReveal`, `SmoothSwitcher`, `AnimatedCount`).
- **Interactive Shield Logo:** `lib/core/widgets/sentry_interactive_logo.dart` (`SentryInteractiveLogo`, `SentryInteractiveLogo.inverted`, `SentryLogo`, `SentryPointer.position`).

### Navigation Taxonomy (Strict Role Separation)

#### A. Security Guard (`UserRole.guard`) — STRICTLY 5 Screens (+ Account Menu + Live Status)
1. **Review Queue** (`nav_tab_guardReviewQueue`) → `lib/features/guard_reviews/presentation/guard_reviews_screen.dart`
2. **Monitor** (`nav_tab_guardMonitor`) → `lib/features/guard_ops/presentation/guard_monitor_screen.dart`
3. **Guest Check** (`nav_tab_guardGuestCheck`) → `lib/features/guard_ops/presentation/guard_guest_check_screen.dart`
4. **Manual Entry** (`nav_tab_guardManualEntry`) → `lib/features/guard_ops/presentation/guard_manual_entry_screen.dart`
5. **Overdue Guest Cars** (`nav_tab_guardOverdueGuests`) → `lib/features/guard_ops/presentation/guard_overdue_guests_screen.dart`

#### B. Administrator (`UserRole.administrator`) — 9 Live Screens (NO Announcements Tab!)
1. **Dashboard** (`nav_tab_dashboard`) → `lib/features/overview/presentation/overview_screen.dart` (+ `campus_aerial_painter.dart`, `campus_tactical_map.dart`, `overview_charts.dart`, `spatial_glass.dart`)
2. **Users** (`nav_tab_users`) → `lib/features/users/presentation/users_screen.dart` (4 sub-tabs: Directory + General Password, Register User, Face Enrollment, OTP & Activation via `administration_screen.dart`)
3. **Vehicles & RFID** (`nav_tab_vehiclesRfid`) → `lib/features/vehicles_rfid/presentation/vehicles_rfid_screen.dart` (3 sub-tabs: Vehicles, Vehicle Requests, RFID Tags)
4. **Parking** (`nav_tab_parking`) → `lib/features/parking_management/presentation/parking_management_screen.dart` & `lot_blueprint_canvas.dart` (`B1`–`B5`, Building Matrix, Parking Rules)
5. **Guests** (`nav_tab_guests`) → `lib/features/guests/presentation/guests_screen.dart` (3 sub-tabs: Visit Requests, Guest Accounts, Overdue & History)
6. **Monitoring** (`nav_tab_monitoring`) → `lib/features/monitoring/presentation/monitoring_screen.dart` (5 sub-tabs: Live Gates, Review Cases [read-only!], Entries & Exits, Cameras & Devices, Guard Accounts)
7. **Reports** (`nav_tab_reports`) → `lib/features/reports/presentation/reports_screen.dart` (all 9 Contract `1.1.0` reports + async CSV/PDF exports + Export History)
8. **Audit** (`nav_tab_audit`) → `lib/features/audit/presentation/audit_screen.dart`
9. **Settings** (`nav_tab_settings`) → `lib/features/settings/presentation/settings_screen.dart`

#### C. Authentication Screens
- `lib/features/authentication/presentation/login_screen.dart` (Sign In + First-time / Reset login + Guard activation + Forgot password)
- `lib/features/authentication/presentation/first_login_password_screen.dart` (Forced password change gate)
- `lib/features/authentication/presentation/change_password_dialog.dart`, `guard_activation_dialog.dart`, `guard_password_reset_dialog.dart`

---

## 5. Non-Negotiable Rules & Invariants Codex MUST NOT Break

1. **Production Cleanliness (`DATA_SOURCE=real`):**
   - On `LoginScreen` in real mode: username & password inputs MUST start empty, NO persona chips (`persona_guard_chip`/`persona_admin_chip`), NO visible hints/tooltips/text mentioning `4102`, `tap`, `gesture`, `Ctrl+Shift`, or backdoor credentials.
   - In `DesktopShell` in real mode: NO `DEV` or `MOCK` pill, NO `open_demo_controls_button`, NO `Simulate encounter`, NO `Test version conflict`, NO `Cycle camera state`, NO fake `Peak:` chart labels, and NO prefilled mock records (`U001–U007`, etc.).
   - Signing out MUST reset `devModeUnlockedProvider = false` and restore `DATA_SOURCE=real`.
   - **Hidden Developer Test Mode** (for offline QA & UI previewing):
     - Backdoor login: `emman.dev@sentry.internal` / `SENTRY-DEV-4102!`
     - Or 5x tap on `login_logo_hero` within 2s
     - Or `Ctrl+Shift+Alt+D`
     - Keep all 3 working and 100% invisible in normal mode!
2. **Strict Role Separation:**
   - Desktop is strictly `guard` + `administrator`. `student`, `faculty`, `staff`, and `guest` logins are rejected (`POST /api/v1/auth/logout`, tokens cleared, `"Please use the SENTRY Mobile Application"`).
   - Guard sees ONLY the 5 Guard screens (`guardReviewQueue`, `guardMonitor`, `guardGuestCheck`, `guardManualEntry`, `guardOverdueGuests`). Admin providers (`adminRegistrationApiProvider`, `registerFormControllerProvider`) MUST NEVER be instantiated during Guard sessions!
   - **Only Guards resolve Review Cases.** Admin `Monitoring -> Review Cases` MUST stay strictly read-only with `Key('resolved_by_guards_badge')` (`"Resolved by Guards"`) and disabled action buttons.
   - **No Announcements tab:** `DesktopNavTab.announcements` MUST remain hidden (`isVisibleFor` returns `false`, zero `/announcements` routes in Contract `1.1.0`).
3. **Privacy & Security Invariants:**
   - **Admin NEVER sees guest `BSUAL-0000` pass codes** (DTOs strip any `code`/`pass_code` fields).
   - **Admin NEVER sees stored face images** (biometric status/consent/history metadata only; RA 10173 consent checkbox gates capture/submit; local frame bytes purged immediately).
   - **ArcFace cosine similarity** MUST be displayed strictly as raw `[-1.0, 1.0]` values — NEVER as percentages!
   - **Never log** access tokens, refresh tokens, passwords, `setup_ticket`, or live WS `ticket`.
4. **Domain Validation Rules:**
   - **Parking (`B1–B5`):** Official 127 plan slots (`B1`=50, `B2`=27, `B3`=23 incl. `L10` PWD, `B4`=27, `B5`=0 overflow aggregate). Camera-sensed slots (`sensed == true` / `B2–B4`) cannot be manually toggled. Camera offline threshold = **180s** (offline marks slots `unknown`, never allocatable).
   - **Admin Guest Visit Reject:** Mandatory non-empty `reason` (Confirm Reject button disabled when empty).
   - **Reports `status` Filter:** NEVER send `status` on `access`, `devices`, `guards`, or `parking` (`422 STATUS_FILTER` on backend); hide the Status dropdown for those 4 reports! Valid values only for `users`, `vehicles`, `guests`, `cases`, and `rfid`.
   - **Timestamps:** Wire UTC RFC 3339; UI always displays `Asia/Manila` (`UTC+8`) via `ManilaTime`.

---

## 6. Critical Flutter Pitfalls & Widget Keys Used by Automated Tests

### Known Flutter Pitfalls Already Solved (Don't Reintroduce!)
1. **`CheckboxListTile` / `ListTile` / `ExpansionTile` inside `SentryCard`:** `SentryCard` uses a `DecoratedBox` with background color. Any `ListTile`/`CheckboxListTile`/`ExpansionTile` inside `SentryCard` MUST be wrapped in `Material(type: MaterialType.transparency, child: ...)` or Flutter throws a framework assertion in tests!
2. **Sign-Out Frame Null Safety:** `_Sidebar` and Admin screens must check `if (profile == null) return const SizedBox.shrink();` during sign-out transitions.
3. **Zero `flutter_animate` `Future.delayed` Timer Leaks:** Use `BentoReveal` / `Reveal` (`lib/core/motion/motion.dart`) instead of `flutter_animate`'s `.animate(delay: ...)` so single-pump widget tests never fail `!timersPending`.
4. **Hoist Keyed Lot Tabs Outside `SmoothSwitcher`:** Keep `Key('parking_tab_*')` outside animated switchers so rapid tab changes don't duplicate keys.
5. **Top-Bar Overflow Protection:** Wrap dynamic top-bar telemetry chips (`_ConnectionStatus`) in `FittedBox(fit: BoxFit.scaleDown)` and test across `1920x1080`, `1366x768`, `1280x720`, and `600x800` (zero `RenderFlex` overflows!).

### Key Widget Keys Asserted by the 76 Automated Tests (Keep Stable!)
- **Login & First-Login:** `login_logo_hero`, `login_username_field`, `login_password_field`, `login_submit_button`, `login_error_banner`, `persona_guard_chip`, `persona_admin_chip`, `first_login_setup_link`, `guard_activation_link`, `guard_password_reset_link`, `first_login_new_password_field`, `first_login_confirm_password_field`, `first_login_submit_button`, `first_login_logout_button`
- **Shell & Sidebar:** `floating_sidebar_rail`, `sidebar_theme_toggle`, `sidebar_collapse_toggle`, `operator_account_menu_button`, `menu_own_profile`, `menu_change_password`, `menu_sign_out`, `open_command_palette_button`, `command_palette_field`, `open_demo_controls_button` (mock-only), `nav_tab_<enumName>`
- **Guard Screens:** `resolved_by_guards_badge`, `review_case_<id>`, `guard_review_approve_button`, `guard_review_deny_button`, `guard_review_escalate_button`, `guard_review_feedback_banner`, `guest_check_prefix_badge`, `guest_check_code_field`, `guest_check_lookup_button`, `guest_check_details_card`, `guest_check_visit_window`, `guest_check_vehicle_info`, `guest_check_id_checked_checkbox`, `guest_check_mismatch_button`, `guest_check_confirm_button`, `guest_check_confirmed_banner`, `guest_check_outside_window_banner`, `guest_check_error_banner`, `guest_check_rate_limit_banner`, `manual_entry_type_0`/`1`, `manual_entry_guest_name_field`, `manual_entry_plate_desc_field`, `manual_entry_purpose_id_field`, `manual_entry_submit_button`, `overdue_guest_count_pill`
- **Admin Screens:** `dashboard_system_health_card`, `dead_letter_retry_<id>`, `users_subtab_0..3`, `reset_user_pwd_<codeId>`, `confirm_reset_to_general_pwd_btn`, `general_password_show_btn`, `general_password_change_btn`, `general_password_new_field`, `general_password_save_btn`, `parking_tab_B1..B5`, `parking_tab_MATRIX`, `parking_tab_RULES`, `bay_card_<spaceCode>`, `b1_slot_active_switch_<spaceCode>`, `b1_manual_status_toggle_<spaceCode>`, `camera_locked_slot_notice`, `lot_b5_overflow_aggregate_card`, `reject_guest_req_<id>`, `guest_reject_reason_field`, `guest_confirm_reject_button`, `monitoring_subtab_0..4`, `guest_pass_prefix_badge`, `guest_pass_4digit_field`, `guest_pass_verify_button`, `guest_pass_verify_result`, `access_logs_subtab_0..2`, `access_logs_export_report_button`, `report_preset_<wireValue>`, `reports_preview_table`, `reports_export_csv_btn`, `reports_export_pdf_btn`

---

## 7. Suggested Focus Areas for Codex's Frontend Polish Pass

All functional plumbing is complete — Codex can focus cleanly on **visual craft, ergonomics, responsive polish, and live-UI wiring of Contract `1.1.0` controls** without touching API routes/DTO contracts:

1. **Admin Screens Visual Polish & Ergonomics:**
   - Polish visual hierarchy, spacing, table density, empty states, and detail drawers across `Users`, `Vehicles & RFID`, `Parking`, `Guests`, `Monitoring`, `Reports`, `Audit`, and `Settings`.
   - Expose clean UI drawers/panels for Contract `1.1.0` capabilities already wired in the new repositories (e.g., Admin Two-Admin Password Reset Approvals queue from `adminUsersRepositoryProvider.listPasswordResets()`, Saved Report Presets + Async Export progress indicator from `adminReportsRepositoryProvider`, Parking Conflicts & Slot-Table CSV export button from `parkingRepositoryProvider`, Audit Facets filters from `adminAuditSettingsRepositoryProvider.getAuditFacets()`, Guard Activity & Decision Log drawer from `adminMonitoringRepositoryProvider`).
2. **Guard 5-Screen Workstation Ergonomics:**
   - Optimize high-speed gatehouse readability and keyboard focus flow on `Review Queue` (incl. Claim / Release / Resolve status badges in real mode), `Monitor` (crisp `B1–B5` cards + camera online/offline + live stream), `Guest Check` (prominent `BSUAL-` input, pre-confirm ID match card, mismatch dialog), `Manual Entry`, and `Overdue Guest Cars`.
3. **Light & OLED Dark Mode Parity:**
   - Audit contrast ratios, subtle borders, hover states, focus rings, and chart/badge readability in both Light Mode and Pure OLED Dark Mode across `1920x1080`, `1366x768`, `1280x720`, and `600x800`.

---

## 8. Mandatory Verification Commands (Run After Every Codex Pass)

```powershell
# Ensure Flutter is on PATH if needed
$env:Path = "C:\Users\emman\scoop\apps\flutter\current\bin;$env:Path"

# 1. Static analysis MUST return 0 issues
flutter analyze --no-pub

# 2. Full automated test suite (currently 76/76 passing across 13 suites)
flutter test --no-pub

# 3. Verify Windows desktop release build compiles cleanly
flutter build windows --release
```

### Reference Documentation Already in Workspace
- Master living reference & audit log: `PROJECT_PROGRESS.md` (mirrored identically in both `\SENTRY\PROJECT_PROGRESS.md` and `campus_parking_desktop\PROJECT_PROGRESS.md`)
- Contract `1.1.0` master prompt & all 142 endpoints catalog: `..\antigravity_neon_master_contract_1_1_0.md`
- Visual design reference: `..\design_reference\`
