# PRD.md — Us: Private Couple Companion

> **Status:** Draft v1.0  
> **Product codename:** Us (working name; final brand name TBD)  
> **Document date:** 7 November 2026  
> **Product type:** Private mobile application for exactly two connected users  
> **Primary language:** Bahasa Indonesia  
> **Platforms:** Flutter; Android and iOS are both first-class target platforms from the initial product design and release scope  
> **Core principle:** Consent-based, transparent, privacy-preserving location sharing.

---

## 1. Product overview

Us is a private companion application for two people. It combines:

1. High-detail, high-accuracy location sharing.
2. Relationship dates, anniversary counters, birthdays, and reminders.
3. Shared savings records with a traceable transaction ledger.
4. A lightweight shared space for memories and plans.

The product is not intended to be a covert surveillance tool, a replacement for emergency services, or a regulated banking application. Both members must knowingly join the same private space and independently control whether their location is shared.

### 1.1 Product vision

Give two consenting users a reliable and calm private space to stay connected, remember important dates, and record shared financial goals.

### 1.2 Product goals

- Let each member voluntarily share their current device location with the other member.
- Present location detail honestly, including accuracy radius, timestamp, freshness, and data limitations.
- Distinguish stationary, walking-like, and vehicle-like movement as estimates, not facts.
- Keep anniversary and birthday information in one shared calendar.
- Maintain an auditable record of deposits, withdrawals, corrections, and approvals.
- Deliver a polished, modern interface that feels intentionally designed rather than template-generated.
- Minimize collection, retention, and exposure of sensitive location and financial data.

### 1.3 Non-goals

- Covert or non-consensual tracking.
- Guaranteeing GPS accuracy to a fixed number of meters in all environments.
- Guaranteeing a location update every second or uninterrupted background execution.
- Identifying a specific vehicle type (motorcycle vs car) from speed alone.
- Providing banking, payment processing, custody, or money-transfer services.
- Public social feeds, public profiles, or group spaces.
- Full chat/messaging in the initial release.
- Emergency dispatch or personal safety guarantees.
- Tracking a user after they disable sharing, revoke permission, sign out, or disconnect the couple space.

---

## 2. Users, roles, and access model

### 2.1 Target users

Exactly two people who mutually agree to use the application and share selected information.

### 2.2 Roles

There are no privileged relationship roles. Both members have equal permissions within the couple space, subject to ownership of personal data and consent settings.

| Role | Permissions |
|---|---|
| Member A | Manage own profile, own location-sharing consent, shared dates, shared savings, shared memories |
| Member B | Same permissions as Member A |

### 2.3 Couple-space constraints

- A couple space contains exactly two active members.
- A user may belong to only one active couple space in the MVP.
- Invitation codes are short-lived, single-use, rate-limited, and never treated as authentication credentials.
- Joining requires a signed-in account and explicit acceptance.
- Disconnecting immediately revokes the former partner's access to future location updates and shared resources according to the data-export/deletion policy.
- Reconnection requires a fresh invitation and fresh consent.

---

## 3. Product principles

1. **Consent first:** location sharing is opt-in, visible, and reversible.
2. **Truthful freshness:** show when a location was recorded and received; never label stale data as live.
3. **Accuracy with uncertainty:** display the platform's reported accuracy radius; do not promise precision unsupported by the device.
4. **Privacy by default:** collect the minimum data necessary and retain history only when enabled.
5. **Ledger integrity:** financial records are append-only; corrections are compensating entries.
6. **Accessible simplicity:** clear hierarchy, readable typography, predictable navigation, and restrained motion.
7. **Graceful degradation:** network, permission, battery, and operating-system restrictions must be represented clearly.
8. **No dark patterns:** no hidden sharing, guilt prompts, or pressure to keep location enabled.

---

## 4. Information architecture

Bottom navigation:

1. **Home** — concise summary of location-sharing state, important date, and savings balance.
2. **Location** — map, member location cards, accuracy, speed, direction, address, timestamp, and sharing controls.
3. **Savings** — balance, ledger, goals, contributions, and reports.
4. **Moments** — anniversary, birthdays, custom dates, calendar, and memories.
5. **Profile** — personal settings, connected devices, privacy, security, and couple-space management.

### 4.1 Home dashboard

Show only useful summaries:
- Each member's sharing state and last update time.
- A clear status for fresh, stale, unavailable, or sharing-off location.
- Days together and next important date.
- Shared savings balance and progress toward the active goal.
- Recent shared activity (e.g. new transaction), without exposing unnecessary detail.

Do not display a false “online” status based solely on a recently received GPS sample.

---

## 5. Functional requirements

Priority definitions:
- **Must:** required for a safe and usable MVP.
- **Should:** strongly desirable; may follow after core validation.
- **Could:** optional enhancement.
- **Won't (MVP):** explicitly excluded from the first release.

### 5.1 Authentication and couple connection

| ID | Requirement | Priority | Acceptance criteria |
|---|---|---:|---|
| AUTH-01 | Sign up and sign in with email/password or supported secure provider | Must | Valid credentials create an authenticated session; invalid credentials are rejected |
| AUTH-02 | Email verification and password reset | Must | User can verify email and complete a reset flow |
| AUTH-03 | Profile name and avatar | Must | User can edit own profile |
| AUTH-04 | Create a couple space | Must | Authenticated user can create one active space |
| AUTH-05 | Invite partner | Must | Server generates cryptographically random, expiring, single-use invite |
| AUTH-06 | Accept invitation | Must | Only authenticated eligible user can join; space never exceeds two members |
| AUTH-07 | Prevent third-member access | Must | Database constraints and server authorization reject additional members |
| AUTH-08 | Disconnect couple space | Must | Access is revoked promptly; user sees consequences before confirmation |
| AUTH-09 | Account deletion/export request | Must | User can request export and deletion through a documented flow |
| AUTH-10 | Session/device management | Should | User can revoke a lost or old device session where supported |

### 5.2 Location sharing and high-precision detail

Location is the highest technical-risk feature. The app should request the best practical location quality available from the device, while adapting update behavior to movement, permissions, battery, and OS restrictions.

#### 5.2.1 Location data displayed

| Field | Description |
|---|---|
| Latitude / longitude | Device-provided coordinates |
| Address | Reverse-geocoded label; may be approximate or unavailable |
| Horizontal accuracy | Platform-reported estimated horizontal uncertainty in meters |
| Speed | Device-reported speed, converted to km/h; validity checked |
| Speed accuracy | Display when supported by the platform |
| Heading/course | Direction of travel in degrees and compass label, when reliable |
| Altitude | Elevation when available |
| Vertical accuracy | When supported |
| Activity estimate | Stationary / walking-like / vehicle-like / unknown |
| Recorded time | Time the device captured the sample |
| Received time | Time the backend received it |
| Freshness | Fresh / delayed / stale / unavailable |
| Battery | Optional device battery percentage, with consent and clear purpose |
| Provider/source | Platform location provider, where available |
| Mock-location signal | Risk signal where platform exposes it; not a definitive fraud verdict |

#### 5.2.2 Accuracy policy

- Use Android's fused location provider with high-accuracy priority where available.
- Use Apple's Core Location with an appropriately high desired accuracy while active tracking is requested.
- Do not claim that requesting high accuracy guarantees a particular result.
- Show the horizontal accuracy radius as an uncertainty indicator on the map.
- A sample with poor or missing accuracy must not be presented as precise.
- Do not silently substitute IP-based or coarse network location while displaying a GPS-precision claim.
- If precise permission is denied, explain the limitation and offer a clear route to system settings.
- If the OS supplies no new sample, keep the last known location visibly timestamped and mark it stale after the configured freshness threshold.
- Use sensor/activity recognition only where supported and permissioned; movement classification remains probabilistic.

Initial display-quality guidance (tune after field tests; not guarantees):
- Excellent: reported horizontal accuracy <= 5 m.
- Good: > 5 m and <= 15 m.
- Approximate: > 15 m and <= 50 m.
- Poor: > 50 m.
- Unknown: accuracy absent or invalid.

These labels describe the reported uncertainty, not a verified error bound.

#### 5.2.3 Update strategy

Proposed adaptive targets, subject to Android/iOS scheduling:
- Active movement: request updates around every 5–10 seconds or after meaningful displacement, when platform and battery allow.
- Stationary: use geofence/significant-change events and lower-frequency checks (for example 2–5 minutes).
- Location screen in foreground: temporarily request more frequent high-quality updates.
- Low battery / battery saver: reduce frequency and explain that refresh may slow.
- Sharing off: stop collecting and transmitting location.
- No network: queue only a small, bounded set of recent samples if needed; do not replay a long trail by default. Show “last updated” clearly.
- Background: use platform-compliant background location mechanisms and visible OS disclosures/notifications where required.

These are target request intervals, not guaranteed delivery intervals. OS scheduling, device vendor restrictions, power state, permission state, and connectivity can delay or stop updates.

#### 5.2.4 Movement status

Use multiple signals:
- Reported GPS speed and speed accuracy.
- Distance between consecutive acceptable samples.
- Elapsed time between samples.
- Horizontal accuracy.
- Activity recognition / motion sensors where available.
- Heading stability.

Initial heuristic (must be field-tested):
- Within configured home geofence: “At home” (only if user enabled that saved place and the location quality is sufficient).
- Very low speed over multiple valid samples: “Stationary”.
- Walking-range speed over multiple samples: “Possibly walking”.
- Higher sustained speed with consistent displacement: “Likely in a vehicle”.
- Insufficient/conflicting samples: “Movement unknown”.

Never infer “motorcycle” or “car” from speed alone. Use cautious labels such as “Likely in a vehicle”. Avoid showing a status if the confidence is weak.

#### 5.2.5 Location requirements

| ID | Requirement | Priority | Acceptance criteria |
|---|---|---:|---|
| LOC-01 | Explicit opt-in for sharing | Must | Sharing remains off until the user enables it |
| LOC-02 | Clear sharing indicator | Must | User can see sharing state in app |
| LOC-03 | Pause/stop sharing | Must | Stop action prevents future location transmission |
| LOC-04 | Request precise permission | Must | Permission rationale explains why it is needed |
| LOC-05 | High-quality native location provider | Must | Android/iOS adapter requests appropriate high accuracy |
| LOC-06 | Display accuracy radius | Must | Map shows reported horizontal uncertainty |
| LOC-07 | Display coordinates | Should | Coordinates can be viewed and copied |
| LOC-08 | Reverse-geocoded address | Should | Address is labelled as a geocoded estimate |
| LOC-09 | Display speed | Must | Valid speed is converted correctly to km/h |
| LOC-10 | Display direction | Should | Heading appears only when reliable |
| LOC-11 | Display altitude | Could | Shows only if supplied with meaningful quality |
| LOC-12 | Home geofence | Should | User can set/edit/remove their own home place |
| LOC-13 | Stale-state handling | Must | Old samples are never presented as live |
| LOC-14 | Background tracking | Must | Tested on supported devices with OS-compliant permissions |
| LOC-15 | Adaptive update policy | Must | Frequency responds to movement and power conditions |
| LOC-16 | Network recovery | Must | Failed updates are handled without misleading freshness |
| LOC-17 | Location access control | Must | Only current couple member can read permitted shared location |
| LOC-18 | Location history opt-in | Must | History is disabled by default unless explicitly enabled |
| LOC-19 | Retention and deletion | Must | Retention job deletes expired history |
| LOC-20 | Permission change handling | Must | App reacts to revoked/reduced permission |
| LOC-21 | Battery disclosure | Must | Explain that high-accuracy background tracking uses more battery |
| LOC-22 | Mock-location signal | Could | Show internal risk signal only when platform exposes it |

### 5.3 Relationship dates and Moments

| ID | Requirement | Priority | Acceptance criteria |
|---|---|---:|---|
| MOM-01 | Set relationship start date | Must | Date can be created and edited by authorized members |
| MOM-02 | Days-together counter | Must | Correct calendar-day calculation using configured timezone |
| MOM-03 | Next anniversary countdown | Must | Leap years and date boundaries handled |
| MOM-04 | Birthday for each member | Must | Owner and privacy scope are clear |
| MOM-05 | Custom important dates | Should | Members can add, edit, and archive dates |
| MOM-06 | Reminder preferences | Must | User chooses reminders and lead times |
| MOM-07 | Shared calendar | Should | Dates appear in chronological order |
| MOM-08 | Memories/notes | Should | Members can create, edit, and delete according to ownership policy |
| MOM-09 | Photo memories | Could | Private storage with access control and size limits |

Reminder defaults may include 7 days, 3 days, 1 day, and the day itself. Each user can change or disable their own notification preferences. Store dates as `DATE`; use an explicit timezone for scheduled delivery.

### 5.4 Shared savings

The MVP records money movement; it does not hold or transfer money.

Recommended MVP model: one shared ledger/account per couple space. Future versions may add separate personal balances.

| ID | Requirement | Priority | Acceptance criteria |
|---|---|---:|---|
| SAV-01 | Shared savings account | Must | Couple has one shared ledger |
| SAV-02 | Deposit entry | Must | Amount, creator, date/time, and description stored |
| SAV-03 | Withdrawal entry | Must | Amount, requester, date/time, and reason stored |
| SAV-04 | Current balance | Must | Computed from posted ledger entries, never trusted from client |
| SAV-05 | Transaction history | Must | Entries sorted by timestamp |
| SAV-06 | Actor identity | Must | Every entry records authenticated actor |
| SAV-07 | Append-only correction | Must | Mistakes corrected with compensating entry, not silent edit/delete |
| SAV-08 | Idempotent writes | Must | Retry cannot duplicate a transaction |
| SAV-09 | Contribution summary | Should | Deposits grouped by member |
| SAV-10 | Savings goals | Should | Target amount and progress displayed |
| SAV-11 | Monthly report | Should | Deposits, withdrawals, and net movement summarized |
| SAV-12 | Withdrawal approval | Could | Optional second-member approval workflow |
| SAV-13 | Receipt attachment | Could | Private object storage and strict file validation |
| SAV-14 | Export | Should | Authorized members can export ledger |
| SAV-15 | Audit trail | Must | Important actions are attributable and timestamped |

Financial rules:
- Store IDR amounts as integer rupiah (`BIGINT`), never floating-point.
- Amount must be positive; transaction type determines sign.
- Posted transactions are immutable.
- Balance is derived from posted transactions or a transactionally maintained, verifiable projection.
- Pending approval entries do not affect available balance.
- Database transaction must atomically create the ledger entry and update any balance projection.
- The backend derives actor identity from the authenticated session, not a client-supplied user ID.
- A correction references the original transaction and creates a reversing/adjusting entry.
- The app must clearly state that it is a record-keeping tool and does not verify physical cash/bank balances.

### 5.5 Shared space

| Feature | MVP priority | Notes |
|---|---:|---|
| Shared notes | Could | Keep lightweight |
| Wishlist | Could | Shared list of ideas |
| Bucket list | Could | Activities to do together |
| Photo memories | Could | Private storage |
| Full chat | Won't | Use existing messaging apps |
| Public feed | Won't | Not aligned with private product |

### 5.6 Notifications

- Push notifications: transaction events, invitation events, optional arrival events, and server-scheduled reminders.
- Local notifications: reminders that can be safely scheduled on device.
- Notification content must not reveal sensitive location or financial details on lock screen by default.
- Users can configure each notification category.
- Notification delivery is best-effort and depends on OS settings, network, and provider delivery.

---

## 6. Non-functional requirements

| ID | Area | Requirement |
|---|---|---|
| NFR-01 | Security | Enforce authentication and authorization server-side |
| NFR-02 | Privacy | Collect only data required for enabled features |
| NFR-03 | Location truthfulness | Expose accuracy, recorded time, received time, and stale state |
| NFR-04 | Reliability | Handle offline state, retries, and duplicate requests |
| NFR-05 | Battery | Use adaptive tracking and explain battery impact |
| NFR-06 | Performance | Main screens should feel responsive on supported mid-range devices |
| NFR-07 | Accessibility | Support readable text, contrast, scalable fonts, and screen readers |
| NFR-08 | Compatibility | Define and test minimum OS versions before release |
| NFR-09 | Integrity | Financial ledger writes are atomic and auditable |
| NFR-10 | Observability | Log errors without unnecessarily logging coordinates or secrets |
| NFR-11 | Maintainability | Separate UI, domain logic, data access, and platform adapters |
| NFR-12 | Localization | Use locale-aware date, time, and IDR formatting |
| NFR-13 | Data lifecycle | Provide retention, export, and deletion processes |
| NFR-14 | Graceful degradation | Permission/network/OS limitations are visible and understandable |

---

## 7. Technical architecture

### 7.1 Recommended stack

| Layer | Technology | Purpose |
|---|---|---|
| Mobile UI | Flutter / Dart | Android and iOS client |
| State management | Riverpod | Predictable application state |
| Routing | GoRouter | Navigation and guarded routes |
| Backend | Supabase | Managed backend |
| Database | Cloud Firestore | Relational data |
| Geospatial | PostGIS | Radius/geospatial operations where needed |
| Authentication | Firebase Authentication | User identity and sessions |
| Authorization | Cloud Firestore Firebase Security Rules | Row-level data access |
| Realtime | Cloud Firestore realtime listeners | Shared updates |
| Server logic | Firestore transactions and Security Rules; avoid Cloud Functions in the Spark-only MVP | Trusted operations and scheduled tasks |
| Map | Google Maps SDK | Map rendering |
| Android location | Fused Location Provider | High-quality Android location |
| iOS location | Core Location | iOS location |
| Notifications | FCM + local notifications | Push and local reminders |
| Private files | Firebase Cloud Storage (excluded from no-cost MVP unless current Spark eligibility is verified) | Avatars and memories |
| Secrets | Server-side environment/secrets | Protect privileged credentials |
| Source control | Git + GitHub | Version control |
| Design | Figma | Design system and screens |

Package choices must be verified against current Flutter, Android, iOS, and licensing requirements before implementation. In particular, background-location SDKs may have licensing costs and must be reviewed before adoption.

### 7.2 Architecture diagram

```mermaid
flowchart TB
  subgraph Client["Flutter mobile app"]
    UI["Presentation layer"]
    Domain["Domain / use cases"]
    Repo["Repositories"]
    Native["Native location adapters"]
    UI --> Domain --> Repo
    Native --> Domain
  end

  subgraph Supabase["Firebase project"]
    Auth["Firebase Authentication"]
    DB["Cloud Firestore + Firebase Security Rules"]
    RT["Realtime"]
    EF["No server functions in the no-cost MVP; trusted operations use carefully designed Firestore transactions and Security Rules"]
    Storage["Private Storage"]
    DB <--> RT
    EF --> DB
  end

  subgraph External["Platform services"]
    Maps["Google Maps"]
    Android["Android Fused Location"]
    Apple["Apple Core Location"]
    Push["Firebase Cloud Messaging"]
  end

  Repo <--> Auth
  Repo <--> DB
  Repo <--> RT
  Repo <--> EF
  Repo <--> Storage
  Native <--> Android
  Native <--> Apple
  UI <--> Maps
  EF --> Push
```

### 7.3 Location ingestion flow

1. User enables sharing after seeing an explanation and granting required OS permissions.
2. Native location adapter requests high-quality location.
3. Client validates basic sample integrity (finite coordinates, valid ranges, timestamp, accuracy).
4. Client submits sample through authenticated channel.
5. Server verifies user, couple membership, sharing state, and allowed payload.
6. Server updates the user's latest-location record.
7. Realtime broadcasts only to authorized current partner(s).
8. Recipient shows marker, uncertainty radius, speed, timestamp, and freshness.
9. Retention job removes expired history when history is enabled.

Do not allow a client to write directly to another user's location row. Use a server-validated operation or a tightly scoped Firebase Security Rules policy.

### 7.4 Freshness model

Initial suggested thresholds (configurable and validated in tests):
- Fresh: sample received within 30 seconds.
- Delayed: 31–120 seconds.
- Stale: more than 120 seconds.
- Unavailable: no usable sample or sharing is off.

The UI must distinguish:
- Sharing off.
- Permission denied.
- Precise permission unavailable.
- Device offline.
- Backend unavailable.
- No recent sample.
- Fresh location.

Do not conflate “user online” with “location fresh”.

---

## 8. Data model (logical)

The exact SQL schema and migrations are implementation deliverables. Suggested entities:

| Table | Purpose |
|---|---|
| `profiles` | Public-to-couple profile fields |
| `couples` | Private couple-space record |
| `couple_members` | Membership and role-neutral access |
| `invitations` | Hashed invitation token, expiry, usage |
| `location_settings` | Per-user sharing preferences |
| `locations` | One latest location per user |
| `location_history` | Optional, expiring location samples |
| `saved_places` | User-owned home/places and geofence radius |
| `important_dates` | Anniversary, birthdays, custom dates |
| `memories` | Shared notes and memory metadata |
| `savings_accounts` | Shared ledger account |
| `savings_transactions` | Append-only financial ledger |
| `transaction_approvals` | Optional second-person approvals |
| `savings_goals` | Shared targets |
| `notification_preferences` | Per-user categories and schedules |
| `device_tokens` | Push tokens tied to authenticated user/device |
| `audit_events` | Security-sensitive and financial event metadata |

### 8.1 Key data rules

- Use UUID primary keys.
- Use `TIMESTAMPTZ` for instants; use `DATE` for birthdays and anniversaries.
- Store a timezone identifier (e.g. `Asia/Jakarta`) for reminder scheduling and relationship-day calculations.
- Store coordinates in appropriate numeric/geospatial types and validate latitude/longitude ranges.
- Keep `recorded_at` separate from server-generated `received_at`.
- Enforce one latest-location row per user.
- Use foreign keys and unique constraints for couple membership and transaction idempotency.
- Never store passwords, service-role keys, or raw invitation tokens in application tables/logs.
- Keep location history disabled by default and enforce expiry.
- Financial ledger rows should be append-only for normal application roles.

---

## 9. UX and visual design requirements

### 9.1 Art direction

Target: modern, calm, premium, personal, restrained.

Suggested initial palette:
- Deep navy: `#202B3C`
- Warm background: `#F8F7F4`
- White surface: `#FFFFFF`
- Muted sage: `#A8B5A0`
- Dusty rose accent: `#C98F91`
- Primary text: `#252A30`
- Secondary text: `#858B91`

Typography: Inter or Manrope (validate readability and licensing).

### 9.2 Design rules

- Avoid gratuitous gradients, excessive glassmorphism, random decorative blobs, and excessive rounded cards.
- Use whitespace and typography to establish hierarchy.
- Use consistent iconography (Lucide or Material Symbols).
- Use color only when it conveys meaning (success, warning, error, neutral).
- Use restrained motion with a clear purpose.
- Do not use emoji as primary navigation icons.
- Provide loading, empty, error, offline, permission-denied, and stale states.
- Keep map controls legible and reachable.
- Avoid showing precise home coordinates in notifications or screenshots by default.
- Support light theme first; dark theme can follow.

### 9.3 Required screens

1. Splash and onboarding.
2. Sign up / sign in / password reset.
3. Create or join couple space.
4. Home dashboard.
5. Location map and member detail.
6. Location sharing and permission explanation.
7. Saved places / home geofence.
8. Relationship dates.
9. Birthday and anniversary detail.
10. Shared calendar.
11. Savings dashboard.
12. Add deposit.
13. Request/record withdrawal.
14. Transaction detail and correction.
15. Savings goals and report.
16. Memories.
17. Profile and device management.
18. Privacy and security settings.
19. Data export / account deletion.

---

## 10. Analytics and success metrics

Analytics must avoid collecting raw coordinates, exact addresses, transaction descriptions, or other sensitive content.

Suggested product metrics:
- Successful account-to-couple connection rate.
- Percentage of users who complete location permission onboarding.
- Location sample delivery success rate (aggregate only).
- Location freshness distribution (aggregate only).
- Percentage of sessions with clear permission/offline/stale states.
- Reminder scheduling and delivery success (aggregate).
- Transaction creation success and duplicate prevention.
- Crash-free sessions.
- Battery impact from controlled device tests.

Do not use analytics to create a hidden movement history or infer private behavior.

---

## 11. Acceptance criteria for MVP

### Authentication
- Two distinct accounts can create and join one couple space.
- Third account cannot join a full space.
- Invite expires and cannot be reused.
- Disconnection revokes access.

### Location
- Sharing is off by default.
- Both users can independently enable and disable sharing.
- The app shows coordinates, reported accuracy, speed when valid, and sample timestamp.
- Stale data is visibly stale.
- Poor accuracy is not labelled “high precision”.
- Background behavior is tested on actual supported devices.
- Permission revocation and network loss are handled clearly.
- One member cannot read another couple's location.

### Moments
- Days-together calculation handles leap years and timezone boundaries.
- Birthday/anniversary reminders can be configured and disabled.
- Date changes are reflected consistently.

### Savings
- Deposit and withdrawal entries record authenticated actor and server timestamp.
- Duplicate requests do not duplicate entries.
- Balance matches ledger calculation.
- Corrections are traceable and do not erase original entries.
- Unauthorized users cannot read or write the ledger.

### UX and reliability
- Every screen has loading, empty, error, and offline states where applicable.
- Navigation and visual components are consistent.
- Accessibility basics are tested.
- No secret keys are present in the client bundle or repository.

---

## 12. Risks and dependencies

| Risk | Impact | Mitigation |
|---|---|---|
| OS background limits | Updates may be delayed/stopped | Native implementation, permission education, device testing |
| GPS environment | Accuracy varies | Show uncertainty, filter poor samples |
| Battery use | User disables feature | Adaptive intervals and transparent settings |
| Vendor battery management | Background process may be restricted | Test common devices and explain settings without bypassing OS controls |
| Map API cost | Operating cost | Restrict keys, monitor usage, cache permitted results |
| Background SDK licensing | Unexpected cost | Review terms before choosing package |
| Firebase Security Rules mistakes | Data exposure | Negative authorization tests and security review |
| Realtime disconnect | Stale map | Reconnect and freshness states |
| Duplicate ledger write | Wrong balance | Idempotency and database transaction |
| Reminder delivery limits | Late/missed reminder | Local + server scheduling; explain best-effort nature |

---

## 13. Open decisions

The following must be confirmed before production release:

1. Confirm minimum supported Android and iOS versions and device test matrix.
2. Shared balance model is confirmed: one combined balance, with a detailed audit trail identifying the member behind every transaction.
3. Whether location history is disabled by default permanently or offered as an opt-in feature with a retention period.
4. Whether every location-sharing session uses high-accuracy mode, or whether high accuracy is prioritized during movement/foreground use with adaptive stationary behavior.
5. Minimum supported Android and iOS versions.
6. Final map provider and expected usage/cost.
7. Background-location SDK choice and licensing.
8. Final visual identity and app name.
9. Whether withdrawal approval is required or optional.

Recommended defaults:
- Android and iOS are both in scope from the first release; no Android-only MVP assumption.
- One shared balance and one shared ledger. Each entry visibly records who deposited/withdrew, amount, date/time, type, and note.
- Location history off by default; if enabled, short retention (e.g. 7 days).
- High-accuracy location requested while sharing is active, with adaptive update frequency and OS-compliant power behavior.
- No withdrawal approval in the first MVP unless both users explicitly want it.

---

## 14. Release strategy

### MVP 0 — Internal prototype
- Authentication and couple pairing.
- Foreground location.
- Map and accuracy display.
- Relationship date counter.
- Basic savings ledger.

### MVP 1 — Private device testing
- Background tracking.
- Permission lifecycle.
- Freshness and offline states.
- Notifications.
- Firebase Security Rules and security tests.
- Android and iOS real-device test matrix.

### Release 1 — Private production
- Stable two-member couple space.
- High-quality location sharing with truthful limitations.
- Anniversary and birthday reminders.
- Shared savings ledger and history.
- Privacy, export, and deletion workflows.

### Release 2 — Enhancements
- Savings goals and monthly reports.
- Memories and private photo storage.
- Optional withdrawal approval.
- Cross-platform enhancements after both Android and iOS have passed their release acceptance tests.


## 15. Confirmed product decisions — cross-platform, shared balance, and adaptive live location

This section supersedes any earlier wording elsewhere in this document that implies Android-first delivery, a later iOS release, or unresolved balance ownership.

### 15.1 Android and iOS parity from the start
- Flutter is the shared application layer, with native Android and iOS location/permission adapters where required.
- Both platforms are in the initial supported product scope. Core features must be available on both: account/pairing, shared location, relationship dates and reminders, and the shared savings ledger.
- Platform-specific behavior may differ where the operating systems impose different background execution rules. The UI and documentation must explain these differences rather than pretending the behavior is identical.
- CI/build validation and a real-device test matrix must cover both Android and iOS before release. Define minimum OS versions before implementation.

### 15.2 One shared savings balance with transaction attribution
- There is exactly one shared balance for the couple in the initial release. It is calculated from all posted deposits, withdrawals, reversals, and adjustments in the shared ledger.
- Every ledger row must include: transaction ID, transaction type, amount in IDR, actor/member ID, actor display name snapshot or stable profile reference, server-recorded timestamp, optional user-entered transaction date if backdating is permitted, note/category, status, and correction linkage where relevant.
- Both members can inspect the same chronological transaction history and see clearly who performed each action. A member's contribution total may be shown as a report, but it is not a separate wallet or balance.
- The balance is server-authoritative and updated atomically with the ledger entry. Never allow clients to overwrite the balance directly.

### 15.3 Adaptive near-real-time location strategy
- Product goal: deliver the freshest practical location while sharing is enabled, without using a fixed high-frequency polling loop when the device is stationary or power constrained.
- Foreground map open: temporarily request high-quality updates and publish meaningful new samples promptly. A configurable target such as 2–5 seconds while moving may be evaluated, but is not a guaranteed OS delivery interval.
- Background while moving: use the most responsive platform-compliant mode available; an initial target around 5–15 seconds or meaningful displacement may be tested against battery impact and OS policy.
- Stationary: switch to significant-change/geofence or lower-frequency monitoring, with a longer heartbeat (for example 2–5 minutes) rather than continuous GPS.
- Adaptive controls: increase sampling when displacement/speed indicates movement; reduce it when stationary, accuracy is poor, battery is low, battery saver is active, or the device is thermally constrained. Resume higher sampling when conditions improve.
- Apply displacement and time thresholds, accuracy filtering, batching where appropriate, and deduplication to avoid transmitting redundant samples. Do not send a network request for every raw sensor callback.
- The UI must distinguish location sample time from server receive time and show a freshness state (live/recent/stale/unavailable). A realtime socket only transports the latest received sample; it does not make an old GPS sample live.
- Test battery consumption over representative 1-hour, 4-hour, and 8-hour sharing sessions on both platforms, in foreground and background, with movement and stationary scenarios. Establish an acceptable battery budget from measured results before release.
- Background delivery is best-effort and subject to user permissions, OS scheduling, connectivity, device settings, and vendor restrictions. Never bypass these restrictions or promise fixed update intervals.


---

## 16. Confirmed architecture decision — Firebase Spark and cost-conscious data design

This section is the current source of truth and supersedes earlier Supabase/PostgreSQL architecture references in this document.

### 16.1 Selected stack

| Layer | Selected technology | Notes |
|---|---|---|
| Mobile | Flutter / Dart | One codebase for Android and iOS |
| State management | Riverpod | Client state |
| Routing | GoRouter | Navigation |
| Authentication | Firebase Authentication | Email/password; do not use SMS sign-in in the free-first MVP |
| Database | Cloud Firestore | NoSQL document database |
| Realtime | Firestore snapshot listeners | Listen only to the partner's latest location and relevant shared data |
| Authorization | Firebase Security Rules | Deny by default; test every collection and operation |
| Push notifications | Firebase Cloud Messaging | No-cost messaging service; delivery remains best-effort |
| Android location | Fused Location Provider | Native/platform integration |
| iOS location | Core Location | Native/platform integration |
| Maps | Provider selected after pricing review | Map SDK/API costs are separate from Firebase |
| Local cache | SQLite/Drift or Firestore offline cache | Keep only what is needed |
| Monitoring | Firebase Crashlytics (optional) | Do not include coordinates or financial notes in crash logs |

The first release must not depend on Cloud Functions, paid extensions, phone/SMS authentication, or paid storage. A feature that requires a paid backend component must be deferred or explicitly approved before implementation.

### 16.2 Free-plan operating assumptions

The project targets Firebase Spark with no billing account attached. Firestore free quota is subject to Firebase's current published limits and can change. The planning baseline used for this document is one free Firestore database with up to 1 GiB stored data, 50,000 document reads/day, 20,000 document writes/day, 20,000 deletes/day, and 10 GiB outbound transfer/month. These are quotas, not a guarantee of unlimited service. If a quota is exceeded, requests may be rejected or service may be restricted until the quota resets or the project is upgraded.

Before release, verify current plan eligibility and quota details in the Firebase console and official pricing documentation. Do not add a billing account merely to resolve a quota warning without the owner's explicit approval.

### 16.3 Minimal data model

Use the following Firestore collections/documents as the initial logical model:

| Collection/document | Purpose | Retention |
|---|---|---|
| `users/{uid}` | Display name, email reference, created timestamp, preferences | Until account deletion |
| `couples/{coupleId}` | Couple metadata, relationship start date, shared balance projection if used | Until couple deletion |
| `couples/{coupleId}/members/{uid}` | Two authorized members and membership state | While connected |
| `couples/{coupleId}/importantDates/{dateId}` | Birthdays, anniversary, custom dates and reminder settings | Until deleted |
| `couples/{coupleId}/transactions/{transactionId}` | Immutable deposit/withdrawal ledger entries | Until explicitly deleted/exported |
| `users/{uid}/location/current` | The single latest location sample for each member | Overwritten on update |
| `users/{uid}/location/settings` | Sharing enabled, precision/permission state and update preferences | Until changed/deleted |
| `users/{uid}/deviceTokens/{tokenId}` | FCM token metadata for that user's device | Remove invalid/old tokens |

The MVP does not create a continuous location-history collection. It stores only the latest location document per user and overwrites it when a meaningful new sample is published. If route history is requested later, it must be opt-in, short-lived, separately costed, and accompanied by deletion controls.

### 16.4 Location write/read budget

- Do not write every raw GPS callback to Firestore.
- Publish only when a meaningful displacement, elapsed-time threshold, or explicit foreground refresh warrants an update.
- Use adaptive sampling: more responsive while moving and actively viewing the map; slower while stationary, backgrounded, or on low battery.
- Keep one latest-location document per user; overwrite rather than append.
- Subscribe only to the partner's current-location document while the location screen is relevant.
- Stop listeners when the screen/session no longer needs them.
- Do not repeatedly poll Firestore if a listener can provide the update.
- Cache the last received location locally and label it with its timestamp; never present cached data as live.
- Add a local diagnostic counter for reads/writes during development. Avoid logging exact coordinates.

A simple budget example: even 1,000 location writes/day per person is only 2,000 writes/day for two people, but actual writes must be measured and leave room for transactions, dates, and savings activity. This is an illustrative budget, not a target update frequency.

### 16.5 Shared savings ledger

There is one combined shared balance. Every transaction document contains:
- `type`: `deposit` or `withdrawal` (corrections use a separate adjustment/reversal type).
- `amountIdr`: positive integer rupiah.
- `actorUid`: authenticated user ID, derived/validated by the write path.
- `actorNameSnapshot`: display name at transaction time, if needed for stable history display.
- `createdAt`: server timestamp.
- `note`: optional text with a reasonable length limit.
- `idempotencyKey`: unique client-generated request key.
- `status`: posted or voided/reversed according to the ledger policy.
- `reversesTransactionId`: optional link to the original entry.

The displayed balance must be derived from the ledger or updated atomically with the ledger using a transaction that validates current balance. Clients must never write a balance value directly. Because Firestore Security Rules cannot replace arbitrary trusted server-side business logic, keep the first implementation conservative: tightly restrict transaction creation, validate all possible fields and membership in Rules, use Firestore transactions, and test concurrent withdrawals and duplicate submissions. If the required invariants cannot be guaranteed safely from the client under Security Rules, do not weaken security to preserve Spark-only operation; pause that feature and obtain explicit approval for a trusted paid/server component or choose a different architecture.

### 16.6 Cost exclusions and user consent

The following are outside the guaranteed free Firebase core and must be checked separately:
- Google Maps Platform usage and billing.
- Apple Developer Program membership for App Store distribution.
- Paid background-location SDK licenses.
- SMS/phone authentication.
- Cloud Functions and other services requiring Blaze.
- Cloud Storage availability/eligibility and any required billing plan.
- External geocoding, address lookup, analytics, or notification services.

No billing account, paid upgrade, paid SDK, or billable API should be enabled without explicit owner approval. The app should remain useful if optional map/address enrichment is unavailable.

### 16.7 MVP exclusions to preserve the free target

Defer photo uploads, receipt attachments, shared media storage, route replay, server-scheduled functions, SMS verification, and advanced geocoding. Use text-only notes and local notifications where possible. Push notifications must not rely on a custom Cloud Function in the Spark-only version; if a requested cross-device notification needs trusted server execution, document it as a later paid-dependent enhancement rather than silently enabling billing.
