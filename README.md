# SPENDLY — Student Finance App

SPENDLY keeps a guest's expenses, budgets, loans, recurring payments and group trip records in local SQLite. Chrome uses the bundled SQLite worker and WebAssembly assets with IndexedDB persistence. Android uses native SQLite.

## Run

From the project directory, use the existing Flutter installation.

```powershell
flutter pub get
flutter run -d chrome
```

For Android, use `flutter devices` and `flutter run -d <device-id>`. Use the same Chrome origin and browser profile to reopen existing records.

## Reports and sharing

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
