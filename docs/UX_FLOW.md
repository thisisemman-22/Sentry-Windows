# SENTRY Windows Desktop (`v1.4.0`) — UX Flow

A shareable overview of the **SENTRY Campus Parking Desktop Console** (BatStateU TNEU · Alangilan Campus) navigation, role boundaries, and core operator workflows, matching [router.dart](../lib/app/router.dart) and [desktop_shell.dart](../lib/app/desktop_shell.dart).

---

## 1. Entry, Authentication & Role Isolation Flow

Every operator signs in through a single desktop shell, which immediately isolates the workspace by role (`DesktopRouter` prevents cross-role access).

```mermaid
flowchart TD
    Launch["Launch SENTRY.exe"] --> Login["Login Screen"]
    Login --> Auth{"Authenticate Role"}

    Auth -->|"ICT Administrator"| AdminShell["Admin Workspace (9 Visible Sections)"]
    Auth -->|"Security Guard"| GuardShell["Guard Workspace (5 Focused Screens)"]
    Auth -->|"Invalid / Expired"| LoginError["Show Error or Session Expiry"] --> Login

    AdminShell --> AdminDefault["Landing: Dashboard (Overview Map)"]
    GuardShell --> GuardDefault["Landing: Review Queue"]

    AdminShell -.-> GlobalBar["Global Shell Controls"]
    GuardShell -.-> GlobalBar
    GlobalBar --> Actions["Connection Status · Clock · Theme · Change Password · Sign Out"]
```

**Global Desktop Ergonomics (`DesktopShell`)**
- **Keyboard shortcuts**: `Ctrl+1..9` switch main section · `Ctrl+B` collapse/expand sidebar rail · `Ctrl+K` Command Palette · `Ctrl+Shift+L` Light / OLED Dark mode.
- **Responsive layout**: Full BatStateU Crimson sidebar rail on desktop (`>= 760px`), switching automatically to drawer + bottom navigation on narrow windows (`< 760px`).
- **Live vs. Demo mode**: Defaults to fail-closed **Live (`real`)** mode against the backend API & WebSocket stream; Developer Test Mode (`mock`) is hidden behind `Ctrl+Shift+Alt+D` or `5x` logo tap.

---

## 2. ICT Administrator UX Flow (9 Sections)

Admins configure campus data, approve requests, tune AI services, and audit operations—while Guard review decisions remain strictly read-only for Admins.

```mermaid
flowchart LR
    Admin["ICT Administrator"] --> Dash["1. Dashboard"]
    Admin --> Users["2. Users"]
    Admin --> Fleet["3. Vehicles & RFID"]
    Admin --> Parking["4. Parking"]
    Admin --> Guests["5. Guests"]
    Admin --> Mon["6. Monitoring"]
    Admin --> Reports["7. Reports"]
    Admin --> Audit["8. Audit"]
    Admin --> Settings["9. Settings"]

    Dash --> DashA["Interactive B1-B5 Map & Anchored Lot Popover"]
    Dash --> DashB["Live Signal Cards: Lots, Gates, Reviews"]

    Users --> U0["Directory & Password Resets"]
    Users --> U1["Register User Form"]
    Users --> U2["Face Enrollment (RA 10173)"]
    Users --> U3["OTP & Activation Help"]

    Fleet --> F0["Approved Vehicles"]
    Fleet --> F1["Vehicle Requests"]
    Fleet --> F2["RFID Tags"]

    Parking --> P0["Parking Map (Lots B1-B5)"]
    Parking --> P1["Building Routing Matrix"]
    Parking --> P2["Parking Rules"]

    Guests --> G0["Visit Requests"]
    Guests --> G1["Guest Accounts"]
    Guests --> G2["Overdue & History"]

    Mon --> M0["Live Gates"]
    Mon --> M1["Review Cases (Read-Only)"]
    Mon --> M2["Entries & Exits"]
    Mon --> M3["Cameras & Devices"]
    Mon --> M4["Guard Accounts"]

    Settings --> S0["System & Display"]
    Settings --> S1["AI Occupancy"]
    Settings --> S2["ALPR"]
    Settings --> S3["Facial Recognition"]
```

### Admin Screen-by-Screen Capabilities

| Section | Sub-Views | Primary User Actions |
| :--- | :--- | :--- |
| **Dashboard** | Overview Map | View real-time `B1–B5` free counts on map pins, click a pin for an anchored floating blueprint popover, inspect Parking / Gate / Review signal cards, and jump directly into Parking Map. |
| **Users** | `Directory`, `Register User`, `Face Enrollment`, `OTP & Activation` | Search/filter accounts by role & status, inspect/edit account sheets, enforce second-Admin password reset rules, onboard new members, and run live webcam RA 10173 face enrollment (in-memory capture, zero raw images saved on disk). |
| **Vehicles & RFID** | `Vehicles`, `Vehicle Requests`, `RFID Tags` | Manage approved cars (plate) & motorcycles (RFID), approve/reject member vehicle submissions, and register/link/deactivate RFID tags. |
| **Parking** | `Parking Map`, `Building Routing`, `Parking Rules` | Inspect `B1–B5` blueprints (`B1` CET, `B2–B4` camera-monitored, `B5` aggregate overflow), view live `Assignments` / `Conflicts`, export `Slot table CSV`, review building routing order, and inspect lot eligibility rules. |
| **Guests** | `Visit Requests`, `Guest Accounts`, `Overdue & History` | Approve or reject incoming guest passes (with reason), manage guest portal accounts, and review overdue or completed stays. |
| **Monitoring** | `Live Gates`, `Review Cases`, `Entries & Exits`, `Cameras & Devices`, `Guard Accounts` | Watch gate events, inspect Guard-resolved cases (**read-only** for Admins), drill into gate attempt history, inspect camera telemetry history, and manage Guard accounts & decision logs. |
| **Reports** | Unified Report Workbench | Filter by report preset, date range, and role; preview rows on demand; export CSV/PDF; inspect `Saved presets`, `Report runs`, and `Recent exports`. |
| **Audit** | Audit Log | Search immutable security/admin actions and filter by `target_type` and `result` facets. |
| **Settings** | `System & Display`, `AI Occupancy`, `ALPR`, `Facial Recognition` | Tune AI thresholds/presets with optimistic concurrency (`expected_version`, `change_id`), reset to defaults, and inspect `Email config` & `Change history`. |

*(Note: `Announcements` is hidden from navigation because Contract `1.1.0` exposes no `/announcements` endpoints.)*

---

## 3. Security Guard UX Flow (5 Focused Gate Screens)

Guards get a streamlined, low-friction workstation focused exclusively on gate exceptions, live campus telemetry, and guest check-in.

```mermaid
flowchart TD
    Guard["Security Guard"] --> RQ["1. Review Queue (Landing)"]
    Guard --> Mon["2. Monitor"]
    Guard --> GC["3. Guest Check"]
    Guard --> ME["4. Manual Entry"]
    Guard --> OG["5. Overdue Guest Cars"]

    RQ --> RQ1["Select Pending Case"]
    RQ1 --> RQ2["Inspect Plate, Reason, & Evidence"]
    RQ2 --> RQ3["Claim & Decide: Approve / Deny / Escalate"]
    RQ3 --> RQ4["Optional Slot Action: Keep / Release / Reassign"]

    Mon --> Mon1["Read-Only B1-B5 Lot Availability"]
    Mon --> Mon2["Camera Online / Offline Status"]
    Mon --> Mon3["Live Gate Events Stream"]

    GC --> GC1["Enter or Paste BSUAL-XXXX Code"]
    GC1 --> GC2{"Lookup Pass"}
    GC2 -->|"Valid Car Pass"| GC3["Verify Physical ID & Confirm Entry"]
    GC2 -->|"Motorcycle or On Foot"| ME
    GC2 -->|"Invalid / Outside Window / 429 Lockout"| GC4["Show Refusal or Lockout Countdown"]

    ME --> ME1["Choose Mode: Guest Motorcycle or Guest on Foot"]
    ME1 --> ME2["Record Name, Pass Code, Plate or Purpose & Submit"]

    OG --> OG1["Track Guest Cars Past Approved Visit Window"]
```

---

## 4. Three Core End-to-End Campus Journeys

### A. New Member Onboarding (Admin)
1. **Register User** (`Users -> Register User`): Admin enters University ID, full name, role (`Student`, `Faculty`, `Staff`, `Guard`, or `Admin`), vehicle details, and issues onboarding credentials/receipt.
2. **Enroll Face** (`Users -> Face Enrollment`): Member gives RA 10173 consent -> Admin captures live frames via webcam -> status updates to `Enrolled`.
3. **Link Credential** (`Vehicles & RFID`): Approve vehicle plate (cars) or assign/link RFID tag (motorcycles) -> member is eligible at automated gates.

### B. Automated Gate Exception & Guard Resolution (Guard + Admin)
1. **Gate Trigger**: Unrecognized plate, mismatch, or policy exception opens a case in the Guard's **Review Queue**.
2. **Guard Decision**: Guard opens the case, checks vehicle/driver evidence, selects Approve/Deny/Escalate (and optional slot action: keep, release, or reassign), and submits.
3. **Admin Visibility**: Admin sees the resolved record read-only under `Monitoring -> Review Cases` and in the `Audit` trail.

### C. Pre-Approved Guest Arrival (Admin -> Guard)
1. **Approval** (`Guests -> Visit Requests`): Admin approves a guest visit request, issuing a `BSUAL-XXXX` gate pass with a defined visit window.
2. **Gate Verification** (`Guard -> Guest Check`): Guard enters the 4-digit suffix or pastes the full `BSUAL-XXXX` code, matches the guest's physical ID against the lookup card, and confirms entry (or hands off motorcycle/walk-in guests straight into **Manual Entry** with fields prefilled).
3. **Overstay Tracking**: If a guest car remains on campus past its approved window, it automatically surfaces in both **Guard -> Overdue Guest Cars** and **Admin -> Guests -> Overdue & History**.
