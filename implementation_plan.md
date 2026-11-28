# implementation_plan.md — Us Development Plan

> **Status:** Draft v1.0  
> **Product:** Us — Private Couple Companion  
> **Implementation approach:** Small, testable increments; Android and iOS are both first-release targets; Flutter client + Firebase Spark backend.  
> **Important:** Estimates are planning ranges, not commitments. Background location is the largest technical uncertainty.

---

## 1. Implementation strategy

Build the application in layers. Do not begin by implementing every screen or by wiring the entire UI directly to Firebase.

Recommended sequence:

1. Confirm product decisions and platform constraints.
2. Establish repository, environments, and design system.
3. Implement authentication and couple membership.
4. Implement secure database authorization before adding sensitive data.
5. Build foreground location and validate sample quality.
6. Add background tracking using native platform capabilities.
7. Add relationship dates and reminders.
8. Add the append-only savings ledger.
9. Complete privacy, reliability, and device testing.
10. Prepare private release.

### 1.1 MVP scope

Must ship:
- Two-account authentication and couple pairing.
- Consent-based location sharing.
- High-quality location request and truthful accuracy display.
- Foreground and background location behavior on supported devices.
- Last-update/freshness states.
- Relationship start date and days counter.
- Birthdays and reminders.
- Shared savings deposits, withdrawals, balance, and immutable history.
- Firebase Security Rules, privacy controls, and disconnection.
- Modern, consistent UI.

Defer:
- Full chat.
- Public social features.
- Advanced route replay.
- Vehicle make/type detection.
- Payments or bank integration.
- Complex budgeting.
- Large photo-sharing feature.
- Advanced analytics.

---

## 2. Decisions and assumptions to confirm

Before production implementation, confirm:

| Decision | Recommended initial choice |
|---|---|
| Platform | Android and iOS from initial release; validate each platform independently |
| Savings model | One shared ledger/account for MVP |
| Location history | Off by default; optional maximum 7-day retention |
| Location quality | Request high accuracy while sharing; adapt frequency to movement and OS power state |
| Location consent | Each user independently opts in and can pause |
| Couple membership | Exactly two active members |
| Map | Google Maps initially; verify API pricing and key restrictions |
| Backend | Firebase Spark: Cloud Firestore, Firebase Authentication, Firebase Cloud Messaging, and Firestore Security Rules |
| Background SDK | Evaluate native implementation vs licensed SDK before committing |
| Withdrawal approval | Defer unless both users require it |
| Final name | “Us” is a working codename |

Both Android and iOS are confirmed launch targets. Background location has platform-specific constraints and must be validated separately on real devices; do not assume identical update cadence.

---

## 3. Repository and project setup

Suggested repository:

```text
us-app/
├── README.md
├── PRD.md
├── security.md
├── implementation_plan.md
├── .gitignore
├── .env.example
├── docs/
│   ├── architecture.md
│   ├── database_schema.md
│   ├── api_contracts.md
│   ├── location_strategy.md
│   └── testing_strategy.md
├── app/
│   ├── android/
│   ├── ios/
│   ├── lib/
│   │   ├── main.dart
│   │   ├── app/
│   │   │   ├── app.dart
│   │   │   ├── router.dart
│   │   │   └── theme/
│   │   ├── core/
│   │   │   ├── config/
│   │   │   ├── errors/
│   │   │   ├── logging/
│   │   │   ├── network/
│   │   │   ├── permissions/
│   │   │   ├── utils/
│   │   │   └── widgets/
│   │   ├── features/
│   │   │   ├── auth/
│   │   │   │   ├── data/
│   │   │   │   ├── domain/
│   │   │   │   └── presentation/
│   │   │   ├── couple/
│   │   │   ├── home/
│   │   │   ├── location/
│   │   │   ├── moments/
│   │   │   ├── savings/
│   │   │   └── profile/
│   │   └── shared/
│   └── test/
├── firebase/
│   ├── config.toml
│   ├── migrations/
│   ├── functions/
│   └── seed.sql
└── assets/
    ├── fonts/
    ├── icons/
    └── images/
```

### 3.1 Flutter architecture

Use feature-first organization with clear layers:

- **Presentation:** screens, widgets, view models/providers.
- **Domain:** entities, repository interfaces, use cases, business rules.
- **Data:** Firebase clients, DTOs, repository implementations.
- **Platform adapters:** Android/iOS location and permission integrations.

Avoid:
- Putting all logic in widgets.
- Direct SQL/database logic in UI.
- A single giant `main.dart`.
- Duplicated design components.
- Hard-coded API secrets.
- Unreviewed background plugins.

### 3.2 Initial setup tasks

- Install Flutter stable and platform toolchains.
- Create Flutter project.
- Configure Android application ID and iOS bundle ID when decided.
- Initialize Git repository.
- Create `.gitignore` and `.env.example`.
- Add formatting/lint rules.
- Add Riverpod and GoRouter.
- Create Firebase development project on the Spark plan.
- Configure local/staging environments.
- Create Figma file and design tokens.
- Add CI for formatting, static analysis, and tests.

Deliverable: app opens to a branded placeholder screen, builds successfully, and has a clean repository.

---

## 4. Phase 0 — Product and technical validation

**Estimated duration:** 2–4 days.

Tasks:
1. Confirm MVP platform and minimum OS versions.
2. Decide shared-ledger behavior.
3. Decide location-history policy.
4. Define precise-location permission and user-facing consent copy.
5. Review Google Maps pricing and API restrictions.
6. Compare background-location options:
   - Native Android Fused Location Provider + foreground service.
   - Native iOS Core Location.
   - Flutter plugin with verified platform support.
   - Commercial SDK, including license and privacy implications.
7. Verify background-location store policy requirements.
8. Define test devices and test locations.

Deliverables:
- Confirmed decision log.
- Platform compatibility matrix.
- Location proof-of-concept plan.
- Third-party dependency/license review.

**Gate:** Do not promise “always live” or a fixed GPS accuracy until the proof of concept has been tested on real devices.

---

## 5. Phase 1 — Foundation, design system, and authentication

**Estimated duration:** 1–2 weeks.

### 5.1 Design system

Create:
- Color tokens.
- Typography scale.
- Spacing scale.
- Button styles.
- Input styles.
- Navigation components.
- Empty/loading/error states.
- Location status chips.
- Transaction list components.
- Light theme; dark theme can follow.

Design screens:
- Onboarding.
- Sign up/sign in.
- Password reset.
- Create/join couple space.
- Home skeleton.
- Profile.

### 5.2 Authentication

Implement:
- Firebase Authentication integration.
- Registration and login.
- Email verification.
- Password reset.
- Session persistence in secure platform storage.
- Logout.
- Auth state routing.
- Error handling.

Tests:
- Valid and invalid credentials.
- Expired session.
- Password reset.
- Unverified account restrictions.
- Logout clears protected local state.

Deliverable: two independent users can authenticate safely.

---

## 6. Phase 2 — Couple space and database security

**Estimated duration:** 1 week.

### 6.1 Database migrations

Create migrations for:
- `profiles`
- `couples`
- `couple_members`
- `invitations`

Add:
- UUID primary keys.
- Foreign keys.
- Unique constraints.
- Maximum-two-members enforcement through transactional server-side logic.
- Membership helper functions if needed.
- Firebase Security Rules policies.
- Indexes.

### 6.2 Invitation flow

1. User A creates a couple space.
2. Server generates random single-use invite.
3. Store token hash and expiry.
4. User B signs in and submits invite.
5. Server atomically validates invite and membership eligibility.
6. Invite is consumed.
7. Both users see connected state.

### 6.3 Security tests

- Couple A cannot read Couple B.
- Third user cannot join full couple.
- Expired invite rejected.
- Reused invite rejected.
- Former member access revoked.
- Client cannot assign membership to arbitrary user.

Deliverable: secure two-member space.

---

## 7. Phase 3 — High-quality location proof of concept

**Estimated duration:** 1–2 weeks; may extend.

This phase is the highest technical risk. Implement and test it separately before polishing the full map UI.

### 7.1 Native location adapter

Define a platform-neutral domain model:

```text
LocationSample
- latitude
- longitude
- horizontalAccuracyMeters
- altitudeMeters?
- verticalAccuracyMeters?
- speedMetersPerSecond?
- speedAccuracyMetersPerSecond?
- headingDegrees?
- recordedAt
- provider
- isMockLocation?
- permissionPrecision
```

The native adapter should:
- Request high-accuracy location when sharing is active.
- Read platform accuracy and timestamps.
- Handle permission changes.
- Distinguish approximate and precise permission.
- Avoid inventing values when a field is unavailable.
- Stop location collection when sharing is off.
- Handle app foreground/background transitions.
- Report provider errors clearly.

### 7.2 Android

Validate:
- Fine location permission.
- Background location permission flow where required.
- Foreground service type and persistent notification requirements for ongoing location.
- Android version-specific permission behavior.
- Fused Location Provider high-accuracy request.
- Battery optimization/vendor restrictions.
- App process death and reboot behavior according to platform rules.

Do not bypass OS controls or attempt hidden persistence.

### 7.3 iOS

Validate:
- When In Use vs Always authorization and the justification for requesting it.
- Precise Location permission.
- Background location capability and purpose strings.
- Core Location accuracy configuration.
- Significant-change/region monitoring where appropriate.
- Suspension and relaunch behavior.
- App Store review requirements.

Do not assume iOS will deliver a location sample at a fixed interval.

### 7.4 Quality filter

Initial rules:
- Reject invalid coordinates.
- Reject non-finite numbers.
- Reject samples with impossible timestamps.
- Treat poor horizontal accuracy as approximate/poor, not precise.
- Avoid updating the map with an obviously worse sample unless it is the only available sample and clearly labelled.
- Smooth marker animation separately from raw stored coordinates.
- Keep raw sample timestamp and server receive timestamp.

### 7.5 Movement classifier

Implement a conservative classifier using:
- GPS speed.
- Speed accuracy where available.
- Distance and time between samples.
- Horizontal accuracy.
- Heading consistency.
- Activity recognition if available.

Return one of:
- `stationary`
- `walking_likely`
- `vehicle_likely`
- `unknown`

Do not classify motorcycle/car from speed alone.

### 7.6 Test matrix

Test at minimum:
- Open outdoor area.
- Dense urban street.
- Indoors near windows.
- Indoors deep within a building.
- Walking.
- Bicycle.
- Motorcycle/car passenger.
- Stationary.
- Poor network.
- Battery saver.
- Precise permission disabled.
- Location permission revoked.
- App backgrounded.
- App force-stopped (document expected OS behavior).
- Device reboot (document expected behavior).

Measure:
- Horizontal accuracy distribution.
- Time between device sample and server receipt.
- Update delivery success.
- Battery drain over a controlled period.
- False movement classifications.
- Stale-state correctness.

Deliverable: tested location service with honest quality/freshness reporting.

---

## 8. Phase 4 — Location backend, realtime, and UI

**Estimated duration:** 1–2 weeks.

### 8.1 Backend schema

Create:
- `location_settings`
- `locations` (one latest row per user)
- `location_history` (optional and off by default)
- `saved_places`

### 8.2 Secure ingestion

Use a server-validated operation:
- Validate JWT.
- Derive user ID from authenticated identity.
- Confirm active couple membership.
- Confirm sharing enabled.
- Validate payload and timestamp.
- Prevent older sample overwriting newer sample.
- Update latest location.
- Insert history only if user opted in.
- Apply rate limits.

### 8.3 Realtime

- Subscribe only to authorized partner's latest location.
- Handle reconnect.
- Refresh canonical data after reconnect.
- Show last received timestamp.
- Never assume websocket connection means location is fresh.

### 8.4 Location UI

Build:
- Map.
- Member marker.
- Accuracy circle.
- Current address label.
- Coordinates detail sheet.
- Speed and heading.
- Last updated and freshness.
- Sharing toggle.
- Permission explanation.
- Empty/offline/stale/approximate states.
- Home geofence editor.

### 8.5 Update policy

Initial target:
- Movement: request roughly 5–10 second updates when platform permits.
- Stationary: geofence/significant-change and lower-frequency checks.
- Foreground map: temporarily request more frequent samples.
- Low battery: reduce frequency.
- Sharing off: stop collection.

These are desired requests, not delivery guarantees.

Deliverable: both members can see each other's voluntarily shared, current location with clear accuracy and freshness.

---

## 9. Phase 5 — Relationship dates and reminders

**Estimated duration:** 4–7 days.

### 9.1 Database

Create:
- `important_dates`
- `notification_preferences`

### 9.2 Features

- Relationship start date.
- Days-together counter.
- Next anniversary.
- Each member's birthday.
- Custom important dates.
- Reminder lead times.
- Per-user notification preferences.
- Shared calendar list.

### 9.3 Date correctness

- Store calendar dates as `DATE`.
- Store timezone identifier separately.
- Define how days-together is calculated.
- Handle leap years.
- Handle month-end and timezone boundaries.
- Avoid calculating birthday reminders by subtracting fixed 365-day durations.
- Make recurring-date rules explicit.

### 9.4 Notifications

- Use local scheduling where suitable.
- Use server scheduler/Edge Function for shared or cross-device reminders where appropriate.
- Keep notification payloads privacy-safe.
- Handle token changes and invalid tokens.

Deliverable: dates and reminders work consistently for both users.

---

## 10. Phase 6 — Shared savings ledger

**Estimated duration:** 1–2 weeks.

### 10.1 Database

Create:
- `savings_accounts`
- `savings_transactions`
- `savings_goals` (if included)
- `transaction_approvals` (only if approval is in MVP)

### 10.2 Ledger operation

Implement server-side transaction function:
1. Authenticate.
2. Derive actor ID.
3. Validate active couple membership.
4. Validate amount and transaction type.
5. Validate idempotency key.
6. Validate balance/withdrawal policy.
7. Insert immutable ledger record.
8. Update optional balance projection atomically.
9. Return canonical result.

### 10.3 UI

Build:
- Shared balance.
- Deposit form.
- Withdrawal form.
- Transaction list.
- Transaction detail.
- Correction flow.
- Contribution summary.
- Optional goal progress.

### 10.4 Tests

- Deposit adds correct amount.
- Withdrawal subtracts correct amount.
- Invalid/negative/zero amount rejected.
- Insufficient balance rejected if overdraft is disallowed.
- Duplicate idempotency key does not duplicate.
- Actor cannot be spoofed.
- Original entry remains after correction.
- Cross-couple access denied.
- Concurrent transactions do not corrupt balance.

Deliverable: auditable shared ledger with correct balance.

---

## 11. Phase 7 — Home dashboard, profile, and polish

**Estimated duration:** 1 week.

Build:
- Home summary.
- Profile editing.
- Notification preferences.
- Location sharing preferences.
- Saved home place.
- Connected device/session management.
- Privacy settings.
- Couple disconnect flow.
- Export/deletion request screens.

Polish:
- Typography and spacing.
- Loading skeletons.
- Empty states.
- Error messages.
- Accessibility.
- Keyboard and form behavior.
- Responsive layouts across phone sizes.
- Light/dark theme if in scope.

Deliverable: complete, coherent product experience.

---

## 12. Phase 8 — Security, QA, and release

**Estimated duration:** 1–2 weeks, plus remediation.

### 12.1 Security validation

Follow `security.md`:
- Firebase Security Rules review and negative tests.
- Invitation abuse tests.
- Session revocation.
- Storage policy tests.
- Secret scanning.
- Dependency review.
- Financial idempotency and atomicity.
- Location consent and revocation.
- Disconnect access revocation.
- Log/analytics privacy review.

### 12.2 QA matrix

| Area | Test |
|---|---|
| Authentication | Signup, login, reset, logout, expired session |
| Couple | Create, invite, join, full space, disconnect |
| Location | Permission, accuracy, background, stale, offline |
| GPS | Outdoor, urban, indoor, movement, stationary |
| Battery | Normal, low-power, prolonged tracking |
| Moments | Leap year, date boundary, reminder schedule |
| Savings | Deposit, withdrawal, correction, duplicate, concurrency |
| Security | Cross-couple access, unauthorized write, storage access |
| UI | Small/large screens, accessibility, dark/light if supported |
| Reliability | App restart, network loss, realtime reconnect |

### 12.3 Release gates

Do not release until:
- No known critical/high security issue remains.
- Firebase Security Rules and negative authorization tests pass.
- No privileged secrets are bundled in the client.
- Location permission disclosures match actual behavior.
- Background tracking behavior is tested on real devices.
- Accuracy and freshness are represented honestly.
- Ledger invariants pass tests.
- Data export/deletion behavior is documented.
- Crash and error monitoring are configured without sensitive payloads.
- Store privacy disclosures are accurate.

---

## 13. Suggested timeline

For one developer working consistently:

| Phase | Estimate |
|---|---:|
| Product/technical validation | 2–4 days |
| Foundation and authentication | 1–2 weeks |
| Couple space and Firebase Security Rules | 1 week |
| Location proof of concept | 1–2+ weeks |
| Location backend and UI | 1–2 weeks |
| Relationship dates | 4–7 days |
| Savings ledger | 1–2 weeks |
| Dashboard and polish | 1 week |
| Security, QA, release | 1–2 weeks |

Indicative total: approximately 8–12+ weeks. The location subsystem, platform restrictions, and background SDK choice can extend this schedule. Both platforms must pass their own location, battery, permission, and store-policy acceptance checks before the shared release.

---

## 14. Development workflow

For each feature:

1. Read the relevant PRD requirement IDs.
2. Update schema/migration if needed.
3. Write or update authorization policies.
4. Add domain model and business rules.
5. Add repository/data layer.
6. Add state management.
7. Build UI and all states.
8. Add unit and integration tests.
9. Test on a real device if platform behavior is involved.
10. Update documentation and decision log.

Definition of Done:
- Requirement is implemented.
- Loading, empty, error, and permission states exist.
- Authorization is enforced server-side.
- Tests pass.
- No secrets or sensitive logs are introduced.
- UI follows design system.
- Relevant documentation is updated.
- Manual device test is recorded where required.

---

## 15. First 10 implementation tasks

1. Confirm platform, savings model, history policy, and background tracking behavior.
2. Create Git repository and Flutter app.
3. Create Firebase development project on the Spark plan.
4. Add Flutter architecture, Riverpod, GoRouter, and theme tokens.
5. Implement authentication.
6. Create profiles/couples/members/invitations migrations.
7. Implement invite flow and test maximum-two-member enforcement.
8. Implement Firebase Security Rules and cross-couple negative tests.
9. Build a standalone native high-accuracy location proof of concept.
10. Test location accuracy, update latency, background behavior, and battery before building the complete location UI.

**Do not start with the full dashboard.** Validate the technically risky location subsystem early so the product design is based on what the target devices can reliably do.


## 14. Confirmed scope updates

This section overrides any earlier Android-first or Android-only sequencing language.

### 14.1 Cross-platform delivery
- Build and validate Android and iOS in parallel from the start of the Flutter project.
- Configure both Android application metadata and iOS bundle metadata early; maintain platform-specific permission strings, capabilities, entitlements, and store disclosures.
- Keep business logic and UI shared where practical, but implement/test native location behavior independently through platform adapters.
- Every milestone that touches location, notifications, permissions, authentication, and ledger behavior must include Android and iOS acceptance checks.
- Define minimum OS versions and a representative real-device matrix before committing to implementation estimates.

### 14.2 Shared savings ledger
- Implement a single shared balance for the couple, not two personal balances.
- Each transaction must record actor/member, transaction type (deposit/withdrawal/reversal/adjustment), amount, server timestamp, note/category, and status. Both members see the same balance and detailed history.
- Build transaction creation as a server-authorized atomic operation: validate membership and amount, derive actor from auth, insert immutable ledger entry, and update any balance projection in one database transaction.
- Show contribution summaries by member only as reporting; do not imply those are independently spendable balances.
- Test simultaneous deposits/withdrawals, duplicate requests, insufficient balance, reversal, and concurrent updates.

### 14.3 Near-real-time location with battery efficiency
Implement a policy-driven location scheduler, not a single fixed interval. Initial values below are experiment targets and must be tuned using actual battery and freshness measurements.

| Device/app condition | Initial target to evaluate | Behavior |
|---|---:|---|
| Map open, moving | 2–5 seconds | High-quality foreground updates; publish meaningful samples promptly |
| Background, moving | 5–15 seconds or meaningful displacement | Use OS-approved background mode; best-effort only |
| Stationary | 2–5 minute heartbeat or significant-change event | Reduce continuous GPS use; use geofence/significant-change mechanisms where suitable |
| Low battery / battery saver | Relax cadence substantially | Preserve latest known point and show slower refresh status |
| Sharing paused/off | No collection/upload | Stop promptly and clear active-sharing state |

Engineering tasks:
1. Define a location policy state machine using foreground/background state, movement, displacement, horizontal accuracy, battery state, and permission level.
2. Use Android Fused Location Provider and iOS Core Location behind a common domain interface; do not assume the APIs expose identical signals.
3. Filter invalid/low-quality samples, coalesce near-duplicate samples, and avoid a network upload for every native callback.
4. Keep one latest-location record as the default; history remains opt-in with short retention.
5. Record sample time and server receive time separately. UI freshness must be derived from the sample timestamp, not websocket connectivity.
6. Run controlled battery tests for 1, 4, and 8 hours, foreground and background, moving and stationary, on both OSes. Record battery delta, sample delivery latency, accuracy distribution, and missed-update behavior.
7. Tune targets only after measurements. Never promise a fixed update interval or guaranteed battery drain because OS scheduling and device conditions vary.

### 14.4 Updated release gates
- Android and iOS builds install, authenticate, pair, and use all core features.
- Both platforms pass location permission, pause/revoke, background, stale-data, and battery test scenarios.
- Shared balance and transaction actor attribution remain consistent across both clients under concurrent writes.
- Store privacy disclosures accurately describe background location collection and the user controls available.


---

## 16. Updated implementation baseline — Flutter + Firebase Spark

This section supersedes the Supabase/PostgreSQL setup described earlier.

### 16.1 Project setup

1. Install Flutter stable and the Android/iOS toolchains.
2. Create the Flutter project and initialize Git.
3. Create a Firebase project and keep it on Spark (do not attach a billing account for the free-only target).
4. Register Android and iOS app identifiers in Firebase.
5. Add Firebase Authentication, Cloud Firestore, and Firebase Cloud Messaging.
6. Configure FlutterFire using the official FlutterFire CLI.
7. Add Riverpod, GoRouter, and the selected location plugin/native adapters.
8. Add Firestore Security Rules and Firebase Emulator Suite tests to version control.
9. Configure separate development and production Firebase projects if practical, both without billing for the no-cost target.
10. Document any external API key and its independent pricing/usage restrictions.

### 16.2 Firestore collections

Implement the minimal data model from PRD section 16.3:
- `users`
- `couples`
- `couples/{coupleId}/members`
- `couples/{coupleId}/importantDates`
- `couples/{coupleId}/transactions`
- `users/{uid}/location/current`
- `users/{uid}/location/settings`
- `users/{uid}/deviceTokens`

Do not create `location_history` in the MVP. Do not add media storage, receipts, or photo memories until a free and secure storage path is verified.

### 16.3 Location implementation and quota control

- Implement native location collection separately from Firestore publication.
- Filter duplicate/noisy samples before upload.
- Maintain a single latest-location document per user and overwrite it.
- Publish meaningful updates rather than every sensor callback.
- Use a Firestore listener for the partner's latest location; do not add frequent polling on top.
- Stop listeners when no longer needed.
- Measure Firestore reads/writes and battery consumption during 1-hour, 4-hour, and 8-hour tests.
- Retain only the latest sample in cloud storage. Local device cache may be used for UI continuity but must display its timestamp.
- Do not promise fixed background update intervals; Android and iOS control scheduling and permissions.

### 16.4 Savings ledger implementation gate

1. Define the exact transaction document schema and allowed field set.
2. Write Security Rules before building the transaction form.
3. Build deposit and withdrawal using Firestore transactions and idempotency keys.
4. Ensure the actor UID is bound to the signed-in user.
5. Test simultaneous withdrawals, duplicate taps/retries, invalid amounts, cross-couple access, and balance consistency in the Emulator Suite.
6. Do not release ledger writes if atomic balance and membership invariants cannot be guaranteed without trusted server code. In that case, defer the write feature or obtain explicit approval for a paid server-side component.

### 16.5 Free-only release checklist

- [ ] Firebase project remains on Spark and has no billing account attached.
- [ ] No Cloud Functions or paid extensions are deployed.
- [ ] Authentication uses email/password, not SMS.
- [ ] Firestore reads/writes are measured under realistic two-user location use.
- [ ] Location writes overwrite one current-location document per user.
- [ ] No location-history collection is created.
- [ ] Firestore Security Rules deny all unauthorized/cross-couple access.
- [ ] Financial concurrency/idempotency tests pass.
- [ ] No photo, receipt, or other Cloud Storage feature is required by MVP.
- [ ] Map provider pricing and API key restrictions are checked separately.
- [ ] Background location is tested on real Android and iOS devices.
- [ ] No paid service is enabled without explicit owner approval.

### 16.6 Revised scope and sequencing

Prioritize:
1. Authentication and two-person pairing.
2. Security Rules and emulator tests.
3. Relationship date and days-together counter.
4. Basic shared ledger after its security gate passes.
5. Foreground location and latest-location document.
6. Background location proof of concept and battery tuning.
7. Reminders using local notifications where possible.
8. UI polish and private testing.

Defer cross-device server-scheduled reminders, photo uploads, receipt attachments, route history, and any feature that requires Cloud Functions or paid storage.
