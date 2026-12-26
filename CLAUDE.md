# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

**نسب برعاص (Nasab Baraas)** is an Arabic, right-to-left family-genealogy system for the Baraasa Ashraf. The lineage runs patrilineally from آدم through the Prophet ﷺ's line to محمد «برعاص» (person id 66) and the local families under him. It is a monorepo:

- `backend/`: Laravel 12 REST API (PHP 8.2+, MySQL 8 / MariaDB), Sanctum bearer tokens, Pest tests.
- `nasab_app/`: Flutter 3.41 client (Android/iOS/web/Windows), `provider` for state.
- `docs/`:
  - `operations.md`: deploy, backups, monitoring, privacy.
  - `release.md`: app builds and signing.
  - `superpowers/plans/`: the design plans. `2026-11-28-laravel-mysql-backend.md` holds the API contract, schema and design decisions.
- `index (2).html`: the original single-file React prototype the app was ported from. It is historical, not used.

All user-facing text, including API error messages, is Arabic. Reuse existing wording rather than inventing new strings.

Digits are always 0-9, never ٠-٩ (owner, 2026-12-23), in what the app shows, takes and stores:
- Every text field converts what an Arabic keyboard types (`kWesternDigits` in `lib/widgets/digits.dart`).
- Material's texts load through `LatinDigitsMaterialLocalizations`, because Flutter's own Arabic dates (the date picker) are written ٠-٩.
- `test/latin_digits_test.dart` reads `lib/` for both and opens the date picker.

Every text field also has `selectionWidthStyle: kTightSelection` (owner, 2026-12-24: a word could hardly be chosen and changed):
- Flutter's default `BoxWidthStyle.max` lights a right-to-left selection from the chosen word to the end of its line, and puts the handles there.
- `latin_digits_test.dart` checks each field. `text_selection_test.dart` long-presses words in the real Amiri font; the test font does not show the bug.
- It was not the app's `NaskhTextScaler`: a linear scale showed the same.

Every text field also has `contextMenuBuilder: editMenu` and `selectAllOnFocus: false` (owner, 2026-12-26: «نفس ما يتم في محادثات واتساب»; `lib/widgets/text_editing.dart`, checked by `latin_digits_test.dart`):
- The menu is «قص»، «نسخ»، «لصق»، «تحديد الكل», and «تحديد» at a bare cursor. Flutter's own hides on the web, and on an iPhone leaves «تحديد الكل» out once a word is chosen.
- On an iPhone (the web link) `TouchTextEditing`, around the whole app, changes what Flutter does there: a tap puts the cursor on the letter (not at the word's edge), holding selects the word (not a grey floating cursor), and an end of the selection moves with the finger at once. Android already did the first two.
- `prepareWebTextInput` turns the browser's menu off, which is what lets Flutter's show, and makes the browser's hidden field untouchable and clear: Safari moved the cursor in it by its own font. `refocusWebTextInput` brings the keyboard back when the finger lifts, the only moment Safari allows it.
- The menu is written in Amiri: Flutter's default font is fetched from the internet when the menu first opens, and it was drawn cut in half.
- `touch_text_editing_test.dart` pins it. Playwright's WebKit can try a build of it, but not the iPhone's keyboard.

## Commands

### Backend (run in `backend/`)

```bash
./vendor/bin/pest                                   # full suite (needs MySQL; DB nasab_testing, see phpunit.xml; add -d extension=gd on XAMPP: php -d extension=gd vendor/bin/pest)
./vendor/bin/pest tests/Feature/MergeTest.php       # one file
./vendor/bin/pest --filter="re-parents children"    # one test by name
php artisan migrate:fresh --seed                    # local DB "nasab": real family data + 3 dev accounts
php artisan serve --host=0.0.0.0 --port=8000        # API at http://127.0.0.1:8000/api/v1
php artisan queue:work                              # needed for exports (queue driver = database)
php artisan nasab:import-json <file.json>           # import a family file (all-or-nothing)
php artisan nasab:create-admin "<name>" <phone>     # first production account (signs in by WhatsApp code)
php artisan nasab:login-code <phone>                # a sign-in code by hand (10 min), when WhatsApp fails
php artisan nasab:pictures                          # light copies of the pictures (safe to run again)
```

Locally, MySQL is XAMPP MariaDB 10.4 (`root`, no password). CI runs MySQL 8.0 (`.github/workflows/ci.yml`).

Dev accounts created by `db:seed` all use the password `password` (password sign-in works only where `config('nasab.password_login')` allows it: local and testing, or `NASAB_PASSWORD_LOGIN=true`):

| Role | Phone |
|---|---|
| `super_admin` | `+218910000000` |
| `branch_supervisor` (branch rooted at 66) | `+218910000001` |
| `member`: المهدي (219), sees his line up to أبوفراج (152) | `+218910000002` |

Never run `db:seed` in production.

### Shared database data (team seed)

Everyone on the team gets the same data from one committed file: `backend/database/data/prophet_family.json`. It holds the real tree: 250 persons, 25 marriages, wife/mother links and `stage`.

- **Get the shared data:** `php artisan migrate:fresh --seed` (in `backend/`). It wipes your local DB and loads that file plus the 3 dev accounts.
- **Share your local data changes:**
  1. Run `php artisan nasab:export-json`. This overwrites the seed file from your DB.
  2. Review `git diff backend/database/data/prophet_family.json`, then commit and push.
  3. Teammates pull and run `migrate:fresh --seed`.
  - The round trip is lossless: export → reseed → export gives a byte-identical file (`tests/Feature/ExportJsonTest.php`).
- **Privacy:** by default the export **omits phones and living persons' `current_place`**, because the file goes into git. `--include-private` keeps them; use it only with a path outside the repo, e.g. `php artisan nasab:export-json ~/nasab-full.json --include-private`.
- **Not in the seed:** users, change requests, audit logs, exports, narration audio and source pictures. Merged (soft-deleted) persons are not exported either.
- **Load another family file:** `php artisan nasab:import-json <file>`. It validates everything first, keeps ids on an empty tree and remaps them otherwise.
- **Full local snapshot** (everything, including users, for your own machine; don't commit it):

  ```bash
  "C:/xampp/mysql/bin/mysqldump.exe" -uroot --single-transaction --default-character-set=utf8mb4 nasab > nasab-backup.sql
  "C:/xampp/mysql/bin/mysql.exe" -uroot --default-character-set=utf8mb4 nasab < nasab-backup.sql
  ```

  Production backups: `backend/deploy/backup.sh`, described in `docs/operations.md`.

### App (run in `nasab_app/`)

```bash
flutter analyze
flutter test                                        # all tests
flutter test test/state/family_store_test.dart      # one file
flutter test --plain-name "410 triggers a full reload"
run_emulator.bat                                    # debug app on the emulator, against the live server
flutter run -d emulator-5554                        # debug against a LOCAL API: http://10.0.2.2:8000/api/v1
build_apk_release.bat                               # release APKs (arm64 + arm32) for the live server
publish_update.bat                                  # publish them for the in-app updater
```

- **API address:** `API_BASE_URL` is required for release builds; `lib/core/config.dart` asserts it. Both launchers read the live server's address from their argument or `NASAB_API_URL`, else from `nasab_app\api_url.txt` (one line, git-ignored, so the server address stays out of the public repo), and ask for it once when none exists.
- **APK size (≈10 MB per ABI, was ≈28 MB):** native libraries are stored compressed (`useLegacyPackaging` in `android/app/build.gradle.kts`), the build uses `--obfuscate --split-debug-info=build\symbols` (keep that folder to read stack traces), and the Android splash is ONE small palette PNG per image in `res/drawable-nodpi/` made by `dart run tools/shrink_splash.dart`. Do not run `flutter_native_splash:create`: it brings back about 7 MB of per-density PNGs.
- **Emulator = the phones' build:** `update_emulator.bat` installs the signed release APK from `release\` (the one `publish_update.bat` publishes) on the running emulator; the x86_64 emulator image runs it through ARM translation. Signed like a phone, it then updates itself from the `updates` branch like any phone. It removes a differently signed debug copy first, and `run_emulator.bat` (debug) reinstalls the debug copy again, so run `update_emulator.bat` after a debug session.
- **Cleartext HTTP:** allowed only in debug builds, through `android/app/src/debug/AndroidManifest.xml`.
- **Signing:** release builds always use the permanent keystore through `android/key.properties`, kept outside the repo. There is no debug-key fallback, because in-app updates only install over an app signed with the same key.
- **In-app updates:** `lib/update/` checks the repo's `updates` branch via the GitHub API and installs the new APK. Build numbers are bumped by `tools/bump-build.ps1`.

### One-click launchers (Windows)

The API runs on the VPS, so there is no script for a local backend any more (the manual commands above still work for one). Two scripts cover the daily work:

| File | What it does |
|---|---|
| `nasab_app\run_emulator.bat [AVD]` | Uses the running emulator or starts one, checks that the live server answers, then runs `flutter run` with `API_BASE_URL` set to it. What you save in the emulator is real data. |
| `nasab_app\build_apk_release.bat [https-url]` | Builds the release APKs (arm64 + arm32) into `release\`, with the live server's address baked in; plain `http://` is refused. Raises the build number and puts it back if the build fails. |

- **Another server:** set `NASAB_API_URL` before running to use a different one; `run_emulator.bat` checks `/health` from this PC, so it must answer there. A local API on the emulator (`http://10.0.2.2:...`) is not reachable from the PC, so use the manual `flutter run` command above for that.
- `NASAB_NO_PAUSE=1` stops the scripts from waiting for a key after an error (for automation).
- **Developer Mode:** on Windows, Flutter links plugins with symlinks (for example `flutter_secure_storage_windows`). Turn on Settings > System > For developers > Developer Mode, or `flutter pub get`, `run` and `build` stop with "Building with plugins requires symlink support".

## Architecture

### The server is the single authority
Permissions and privacy are enforced in the API. The app only hides buttons, using flags the server sends.

- **Permissions:** `app/Services/PersonPermissions.php` returns an `EditDecision{ok, direct, reason}`. `PersonPolicy` is a thin Gate adapter over it.
- **Accounts (owner, 2026-12-21):** the super admin registers each subscriber by name and phone, as a person of the tree (`linked_person_id`, required for all but a super admin). `UserController::place` sets the rest, and `AccountRules` (app) does the same offline:
  - The branch he adds in is himself and his descendants: `branch_root_person_id` = the linked person. Never hardcode a person id.
  - What he adds is set by the role. The app shows these labels:
    - `branch_supervisor`: «يضيف مباشرة», writes directly inside the branch.
    - `member`: «يضيف بموافقة الإدارة». Writes become `change_requests` (HTTP 202) that a super admin approves, and approval re-validates the payload against the *current* tree (`ChangeRequestReviewer`). A legacy member with no branch still proposes anywhere.
      - His family editor (owner, 2026-12-23): from «اقتراح تعديل» → «الأسرة», or «بطاقة الأسرة» → «اقتراح تعديل الأسرة», for a family in his branch.
        - There he proposes a son, a daughter or a wife (with what is known of a wife from outside), and corrects their names.
        - Moving, deleting, and later changes to a wife's link or to what is written about her stay with direct writers (`MarriageWriter::DIRECT_ONLY`).
        - The «ابن / ابنة» on the person card still works too.
      - His «اقتراح تعديل» form keeps the person in place: no father, stage or batn when editing (a new child still picks his mother).
      - A wife's requests are `change_requests` of type `wife_add` (the husband in `person_id`) and `wife_edit` (`marriage_id` in the payload, its version in `base_version`).
        - Approving one answers `resulting_marriage_id`; the app's ops are `approveWifeAdd` and `approveWifeEdit`.
        - An approved rename also renames what a direct writer's rename does: the daughter's name where she is a wife, and a wife's record made from her name.
    - `viewer`: «عرض فقط», writes nothing.
  - `super_admin` writes directly and sees everything.
  - When re-parenting, both the old and the new parent must be in the branch.
- **What an account sees** (`app/Services/TreeScope.php`): `view_scope` = `all`, or `line`, which is the linked person's line up to `view_root_person_id` (the ceiling, one of his ancestors), plus the whole offspring of `view_branch_person_id`.
  - `view_branch_person_id` is one of that line, from him up to the ceiling (owner, 2026-12-22; the form's «ويرى من الفروع»). Null means his own descendants. His father opens «إخوته وفروعهم», his grandfather «أعمامه وفروعهم», and so on up to the ceiling. The labels are `MeResource::branchWords` and its twin `AccountRules.branchWords`.
  - It includes every marriage in that branch (a half-brother keeps his mother), and of an ancestor above it only the marriage the line passes through.
  - A branch that no longer fits (off his line, or above the ceiling) leaves him his own. `place()` refuses one that is sent, and narrows an old one to null when an app that does not know the field changes the person or the ceiling.
  - Seeing wider never widens where he adds: that stays his own branch.
  - A new subscriber's form opens on one default for everyone (owner, 2026-12-23):
    - What he sees (`AccountRules.newcomerView`): up to برعاص, and from the branches all of أبوفراج's offspring when he is of it, else his father's grandfather's («أعمام أبيه وفروعهم»), never above برعاص.
    - أبوفراج is pinned as `abuFarajId` = 152, because the name repeats under him (206, 228).
    - He adds «بموافقتي» (`member`), and «الإدارة العليا» is off.
    - One not of برعاص's offspring keeps his line up to كعب.
    - A change made by hand on the form stays; existing accounts are not touched. It is the form's default only; the server keeps what is sent.
  - Above الحسن the tree draws two routes to عبدالمطلب: الحسن → فاطمة → the Prophet ﷺ → عبدالله, and beside it the fathers' route الحسن → علي → أبو طالب. When the ceiling is عبدالمطلب or above, both are shown; generations still count along the fathers' route. The ceiling is chosen along the fathers only (`isUnder`), so فاطمة and the Prophet ﷺ are refused as ceilings with «هذا الاسم ليس من أجداده.». `seenPart` (`lib/domain/tree_cut.dart`) is the app's twin of it: the users form counts with it the names an account will see, and `test/fixtures/scoped_tree.dart` cuts the tree with it. `TreeScopeRealTest` pins it on the real tree.
  - Every read path filters through it: the snapshot and delta (sanitized by `ScopeSet::row`), the card, search, files, `/offline`, stats and exports. `PersonWriter` and `MarriageWriter` refuse links to a hidden person with «هذا الاسم خارج ما يُسمح لك برؤيته.».
  - The snapshot carries `scope {hash, top_id, top_depth, through_kaab, above}`. The app sends the `scope` hash with every delta, and a different part answers 410.
  - The app counts generations and the living lines above the ceiling from `top_depth`/`above` (`Genealogy.scope`, `lineIdsOf`, `countsFromKaab`).
  - Anything missing narrows the view and never widens it. `TreeScopeTest` walks every authenticated GET route for hidden names.
  - Two deliberate exceptions, both pinned in `TreeScopeTest`: the account names of المحادثات (see Chat), and «الوثائق والمصادر», whose pictures every account reads whole (only their `person_ids` are cut to his part).
- **Sign-in (owner, 2026-12-21):** sign-in is by phone and a 6-digit code sent by WhatsApp from the company number (Rehala's gateway, `services.whatsapp`; the values live only in the server's `.env`, never in the repo).
  - Only a registered, active phone gets a code (`AuthController`, `LoginCodes`).
  - A code is valid for 120 s and is stored hashed. 3 wrong codes lock the account for 5, then 15, then 30 minutes. At most 5 codes per account per 10 minutes, plus `throttle:sign-in` per IP.
  - Phones are kept in one form, `+2189XXXXXXXX` (`Phone::normalize` and `normalizePhone` in the app are twins). There are no passwords to change.
  - The password route `/auth/login` answers only where `config('nasab.password_login')` allows it (the debug auto-login).
- **Finding an account (owner, 2026-12-24):** «إدارة المستخدمين» has a search over the device's list (`AccountSearch`, `lib/domain/account_search.dart`).
  - Every word typed must be found, in any order, in the name or the phone. Spelling variants match, and so do «عبدالله»/«عبد الله».
  - «بن»/«بنت» are optional. A phone matches written in any form, or any part of it.
  - Names that start with what was typed come first.
- **The list of accounts (owner, 2026-12-24):** each account is folded to its name; a tap opens it whole, with «تعديل الحساب» for its form (`_AccountTile`).
  - Three lists (`AccountSections`), each numbered from 1:
    - «مستخدمون مفعّلون»: those that have entered the app, the oldest activation on top. Green numbers.
    - «مستخدمون غير مفعّلين»: in the order they were registered. Orange numbers (`AppColors.orange600`).
    - «مستخدمون موقوفون»: every stopped account (`is_active` false), activated or not, because a stopped account cannot sign in. Red numbers (owner, 2026-12-24).
  - "Activated" is the first sign-in, `users.first_login_at`. `AuthController::open` stamps it once; its migration filled it from the oldest trace of each account. The app falls back to `last_login_at` (`UserAccount.activatedAt`). It is not `is_active` («الحساب نشط»/«موقوف»).
  - A search filters inside each list and keeps the numbers.
  - Open, the line of what he may do and see is bold dark green, and his number calls him (`tel:` through `UsersScreen.dial`; Android needs the `tel` `<queries>` entry in `AndroidManifest.xml`).
- **Account activity:** `users.last_seen_at` is stamped by the `RecordLastSeen` middleware (at most every 5 minutes; the app syncs on resume). `GET /users/{id}/activity` (super admin) merges the account's audit rows, the changes it proposed and the events it posted (`UserActivity`), with field names only, never values.
- **Deleting an account (owner, 2026-12-23):** «حذف المستخدم» in the account's form (super admin, never his own: «لا يمكنك حذف حسابك.»). `DELETE /users/{id}` stops it, revokes its tokens and sign-in codes, empties its phone and sets `users.removed_at`. No person and no tree version is touched.
  - The app closes for him at its next call (401). It opens again only if he is registered anew, which makes a new account: his old chats and suggestions stay with the hidden one.
  - The row stays, so its name stays on what it wrote. It is not `SoftDeletes` on purpose: a global scope would empty those names. So every list of accounts filters `removed_at` itself (the index and `/offline`); sign-in and chat already need `is_active`.
  - A removed account answers 404 to `PUT`/`DELETE`. In the app it is `OpKind.deleteUser` (`FamilyStore.deleteAccount`).
- **The shorter app (owner, 2026-12-23):** `users.simple_ui`.
  - It is on for every new account: the column defaults to true, and the accounts there before were set to false. The users form has a switch per account («الواجهة المختصرة»).
  - It hides the «الرئيسية» tab, so the tree is the first tab (`HomeShell`). In «الإدارة» it hides «صلاحياتك», «الخصوصية» and «التصدير والنسخ الاحتياطي», and the family's notices (`FamilyEventsCard`) move there.
  - It only hides: every endpoint stays as it is. `Me.shortApp` is never true for a super admin.
  - Changing it raises `users.tree_reset_version`, like any change of the account, so a pull or a resume brings it.
- **Locked ancestors** (`is_locked`) can only be edited by a super admin, but locking does not block adding children under them.
- **Super-admin-only tree shaping:** creating a person with no parent (the first ancestor of a line), `POST /persons/{id}/father` (add a father above a root), and `DELETE /persons/{id}` (soft-deletes the whole branch; `BranchService`).
- **Privacy:** `app/Support/SensitiveFields.php` decides who sees `phone`, `national_id` (الرقم الوطني; both appear only on the full person card) and the `current_place` of *living* persons. The rule is: role `view_sensitive`, or the setting `hide_sensitive_for_members = false`. Resources null out masked fields and list them in `masked`. The setting is memoized per request: call `SensitiveFields::flush()` after changing it; `tests/TestCase.php` does this between tests. `tests/Feature/SensitiveDataLeakTest.php` checks every read path. Extend it whenever you add an endpoint that returns persons.

### Every tree write goes through one path
`PersonWriter` (create/update), `MergeService`, `BranchService`, `ChangeRequestReviewer`, `NarrationController`, `PersonImageController` and `MarriageWriter` (behind `MarriageController`) each do the same four things:
1. Run in a DB transaction.
2. Bump the person/marriage `version` (optimistic lock: a stale `version` gets 409).
3. Call `TreeVersion::touch()`.
4. Write an `AuditLogger` row.

`TreeVersion::bump()` row-locks the `settings.tree_version` counter until commit, so versions become visible in order. That ordering is what makes delta sync safe. Merges soft-delete the duplicate and set `merged_into_id`; nothing is hard-deleted.

**Source pictures** (`person_images`: pages of a book or magazine about a person, several per person) sit on the `narrations` disk under `persons/{id}/images`, so backups and storage settings cover them. Direct writers upload and delete; everyone who can open the card reads them through signed URLs that expire after 30 minutes, or (the app, to keep a copy) through `GET /person-images/{id}/file` and `GET /persons/{id}/narration/file` under its own sign-in.

**Light copies of the pictures** (owner, 2026-12-25: «صور المصادر بطيئة جداً»; a page saved as a screenshot was a 3.6 MB PNG, downloaded whole even for a thumbnail). `App\Support\Pictures` keeps beside each source picture and document a reading copy (`<path>.view.jpg`: the same pixels up to 2560, JPEG q90, because a page is read at 8× zoom; 3.6 MB → 0.65 MB) and a thumbnail (`<path>.thumb.jpg`, 400 px).
- The original is never changed. `?size=thumb|original` on the `/file` routes and the signed links picks one; the reading copy is the default, so older apps got it too.
- Made after the upload (`DB::afterCommit`), by `php artisan nasab:pictures` for earlier pictures, else when first asked for. A file GD cannot read (or of more than 40 MP) is served as it is. Phone photos are turned upright from their EXIF. Deleting a picture deletes its copies.
- Picture links (`Pictures::link`) stay the same for half an hour (they last 30 to 60 minutes) and are sent with `Cache-Control: private, max-age=3600`, so a browser keeps what it fetched; before, every screen asked for new links and the web started each picture over.
- The app fetches all thumbnails first (`img_<id>_t`, `doc_<id>_t`), then the pictures, then the recordings (`OfflinePack.files`). Small boxes read the thumbnail (`SourcePicture(thumb: true)`), and the full screen shows it until the picture has come.
- Local tests need GD: `php -d extension=gd vendor/bin/pest` (XAMPP does not load it, and its `php.ini` is shared). CI loads `gd` and `exif`.

### Sync protocol (app ⇄ API)
The app holds the whole tree on the device:
- `GET /tree/snapshot` downloads it, with an ETag per privacy class.
- `GET /tree/changes?since=<version>` then returns only the changed rows plus `deleted.persons`.
- A `410` means the client must re-download the snapshot. It happens when `since` is in the future, or older than `tree_reset_version` (bumped when the privacy setting changes) or than the account's own `users.tree_reset_version`.

Changing a user's role, person or what he sees does not sign him out (owner, 2026-12-22: no new WhatsApp code for it).
- `UserController::update` raises his `users.tree_reset_version` (`TreeVersion::bump()`), so his devices' old deltas answer 410 on the same session.
- On that 410 the app first reads `/me` again (`FamilyStore.checkAccount` → `AuthStore.recheck`), and it does so on every return to the app too, so a pull, a resume or a restart is enough. When `Me.cacheOwner` differs, `SessionScope` hands it to `FamilyStore.adopt`, which reads the tree and the offline lists once under the new account, in place. No screen is closed, because a form may still be awaiting its write. The outbox stays.
- Only deactivating or deleting an account revokes its tokens.

**A snapshot/delta row carries every field of the person card except the private ones** (`phone`, `national_id`), the narration, the source pictures (`images`) and `can`. The app keeps the row as the person's record, and screens read from it: the Prophet's chart reads his foster brothers from `bio`, and the info panel reads `birth_place` and `burial_place`. A row without them once emptied those screens while the card still looked right.
- `PersonLiteResource` (backend) and `Person.toApiLite()` (app) must list the same fields. `TreeSyncTest` pins the backend side: a new card field has to be added to the row or listed there as card-only.
- A delta only re-sends rows that changed, so a device holding older rows never fills a new field. Whenever the fields of a row change, raise `FamilyStore.cacheFormat`: the next start shows the old cache at once, then reloads the whole tree.

### Offline work
Everything works without a connection: viewing (also phones, pictures, recordings, requests, accounts and history) and every write, uploads included. Only these need one: signing in (a code on WhatsApp) (the first time on a device, and after a sign-out) and app updates. The web version is the exception: its page needs the internet to open, and a browser keeps no pictures, recordings, phones or accounts (`SecureSnapshotCache.named`), because its "secure storage" has the key beside the data.
- **What is kept:** beside the tree, `GET /offline` (`OfflinePack` on both sides) gives in sections what the rows leave out, each filtered for the viewer by the server and re-sent only when its hash changed. A new screen that reads from the server needs its data there (and in `SensitiveDataLeakTest`), or it stays empty offline. Pictures and recordings are files in `MediaStore`.
- **Private data:** phones, national ids, accounts and requests waiting to be sent lie only in the device's secure storage (the `vault`: `SecureSnapshotCache`), never in a plain file (an outbox of Build 38 held them in the open; the first start moves them). `PendingOp._private` lists the fields of a write that go there. Android backups are off for the same reason. A sign-out, a 401 or another account wipes everything but the unsent writes (`AuthGate` calls `FamilyStore.clear()`). An export made offline (`domain/exporters.dart`, which must give the same file as the server's exporters) is a plain file until the next start deletes it (`data/shared_exports.dart`).
- **Outbox (`state/outbox.dart`):** a write the server could not be reached for is kept in its own file per account (`outbox_<user id>`, beside the tree cache) and laid over the server's rows, so the store has base rows (from the server) and view rows (base + outbox). It survives a restart and a sign-out; only sending or the user discards it.
- **Sending:** in order, on the next `refresh()`. A write that was sent but not answered (`attempted`) is settled before the tree is read, or the person would show twice. `SessionScope` also tries every 15 s while something can be sent. A refused write stays, with the server's message, in `unsent_screen.dart` until the user tries again or discards it (with whatever depends on it).
- **Local ids:** a person or marriage added offline has an id from `kLocalIdBase` (1e12) up. When it is sent, the outbox, the selection and open screens move to the real id (`Genealogy.aliases`). Never send a local id to the API, and check `isLocalId` before asking the server about a person.
- **A new kind of write** is an `OpKind`: say which record it is about, check it in `FamilyStore._checkOffline` by the server's rules and with its messages, send it in `_send`, and show it in `FamilyView.apply`. What an approval will do is shown at once; a member's proposal is not.
- **Files apart:** uploads and deletions of pictures and recordings (`OpKind.media`) are sent after the rest, one at a time, so that a large file on a bad line never holds back the names.
- **Never twice:** every write carries an `Idempotency-Key` (a UUID made once per write and repeated on every retry). The `Idempotency` middleware stores the key with the answer in the same transaction as the write and replays that answer for a repeated key. It runs before route model binding, so a repeated delete gets its first answer and not a 404. A refused write (4xx/5xx) keeps no key. Because the transaction ends after the controller, delete stored files only in `DB::afterCommit`.
- **Conflicts:** an offline edit of a person someone else changed meanwhile is sent again on the new version when the two touched different fields; on the same field it waits for the user. A deletion carries the branch as the user saw it (`known`): if someone was added to it since, the server answers 409 and nothing is deleted. A request that got the same decision from someone else counts as done.
- **Session:** `AuthStore.bootstrap()` opens with the saved profile and checks `/me` behind it. Only a 401 signs out.

### المقترحات (suggestions)
Owner, 2026-12-23.
- **«مقترحاتي»** (in «الإدارة», for every account but a super admin): a title of at most 30 letters and a suggestion of at most 400.
  - Both sides count code points (`Suggestion.letters`, Laravel's `max`), and the app's fields refuse a letter past the limit.
- **«مقترحات الأعضاء»** (super admin): every suggestion, newest first. Its tile counts the ones not yet opened.
  - Opening one marks it read. «تمت المتابعة» marks it done, and that is final: a late «read» never undoes it.
  - A written reply (at most 400) shows to its author under the suggestion. An empty one takes it away.
- **API** (`SuggestionController`): `GET`/`POST /suggestions`, and `PUT /suggestions/{id}` for a super admin. A member reads only his own (`listFor`).
- **Offline:** the list is the `suggestions` section of `/offline`, kept in the vault. The writes are `OpKind.sendSuggestion` and `markSuggestion`. While unsent, their `body` and `reply` sit in the vault.

### الوثائق والمصادر (documents)
Owner, 2026-12-24: «مكان لرفع المصادر ليكون مصدر توثيق ليراه الأعضاء», for pictures such as a family tree written by hand.
- **Who:** every account reads every document, the shorter app included (a button «الوثائق» beside «بحث» on the tree tab, `tree-documents`). Only a super admin adds, edits and deletes (`DocumentController::ADMIN_ONLY`, the app's `kDocumentsAdminOnly`).
  - A picture cannot be cut to an account's part, so a line-scoped member may read names outside it in the picture. What the super admin wrote (`title`, `note`) shows whole; of the linked names he gets only the ids he sees (`DocumentResource::personIds`, which also drops deleted and merged persons).
- **A document** (`documents`, `document_person`): a picture (jpg, png or webp, at most 20 MB) on the `narrations` disk under `documents/`, a title of at most 150 letters, a note of at most 2000 (who wrote it, when, where it was found), and the persons it names. It never touches a person row or the tree version. A merge re-points its links without duplicates.
- **Where it shows:** `DocumentsScreen` (newest first), `DocumentScreen` (full screen, zoom up to 8×, the note and the names under it, each opening the person card), and on each linked person's card under «صور المصادر» («من الوثائق والمصادر», read only).
- **API:** `GET`/`POST /documents`, `PUT`/`DELETE /documents/{id}`, `GET /documents/{id}/file` (under `throttle:files`), and the 30-minute signed `GET /document-files/{id}` (web).
- **Offline:** the list is the `documents` section of `/offline` (no links), and the pictures are `MediaFile.document` files (`doc_<id>`, their own prefix: an id may also be a source picture's). The web reads them by link (`FamilyStore.loadDocumentLinks`). The writes are `OpKind.uploadDocument`, `updateDocument` and `deleteDocument`, all `media`, so they follow the upload they may be about. `person_ids` may name persons added offline: `needs` and `renumbered` follow the list like `known`.

### المحادثات (chat)
Ported from the العدايل app (owner, 2026-12-21): its rooms, rules and Arabic wording, on this API. That app (`D:\ai\Adayl-family`) is read-only from here: never run anything in it and never point Nasab at its services. Not ported: voice calls, and any phone notification outside the open app (in the background or closed), because nothing polls there.
- **Rooms** (`chat_messages`, `ChatMessage::room()`):
  - `hall` («المجلس», «محادثة جماعية»): every active account writes and reads it, viewers too.
  - `board`: one thread per subscriber with the administration (`thread_user_id`). He and super admins read it. A super admin may write first: the inbox lists every subscriber without a thread under its threads (owner, 2026-12-21).
  - `direct`: two subscribers (`peer_a` < `peer_b`); only they read it, never a super admin.
  - "Staff" means `super_admin` only.
- **The one exception to `TreeScope`:** `GET /chat/peers` and the authors in المجلس name every active non-admin account to everyone, line-scoped accounts included, so anyone may write to anyone. The name is the account's name as the super admin typed it, often four parts (his father and grandfather too), shown whole (owner, 2026-12-21). Only that, never a person record or a line. `TreeScopeTest` pins this.
- **Rules** (`app/Services/Chat.php`, every message in its constants):
  - At most 1000 characters, and 20 messages per minute per account (429).
  - A voice clip is 1 to 60 s, sent in the same multipart request. It is checked by its contents (`VOICE_TYPES`: Android writes `video/mp4`, Chrome `video/webm`) and stored on the `narrations` disk under `chat/{user}/`.
  - A picture (owner, 2026-12-25: «امكانية لاظافة ورفع صور وارسالها في المحادثات») is jpg, png or webp, at most 15 MB, sent in the same multipart request (`image`), with or without words, never with a voice («أرسل الصورة وحدها أو المقطع وحده.»). It is stored beside the voices, and its upright size (`image_w`, `image_h`, from `Pictures::uprightSize`) is kept so that a bubble has its shape before the picture comes. It gets the light copies of `App\Support\Pictures` (`?size=thumb`), and a tombstone, a clear or the stored answer forgets it like a voice.
  - Deleting leaves a tombstone. The author deletes his own; a super admin deletes any message except a direct one. Deleting several is all or nothing.
  - Clearing one board thread or all of them is super-admin only, and is a hard delete.
  - Deleted words also leave the stored answer of the write that sent them (`Idempotency::rewrite`). Files are removed in `DB::afterCommit`.
  - Audit actions are `chat.deleted` and `chat.cleared`. The tree version is never touched.
- **Routes:** `/chat/*` run under their own limiter `throttle:chat` (300/min per account) instead of `throttle:api`, because an open room polls. Voices are served through `/chat/messages/{id}/voice` (under the account's sign-in, kept by the app) or a 30-minute signed URL (web). Pictures likewise: `/chat/messages/{id}/image` and the signed `chat-image/{id}` (`image_url`, `image_thumb_url`).
- **App (`lib/chat/`):**
  - `ChatStore` holds the rooms, the lists and the unread count.
  - The typing field asks for the Arabic keyboard (`hintLocales`, owner 2026-12-23). Android 7 and later honour it where the phone has Arabic; iOS and browsers keep the user's keyboard.
  - It keeps a copy and its own outbox in the vault (`chat_<id>`, `chat_outbox_<id>`) and voices in `MediaStore`.
  - Pictures (`ChatPicture`, `chat_picture.dart`): «إرسال صورة» beside the microphone picks one (`ChatScreen.pickImage`, replaced in tests), and what was typed becomes its words. A bubble shows the thumbnail in the picture's shape; a tap opens it full screen (zoom up to 8×).
    - Kept in `MediaStore` (`chat_image_<id>`: `<msg id>` and `<msg id>_t`): the thumbnails of a room first, then its recordings, then its 12 newest pictures; others when first shown, one download per file. His own picture is kept from what he sent. A deleted message's files go, also when someone else deleted it or the administration cleared the thread.
    - Offline, it waits like a recording (`ChatOp.imageFile`). The web keeps no files: it reads the links, and a link that fails reads the room again, once per link (so a broken picture never loops).
  - Copying (owner, 2026-12-25: «نسخ اي جمله في المحادثات»): a long press on any message opens «نسخ», «تحديد جزء من النص» (its words in a `SelectableText`), «تحديد رسائل», and «حذف هذه الرسالة» where he may. Chosen messages copy in order, several as «name: words» lines, and «حذف» shows only when all of them are his to delete.
  - On sign-in it warms المجلس, his thread and the lists, so they open offline.
  - In a browser the recorder asks for the microphone itself (`mic_access_web.dart`), never through `record`'s `hasPermission`: that one asks `navigator.permissions` first, which Safari may refuse to answer, and the page then said permission was missing without the browser asking. It records WebM, else AAC (Safari), else WAV, and says the browser's reason when it cannot.
  - Sending, deleting and clearing work offline like tree writes: ops in order, each with its `Idempotency-Key`. A refusal stays on the message with its reason.
- **Polling:**
  - An open room reads from its last id every 1.5 s, and every 4 s after 60 s of quiet. Every 8th read re-reads the last 40 messages, so deletions show.
  - The bell (`ChatSession`) asks `/chat/unread` every 6 s while the app is in front, with the read marks the device keeps.
  - The tab's red circle counts only what came since «المحادثات» was last open on the screen (`ChatMarks.read`, raised by `ChatStore.markSeen`), so opening it takes the circle off (owner, 2026-12-21). Inside, each section and conversation keeps its own count until it is read.
  - A count the server made against marks that have risen since is dropped and asked again (`_marksRev`), or it would bring back what was just read.
  - The chime rings only when the count rises, never on the first count and never with the chat open.
  - Nothing polls in the background.
- **Tab:** «المحادثات» is tab 3 of the home shell, and «الإدارة» moved to 4.

### App layers (`nasab_app/lib/`)
- `core/`: `ApiClient` (Dio; maps errors to `ApiException` with the Arabic message and field errors; a 401 triggers `AuthStore.onUnauthorized`) and `TokenStore` (secure storage for the token and the last `/me`, so the app can open offline).
- `data/repositories/`: `FamilyRepository` interface, with one method per endpoint; `ApiFamilyRepository`; `SnapshotCache` (a file, or shared_preferences on web) and `SecureSnapshotCache` (secure storage).
- `data/`: `OfflinePack` and `MediaStore` (see Offline work).
- `state/`:
  - `AuthStore`: session status.
  - `FamilyStore`: cache first, then delta sync, offline flag, server-first writes followed by `refresh()`, or kept in the outbox when the server cannot be reached (see Offline work). Screens read the lists (requests, accounts, activity, history) and write through it, not through the repository. The cache is tagged with an owner (`Me.cacheOwner`) and discarded for another account.
  - `FamilyView`: the server's data with the waiting writes laid over it.
- `domain/`: pure client-side queries over the cached tree (`Genealogy`: ancestors, batns, kinship, search) and `arabic_normalizer.dart`. That file must stay identical to `backend/app/Support/ArabicNormalizer.php`; tests on both sides pin the same cases.
- **The line starts at كعب** (owner, 2026-12-19): the tree page (its start buttons, «صعود», «النسب», «الفروع»), the person card's «سلسلة النسب» and the numbered copy show no one above him, and generations count from him (`generationDepth`, `maxDepth`). The short lines of names, the chart («المخطط»), the search, the calculator, the family and kinship cards and the person pickers stop at him too; `test/kaab_short_lines_test.dart` reads every screen of the first names for one above him. Only the father's field in the form of كعب himself still shows his father, so that saving keeps the link. Use `Genealogy.ancestorsUpToKaab` / `shownRoots` / `lineFromRoot` / `shownNasabOf` for anything shown. The names up to آدم stay in the data, and `ancestorsOf` still returns them for kinship and permissions. A line that does not pass through كعب is shown whole.
- **Ended lines in red** (owner, 2026-12-26: «حاويته حمراء فاقعة اللون … ليعلم من مجرد النظرة انه منقطع النسل»): on the tree page, in all its views, a deceased person of the offspring of حسين (119) with no children stands in a bright red box, sons and daughters alike (`Genealogy.endedLines`). «بطاقة الأسرة» and «بطاقة النسب» show the same box, with the mourning ribbon over it.
  - The box is a ruby with a gold rim and a gloss (`EndedGem`, `lib/widgets/gem.dart`; owner: «اجمل … ثلاثي الأبعاد»). The stars of light it first had were taken off every box in the app (owner, 2026-12-26: «الغاء الألأة من جميع الحاويات»): do not bring them back.
  - Every box of a name on the tree page, the kinship page and the cards has the same polish in its own colours (`GemDecoration`; owner, 2026-12-26: «كلا بلونها لا نغير او نعدل اي لون»). Colours other than the red are lit more softly, or they would look paler than they are.
  - It is worked out, never stored: a child added, or «حيّ», takes the red off. It closes nothing: the card and its editing stay as they were.
  - A daughter's children count through her marriage (`kidsOf`). An account that sees a part does not have the children of a daughter married outside it, so the server names her by id in `scope.mothers_elsewhere`. Where it does not say, no woman is red.
  - The brothers of حسين (120, 121, 122) are left out, and so is a name recorded under his mother alone (238–241, «عائلة بوظاوي» among them): it is of another family.
- `screens/`:
  - The home shell has 5 tabs (dashboard, tree, kinship, chat, admin); the shorter app has 4, without the dashboard. The tree tab includes the large `person_chart.dart`.
  - The top of the tree tab (owner, 2026-12-26) has the account's name beside the logo, as the administration registered it. It is one line, never cut or broken: as large as fits, and where that would be too small to read beside the logo, on a line of its own under it (`PageHeader.longTitle`). «شجرة النسب» is the title of the box of the five views, with «المحدد: …» at its other end, only when the chosen name is not the account's own.
    - The logo is the first on the right, then the name (owner, 2026-12-26). The way back (`HeaderBackButton`) is a small circle at the far left: in the title of the views' box on the tree, at the end of the title's line on the other tabs. Never put it before the logo.
    - The Prophet's ﷺ button among the starts of the chain is like no other (owner, 2026-12-26): the lapis blue and gold of his banner, rounder and in larger letters, chosen or not. Chosen, it has a wider rim and a halo of gold. Give no other button these colours. All three starts are raised like the boxes of the branches (`GemDecoration`).
  - What the account may do («يضيف بموافقة الإدارة») is written only on the account's card in «الإدارة», never in the headers (owner, 2026-12-26). The headers and the top of the person card are one shade lighter than the rest (`AppColors.headerGradient`).
  - «الفروع» (`branches_view.dart`, owner, 2026-12-26) shows the families of برعاص one name at a time, instead of the long list from كعب that repeated «السلسلة».
    - The name stands on top with its numbers. Under it is a box for each child with offspring (a tap enters his branch, the badge opens his card), then the other children (a tap opens the card).
    - It opens where the line first divides, or, for an account that does not see برعاص, under the first name it sees. When another person is selected it opens on his family.
    - On that opening page the Prophet ﷺ stands on top, joined to برعاص by a gold shaft (`prophet_column.dart`; owner, 2026-12-26: «اتصال محمد برعاص بالعمود النبوي الشريف»). The names between are folded behind «العمود النبوي الشريف • 20 اسمًا», with فاطمة beside علي, and those between برعاص and the name under him behind «6 أسماء», so that nobody reads that name as his son. The counts and numbers come from the tree. An account that does not see up to the Prophet ﷺ does not get it.
    - The path on top and the back arrow lead back; «فرعي» goes to the account's own family. «الأحياء» is not written when it is 0.
    - Children follow the line (`Genealogy.lineChildrenOf`), so they agree with `descendantCount` and `livingUnder`.
  - The tree tab has «بحث» (`tree-search`) and «الوثائق» (`tree-documents`) in one row of its green header, under the starts of the chain (owner, 2026-12-26: floating over the page they covered the names). Never float a button over the tree. They scroll away with the page; «الشجرة» tapped again while on it goes back up to them (`TreeBackController.toTop`). «بحث» pushes `TreeSearchScreen` (`person_search.dart`), the home page's search on a page of its own (owner, 2026-12-23: the shorter app had no search). Both use `PersonSearchResults`.
  - Pushed screens: person detail, person form, users, login, splash.
  - The welcome (`welcome_screen.dart`, owner 2026-12-22) has the verse between «بسم الله الرحمن الرحيم» and «صدق الله العظيم» (owner, 2026-12-23), «مرحباً بك في تطبيق نسب يا <the account's name>», and at the bottom the owner's own words on who made the app and for whom, kept as he wrote them («أبوفراج» is always one word).
    - It shows after a sign-in by code and every time the app opens with a saved session (owner, 2026-12-23): `AuthGate` lays it over the app, which loads the tree behind it, until «دخول». Not on a return from another app, nor when `/me` is read again.
    - Drawn in relief (gold rims, metal lettering, shadows) and laid out for an iPhone 16 Pro Max (`WelcomeScreen.designSize`): every size is multiplied by `scaleFor` the screen, so another phone shows the same picture in step.
    - It never scrolls (owner, 2026-12-23): what its words need beyond the screen (a small phone, large letters) is drawn smaller, all of it in step (`FittedBox`). No logo above the verse: the emblem is a faint gold watermark behind the welcome, between the verse and the credit. Its filter is on the picture itself (`DecorationImage.colorFilter`); over a whole layer it turned the picture's half-clear edges into lines of solid gold.
    - Tests open the app without it: `test/flutter_test_config.dart` sets `AuthGate.welcomeAtLaunch = false`, and the welcome's own tests turn it on. They load the Amiri font, or the test font's wide boxes break the lines.
  - The person card trusts the server's `can{update, direct, add_child, reason}`.
  - Edits send only `Person.changedFields()`, which never includes masked fields, so a hidden phone or national number can't be overwritten.
- `state/ui_memory.dart`: remembers UI state (last tab, expanded branches) in shared_preferences.
- `domain/kinship.dart`: the detailed kinship calculator, which follows mother links. `models/stage.dart`: the five documentation stages.

### Keeping the app light
Measured on the real tree (2026-12-19); `test/smooth_test.dart` pins it.
- **Follow only what you draw:** `FamilyStore` notifies on every sync and every tap. `store.genealogy` stays the same object until a person or marriage changes, so a widget that needs only the tree uses `context.select<FamilyStore, Genealogy>((s) => s.genealogy)`, not `watch`. A selector also runs in the moment a sign-out empties the store: no `!` inside it.
- **Hidden tabs rest** (`_Tab` in `home_shell.dart`): they neither follow the store nor animate, and are brought up to date in the frame that opens them.
- **Long lists are lazy:** in a page of slivers use `SliverSectionCard`, not a `SectionCard` around a `Column` of rows. The chain page stays whole on purpose: its jumps need every name laid out.
- **The banners' ornament** is drawn once into an image (`_AndalusianPainter`), never per frame.
- **The selected person** is saved in a small file of his own (`selection`), not by rewriting the whole tree.

### Data model notes
- **Batn (بطن):** a `marriages` row. Children point to `father_id` and `marriage_id`, and the marriage must belong to that father.
- **A daughter's name is written twice:** in her record and, where she is a linked wife, at the start of `marriages.wife_name` («خديجة بنت عبدالعزيز»). Correct it through `FamilyStore.renamePerson` (✎ in «تعديل الأسرة»), which changes both.
  - On the family card and the upward card, such a wife shows by her own name alone, with the family's emblem in her medallion in place of her first letter (owner, 2026-12-26). Her whole lineage there made the box's letters tiny. The rule is `isFamilyDaughter`: her record has a father or a mother in the tree. The marriage keeps the full name.
  - A tap on a wife's box on those cards (owner, 2026-12-26) leads two ways (`_putSpouse`). For such a daughter it opens her father's family card: her own card only put her where her husband stood. For a wife from outside it opens `WifeInfoScreen`, a card the size of the screen with her name, «زوجة …» and what is written about her (`wife_info`, or her record's `bio`). Everyone who opens the card can see it. The shared image has no links.
- **Names sized by their box on the cards** (owner, 2026-12-26: «يكون حجم الخط المكتوب مناسب مع حجم الحاوية»): on the card of a father, a wife or a person of the kinship card (`_PersonCard`), the medallion and the role stay small and the name takes the largest letters that fit the rest, on up to three lines with no word broken (`_fitting`). The order is the same on every card. `card_name_size_test.dart` measures it for everyone under حسين.
- **The mother on the cards** (owner, 2026-12-26: «أسرة المبروك والده محمود يفترض تعرض زوجة محمود والتي هي أم المبروك وهكذا لكل الفروع والأصول»): `motherOnCard` names her from the child's own marriage.
  - The family card shows «والدته …» beside «والده …». The upward card shows beside every father the mother of the next on the line.
  - Where no mother is recorded, nothing is drawn. A tap leads as on any wife's box (`_putWife`).
- **Another mother for a child:** only his own `marriage_id` changes (`FamilyStore.assignToMarriage`); his branch hangs on him and is never rewritten. In «تعديل الأسرة» each child has ⇄ for it, with the number of his descendants (`Genealogy.descendantCount`, the same number a deletion names). When the new mother already has an empty record of his name (`emptyCopyOf`), the super admin is asked whether to merge it into him, never the other way round: a merge does not carry the record's own fields.
- **Parents:** fathers must be male and mothers female (validated server-side).
  - A child entered under a woman is recorded under his mother alone (`father_id` null, `mother_id` set). The app converts this before sending.
  - Lineage (`LineageService`, `Genealogy`) follows the father, or else the mother, so supervisor branches include such children.
- **Wife links:** `marriages.wife_id` links a wife who has her own person record. Imported, exported, returned by the API and re-pointed on merge.
- **A wife from outside the family:** `marriages.wife_info` keeps what is known of her (four-part name, tribe, anything else) as one text while she has no person record. When she gets one (`FamilyStore.createWifeRecord`), the text moves into its `bio` and the column is emptied, so it has one home at a time. It shows in the family editor, never in tree boxes or on the card images.
- **Deleting a wife (owner, 2026-12-26):** «اجعل الحذف للزوجة الغير مرتبطة بابناء فقط».
  - It is for a super admin only, and only for a wife with no children. «حذف الزوجة» (🗑) sits beside ✎ in her section of «تعديل الأسرة» and shows only then.
  - The server call is `DELETE /marriages/{id}` (`MarriageWriter::delete`). It refuses with `DELETE_ADMIN_ONLY` (403), and with `HAS_CHILDREN` (422) while any person has her `marriage_id`.
  - The marriage is soft-deleted and reaches devices through `deleted.marriages`.
  - Her own record goes with her when it was hers alone, because left behind it would stand as the first name of a line. "Alone" means: no father, no mother, no other marriage, and nobody whose parent she is. A daughter of the family keeps hers. `FamilyView.lonelyWife` is the app's twin of this rule.
  - Pending requests about her are rejected with «حُذفت الزوجة من الشجرة.».
  - In the app this is `OpKind.deleteMarriage` (`FamilyStore.deleteWife`). A wife added on the device and never sent is simply dropped, together with such a record.
- **`persons.stage`:** documentation stage 1–5, used by the app's stage views. The source data uses 1 (Prophet's lineage), 2 (Ashraf line to برعاص) and 5 (local families).
- **Seed data:**
  - Real data: `backend/database/data/prophet_family.json`, about 250 persons and 80 generations deep. UI that recurses per generation breaks on it; «الفروع» shows one generation at a time for that reason.
  - Test fixture: `DevFamilySeeder`, the 10-person demo family from the prototype. Backend tests use it, and so does the app via `test/fixtures/seed_data.dart`. Server and client tests share its ids and expectations.

## Testing conventions

- **Widget tests:** use `test/helpers.dart` with `test/fakes/fake_family_repository.dart` and `fake_auth_api.dart`:
  - `pumpApp(tester, role:, repo:)` pumps the whole app signed in.
  - `memoryStore(persons:, …)` and `await testApp(store)` start the app from specific records.
  - `fakeOf(store)` reaches the fake API, e.g. `maskedOnCard` to simulate server masking.
  - The fake sends snapshot and delta rows through `Person.toApiLite()`, like the server. A store therefore never holds `phone`, `national_id` or narration data: read those through `person()` (the card), and assert on the fake's own records (`fakeOf(store).persons[id]`) when checking what was saved.
  - Offline: `fakeOf(store).offline = true` cuts the connection and `loseNextAnswer` does the write but loses its answer. Every write of the fake goes through `_once`, which checks both and the key. Set `role` on it when the test is not about a super admin. See `test/state/offline_writes_test.dart` and `offline_everything_test.dart`.
- **Tests over the real tree:** read the backend seed through `test/fixtures/real_tree.dart` (`RealTree.load()`).
- **Arabic in a raw answer:** the API escapes Arabic in JSON (`\u0622…`), so `toContain('آدم')` on `getContent()` never finds it, leaked or not. Pass the body through `readable()` (`tests/Pest.php`) first.
- **Numbers on the web:** a browser shifts in 32 bits, so `1 << 50` is 0 there while the VM tests see 2^50. Write large constants out; `test/web_safe_numbers_test.dart` reads `lib/` for such shifts. `kPendingIdBase` was one, and on the web link no chat room was ever marked read.
- **No Dio in widget tests:** never use Dio inside `testWidgets`; its futures never complete in the fake-async zone. Test `ApiClient` and the repository with `http_mock_adapter` in plain `test()`.
- **`setState`:** never use an arrow closure that returns an assigned `Future` (`setState(() => _f = repo.x())`). Debug builds reject it and the screen silently never refreshes.
- **Dialog text controllers:** give dialogs their own `StatefulWidget` that owns the controllers. Disposing them right after `showDialog` returns crashes during the closing animation.
