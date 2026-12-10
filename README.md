# SPENDLY — Student Finance App

SPENDLY keeps a guest's expenses, budgets, loans, recurring payments and group trip records in local SQLite. Chrome uses the bundled SQLite worker and WebAssembly assets with IndexedDB persistence. Android uses native SQLite.

## Run

From the project directory, use the existing Flutter installation.

```powershell
flutter pub get
flutter run -d chrome
```

For Android, use `flutter devices` and `flutter run -d <device-id>`. Use the same Chrome origin and browser profile to reopen existing records.

## Optional Supabase initialization

The default build starts directly in local SQLite mode. To initialize the SDK, copy the sample into the Git-ignored local configuration file and set `SUPABASE_PUBLISHABLE_KEY` to the project's **publishable** key from Supabase Dashboard → Settings → API Keys. The sample already contains the SPENDLY project URL. Client builds expose these values, so use only a client publishable key.

```powershell
Copy-Item supabase.example.json .env.local.json
flutter devices
flutter run -d <android-device-id> --dart-define-from-file=.env.local.json
flutter run -d chrome --dart-define-from-file=.env.local.json
```

Replace `<android-device-id>` with the ID reported by Flutter. Use the same define-file option with `flutter build apk` or `flutter build web` for configured builds. Restart the run or rebuild after changing values. Omitting either value skips the SDK. Guest profiles, expenses and trips continue to use local SQLite.

### Android email-link sign-in

1. Enable Email in Supabase **Authentication ? Sign In / Providers**. Enable new signups for first-time accounts.
2. Under **Authentication ? URL Configuration ? Redirect URLs**, add the exact entry `io.spendly.app://login-callback/` including the trailing slash. In **Emails ? Templates**, both **Confirm signup** and **Magic Link** must link to `{{ .ConfirmationURL }}`.
3. In a configured Android build, open **Profile ? Cloud account**, enter an authorized email address and tap **Send sign-in link**. Open the newest email link on the same Android installation that requested it. The app exchanges the returned code with Supabase using its locally stored PKCE verifier. Opening it on the host PC will not complete an emulator login.
4. The account screen shows the signed-in address. Restart the app to restore the session or use **Sign out on this device** to end it. Local guest finance stays available independently.

The project uses Supabase's built-in email sender. Delivery is limited to authorized team addresses and is rate-limited. The Android callback requires no website or custom domain. Web builds continue to support guest finance. [Supabase email delivery limits](https://supabase.com/docs/guides/auth/auth-smtp)

## Reports and sharing

### Shared trip membership (requires Supabase)

Open **Groups → My shared trips** while signed in. Supply a display name on creation or joining. Your first membership establishes that name; your immutable Supabase user ID identifies you on the roster. The creator becomes treasurer. From trip details the treasurer can edit the name and description, generate a seven-day invitation, copy it, or share it through the Android share sheet. A recipient opens **My shared trips → Join shared trip** and pastes the code. Refresh to see the current membership. Revocation stops future joins using that invitation; it retains existing memberships.

Invitations are reusable bearer codes for a group, with no HTTPS landing page. Share them privately. The code is shown on issue and cannot be recovered from the trip list. Local trips, contributions, expenses, approvals, and settlements stay in SQLite. Only shared trip metadata, cloud display names, and memberships use the cloud.

**Database deployment** requires owner approval. Review [the migration](supabase/migrations/202612090001_shared_trips.sql). After approval, open the intended Supabase project → **SQL Editor → New query**, paste the entire migration including its transaction, and run it once. It creates new tables and does not import SQLite records. If an object name already exists, the transaction fails; inspect the conflict before retrying. Keep the private helper schema outside the Data API's exposed schemas. Run [the transactional role tests](supabase/tests/shared_trips.sql) only on a disposable migrated test database with Supabase Auth roles and functions.

### Financial reports

Open **Reports & insights** from Home, **Export your data** from Profile, or **Trip report** from Trip Details. Personal reports support the current month, previous month, last six months and a custom inclusive date range. A partial month's budget comparison uses spending inside the selection and the full configured monthly limit. Loans show today's outstanding principal and schedules show the next active charge. Only posted expense rows count toward spending.

Trip reports cover the whole trip, including removed members' historical shares. Positive member balances are receivable and negative balances are payable. The available pool already deducts approved pool spending and recorded refunds. Suggested payments are outstanding transfers. Only confirmed transfers appear in payment and refund history.

Choose **Export PDF** or **Export CSV**. Chrome downloads the document. Android hands the file to its system share sheet. Trip summaries can also be copied in Chrome or shared as text on Android. Reports include titles, names and amounts. Notes, receipt images and the underlying database are excluded. CSV rows are labeled by section; sum itemized rows within a section to avoid counting summary totals again. Amounts are in INR, with two decimal places.

The app operates locally. A recipient receives a snapshot. PDF and CSV exports cannot be restored into SPENDLY.

## Verify

```powershell
flutter analyze
flutter test
flutter build web
flutter build apk --debug
```

Report calculations, exports, classification and reopen behavior are covered in `test/report_test.dart`. Navigation is covered in `test/navigation_test.dart`. For an end-to-end check, record a ₹17.45 expense and compare its transaction, category and total rows in the downloaded files. For a trip, contribute ₹100.50, approve a ₹25.25 pool expense shared equally by two members and refund ₹75.25. Verify the refund appears once, the pool is zero after refresh and the two allocations sum to ₹25.25.

See [PLAN.md](PLAN.md) for milestone history, platform verification and deferred work.
