# Easy Split — Shared Expense Manager (Android)

Built directly from `Shared_Expense_Manager_SRS_v1.0.docx` using **Flutter + Dart + Riverpod**, with a dual-mode data layer:

1. **Local Offline / Demo Mode (Active by default)**: Persisted locally with realistic Indian seed data (`Goa Weekend Trip`, `Koramangala Flat 4B`, `Product Team Lunches`) so the compiled APK runs immediately with zero external keys.
2. **Firebase Cloud Stack (`firebase/`)**: Production `FirebaseEasySplitRepository`, Cloud Firestore security rules (`firebase/firestore.rules`), Storage rules (`firebase/storage.rules`), composite indexes (`firebase/firestore.indexes.json`), and TypeScript Cloud Functions (`firebase/functions/src/index.ts`).

---

## Implemented SRS Capabilities

- **All 15 SRS Screens (`S-01` – `S-15`)**:
  - `S-01` Splash & Onboarding (`lib/features/auth/splash_onboarding_screen.dart`)
  - `S-02` Login / Registration (`lib/features/auth/auth_screen.dart`) — email or mobile+OTP, optional UPI ID, account recovery, privacy consent links
  - `S-03` Home Dashboard (`lib/features/dashboard/home_dashboard_screen.dart`) — overall owed/owing net summary, group list, invitations, recent activity, quick add
  - `S-04` Group List (`lib/features/groups/group_list_screen.dart`) — search, archived filter, member counts, balances, pending invites
  - `S-05` Create / Edit Group (`lib/features/groups/create_edit_group_screen.dart`) — category, base currency, member invites
  - `S-06` Group Details (`lib/features/groups/group_details_screen.dart`) — expenses with search/category filter, member roles/invitations, audit log feed, Add Expense & Settle Up CTAs
  - `S-07` Add / Edit Expense (`lib/features/expenses/add_expense_screen.dart`) — multi-currency live preview, receipt OCR launcher, review confirmation sheet before saving
  - `S-08` Split Editor (`lib/features/expenses/split_editor_screen.dart`) — Equal, Exact, Percentage, and Share-based splits in integer minor units with deterministic remainder allocation
  - `S-09` Expense Details (`lib/features/expenses/expense_details_screen.dart`) — original + fixed converted totals, shares, audit trail, authorized Edit/Void actions
  - `S-10` Balances & Settle Up (`lib/features/settlements/balances_settle_screen.dart`) — net balances, optimized settlement suggestions, rate-limited reminders, settlement status workflow (`pending`, `confirmed`, `rejected`, `reversed`)
  - `S-11` Payment Confirmation (`lib/features/settlements/payment_confirmation_screen.dart`) — Android `upi://pay` intent hand-off with mandatory pre-launch review, idempotency key deduplication, UTR capture, and strict pending-until-confirmed policy
  - `S-12` Receipt Scanner (`lib/features/ocr/receipt_scanner_screen.dart`) — Google ML Kit on-device OCR + sample receipt parser with mandatory user review before applying
  - `S-13` Reports & Analytics (`lib/features/reports/reports_screen.dart`) — Daily/Weekly/Monthly/Annual/All filters, clearly labeled original vs converted currency totals, category/group/member breakdowns, and CSV export
  - `S-14` Notifications (`lib/features/notifications/notifications_screen.dart`) — invitations, expense alerts, settlement updates, rate-limited reminders
  - `S-15` Profile & Settings (`lib/features/profile/profile_settings_screen.dart`) — default currency, UPI ID, quiet hours, push financial-detail privacy toggle, OCR/analytics/ad consents, grievance contact, and account deletion workflow
- **Compliant Monetization (`FR-13`)**: Google AdMob SDK configured with official test App ID and test Banner Unit ID on Dashboard, Groups, and Reports only — never shown on Add Expense, Split Editor, Balances/Settle Up, or Payment Confirmation screens.

---

## Quick Start

### Run static analysis & SRS acceptance tests (`TC-01` – `TC-15`)
```bash
flutter analyze
flutter test -r expanded
```

### Build Android APK
```bash
flutter build apk --debug
# Output: build/app/outputs/flutter-apk/app-debug.apk
```

### Demo Credentials (Offline Mode)
- Tap **"Explore Demo Account (Aarav Sharma)"** on the Splash screen, or sign in with:
  - Email: `aarav@easysplit.demo` | Password: `123456`
  - Other seeded accounts: `priya@easysplit.demo`, `rohan@easysplit.demo`, `sneha@easysplit.demo` (password: `123456`)

---

## Connecting Firebase for Production

1. Create a Firebase project and register Android app package `com.easysplit.app`.
2. Download `google-services.json` into `android/app/google-services.json` (or run `flutterfire configure`).
3. Deploy rules, indexes, and Cloud Functions from `firebase/`:
   ```bash
   cd firebase/functions && npm install && npm run build
   cd .. && firebase deploy --only firestore,storage,functions
   ```
4. Replace the Google AdMob test App ID in `android/app/src/main/AndroidManifest.xml` and test ad unit IDs in `lib/core/services/ad_service.dart` before Play Store release.
