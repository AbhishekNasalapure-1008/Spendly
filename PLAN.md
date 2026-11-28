# Spendly milestones

The supplied Figma page has 18 mobile frames. The flows below are inferred from their visible controls.

1. **Offline guest foundation — implemented.** Welcome (07) → Profile Setup (08) → Home dashboard (01). Guest profiles and spending persist in SQLite. Chrome refresh persistence verified.
2. **Personal spending — implemented.** Activity and See all open Transactions (02). Search titles, combine category and inclusive date-range filters, and inspect monthly subtotals. Add expense (03) records the amount in integer paise, title, category, date, payment method and notes. Budget Management (09) stores separate overall and category limits by calendar month, with progress, remaining amounts and overspending. Transaction Details (12) supports editing, confirmed deletion and local PNG/JPEG receipts up to 5 MB.
3. **Loans and recurring expenses — implemented.** Home links to Loans & Borrowing (11) and Recurring Expenses (10). Loan records track direction, counterparty, principal, dates, notes and individual repayments. Repaid loans can be closed with their history intact. Recurring schedules support weekly, monthly, quarterly and yearly payments, editing, pausing, resuming and cancellation. Reports & Analytics (17) and exports remain future work.
4. **Group trip management — implemented.** Groups and Profile (18) have working tab destinations. Trips (04, 13) support editable dates and descriptions, status changes, members, treasurer assignment, contributions (14), expense submissions with receipts (15), local treasurer review (05), and filtered activity history (16). Profile supports guest name editing and access to budgets and reminders.
5. **Group settlements (06) — implemented.** Trip Details opens balances, suggested payments and transfer history. See the verification record below.
6. **Android acceptance** — Exercise offline restart, error recovery, database migration, accessibility and design comparisons. Optional Supabase sharing follows local release.

Shared components include the wordmark, section headings, dark summary cards, progress bars, quick actions, labeled fields, primary buttons, transaction rows and five-destination navigation. Use actual Android system bars and empty ledger states on new devices.

## Migration and verification

Schema version 2 upgrades the existing database in place. Existing expenses retain their IDs, amounts, titles and timestamps. They begin with category Other, payment method Unspecified and empty notes. The previous undated profile budget becomes the overall limit for the month of upgrade. New guests start with a budget for the month of onboarding. Later months can have independent limits.

The automated suite exercises a version 1 SQLite file, expense CRUD, date and category filters, dashboard recalculation, monthly and category limits, receipt storage and deletion, form validation and guest onboarding. Chrome release testing covered personal-finance navigation, receipt attachment, expense edits and deletion, budget overspending and refresh persistence.

Schema version 4 adds loans, repayments, schedules and occurrence markers. Loan balances and generated expenses use integer paise. Each scheduled date and its expense commit in one transaction. Posting runs at startup, on resume and at midnight while running. Short months clamp to their final day and later months return to the original day. Resuming skips paused dates. Deleting a generated expense preserves its occurrence marker.

Chrome verification covered partial and full repayment, closing, reload persistence, schedule creation and editing, pause/resume/cancel, a single generated expense after refresh, and downloading a calendar event for the next payment. The calendar app handles imported alerts. Android opens its calendar editor for the user to save the event and choose an alert. Later schedule edits do not change exported events.

The automated suite passed nine tests, including database reopen, repayment arithmetic, month-end and leap-year scheduling, duplicate prevention and the existing personal-finance regressions. Static analysis, the web release build and Android debug APK build passed. Android runtime migration, calendar handoff, document picking and restart persistence remain acceptance tasks. The handset requires ADB authorization. At the end of Milestone 3, settlement and Android on-device acceptance remained open.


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

The release web build and Android debug APK built successfully. In headless Chrome, an isolated guest created a trip, contributed ₹100.50 and approved a receipted ₹25.25 pool expense. The Settlements screen recorded the ₹75.25 pool refund, retained its history and zero available cash after a page refresh, and recorded the remaining peer payment. All balances reached zero and Back returned to the trip with zero available. Android device runtime and upgrade acceptance remain pending because Flutter listed only Windows, Chrome and Edge. A mathematically valid legacy split can only be interpreted from its saved values; the previous form did not log unsaved edits.
