# Spendly milestones

The supplied Figma page has 18 mobile frames. The flows below are inferred from their visible controls.

1. **Offline guest foundation — implemented.** Welcome (07) → Profile Setup (08) → Home dashboard (01). Guest profiles and spending persist in SQLite. Chrome refresh persistence verified.
2. **Personal spending — implemented.** Activity and See all open Transactions (02). Search titles, combine category and inclusive date-range filters, and inspect monthly subtotals. Add expense (03) records the amount in integer paise, title, category, date, payment method and notes. Budget Management (09) stores separate overall and category limits by calendar month, with progress, remaining amounts and overspending. Transaction Details (12) supports editing, confirmed deletion and local PNG/JPEG receipts up to 5 MB.
3. **Loans and recurring expenses — implemented.** Home links to Loans & Borrowing (11) and Recurring Expenses (10). Loan records track direction, counterparty, principal, dates, notes and individual repayments. Repaid loans can be closed with their history intact. Recurring schedules support weekly, monthly, quarterly and yearly payments, editing, pausing, resuming and cancellation. Reports & Analytics (17) and exports are delivered in Milestone 6.
4. **Group trip management — implemented.** Groups and Profile (18) have working tab destinations. Trips (04, 13) support editable dates and descriptions, status changes, members, treasurer assignment, contributions (14), expense submissions with receipts (15), local treasurer review (05), and filtered activity history (16). Profile supports guest name editing and access to budgets and reminders.
5. **Group settlements (06) — implemented.** Trip Details opens balances, suggested payments and transfer history. See the verification record below.
6. **Reports, exports and settings — implemented under the expanded Milestone 6 brief.** The earlier plan assigned this number to Android acceptance. The Galaxy A55 acceptance record below lists the verified workflows and remaining release checks. Optional online sharing requires a separate approved stage.

Shared components include the wordmark, section headings, dark summary cards, progress bars, quick actions, labeled fields, primary buttons, transaction rows and five-destination navigation. Use actual Android system bars and empty ledger states on new devices.

## Migration and verification

Schema version 2 upgrades the existing database in place. Existing expenses retain their IDs, amounts, titles and timestamps. They begin with category Other, payment method Unspecified and empty notes. The previous undated profile budget becomes the overall limit for the month of upgrade. New guests start with a budget for the month of onboarding. Later months can have independent limits.

The automated suite exercises a version 1 SQLite file, expense CRUD, date and category filters, dashboard recalculation, monthly and category limits, receipt storage and deletion, form validation and guest onboarding. Chrome release testing covered personal-finance navigation, receipt attachment, expense edits and deletion, budget overspending and refresh persistence.

Schema version 4 adds loans, repayments, schedules and occurrence markers. Loan balances and generated expenses use integer paise. Each scheduled date and its expense commit in one transaction. Posting runs at startup, on resume and at midnight while running. Short months clamp to their final day and later months return to the original day. Resuming skips paused dates. Deleting a generated expense preserves its occurrence marker.

Chrome verification covered partial and full repayment, closing, reload persistence, schedule creation and editing, pause/resume/cancel, a single generated expense after refresh, and downloading a calendar event for the next payment. The calendar app handles imported alerts. Android opens its calendar editor for the user to save the event and choose an alert. Later schedule edits do not change exported events.

The automated suite passed nine tests, including database reopen, repayment arithmetic, month-end and leap-year scheduling, duplicate prevention and the existing personal-finance regressions. Static analysis, the web release build and Android debug APK build passed. At the end of Milestone 3, settlement was planned for Milestone 5. Android on-device acceptance awaited an authorized handset.


## Group ledger and verification

Schema version 5 adds trip tables and indexes. A trip starts with the guest as its first member and treasurer. Membership removal is soft, preserving financial history. Expense submissions capture the active participants at submission. Each mutation and its dated activity entry commit together. Contribution corrections retain the former participant, amount, date and notes in the audit entry.

Available pool equals contributions minus approved pool-funded expenses and recorded pool refunds. Approved personal payments count toward group spending. Pending and rejected submissions have no financial effect. Review checks the current local member against the assigned treasurer inside the write transaction. The acting member can be switched on this device. Closing a trip requires resolving pending submissions.

Verification included tab highlighting and Back, a file-backed SQLite migration and reopen, and Chrome refresh with an edited profile, a trip, a member, a contribution, an approved group expense and a receipt. Existing Chrome personal-finance, loan and recurring-expense checks passed. Both web release and Android debug builds passed. No Android device was connected for a real-device test.

The supplied full logo, header and icon-only Android launcher artwork were retained. The shared green palette and web theme color now use the supplied colors. Five relevant rendered Figma frames were available for comparison. The Starter-plan quota prevented a fresh rendered comparison for Members & Contributions and Group Activity History.


## Milestone 5 settlement audit

The original implementation increased displayed debt after payment, left unused pool cash without a payout mechanism, accepted invalid allocations, and routed the settlement URL into a generic trip section. Windows tests also left SQLite files open.

The revised ledger credits contributions, approved personal funding and outgoing peer payments. It deducts approved shares, incoming peer payments and pool refunds. Across all members, outstanding claims minus debts equal available pool cash. Including the pool as a debtor brings the whole ledger to zero. A suggested payment changes no records until confirmed. Confirming a refund removes that cash from the trip's spending capacity. Each payment and its activity entry commit together.

Schema v7 preserves existing peer transfers and their IDs. New transfers have a unique request key, trip-scoped foreign keys and an optional payer for pool refunds. Existing allocations are preserved. If an old approved allocation fails validation, the local treasurer can explicitly correct it with the old and new values retained in activity. Historically valid allocations require no migration decision.

The 38-test suite passed, including the personal finance, loans, recurring expenses and trip regressions. Settlement coverage includes equal, fixed and rounded percentage shares, selected and removed participants, rejected and pending submissions, different contributions, mixed payments, idle trips, unused cash, partial and full transfers, retry deduplication, migration of a populated v5 trip through v6 to v7, audited repair and database reopen. Static analysis passed.

The release web build and Android debug APK built successfully. In headless Chrome, an isolated guest created a trip, contributed ₹100.50 and approved a receipted ₹25.25 pool expense. The Settlements screen recorded the ₹75.25 pool refund, retained its history and zero available cash after a page refresh, and recorded the remaining peer payment. All balances reached zero and Back returned to the trip with zero available. At the Milestone 5 audit, Flutter listed only desktop and browser targets. A mathematically valid legacy split can only be interpreted from its saved values; the previous form did not log unsaved edits.

## Milestone 6 verification

| Scope | Implementation and verification |
|---|---|
| Personal analytics | A read transaction covers dated expenses, category subtotals, monthly trend (including empty months), overall/category monthly budgets, current loan balances and next active recurring charges. Exact-paise fixtures exercise inclusive boundaries and partial-month budgets. Labeled horizontal bars use Flutter's existing Material controls and semantics; no chart package is required. |
| Trip analytics | The report queries approved expense details and reads the M5 settlement service in the same SQLite transaction. Per-expense allocations use the M5 split function. Tests check unequal one-paise rounding, contribution totals, remaining pool cash, peer payments, refunds and zero final balances. |
| PDFs and CSVs | Both formats consume the displayed snapshot. PDF uses locally bundled DejaVu Sans (license in assets/fonts); CSV exports escape quotes and neutralize formula-like text cells. Automated checks cover empty data, PDF structure, CSV fields and decimal precision. Chrome downloads of both formats for both report types were opened and checked; both pages of the sample group PDF and the personal PDF were rendered for visual review. |
| Settings and navigation | Home, Profile and Trip Details link to Reports. Profile retains local name editing, INR, budgets and recurring reminders, with export access and app version. Automated coverage includes navigation and a real SQLite close/reopen. The Chrome acceptance run edited the guest to Asha and verified the exported name. |
| Sharing | Android uses ACTION_SEND with a read-only URI grant restricted to the report cache directory. Text summary sharing uses the system chooser. Chrome downloads files and offers a copyable trip summary. No runtime storage permissions are requested. |
| Platform checks | Dependency resolution, static analysis, 44 automated tests (38 existing plus six new tests), web release build and Android debug build passed. Physical Android testing followed on the Galaxy A55. See the acceptance record below. |

Chrome verification used an isolated profile. It checked the chart labels and bars for a ₹17.45 expense, current/prior-month filtering, PDF/CSV content and reload persistence. A trip's ₹100.50 contribution and ₹25.25 pool expense produced a ₹75.25 refund, a ₹12.62 peer payment and two zero member balances. The run recorded those payments, refreshed the app and checked the exported trip history. The custom range calculation was exercised in SQLite tests. Exact visual comparison with Figma remains pending: frame metadata for screens 17 and 18 was available, but the Starter quota blocked design context and rendered screenshots.

SQLite remains at v7. Backup/restore was outside the existing plan. Exported files intentionally contain member names and item titles; receipt data and private notes are omitted. Android report cache files are app-private and previous files older than one day are pruned on the next file export. Recipients control any copies they save.

Public report links and synchronized writes are deferred. An online stage would need authenticated ownership, authorized trip membership, server-side checks for approvals and settlements, and explicit opt-in publication of a sanitized, revocable read-only snapshot with expiration. Local member switching cannot authorize backend actions.

## Galaxy A55 acceptance — 29 November 2026

The primary app launched on a Samsung Galaxy A55 (SM-A556E), Android 16, API 36. The interaction tests ran in a separate debug package on the same handset using synthetic records to protect the primary guest profile.

| Workflow | Observed on the handset |
|---|---|
| Guest and personal finance | Onboarding, profile editing, all four main destinations and Back worked. Editing a ₹17.45 expense to ₹20.01 left ₹79.99 of a ₹100 budget and ₹9.99 of a ₹30 category limit. Deleting a disposable expense restored the prior total. |
| Loans and schedules | A ₹23.44 repayment on ₹123.45 lent left ₹100.01 outstanding. A ₹50.09 recurring charge posted once across restart. |
| Trip settlement | A pending ₹25.25 expense left a ₹100.50 pool untouched. Treasurer approval reduced it to ₹75.25. Cancelling a payment preserved history. Recording the ₹75.25 refund and ₹12.62 peer payment settled both members. |
| Reports and documents | Personal and trip reports each produced a PDF and CSV. The exported amounts were checked, the Android share sheet opened, and Back returned to the app. Android's document picker attached a synthetic PNG receipt. |
| Local persistence | After force-stop and cold launch, the profile, expenses, schedule occurrence, loan and group ledger persisted. The stored receipt matched the selected file byte for byte. SQLite v7 integrity and foreign-key checks passed. |

Remaining handset checks include reading a shared file in a separate recipient app, TalkBack and maximum font size, upgrading an older installed database in place, calendar handoff, and cold launch with networking explicitly disabled. The recorded cold-launch test verified persistence without varying the network setting.

## Selective cleanup verification

After removing the four approved generated directories, dependency resolution, static analysis, all 44 regression tests, the Android debug build and the web build passed. Both browser SQLite runtime files matched their source copies in the rebuilt web output.

## Stage 4 cloud finance implementation

Open Groups → My shared trips → a trip → Shared trip dashboard. The treasurer records contributions when money is received. Members submit dated expenses with a funding source and exact participant shares, and may attach a JPEG or PNG while their expense is pending. The treasurer sees the approval queue. Rejection preserves the submission and reason.

PostgreSQL is the authority for shared balances. A member claim equals contributions plus approved personal funding minus approved shares, plus confirmed outgoing transfers minus confirmed incoming transfers and pool refunds. The pool account carries the negative of available cash. Recommendations use integer balances and create no entries. A payer requests a peer payment and the recipient confirms it. A treasurer requests a pool refund; the recipient confirms unless the treasurer is also the recipient, in which case another authenticated member must confirm. A one-member trip can leave the request pending. A decision rechecks both balances inside the transaction. Rejected and pending payments do not move money. Activity and financial changes commit together.

### Deployment review

1. Review and run only the read-only preflight in `supabase/preflight_shared_finance.sql` in project `gtopvqcmduvzgkdwgpqd`. The first result should be empty for a fresh deployment, and the second should identify postgres, the Stage 3 helpers, Storage and the Realtime publication. Review existing Storage policies and hosted privileges. Stop on any collision.
2. Obtain explicit approval for Stage 4 deployment. After approval, apply `supabase/migrations/202612100001_shared_finance.sql` followed by `supabase/migrations/202612100002_shared_finance_services.sql`. Each file is one transaction. If the second fails, the first remains committed; inspect the failure before taking further action. Leave the deployed Stage 3 migration alone.
3. The first migration creates expenses, splits, contributions, payments and a private per-trip revision table. Clients get scoped reads. Definer RPCs authorize the actor and handle submissions, decisions, contributions, payment claims and confirmations. Derived balances and recommended transfers avoid storing duplicate debt. The second migration creates activity, publishes activity inserts, exposes a single RLS-scoped dashboard snapshot, and creates the private 5 MiB JPEG/PNG receipt bucket. Receipt object identity is the trip UUID plus expense UUID. No overwrite or client delete is allowed. Failed uploads can be retried on a pending expense. Only visible expenses grant receipt reads.
4. Run SQL tests only on a disposable cluster. The Node concurrency harness under `supabase/tests` expects the pg module, a fresh empty loopback PostgreSQL cluster with logical WAL, and SPENDLY_TEST_PORT / SPENDLY_TEST_PASSWORD. It creates minimal Auth and Storage catalog fixtures, applies migrations, checks the preflight, runs the SQL regressions and opens separate sessions for simultaneous submissions and conflicting confirmations. These fixtures do not run the Supabase Storage HTTP service or Realtime server.
5. Hosted acceptance remains pending. After deployment verify separate identities, five-member visibility, receipt upload/download and denial to outsiders, reconnect, one-member pending refunds, independent confirmation, rejection, repeat delivery and matching balances after restart. Check offline personal finance on the same devices. No local trips are uploaded by these changes.
