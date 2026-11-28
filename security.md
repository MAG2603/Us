# security.md — Security, Privacy, and Data Protection

> **Status:** Draft v1.0  
> **Applies to:** Us mobile app, Firebase project, database, storage, notifications, and operational tooling  
> **Security posture:** Privacy-first, least privilege, consent-based sharing.

---

## 1. Security objectives

The application handles particularly sensitive information:
- Precise or approximate location and movement patterns.
- Home-place coordinates and inferred arrival/departure.
- Birthdays and relationship dates.
- Shared savings balances and transaction history.
- Private photos and memories.
- Authentication credentials, sessions, and device push tokens.

Security objectives:

1. Only authenticated, authorized members can access their permitted couple-space data.
2. Location sharing cannot be enabled or continued covertly.
3. Users can pause sharing and disconnect without hidden persistence.
4. Financial records cannot be silently altered or duplicated.
5. Privileged backend secrets never ship in the mobile app.
6. Data retention and deletion are enforceable.
7. Logs and analytics do not become a secondary location or financial database.
8. Security failures are observable and can be contained.

This document is an engineering baseline, not a certification or legal opinion. Before public distribution, review applicable privacy, consumer-protection, platform, and data-protection obligations in the target jurisdictions.

---

## 2. Threat model

### 2.1 Assets

| Asset | Sensitivity | Examples |
|---|---|---|
| Account credentials/session | Critical | Password, refresh token |
| Current location | Critical | Coordinates, address, timestamp |
| Location history | Critical | Movement trail |
| Home geofence | Critical | Home coordinates and radius |
| Savings ledger | High | Amount, actor, timestamp, reason |
| Birthdays and relationship dates | Medium | Personal dates |
| Photos/memories | High | Private media |
| Push tokens | Medium | Device notification identifiers |
| Invitation tokens | High | Ability to join a couple space |
| Backend service secrets | Critical | Firebase Admin SDK service account, signing secrets |

### 2.2 Threat actors and scenarios

- A malicious or compromised account attempts to access another couple's records.
- A third person obtains an invitation code.
- A former partner attempts to access data after disconnection.
- A device is lost or stolen while signed in.
- A user modifies client requests to change actor IDs, amounts, or couple IDs.
- An attacker replays a transaction request.
- A backend misconfiguration exposes a table or storage bucket.
- Logs, analytics, crash reports, or push notifications expose sensitive information.
- A malicious user attempts to keep location sharing active after consent is withdrawn.
- A client submits fabricated or manipulated location data.
- A user attempts to create, approve, and self-approve a withdrawal using multiple client requests.

### 2.3 Trust boundaries

1. Mobile app ↔ operating system location services.
2. Mobile app ↔ Firebase SDK/API.
3. Firebase Authentication ↔ database authorization.
4. Database ↔ Realtime subscriptions.
5. Edge Functions ↔ third-party notification/map services.
6. App ↔ private object storage.
7. Developer workstation/CI ↔ production secrets.

Never assume that the mobile client is trusted. All security-critical rules must be enforced server-side.

---

## 3. Identity and authentication

### 3.1 Authentication rules

- Use Firebase Authentication or another established identity provider.
- Never store plaintext passwords.
- Require verified email before joining a couple space or enabling sensitive sharing (final policy may be tuned).
- Provide secure password reset.
- Use short-lived access tokens and managed refresh-token rotation/session controls supported by the provider.
- Revoke sessions after account compromise or explicit device logout where supported.
- Do not place access tokens in ordinary preferences, logs, analytics, or crash reports.
- Store client-side credentials only using platform-secure storage through an appropriate Flutter plugin.
- Require re-authentication for high-impact actions where supported (e.g. account deletion, changing security settings).

### 3.2 Device security

- Provide a way to sign out and revoke a device/session.
- Optional app lock using OS biometrics/PIN may protect local app access; it does not replace backend authorization.
- Avoid storing raw location history locally unless necessary.
- Encrypt sensitive local cache where feasible.
- Clear sensitive cached data after logout or couple disconnection.
- Do not expose precise home coordinates in app switcher previews or notification text by default.

---

## 4. Couple membership and invitation security

- A couple space has a hard maximum of two active members enforced by database constraints/transactional server logic.
- A user may have at most one active couple space in the MVP.
- Invitation tokens must be generated using a cryptographically secure random generator.
- Store a hash of the invitation token, not the raw token, where practical.
- Invitation expires quickly (recommended default: 10 minutes).
- Invitation is single-use.
- Rate-limit invitation creation and validation.
- Avoid sequential or guessable codes; if a short human-readable code is used, add sufficient entropy and rate limiting.
- Require authentication before accepting an invite.
- Validate eligibility and membership count in one atomic server-side operation to prevent race conditions.
- Do not treat invite possession as permanent authorization.
- On disconnect, revoke membership and all associated access immediately.
- Reconnection requires a new invitation and fresh location-sharing consent.

---

## 5. Authorization and Supabase Row Level Security

### 5.1 Mandatory policy

Enable Firebase Security Rules on every table exposed through Firestore client access. Deny by default. Add explicit policies for each operation.

Do not rely on frontend route guards or hidden UI controls.

### 5.2 Access model

| Resource | Read | Write |
|---|---|---|
| Own profile | Owner; limited fields visible to current partner | Owner |
| Couple space | Current members | Authorized member actions only |
| Membership | Current members, minimal fields | Server-controlled join/leave flows |
| Invitation | Creator may see safe metadata | Server function only |
| Own location settings | Owner | Owner |
| Latest location | Current partner only while sharing enabled; owner can inspect own | Owner submits through validated endpoint |
| Location history | Owner and current partner only if history enabled and policy allows | Server-validated ingestion |
| Important dates | Current members | Current members, with audit metadata |
| Savings account | Current members | Controlled account operations |
| Savings transactions | Current members | Server-side transaction function |
| Approvals | Relevant couple members | Eligible non-requesting member |
| Memories | Current members | Current members, subject to ownership rules |
| Device tokens | Owner/server | Owner registration or server maintenance |
| Audit events | Restricted server/security role | Server only |

### 5.3 Firebase Security Rules design guidance

- Use stable helper functions such as `is_current_couple_member(couple_id)` only if they are security-reviewed and avoid recursive Firebase Security Rules problems.
- Derive the caller identity from `auth.uid()`.
- Do not accept `user_id`, `actor_id`, or `couple_id` from the client as trusted authority.
- Ensure membership checks account for revoked/disconnected members.
- Test SELECT, INSERT, UPDATE, and DELETE independently.
- Explicitly deny client-side DELETE/UPDATE on immutable financial ledger records.
- Restrict Realtime subscriptions to rows the subscriber is authorized to read.
- Do not expose service-role credentials to the client.

### 5.4 Negative authorization tests

Must prove:
- User from Couple A cannot read Couple B data.
- Former member cannot read current location after disconnection.
- Third user cannot join a full couple space.
- User cannot submit a location row for another user.
- User cannot create a transaction attributed to their partner.
- Requester cannot self-approve a withdrawal.
- Anonymous users cannot read private tables or files.
- A guessed UUID does not grant access.

---

## 6. Location privacy and consent

### 6.1 Consent requirements

- Location sharing is off by default.
- Each member independently opts in.
- Explain what is collected, why, who can see it, and expected battery impact before the OS permission prompt.
- Show a persistent, understandable in-app sharing state.
- Provide a prominent pause/stop control.
- Respect OS permission changes immediately.
- If permission is reduced from precise to approximate, show that quality is reduced.
- If sharing is stopped, cease new collection/transmission as soon as the platform permits.
- Do not hide the fact that background location is active.
- Do not bypass OS permission prompts or battery-management restrictions.

### 6.2 Location data minimization

Recommended defaults:
- Latest location: stored only while needed for the active sharing feature; define a short expiry after sharing stops.
- Location history: disabled by default.
- If history is enabled, make retention explicit; suggested initial maximum is 7 days.
- Do not collect location when sharing is off.
- Avoid collecting background samples solely to infer behavior.
- Do not send precise location in push notification text.
- Do not log coordinates, home address, or full route in analytics.
- Do not use location for advertising, profiling, or unrelated recommendations.

### 6.3 Location accuracy and integrity

- Treat coordinates as user-device-provided telemetry, not proof of physical presence.
- Validate coordinate ranges, timestamp, accuracy, and speed fields.
- Reject non-finite values and impossible payloads.
- Flag suspicious or mock-location signals where the OS exposes them, but do not claim detection is perfect.
- Use recorded timestamp and server received timestamp separately.
- Prevent replay of stale samples from overwriting newer data.
- Do not claim “GPS accuracy ±X m” unless that value came from the platform and is displayed as an estimate.
- Do not infer a specific vehicle from speed alone.
- Do not use a location marker without an uncertainty radius when the accuracy value is available.
- Never present cached coordinates as live.

### 6.4 Freshness and stale data

- Store `recorded_at` and `received_at`.
- Compare timestamps server-side and reject or quarantine implausibly old/future samples.
- Define freshness thresholds centrally.
- UI states must include fresh, delayed, stale, unavailable, sharing-off, and permission-limited.
- If realtime connection is lost, show that updates may be delayed.
- A stale location must retain its actual timestamp.

### 6.5 Home geofence

- Home coordinates are highly sensitive.
- Save only when user explicitly adds a home place.
- Home place should be owned by the user unless both users explicitly choose to share it.
- Do not expose exact home coordinates in notification previews.
- Allow edit and delete.
- Use geofence radius that reflects GPS uncertainty; avoid declaring arrival if location accuracy is worse than the geofence threshold.
- Arrival/departure notifications are optional and independently configurable.
- Do not treat geofence events as guaranteed.

---

## 7. Financial ledger security

The savings module is a shared record book, not a bank account or payment processor.

### 7.1 Ledger invariants

- Amount is a positive integer in the smallest supported currency unit (IDR whole rupiah for the initial version).
- Type is an enumerated value such as `deposit`, `withdrawal`, `reversal`, or `adjustment`.
- Every entry records server-derived actor identity.
- Posted entries are immutable.
- Corrections create compensating entries linked to the original.
- Duplicate submissions are prevented with an idempotency key and database uniqueness constraint.
- Balance is derived from posted ledger entries or maintained via an atomic, verifiable database function.
- Pending approval entries do not affect the posted balance.
- Only an eligible second member may approve a request when approval is enabled.
- Requester cannot approve their own withdrawal.
- Client cannot directly set the authoritative balance.

### 7.2 Transaction write flow

1. Client sends transaction intent and idempotency key.
2. Backend verifies authenticated user and active couple membership.
3. Backend validates amount, type, account, and available balance rules.
4. Backend inserts transaction using server-derived actor ID.
5. If a balance projection exists, update it in the same database transaction.
6. Return canonical transaction and balance.
7. Emit notification event after successful commit.

### 7.3 Financial data privacy

- Do not include amounts or descriptions in analytics.
- Notification previews should be generic by default.
- Receipt uploads must use private storage and strict file validation.
- Export requires authentication and authorization.
- Deletion must account for legitimate record integrity and any applicable retention obligations; define policy before release.

---

## 8. API, secrets, and transport

- Use HTTPS/TLS for all network traffic.
- Firebase client configuration may be present in a client app only when Firebase Security Rules and other controls are correctly configured; it is not an authorization substitute.
- Never embed Firebase Admin SDK service-account credentials, database password, signing secret, or private third-party key in Flutter code.
- Store privileged secrets in server-side secret management.
- Restrict Google Maps API keys by application identity and API scope.
- Use separate development, staging, and production projects/keys.
- Rotate secrets after suspected exposure.
- Avoid logging authorization headers, tokens, invite codes, raw coordinates, or transaction payloads.
- Validate all client input on the server.
- Rate-limit sensitive endpoints (invite creation, invite redemption, auth-sensitive operations, location ingestion, transaction creation).

---

## 9. Storage and media security

- Keep private memories and receipts in non-public buckets.
- Use short-lived signed URLs or authenticated access.
- Enforce file size, MIME type, extension, and content validation.
- Generate safe object names; do not trust client filenames.
- Consider image metadata stripping, especially EXIF GPS metadata, before storing or sharing photos.
- Do not expose bucket listing publicly.
- Enforce per-user/couple ownership in storage policies.
- Delete orphaned files when records are removed, subject to retention rules.

---

## 10. Notifications and privacy

- Push payloads should contain minimal data and an opaque event reference where possible.
- Avoid exact coordinates, full addresses, savings amounts, or sensitive descriptions in lock-screen content.
- Fetch authorized details after the app opens.
- Store and rotate device tokens safely.
- Remove tokens on logout/device revocation.
- Respect per-category preferences.
- Do not imply push delivery is guaranteed.

---

## 11. Logging, analytics, and monitoring

### 11.1 Safe logging

May log:
- Request ID.
- Error category.
- App version.
- Platform/OS version.
- Non-sensitive performance metrics.
- Pseudonymous user/couple identifier where justified and protected.

Must not log:
- Raw latitude/longitude.
- Exact address or home location.
- Full route history.
- Passwords, tokens, invite codes.
- Transaction descriptions or receipt contents.
- Private photos or memory text.

### 11.2 Monitoring

Monitor:
- Authentication failures and suspicious invite attempts.
- Firebase Security Rules/authorization denials.
- Repeated transaction failures or idempotency collisions.
- Location ingestion errors and stale-data rates (aggregated).
- Realtime connection failures.
- Notification failures.
- Unusual API volume.
- Storage access denials.

Do not create monitoring dashboards that reveal a person's movement pattern.

---

## 12. Data retention, export, and deletion

Proposed initial policy; confirm before production:
- Latest location: expire shortly after sharing is stopped or membership ends (e.g. within 24 hours), unless a user-visible product need requires otherwise.
- Location history: off by default; if enabled, maximum 7 days initially.
- Push tokens: remove on logout/revocation and periodically prune invalid tokens.
- Invitations: expire and purge shortly after expiry.
- Memories: retained until deleted by authorized user or account/couple lifecycle action.
- Savings ledger: user-visible export; deletion/retention policy must be decided with applicable obligations and both members' expectations.
- Audit events: retain only security-relevant metadata for a defined, proportionate period.

Provide:
- Account data export.
- Location history deletion.
- Saved-place deletion.
- Couple disconnection.
- Account deletion request.
- Clear explanation of what happens to shared data when one member leaves.

Deletion must cascade or anonymize according to an explicit data lifecycle policy. Do not leave a former partner's access active because a frontend screen was merely hidden.

---

## 13. Secure development lifecycle

### 13.1 Environments

- Separate development, staging, and production Firebase projects.
- Never test with real sensitive location data in development.
- Use synthetic users and synthetic coordinates.
- Protect production access with least privilege and MFA where available.
- Do not use production service-role credentials locally unless strictly required and approved.

### 13.2 Repository hygiene

- Commit `.env.example`, not `.env`.
- Add `.env`, signing keys, service-role keys, keystores, provisioning profiles, and private certificates to `.gitignore`.
- Use secret scanning in GitHub.
- Pin and review dependencies.
- Review licenses for location SDKs and map services.
- Keep Firestore collection/schema documentation and Security Rules under version control.
- Require review for Firebase Security Rules and financial database changes.

### 13.3 Testing

Required:
- Unit tests for movement classification and balance calculations.
- Integration tests for Firebase Security Rules.
- Negative authorization tests.
- API input validation tests.
- Idempotency/replay tests.
- Couple-disconnect revocation tests.
- Storage access tests.
- Device tests for permission changes and background behavior.
- Dependency and secret scanning.
- Manual security review before production.

### 13.4 Incident response

If a security incident is suspected:
1. Contain: revoke exposed keys/sessions and disable affected endpoint if needed.
2. Preserve relevant security logs without collecting extra sensitive content.
3. Determine affected accounts, data categories, and time window.
4. Patch authorization/configuration issue.
5. Notify affected users and authorities when required by applicable rules.
6. Rotate credentials and verify access policies.
7. Document root cause and prevention actions.

---

## 14. Security release checklist

### Identity and access
- [ ] Auth provider configured securely.
- [ ] Email verification and password reset tested.
- [ ] Invitation entropy, expiry, and rate limiting tested.
- [ ] Couple maximum-membership constraint tested.
- [ ] Disconnection revokes access.
- [ ] Session/device revocation tested.

### Database
- [ ] Firebase Security Rules enabled on every exposed table.
- [ ] Policies reviewed for SELECT/INSERT/UPDATE/DELETE.
- [ ] Anonymous access denied.
- [ ] Cross-couple access tests pass.
- [ ] Financial ledger is append-only for client roles.
- [ ] Server derives actor IDs.
- [ ] Idempotency and atomic writes tested.

### Location
- [ ] Explicit consent and visible sharing state.
- [ ] Stop sharing works.
- [ ] Permission revocation handled.
- [ ] Accuracy and freshness shown honestly.
- [ ] No raw coordinates in logs/analytics.
- [ ] Location history disabled by default.
- [ ] Retention deletion job verified.
- [ ] Former partner cannot read location.

### Storage and notifications
- [ ] Private buckets.
- [ ] Storage policies tested.
- [ ] Signed URL expiry configured.
- [ ] Notification payloads contain no sensitive detail.
- [ ] Invalid device tokens pruned.

### Release
- [ ] No secrets in repository or app bundle.
- [ ] Separate production credentials.
- [ ] Dependency review complete.
- [ ] Privacy disclosures match actual behavior.
- [ ] Incident response contact/process defined.
- [ ] Platform background-location requirements reviewed.


## 14. Confirmed implementation requirements — cross-platform and shared ledger

### 14.1 Android and iOS are both supported targets
- Treat Android and iOS as first-release platforms, not a future port. Review permissions, background execution, privacy disclosures, and store policies separately for each OS.
- Maintain a platform-neutral location domain model, but isolate native permission and location APIs behind platform adapters.
- Test consent revocation, app termination, reboot, permission downgrade, precise-to-approximate changes, and background behavior on real devices from both ecosystems.
- Do not claim feature parity for background update cadence where platform behavior differs; expose the actual last sample time and status.

### 14.2 Shared balance and attributable audit trail
- The couple has one shared balance. All deposits and withdrawals affect that same balance.
- Every transaction must retain the authenticated actor identity and a server-generated timestamp. The UI must identify who performed it and when.
- Transaction attribution must come from the authenticated session on the server, never from a client-supplied member ID.
- Keep entries append-only. Fix mistakes through linked reversal/adjustment entries; do not silently edit or delete posted transactions.
- Ensure balance projection changes and ledger insertion occur atomically. Both members receive the same authoritative balance and history under Firebase Security Rules.

### 14.3 Location freshness and battery-aware collection
- Prefer adaptive, event-driven sampling over constant high-frequency polling. Use foreground state, movement, displacement, reported accuracy, battery state, and OS policy as inputs.
- Batch or coalesce samples where safe; persist only the latest location by default and keep optional history off unless explicitly enabled.
- Avoid repeated uploads of effectively identical coordinates. Apply server-side rate limits and client-side deduplication without suppressing meaningful movement.
- Do not collect continuously when sharing is paused/off. Make active background sharing visible and independently revocable on each device.
- Display both recorded-at and received-at timestamps so delayed background delivery cannot be mistaken for live tracking.
- Measure energy use on real Android and iOS devices. No fixed interval or battery percentage guarantee should be made; document measured results by device/OS test conditions.


---

## 16. Firebase Spark security and privacy implementation

This section supersedes earlier Supabase-specific implementation guidance.

### 16.1 Security model

- Firebase Authentication establishes the account identity.
- Every Firestore request is authorized by Firebase Security Rules.
- Rules deny access by default.
- A user may access only their own profile and the one couple space in which they are an active member.
- The couple space has a maximum of two active members.
- A client must never be able to change its own membership role, add a third member, or impersonate the other member.
- Never ship Firebase Admin SDK service-account credentials in the mobile app.

### 16.2 Suggested Firestore access boundaries

- `users/{uid}`: readable/writable only by that authenticated user, with an allowlist of editable profile fields.
- `users/{uid}/location/current`: writable only by the same authenticated user when sharing is enabled; readable only by the active partner and owner.
- `users/{uid}/location/settings`: owner can update allowed preferences; partner can read only the minimum sharing status needed by the UI.
- `couples/{coupleId}`: readable only by active members; sensitive administrative fields are not client-editable.
- `couples/{coupleId}/members/{uid}`: readable by active members; membership mutation must be constrained to a safe invitation/join flow.
- `couples/{coupleId}/importantDates/{dateId}`: readable/writable only by active members.
- `couples/{coupleId}/transactions/{transactionId}`: readable by active members; client writes must validate allowed fields, amount, actor identity, and transaction type.

Security Rules must validate exact field sets, data types, string lengths, amount ranges, immutable fields, and allowed state transitions. Test both allowed and denied cases with the Firebase Emulator Suite before deploying.

### 16.3 Important limitation: no trusted server code in Spark-only MVP

Cloud Functions require a billing-enabled Blaze plan. Therefore:
- Do not design core functionality around Cloud Functions while claiming a Spark-only deployment.
- Do not put Admin SDK credentials in Flutter to imitate server-side authorization.
- Do not rely on client-side checks alone for high-impact financial invariants.
- Firestore transactions and Security Rules can support a constrained design, but must be proven with adversarial and concurrent tests.
- If a critical operation cannot be made safe under client SDK + Security Rules, defer it or request explicit approval for a paid trusted backend. Never weaken access rules just to keep the feature free.

### 16.4 Location privacy and lifecycle

- Location sharing is off by default and separately consented to by each member.
- Store one latest location per user; overwrite it on update.
- Do not store route history in the MVP.
- Do not put coordinates, home addresses, or movement details in push notification payloads, analytics, or crash logs.
- On pause/disconnect/account deletion, stop collection and revoke partner access.
- A location timestamp must be shown. A stale sample must not be described as live.
- Provide a clear way to remove the latest stored location.

### 16.5 Financial data integrity

- Store IDR as positive integer rupiah, never floating point.
- Treat each transaction as an append-only event; corrections create a reversing/adjusting record rather than silently editing history.
- Actor identity must match `request.auth.uid`.
- Use an idempotency key to prevent duplicate submissions.
- Validate that a withdrawal does not create a negative balance if overdraft is disallowed.
- Ensure transaction creation and balance projection updates are atomic.
- Test concurrent writes, duplicate requests, malformed values, cross-couple access, and actor spoofing.
- If atomicity and authorization cannot be guaranteed using the chosen Spark-only client architecture, do not ship financial write access until a secure trusted operation is available.

### 16.6 Cost and configuration safeguards

- Keep the Firebase project on Spark with no billing account for the free-only deployment target.
- Do not enable Blaze, Cloud Functions, paid extensions, SMS authentication, or billable APIs without explicit approval.
- Set usage monitoring/alerts where available, and review Firestore usage regularly.
- Remember that map services, app-store memberships, and third-party SDKs have separate terms and potential costs.
- Do not assume Cloud Storage is included in the no-cost plan; verify current Firebase plan eligibility before adding uploads.
