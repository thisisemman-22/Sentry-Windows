# SENTRY Windows Desktop — What We Built & How It Works

> For visual diagrams and step-by-step operator journeys, see the **[UX Flow Guide](./UX_FLOW.md)**.

## What It Is

**SENTRY Desktop** is the Windows x64 command console built for **BatStateU TNEU Alangilan Campus** parking and gate operations. It serves two campus staff roles—**ICT Administrators** and **Security Guards**—while Students, Faculty, Staff, and Guests use the companion SENTRY Mobile App.

Right after sign-in, the console opens a dedicated, role-locked workspace so Admins and Guards only see the tools made for their job.

---

## What Users Experience (Day-to-Day)

- **Role-Based Sign-In & First-Login Setup:**
  - **ICT Administrators** land on the interactive **Dashboard** map; **Security Guards** land directly on their **Review Queue**.
  - Anyone with a mobile-only role (`student`, `faculty`, or `staff`) who tries to sign in here is blocked and directed to use the **SENTRY Mobile App** instead.
  - Newly created or password-reset accounts must set a personal password before accessing the workspace.
- **Honest Live Telemetry (`Live / Connecting / Polling`):**
  - The top bar always shows the live backend connection state. If the FastAPI server or WebSocket stream is offline, SENTRY fails closed cleanly—showing awaiting-telemetry states rather than stale or fake parking counts.
- **Guest Pass Privacy:**
  - When an Admin approves a guest visit, a guest-private `BSUAL-XXXX` gate pass is issued directly on the visitor's mobile app. Admins never see that code; only Security Guards look it up and match it against the visitor's physical ID at the gate.

---

## What Each Role Does

### ICT Administrators (9 Sections)
- **Dashboard:** Interactive BatStateU Alangilan campus map showing real-time free bays across Lots `B1–B5`, clickable lot popovers, and gate/review alerts.
- **Users & Biometrics:** Search campus accounts, onboard new users, trigger password resets (enforcing a second-Admin approval check), and run live webcam **RA 10173 Face Enrollment** (frames are processed in memory only—no raw photos are ever saved to disk).
- **Vehicles, RFID & Guests:** Approve car license plates and motorcycle RFID tags, review guest visit requests, and track guest accounts or overstays.
- **Parking (`Lots B1–B5`):** Interactive surveyed blueprints covering all `127` formal bays (`B1` CET, `B2` STEER Hub, `B3` Sparta Gym incl. PWD bay `L10`, `B4` Albert Einstein) plus `B5` Overflow, Building Routing priority order, and Campus Parking Rules.
- **Monitoring, Reports, Audit & Settings:** Watch live gate activity and camera telemetry, review Guard-handled cases (strictly **read-only** for Admins), generate filtered CSV/PDF reports, inspect the immutable audit trail, and tune **AI Occupancy, ALPR, and Facial Recognition** settings live from the console.

### Security Guards (5 Focused Screens)
- **Review Queue:** Claim and resolve gate exceptions (Approve, Deny, or Escalate, plus Keep, Release, or Reassign bay). Only Guards can resolve review cases—Admins view them read-only.
- **Monitor:** Live read-only `B1–B5` availability cards, camera online/offline health, and the real-time entry/exit stream.
- **Guest Check & Manual Entry:** Look up `BSUAL-XXXX` codes (accepting pasted full codes or just the 4 digits), compare the visitor's physical ID before confirming gate entry (with outside-window checks and `429` lockout countdowns), and hand-log guest motorcycles or walk-in visitors.
- **Overdue Guest Cars:** Dedicated tracker of guest vehicles still inside campus past their approved visit window.

---

## How We Built It

- **Desktop Stack:** Built with **Flutter** (Material 3) & **Dart 3** for Windows x64, using **Riverpod** for reactive state management, **Dio** for REST calls (FastAPI OpenAPI Contracts `v1.1.0` + `v1.2.1` Service Settings), and **WebSockets** (`web_socket_channel`) for real-time updates.
- **Custom Map & Hardware Integration:** Interactive `B1–B5` campus map and `127`-bay blueprints drawn with Flutter `CustomPainter`, Windows webcam capture via `camera_windows` + in-memory `image` encoding for biometric enrollment, Light & Pure OLED Dark modes, `Ctrl+K` Command Palette, keyboard shortcuts (`Ctrl+1..9`, `Ctrl+B`), and CSV/PDF exports.
- **Security & Reliability:** Defaults to fail-closed **Live API** mode (with a hidden offline simulator for QA/demos), single-flight JWT refresh + UUID v4 idempotency keys on mutations, and single-use 30-second WebSocket tickets over `Sec-WebSocket-Protocol` (zero tokens in URLs) with exponential backoff and automatic HTTP polling fallback.
- **Packaging & Verification (`v1.4.0`):** Published on GitHub Releases as both a standalone `SENTRY-Windows-x64.zip` and a one-click `SENTRY-v1.4.0-Portable.exe` launcher bundling VC++ x64 runtime DLLs. Verified on `main` with `0` analyzer issues and **140/140 automated tests passing** across desktop and compact window sizes.
