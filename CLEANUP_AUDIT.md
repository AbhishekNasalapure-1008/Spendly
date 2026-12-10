# SPENDLY cleanup audit

**Decision:** Preserve all production Dart files, native integration, migrations and tests. The largest cleanup opportunity is generated output. No application-source deletion was justified by this audit.

**Baseline:** feature/supabase-integration at 7a948f3, one commit ahead of its remote tracking branch. The tracked tree was clean before the audit. build.lnk and qa/android/ are tracked in this checkout. Earlier reports describing them as untracked are outdated.

## Scope and verification

Inspected the tracked file inventory, hidden root directories, generated-output inventory, pubspec declarations, import/export graph, navigation, tests, SQL, Android manifests/resources/platform channels, and web entry points. Followed relative and package imports recursively from lib/main.dart: **30 of 30 lib Dart files reachable**. There are 11 Dart test files. No test entry point was reachable from production. Flutter analyze --no-pub reported **No issues found**; flutter test --no-pub passed **57/57**. These commands may refresh generated caches. No fixes were applied. No build, hosted SQL, authentication or device test was run during this audit. Two-device Google authentication and shared-trip smoke testing are user-reported evidence.

Analyzer diagnostics and a supplementary identifier-reference scan produced no confirmed unused import, class or function. The scan included tests and found no actionable declaration-only candidate. Reachability is file-level; name matching cannot prove every public method or every UI branch runs. Framework callbacks such as main, build, dispose, provider callbacks, plugin registrations and route builders are indirect entry points. No recommendation relies on the absence of a direct Dart call alone.

## Findings

| Path | Classification | Purpose, evidence and recommended action |
|---|---|---|
| lib/main.dart, lib/core/{store,schema,widgets}.dart | KEEP | App startup, Riverpod, routing, SQLite selection and versioned schema, shared UI. Historical migration branches support upgrades from older installs. |
| lib/features/{guest,home,personal,planning}/ | KEEP | Reachable guest/profile/account, dashboard, personal ledger, loan and recurring flows. Google uses Supabase OAuth in guest/cloud_account.dart. Its redirect matches the Android manifest. Email-link support also remains an account entry point. |
| lib/features/groups/{trip_book,trip_screen,settlement_book,settlement_screen,groups}.dart | KEEP | Local, offline group workflow and settlement ledger. Local actor selection has a different trust model from authenticated cloud membership. |
| lib/features/groups/{shared_trips,shared_trip_store,shared_finance}.dart | KEEP | Shared trip UI, Supabase RPCs, Realtime lifecycle, receipts, finance forms and balances. Similar local and cloud screens implement different persistence and authorization requirements. Combining their writers risks changing financial behavior. |
| lib/features/reports/, test/ | KEEP | Local reporting/export and development regressions. Test dependencies include native SQLite initialization on Windows. No evidence test-only Dart files are bundled through production imports. |
| supabase/migrations/, supabase/tests/, supabase/{preflight_shared_finance,verify_shared_finance}.sql | KEEP | Deployment history, disposable authorization/concurrency tests, read-only operational checks. Flutter never needs to import these files. Preflight and post-deployment checks serve different purposes. |
| android/app/src/main/{AndroidManifest.xml,kotlin/,res/}, android/app/src/{debug,profile}/ | KEEP | OAuth callback, launch activity, splash, density/theme resources and FileProvider report_paths.xml. Kotlin and Dart use spendly/reports for export/sharing and spendly/calendar for reminders. Manifest/resource names are runtime references. |
| android/ Gradle scripts, wrapper files, gradle.properties, local.properties | KEEP | Build bootstrap and machine-local SDK discovery. An ignored local file can be necessary. Preserve signing/configuration. |
| assets/brand/{header,spendly}.png, web/spendly.png | KEEP | core/widgets.dart loads both Flutter assets. The full logo and web/spendly.png are byte-identical, but web/index.html loads the latter before Flutter starts. Removing either copy breaks a distinct entry point. |
| assets/fonts/{DejaVuSans.ttf,LICENSE_DEJAVU} | KEEP | report_export.dart loads the TTF from rootBundle for PDF output. Preserve its license. |
| web/{index.html,manifest.json,icon-32.png,icon-192.png,icon-512.png,sqlite3.wasm,sqflite_sw.js} | KEEP | HTML and manifest name the icons. WASM and the worker support browser SQLite and must retain their runtime URLs. |
| pubspec.yaml, pubspec.lock, analysis_options.yaml, .metadata, .gitignore, README.md, PLAN.md, supabase.example.json | KEEP | Dependency resolution, lint rules, tooling, project history and sample build configuration. |
| .env.local.json, .git/, local databases and browser state | KEEP | Private build configuration, Git history and user state. Environment contents and financial data were excluded from inspection. |
| qa/android/{README.md,agent-brief.md,inputs.json} | KEEP | Versioned QA guidance and inputs, outside Flutter's app source and asset roots. |
| .dart_tool/{a55_driver.py,a55_ui.py,check_*.py,*.png,a55-*.txt,a55-flutter.log,report-check/} | KEEP | Handwritten automation and physical-device evidence. check_m6.py explicitly uses report-check. One temporary child there denied access; its contents are unverified. Keep it private. |
| .dart_tool/{a55app/,chrome-device/,sqflite_common_ffi_web/setup/} | KEEP | QA app copy, browser profile and SQLite tooling. The app copy contains source and platform files. No proof its changes are fully captured elsewhere. |
| build.lnk | REVIEW | Tracked Windows shortcut, outside Flutter asset and source roots. No application dependency identified. Its target and personal IDE/shell use were not established. Confirm its purpose before untracking. |
| cupertino_icons in pubspec.yaml | REVIEW | Declared; no CupertinoIcons use or direct package import found in production/tests. Font assets can be selected indirectly. Leave installed; removal would need an explicit dependency change, icon inventory and UI/build verification. |
| .idea/, *.iml, android/.gradle/, remaining .dart_tool metadata | REVIEW | Local IDE settings and tooling caches. Some are regenerable; some preserve developer preferences, plugin discovery or offline builds. No blanket removal. |
| .dart_tool/__pycache__/{a55_driver,a55_ui}.cpython-312.pyc | SAFE TO REMOVE | Generated Python bytecode. Matching handwritten .py files are present. No production, native, asset or test entry point requires the compiled copies. |
| .dart_tool/flutter_build/ | SAFE TO REMOVE between builds | Generated kernel/compiler intermediates and stamps. No tracked files in this tree; regeneration costs build time. Removing this named subtree avoids the adjacent handwritten QA assets. |
| build/ | SAFE TO REMOVE as generated output after retaining any wanted deliverables | Contains Gradle/plugin output, APK copies, packaged web assets, Flutter test bundles and compiler caches. No tracked files; no .db, .sqlite or .sqlite3 files found in this tree. Existing APK/web deliverables become unavailable until rebuilt. Preserve any specific build needed for a demo or comparison. |

## Dependencies and duplication

Production package references were found for flutter, flutter_riverpod, go_router, sqflite, sqflite_common_ffi_web, path, file_selector, pdf and supabase_flutter. Development references were found for flutter_test, sqflite_common_ffi and sqlite3; several tests import sqlite3/open.dart to select the Windows library. analysis_options.yaml includes flutter_lints. Keep pubspec.lock and transitive auth/link/Storage plugins. A native Google Sign-In package is not required to explain the existing Supabase OAuth call.

The repeated Windows SQLite setup across personal_finance_test.dart, planning_test.dart, report_test.dart, settlement_test.dart and trip_book_test.dart is a future test-only consolidation candidate. Preserve initialization order, per-test database isolation and cleanup. Keep local and cloud finance calculations separate pending explicit cross-model equivalence tests. Do not treat density-specific launcher art, alternate Android launch resources, or the web splash as redundant. No confirmed obsolete production backup was found; the filename scan for .bak/.old/.orig/~ excluded Git, browser-profile and generated build/cache trees.

## Size and approval boundary

| Generated target | Files | Logical bytes observed |
|---|---:|---:|
| build/ | 1,115 | 1,012,582,301 |
| .dart_tool/flutter_build/ | 135 | 814,473,936 |
| .dart_tool/__pycache__/ | 2 | 11,666 |
| **Total** | **1,252** | **1,827,067,903 (about 1.70 GiB)** |

This is a snapshot of logical sizes, not actual space recovered. Filesystem allocation and later regeneration affect savings. No cleanup was performed.

## Proposed sequence after separate approval

1. Keep the existing feature-based layout and routes. Add a short local-vs-shared navigation guide to existing documentation if presentation clarity is the priority.
2. If QA organization is approved later, inventory the handwritten .dart_tool scripts and their relative paths before considering a move into qa/. Keep machine-local outputs and private screenshots outside Git. Preserve the QA app copy until a source comparison is complete.
3. For disk cleanup, approve individual generated paths above, verify no active builds, and preserve any APK/web demo deliverable first. Avoid flutter clean and top-level .dart_tool deletion.
4. Recheck Git status, analyze and test; rebuild Android/web only when needed. Smoke-test guest SQLite, OAuth callback, trip invitation, expense submission and export sharing before approving any later dependency or structure changes.
