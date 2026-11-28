# Nasab Baraas — Laravel + MySQL Backend & Production Integration Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the Flutter app's local-only `FamilyStore` (seed data + `shared_preferences`) with a Laravel REST API on MySQL, so the app runs in production with real accounts, server-enforced permissions and privacy, a review queue, audit trail, real audio narrations and server-side exports.

**Architecture:** Monorepo — new `backend/` (Laravel) next to `nasab_app/`. The server is the source of truth and the only place permissions and privacy are enforced. The app downloads a lightweight **tree snapshot** (cached on device, refreshed with delta sync), so the lineage, batn, full-tree, search and kinship views keep working fast and offline. Details, sensitive fields, and every write go through the API. `lib/domain/genealogy.dart` stays as the client query engine; `permissions.dart` is kept only to hide buttons the server would refuse.

**Tech Stack:**
- Backend: PHP 8.3+, Laravel (latest stable 12.x/13.x at start), MySQL 8.0+ (needs `WITH RECURSIVE`), Laravel Sanctum (mobile tokens), Pest, database queue driver.
- App: Flutter 3.41 / Dart 3.11 (existing), plus `dio`, `flutter_secure_storage`, `just_audio`, `file_picker`, `path_provider`, `url_launcher`, `http_mock_adapter` (dev).

**Spec:** the existing app (`nasab_app/lib/**`, prototype `index (2).html`) plus the Screen Inventory and Design Decisions sections of this plan. The Flutter plan it builds on: `docs/superpowers/plans/2026-11-26-nasab-flutter-app.md`.

## Global Constraints

- API base path `/api/v1`; JSON only; all user-facing messages returned **in Arabic**, reusing the app's existing wording verbatim (for example `الأصل التاريخي مقفل للإدارة العليا فقط.`).
- MySQL charset `utf8mb4`, collation `utf8mb4_unicode_ci` on every table.
- Roles exactly: `super_admin`, `branch_supervisor`, `member` (labels: الإدارة العليا / مشرف فرع محدد / عضو عائلة).
- A supervisor's branch is `users.branch_root_person_id`. **Nothing may hardcode person id 4** (today it does: `kSupervisorBranchRootId`).
- Sensitive fields (`phone`, and `current_place` of **living** persons) leave the server only when the viewer may see them: `role ∈ {super_admin, branch_supervisor}` OR setting `hide_sensitive_for_members = false`.
- The client never invents ids. All ids come from MySQL auto-increment.
- Every tree mutation (person, marriage, merge, approval) runs in a DB transaction, writes an `audit_logs` row, and bumps `tree_version`.
- Years are signed `SMALLINT` (BCE allowed, as for عدنان `-120`).
- App API URL comes from `--dart-define=API_BASE_URL=...`, never hardcoded.
- No financial records anywhere (product promise on the About card).

## Design Decisions

| # | Decision | Why |
|---|----------|-----|
| D1 | **Snapshot + delta sync** for the tree (`GET /tree/snapshot`, `GET /tree/changes?since=`), with full details fetched per person | Ancestor chains, batn grouping, full tree and kinship need the whole graph; one family is at most tens of thousands of rows (~100 B each when lite, gzip). Gives offline reads for free. |
| D2 | **Lineage logic duplicated** on the server (`LineageService`), tested with the **same fixtures and expectations** as `test/genealogy_test.dart` | The server must enforce scope (`isUnder`) and cycle prevention; parity tests stop the two copies drifting apart. |
| D3 | Writes by `member` return **202 + change request**, never a person row | Mirrors the current pending-queue flow; the server decides, not the client. |
| D4 | Accounts are **created by an admin** (invitation: name + phone + temporary password); login is **phone + password**. SMS OTP is a later add-on. | No SMS provider is needed to launch. Family-only membership. |
| D5 | Arabic search uses a **`*_normalized` column** (أ/إ/آ→ا, ة→ه, ى→ي, strip tashkeel and tatweel) | `LIKE` on raw Arabic misses common spelling variants. |
| D6 | Exports are generated **on the server** by a queued job; the app downloads through a signed URL | Today the client builds the JSON itself, so a client-side role check is the only thing protecting phone numbers. |
| D7 | Optimistic locking: every person and marriage has a `version` int; `PUT` sends it, a stale one returns `409` | Several supervisors may edit at the same time. |
| D8 | Merge = soft delete of the duplicate with `merged_into_id` | Keeps history, lets deep links resolve, and lets delta sync report the removal. |

## Screen Inventory → Backend Mapping (first screen to last)

Every row is an interaction that exists in the app today (verified by scanning `lib/screens/*` and `lib/widgets/*` for `FamilyStore` usage), plus the screens production adds (★).

| # | Screen / widget (file) | User action today | Today (client) | Production endpoint | Tables |
|---|---|---|---|---|---|
| 0★ | **Splash** (`screens/splash_screen.dart`, new) | App start | `FamilyStore.load(prefs)` | read token → `GET /me` → `GET /tree/snapshot` (or cached + `/tree/changes`) | users, persons, marriages |
| 0★ | **Login** (`screens/login_screen.dart`, new) | Sign in | — (no auth exists) | `POST /auth/login` | users, personal_access_tokens |
| 1 | **HomeShell** (`home_shell.dart`) | Tab nav; "إضافة فرد" FAB; pending badge on الإدارة | `store.selectedId`, `pending.length` | badge ← `GET /change-requests/count?status=pending` (admins) | change_requests |
| 1a | **PageHeader** (`widgets/page_header.dart`) | Role pill | `store.role.label` | from `GET /me` | users |
| 2 | **Dashboard** (`dashboard_screen.dart`) | Search | `genealogy.search` (client) | client search on snapshot `name_normalized` (D5); fallback `GET /persons/search?q=` when the snapshot is stale | persons |
| 2 | Dashboard | 4 stat tiles (persons, living, generations, batns, places) | computed client-side | persons, living, generations, batns from snapshot; places ← `GET /stats/locations` (aggregate, not sensitive) | persons, marriages |
| 2 | Dashboard | Selected-person card | `store.selected` (local) | default = `users.linked_person_id` from `/me`; later picks stay local | users |
| 2 | Dashboard | Events feed | `store.events` | `GET /events` | events |
| 2 | Dashboard | "نشر إشعار" dialog | `store.postEvent` | `POST /events` (admin, supervisor); `DELETE /events/{id}` (admin, author) | events |
| 3 | **Tree** (`tree_screen.dart`) — عمود النسب | Ancestor timeline, tap → detail | `genealogy.ancestorsOf` | client on snapshot | — |
| 3 | Tree — البطون | Children grouped by marriage | `genealogy.childrenByBatn` | client on snapshot (marriages in snapshot) | — |
| 3 | Tree — الفروع | Expandable full tree | `genealogy.childrenOf` | client on snapshot | — |
| 4 | **Person detail** (`person_detail_screen.dart`) | Open card | `genealogy.byId` + client masking | `GET /persons/{id}` → bio, places, phone (server-filtered), verification source, narration URL, `can` flags | persons |
| 4 | Person detail | Edit / suggest edit button | `canModify` (client) | button shown from `can.update` in the response; server re-checks on save | — |
| 4 | Person detail | Narration play | simulated timer | real file: `narration.url` (signed, expiring) played with `just_audio` | persons (audio_*) |
| 4★ | Person detail | Upload / replace / delete narration | — | `POST /persons/{id}/narration` (multipart), `DELETE /persons/{id}/narration` | persons, storage |
| 4 | Person detail | Pin as selected | `store.select` | local only (UI preference) | — |
| 5 | **Person form** (`person_form_screen.dart`) — add | Save | `store.addPerson` | `POST /persons` → `201 {person}` or `202 {change_request}` | persons / change_requests |
| 5 | Person form — edit | Save | `store.updatePerson` | `PUT /persons/{id}` (with `version`) → 200 / 202 / 409 | persons / change_requests |
| 5 | Person form — "بطن جديد" dialog | Create marriage | `store.addMarriage` | `POST /persons/{id}/marriages` | marriages |
| 5 | Person form — father picker (`widgets/person_picker.dart`) | Choose father | snapshot list | snapshot list; server validates existence, scope and no cycle | — |
| 6 | **Kinship** (`kinship_screen.dart`) | Two pickers → relation + paths | `genealogy.kinship` | client on snapshot (pure function, already tested) | — |
| 6 | Kinship — map | Place bars | `genealogy.locations` | `GET /stats/locations` | persons |
| 7 | **Admin** (`admin_screen.dart`) — role switcher | Switch role | `store.setRole` | **removed** → "حسابي" card (`GET /me`, `PUT /me/password`, logout) | users |
| 7★ | **Users** (`screens/users_screen.dart`, new, super_admin) | Invite / edit role / set branch / deactivate | — | `GET/POST /users`, `PUT /users/{id}` | users |
| 7 | Admin — privacy switch | Toggle hide sensitive | `store.toggleHideSensitive` | `GET /settings`, `PUT /settings` (super_admin) | settings |
| 7 | Admin — pending queue | Approve / reject | `store.approve/reject` | `GET /change-requests?status=pending`, `POST /change-requests/{id}/approve`, `POST /change-requests/{id}/reject {note}` | change_requests, persons |
| 7★ | Admin — "طلباتي" (member) | See own requests and their status | — | `GET /change-requests?mine=1` | change_requests |
| 7 | Admin — merge tool | Merge duplicate into target | `store.merge` | `POST /persons/{dup}/merge {target_id}` | persons, marriages, audit_logs |
| 7 | Admin — export JSON / GEDCOM | Copy to clipboard | `exporters.dart` (client) | `POST /exports {format}` → poll `GET /exports/{id}` → open `download_url` | exports |
| 7 | Admin — reset to seed | Wipe data | `store.resetToSeed` | **removed in production** (only `php artisan db:seed` in dev) | — |
| 7★ | Admin — audit (super_admin) | Who changed what | — | `GET /audit-logs?person_id=` (also shown as a "السجل" section on person detail for admins) | audit_logs |
| 7 | Admin — About card | Static | — | none | — |

## API Contract

Common rules:
- Auth header `Authorization: Bearer <sanctum token>`.
- Error body `{ "message": "<Arabic>", "errors"?: {field: [msg]} }`.
- Status codes: `401` → app logs out; `403` → show `message` (policy reason); `409` → "تم تعديل هذا السجل من مستخدم آخر، حدّث الصفحة."; `422` → field errors; `429` → "محاولات كثيرة، حاول لاحقاً."

**Person (row, in snapshot and delta):** `id, first_name, nickname, gender, is_alive, father_id, mother_id, marriage_id, birth_year, death_year, birth_place, current_place*, burial_place, verification, verification_source, is_locked, bio, stage, has_narration, version, masked`
**Person (full, `GET /persons/{id}`):** the row + `phone*, national_id*, narration{title,duration_sec,url}, created_at, updated_at, can{update:bool, direct:bool, add_child:bool, reason?:string}`
`*` = sensitive: `null` plus `"masked": ["phone", ...]` when the viewer may not see it.
The row carries every field of the card that is not private. It was first drawn "lite" (no `bio`, places or source), but the device keeps the row as the person's record and the Prophet's chart reads his foster brothers from `bio`, so the app lost them (2026-11-28). Only `phone`, `national_id`, the narration and the viewer's `can` stay card-only. `TreeSyncTest` pins this: a new card field must go into `PersonLiteResource` or be listed there as card-only. On the real tree the biographies, places and sources add about 17 KB to the snapshot. When the fields of a row change, raise `FamilyStore.cacheFormat` so devices holding the old rows reload the tree once (a delta never re-sends unchanged rows).

**Snapshot:** `GET /tree/snapshot` → `{ version, persons:[lite], marriages:[{id,husband_id,wife_name,origin_type,order,version}] }`. Supports `ETag`/`If-None-Match` → `304`.
**Delta:** `GET /tree/changes?since=<version>` → `{ version, persons:[lite], marriages:[...], deleted:{persons:[ids], marriages:[ids]} }`, or `410` when `since` is too old (client re-downloads the snapshot).

**Write results:** `201 {person}` direct · `202 {change_request:{id,status:"pending"}, message:"تم إرسال الطلب إلى قائمة الاعتماد المركزي."}`.

## Database Schema (MySQL 8)

- **users**: id, name, phone (unique, E.164), email nullable unique, password, role enum(super_admin, branch_supervisor, member), branch_root_person_id FK→persons nullable (required when supervisor), linked_person_id FK→persons nullable, is_active bool, last_login_at, timestamps.
- **persons**: id, first_name varchar(80), first_name_normalized varchar(80) INDEX, nickname varchar(120) nullable, nickname_normalized, gender enum(male,female), is_alive bool, father_id FK→persons nullable INDEX, marriage_id FK→marriages nullable, birth_year smallint nullable, death_year smallint nullable, birth_place, current_place, burial_place (varchar 120), verification enum(documented, oral_tradition, historical_source), verification_source varchar(255), is_locked bool, bio text, phone varchar(20), narration_path, narration_title, narration_duration_sec smallint, version int unsigned default 1, tree_version bigint INDEX, merged_into_id FK nullable, created_by/updated_by FK→users, timestamps, deleted_at (soft delete).
- **marriages**: id, husband_id FK→persons INDEX, wife_name varchar(150), origin_type enum(inside, outside) (app labels: داخل العائلة/القبيلة / من خارج العائلة/القبيلة), `order` tinyint, version, tree_version, timestamps, deleted_at.
- **change_requests**: id, type enum(add, edit), person_id FK nullable (edit target), payload json, base_version int nullable, status enum(pending, approved, rejected) INDEX, requested_by FK, reviewed_by FK nullable, reviewed_at, review_note, resulting_person_id FK nullable, timestamps.
- **events**: id, type enum(new_birth, gathering, death_notice), title varchar(150), details text, event_date date nullable, created_by FK, timestamps. (Replaces today's free text dates like `اليوم`; the app formats them relative.)
- **settings**: key varchar PK, value json. Keys: `hide_sensitive_for_members` (default true), `tree_version` (bigint counter).
- **audit_logs**: id, user_id FK, action varchar(40) (person.created, person.updated, person.merged, marriage.created, request.approved, request.rejected, narration.uploaded, user.updated, settings.updated), subject_type, subject_id, before json, after json, ip, created_at. INDEX(subject_type, subject_id).
- **exports**: id, user_id, format enum(json, gedcom), status enum(queued, done, failed), path, include_sensitive bool, error, timestamps.
- **device_tokens** (phase 2, push): id, user_id, token, platform, timestamps.
- Sanctum `personal_access_tokens`, `jobs`, `failed_jobs`, `cache`.

## Review Focus

1. **A member reads a living person's phone through any path** (snapshot, detail, search, export, approved-request payload) → `null` + `masked` everywhere. Pinned by `SensitiveDataLeakTest` in Task 5, which loops over every GET endpoint.
2. **Cycle through an edit** (setting سالم's father to المهدي), or through approving an old edit request after the tree changed → `422` "لا يمكن جعل أحد الذرية أباً لجده." at approval time too. Pinned in Tasks 3 and 8.
3. **Stale snapshot after a merge** → delta lists the duplicate in `deleted.persons`. The app drops it, and a detail screen open on it shows "هذا السجل لم يعد موجوداً". Pinned in Tasks 9 and 16.
4. **Supervisor moves a person out of their branch** (edits `father_id` to someone outside their branch) → `403` "خارج نطاق الفرع المخصص لك". Both the old and the new father must be in scope. Pinned in Task 5.
5. **Arabic search spelling variants** (`ابراهيم` finds `إبراهيم`, `مختاره` does not crash) → Task 3 normalizer tests and Task 16 client search tests.

---

## File Structure

```
backend/                                   (new Laravel app)
  app/Enums/{Role,Verification,Gender,OriginType,EventType,ChangeRequestStatus}.php
  app/Models/{User,Person,Marriage,ChangeRequest,Event,AuditLog,Export,Setting}.php
  app/Support/ArabicNormalizer.php
  app/Services/{LineageService,PersonWriter,MergeService,TreeVersion,AuditLogger,GedcomExporter,JsonExporter}.php
  app/Policies/{PersonPolicy,ChangeRequestPolicy,EventPolicy,UserPolicy}.php
  app/Http/Controllers/Api/V1/{Auth,Me,Tree,Person,Marriage,ChangeRequest,Merge,Event,Stats,Setting,User,Narration,Export,AuditLog}Controller.php
  app/Http/Requests/{StorePersonRequest,UpdatePersonRequest,...}.php
  app/Http/Resources/{PersonLiteResource,PersonResource,MarriageResource,...}.php
  app/Jobs/GenerateExport.php
  app/Console/Commands/CreateAdmin.php            (php artisan nasab:create-admin)
  database/migrations/*  database/seeders/{DevFamilySeeder (the 10 seed persons), DatabaseSeeder}.php
  routes/api.php
  tests/Feature/**  tests/Unit/**  tests/Fixtures/seed_family.php
nasab_app/lib/
  core/{config.dart, api_client.dart, api_exception.dart}
  data/api/{auth_api,tree_api,persons_api,requests_api,events_api,admin_api}.dart
  data/repositories/{family_repository.dart, api_family_repository.dart, snapshot_cache.dart}
  state/{auth_store.dart, family_store.dart (rewritten async)}
  screens/{splash_screen,login_screen,users_screen}.dart (new) + existing screens rewired
  domain/exporters.dart  → deleted (moved to server)
  data/seed_data.dart    → test-only fixture (moved to test/fixtures/)
.github/workflows/ci.yml                     (Pest + flutter test)
```

---

## Phase A — Backend

### Task 1: Laravel scaffold, MySQL, CI

**Files:** Create `backend/` (`composer create-project laravel/laravel backend`), `backend/.env.example`, `.github/workflows/ci.yml`, `backend/routes/api.php`; Test `backend/tests/Feature/HealthTest.php`.

**Produces:** `GET /api/v1/health` → `{"status":"ok"}`; Sanctum installed (`php artisan install:api`); Pest; MySQL connection with `utf8mb4_unicode_ci`; CI job with a `mysql:8.0` service running `php artisan test` and a Flutter job running `flutter test`.

- [ ] Test `it('reports health')` → 200 `{status: ok}`.
- [ ] Scaffold, configure `config/database.php` charset/collation, add the CI workflow; `php artisan test` PASS locally and in CI. Commit.

### Task 2: Schema, enums, models, dev seeder

**Files:** migrations for every table in *Database Schema*; `app/Enums/*`; `app/Models/*`; `database/seeders/DevFamilySeeder.php`; `tests/Fixtures/seed_family.php`; Test `tests/Feature/SchemaTest.php`.

**Produces:** Eloquent relations `Person::father(), children(), marriage(), marriages()` (as husband), `User::branchRoot(), linkedPerson()`; `Person` uses `SoftDeletes`; enum casts. `DevFamilySeeder` inserts exactly the 10 persons and 4 marriages from `nasab_app/lib/data/seed_data.dart` (same ids for parity tests), 3 events, and the setting `hide_sensitive_for_members=true`.

- [ ] Tests: after seeding, `Person::count() === 10`, `Marriage::count() === 4`, `Person::find(7)->father->first_name === 'عبدالله'`, `Person::find(2)->birth_year === -120`; a row with emoji or Arabic tashkeel round-trips byte-identical (utf8mb4).
- [ ] Implement, PASS, commit.

### Task 3: ArabicNormalizer + LineageService (parity with `genealogy.dart`)

**Files:** `app/Support/ArabicNormalizer.php`, `app/Services/LineageService.php`, `app/Observers/PersonObserver.php` (fills `*_normalized`); Tests `tests/Unit/ArabicNormalizerTest.php`, `tests/Feature/LineageServiceTest.php`.

**Produces:**
- `ArabicNormalizer::normalize(string): string` — maps أإآ→ا, ة→ه, ى→ي; strips U+064B–U+0652 and U+0640; trims and collapses whitespace.
- `LineageService::ancestorIds(int $id): array` (self first; one `WITH RECURSIVE` query, depth cap 500, cycle-safe), `isUnder(int $id, int $ancestorId): bool`, `wouldCreateCycle(int $personId, ?int $newFatherId): bool`.

- [ ] Tests (copy expectations from `nasab_app/test/genealogy_test.dart`): `ancestorIds(7) === [7,6,4,3,2,1]`; `isUnder(7,4)` true, `isUnder(9,4)` false, `isUnder(4,4)` true; after forcing a cycle with raw SQL (1↔2), `ancestorIds(1)` terminates and returns `[1,2]`; `wouldCreateCycle(4, 7)` true; `wouldCreateCycle(9, 6)` false; `normalize('إبراهيم') === normalize('ابراهيم')`; `normalize('مُخْتَار') === 'مختار'`.
- [ ] Implement, PASS, commit.

### Task 4: Authentication

**Files:** `AuthController`, `MeController`, `app/Console/Commands/CreateAdmin.php`, route throttle; Tests `tests/Feature/AuthTest.php`.

**Produces:** `POST /auth/login {phone, password, device_name}` → `{token, user}`; `POST /auth/logout`; `GET /me` → `{id,name,phone,role,role_label,scope_label,branch_root_person_id,linked_person_id,capabilities:{direct_edit,edit_locked,approve,merge,view_sensitive}}` (capability values from `nasab_app/lib/models/app_role.dart`); `PUT /me/password {current_password,password,password_confirmation}`. Inactive users get `403` "الحساب موقوف.". Login throttled to 5/min per phone+IP. `scope_label` for a supervisor = `"فرع " + branchRoot.first_name`.

- [ ] Tests: wrong password → 422 `"بيانات الدخول غير صحيحة."`; 6th attempt → 429; `/me` without token → 401; supervisor scope_label `"فرع سالم"`; `nasab:create-admin` creates a `super_admin`.
- [ ] Implement, PASS, commit.

### Task 5: Authorization & privacy (parity with `permissions.dart`)

**Files:** `app/Policies/PersonPolicy.php`, `app/Http/Resources/PersonLiteResource.php`, `PersonResource.php`, `app/Support/SensitiveFields.php`; Tests `tests/Feature/PersonPolicyTest.php`, `tests/Feature/SensitiveDataLeakTest.php`.

**Produces:** `PersonPolicy::update(User, Person): Response` and `addChild(User, Person $father): Response` with the same rules and Arabic reasons as `canModify` / `canAddChild`, but using `$user->branch_root_person_id` instead of id 4. Update by a supervisor also requires the new `father_id` to be in scope. The result also says `direct` vs `queued` (`member` → queued). `SensitiveFields::visibleTo(User): bool`. Resources null out `phone`, and `current_place` when `is_alive`, and list them in `masked`.

- [ ] Port every case of `nasab_app/test/permissions_test.dart` (admin edits locked; supervisor denied on locked سالم with the exact reason; supervisor denied on 9 with the exact reason; member allowed-queued; supervisor may add child under locked 4; supervisor denied adding under 5).
- [ ] New: supervisor editing 7 with `father_id=9` → 403 (Review Focus 4).
- [ ] `SensitiveDataLeakTest`: as a `member` with hiding on, call snapshot, changes, `persons/{6}`, `persons/search?q=عبد`, the export result, and `change-requests` (own payload ok) → the string `+218-91-0000001` appears in no response body. With hiding off, it appears in `persons/6`.
- [ ] Implement, PASS, commit.

### Task 6: Tree snapshot & delta sync

**Files:** `app/Services/TreeVersion.php`, `TreeController`; Test `tests/Feature/TreeSyncTest.php`.

**Produces:** `TreeVersion::bump(): int` (atomic `UPDATE settings ... value = value + 1` inside the caller's transaction, stamps `tree_version` on touched rows). `GET /tree/snapshot` (ETag = `"v{version}-{viewerPrivacyClass}"`); `GET /tree/changes?since=` (includes soft-deleted ids; `410` when `since` is below the oldest retained version — retain everything for v1, so 410 only for `since > current`).

- [ ] Tests: snapshot has 10 persons + 4 marriages and `version`; a second call with `If-None-Match` → 304; after editing person 9, `changes?since=v` returns only person 9; after a merge, `deleted.persons` contains the duplicate; a member's snapshot hides `current_place` of living persons.
- [ ] Implement, PASS, commit.

### Task 7: Persons write path, marriages, search, detail

**Files:** `PersonController`, `MarriageController`, `app/Services/PersonWriter.php`, `StorePersonRequest`, `UpdatePersonRequest`, `StoreMarriageRequest`; Tests `tests/Feature/PersonWriteTest.php`, `PersonReadTest.php`.

**Produces:**
- `PersonWriter::create(User, array): Person|ChangeRequest` and `update(User, Person, array, int $version): Person|ChangeRequest` — policy check, cycle check, transaction, audit, version bump.
- Validation (Arabic messages): `first_name` required, max 80 → "يرجى إدخال الاسم الأول."; `father_id` required on create and must exist → "يرجى اختيار الأب في السلسلة."; `marriage_id` nullable and must belong to `father_id`; `birth_year`/`death_year` integers between -5000 and the current year → "السنة في المستقبل"; `death_year >= birth_year` → "سنة الوفاة قبل سنة الميلاد."; `phone` matches `^\+?[0-9\-]{7,20}$`; `is_locked` settable only by super_admin.
- `GET /persons/{id}` (full + `can`), `GET /persons/search?q=` (normalized prefix and contains on name and nickname, plus place when visible, limit 30), `POST /persons/{id}/marriages {wife_name, origin_type}` (order = next).

- [ ] Tests: admin create → 201 with a server id; member create → 202 and the persons count is unchanged; stale `version` on PUT → 409; marriage from another father → 422; `search?q=ابراهيم` returns person 8; a merged (soft-deleted) id → 404 `"هذا السجل لم يعد موجوداً (ربما تم دمجه)."`.
- [ ] Implement, PASS, commit.

### Task 8: Review queue

**Files:** `ChangeRequestController`, `ChangeRequestPolicy`; Test `tests/Feature/ChangeRequestTest.php`.

**Produces:** `GET /change-requests?status=&mine=` (admin sees all; others see only their own), `GET /change-requests/count?status=pending`, `POST /{id}/approve` and `POST /{id}/reject {note?}` (super_admin only → otherwise 403 "الاعتماد متاح للإدارة العليا فقط."). Approval re-validates the payload against the **current** tree (cycle, father exists, marriage belongs to father). An edit request whose `base_version` is behind the person's version is still applied, but the response carries `warning:"تم تعديل السجل بعد تقديم الطلب"`.

- [ ] Tests: approve an add → the person exists and `resulting_person_id` is set; reject → no person and `status=rejected`; approving an edit that now creates a cycle → 422 (Review Focus 2); a member approving → 403; a second approval of the same request → 409 "تمت معالجة هذا الطلب مسبقاً.".
- [ ] Implement, PASS, commit.

### Task 9: Merge

**Files:** `app/Services/MergeService.php`, `MergeController`; Test `tests/Feature/MergeTest.php`.

**Produces:** `POST /persons/{dup}/merge {target_id}` (super_admin). In one transaction: re-parent children, move marriages (`husband_id`), move narration if the target has none, repoint `users.linked_person_id` / `branch_root_person_id`, set `merged_into_id` and soft delete, audit with before/after, bump the version. Errors reuse the Arabic messages of `mergePersons` (same id; unknown; target is a descendant).

- [ ] Port the merge cases from `permissions_test.dart` and `family_store_test.dart`; add: a supervisor whose `branch_root_person_id` was the duplicate now points at the target; delta lists the duplicate as deleted (Review Focus 3).
- [ ] Implement, PASS, commit.

### Task 10: Events, settings, location stats

**Files:** `EventController`, `EventPolicy`, `SettingController`, `StatsController`; Tests `tests/Feature/{EventTest,SettingTest,StatsTest}.php`.

**Produces:** `GET /events` (paginated, newest first), `POST /events {type,title,details,event_date?}` (super_admin and supervisor; empty title → "يرجى كتابة عنوان للإشعار."), `DELETE /events/{id}` (admin or author); `GET /settings` and `PUT /settings {hide_sensitive_for_members}` (super_admin; also bumps the tree version, because snapshot contents change); `GET /stats/locations` → `[{place,count}]` sorted desc, null → "غير محدد", counting **all** persons whatever the viewer.

- [ ] Tests: a member POST event → 403; the settings toggle changes what a member's `/persons/6` returns; locations for the seed has `البيضاء: 4`, `طرابلس: 2`.
- [ ] Implement, PASS, commit.

### Task 11: User management

**Files:** `UserController`, `UserPolicy`, `StoreUserRequest`, `UpdateUserRequest`; Test `tests/Feature/UserManagementTest.php`.

**Produces:** `GET /users`, `POST /users {name, phone, role, branch_root_person_id?, linked_person_id?, password}`, `PUT /users/{id}` (same fields + `is_active`). A supervisor without a branch → 422 "يجب تحديد الفرع للمشرف.". An admin cannot demote or deactivate themselves when they are the last active super_admin → 422.

- [ ] Tests for each rule above; non-admin → 403; deactivating revokes all of that user's tokens.
- [ ] Implement, PASS, commit.

### Task 12: Audio narrations

**Files:** `NarrationController`; `config/filesystems.php` disk `narrations` (local private in dev, S3-compatible in production); Test `tests/Feature/NarrationTest.php`.

**Produces:** `POST /persons/{id}/narration` multipart `{file, title}` — mimes mp3/m4a/aac/ogg/wav, max 20 MB, duration read with `getID3` → `narration_duration_sec`; requires `PersonPolicy::update` with `direct` (a member gets 403 "رفع المرويات متاح للمشرفين والإدارة."). `DELETE` the same path. The detail response gives `narration.url` = temporary signed route `GET /narrations/{person}` valid for 30 minutes and streamed with Range support.

- [ ] Tests (`Storage::fake`): upload → file stored, `has_narration` true in delta; an expired signed URL → 403; a 25 MB file → 422.
- [ ] Implement, PASS, commit.

### Task 13: Server exports (JSON & GEDCOM)

**Files:** `app/Services/{JsonExporter,GedcomExporter}.php`, `app/Jobs/GenerateExport.php`, `ExportController`; Test `tests/Feature/ExportTest.php`.

**Produces:** a PHP port of `nasab_app/lib/domain/exporters.dart` with identical output structure (GEDCOM 5.5.1, `0 HEAD` … `0 TRLR`, `1 CHAR UTF-8`, families keyed by marriage, synthetic family per father otherwise). `POST /exports {format}` → `202 {id,status:"queued"}`; `GET /exports/{id}` → `{status, download_url?}` (signed, 15 minutes). Sensitive fields follow `SensitiveFields::visibleTo(requestingUser)`. Files are deleted after 24 hours by the scheduled `exports:prune`.

- [ ] Port `nasab_app/test/exporters_test.dart` assertions (masked phone `محجوب للخصوصية`; GEDCOM contains `1 NAME سالم`, `0 @I4@ INDI`, `1 HUSB @I3@`, `1 CHIL @I4@`); the job runs synchronously in the test via `Queue::fake` + manual handle; another user's export id → 403.
- [ ] Implement, PASS, commit.

### Task 14: Audit log API

**Files:** `app/Services/AuditLogger.php` (already called from Tasks 7–13; extracted here if not yet), `AuditLogController`; Test `tests/Feature/AuditLogTest.php`.

**Produces:** `GET /audit-logs?person_id=&user_id=&page=` (super_admin), each item `{action, user:{id,name}, before, after, created_at}`; secrets (`password`) are never logged.

- [ ] Tests: create, update, merge and approve each leave exactly one row with the correct `action`; a member → 403; no `password` key in any `before`/`after`.
- [ ] Implement, PASS, commit.

---

## Phase B — Flutter integration (screen by screen)

### Task 15: Networking core, auth, Splash & Login screens (screen 0)

**Files:** `lib/core/{config.dart, api_client.dart, api_exception.dart}`, `lib/data/api/auth_api.dart`, `lib/state/auth_store.dart`, `lib/screens/{splash_screen,login_screen}.dart`, modify `lib/main.dart`, `lib/app.dart`; Tests `test/core/api_client_test.dart`, `test/screens/login_screen_test.dart`.

**Interfaces — Produces:**
- `AppConfig.apiBaseUrl` from `String.fromEnvironment('API_BASE_URL')` (asserts non-empty in release builds).
- `ApiClient(Dio)` with `get/post/put/delete<T>`, Bearer interceptor reading the token from `flutter_secure_storage` key `nasab_token`; throws `ApiException {int status, String message, Map<String,List<String>> fieldErrors}`; on 401 calls `AuthStore.onUnauthorized`.
- `AuthStore extends ChangeNotifier`: `AuthStatus status (unknown, signedOut, signedIn)`, `Me? me`, `Future<String?> login(phone, password)` (returns an Arabic error or null), `logout()`, `bootstrap()`.
- `Me` model mirrors `GET /me`; `AppRole` gains `static AppRole fromApi(String)`, and **branch scope is carried on `Me`**, not on the enum.
- App routing: `unknown → SplashScreen`, `signedOut → LoginScreen`, `signedIn → HomeShell`. Login UI uses the existing theme: logo, Amiri title «نسب برعاص», phone field (LTR), password field, gold submit button.

- [ ] Tests with `http_mock_adapter`: 422 maps `message` → `ApiException.message`; 401 triggers `onUnauthorized`; the login screen shows "بيانات الدخول غير صحيحة." on 422 and navigates to `HomeShell` on 200.
- [ ] Implement, `flutter analyze` clean, PASS, commit.

### Task 16: Repository, snapshot cache, async FamilyStore — Dashboard, Tree, Kinship reads (screens 1, 2, 3, 6)

**Files:** `lib/data/repositories/{family_repository.dart, api_family_repository.dart, snapshot_cache.dart}`, `lib/data/api/{tree_api,events_api}.dart`, rewrite `lib/state/family_store.dart`; modify `home_shell.dart`, `dashboard_screen.dart`, `tree_screen.dart`, `kinship_screen.dart`, `widgets/page_header.dart`; move `lib/data/seed_data.dart` → `test/fixtures/seed_data.dart`; Tests `test/data/api_family_repository_test.dart`, `test/state/family_store_test.dart` (rewritten), `test/widget_smoke_test.dart` (uses `FakeFamilyRepository`).

**Interfaces — Produces:**
- `abstract class FamilyRepository { Future<TreeSnapshot> snapshot(); Future<TreeDelta> changes(int since); Future<PersonDetail> person(int id); Future<WriteResult> createPerson(PersonDraft); Future<WriteResult> updatePerson(int id, PersonDraft, int version); Future<Marriage> addMarriage(int fatherId, String wifeName, OriginType); Future<List<FamilyEvent>> events(); Future<FamilyEvent> postEvent(...); Future<Map<String,int>> locations(); ... }` — one method per endpoint used by Tasks 16–19.
- `WriteResult = sealed { Applied(Person) | Queued(int requestId, String message) }`.
- `SnapshotCache` stores the last snapshot JSON + version in a file under `getApplicationSupportDirectory()` (no longer `shared_preferences`, which is meant for small values).
- `FamilyStore(repo, auth)`: `LoadState state (loading, ready, error)`, `String? error`, `Genealogy genealogy` (built from the snapshot), `Future<void> refresh()` (delta, falls back to the snapshot on 410), `select(int)` (local), `events`, `locations`, `pendingCount`. **Removed:** `setRole`, `resetToSeed`, `toggleHideSensitive` (moved to the admin API), local id generation.
- `Person` gains `int version`, `bool hasNarration`, `List<String> masked`; `firstNameNormalized` computed with a Dart `ArabicNormalizer` (same rules as Task 3) and used by `Genealogy.search`.
- Screens: pull-to-refresh (`RefreshIndicator`) on Dashboard, Tree and Kinship; skeleton while `loading`; an error card with a «إعادة المحاولة» button; an offline banner «وضع عدم الاتصال — آخر تحديث …» when serving the cache.

- [ ] Tests: cold start with no cache → snapshot call → `ready`; warm start → cache rendered first, then `changes?since=`; a delta with `deleted.persons:[10]` removes 10 and moves selection to the person's father or the first person (Review Focus 3); a 410 triggers a full snapshot; `search('ابراهيم')` finds `إبراهيم` (Review Focus 5); all existing genealogy tests still pass unchanged.
- [ ] Implement, PASS, commit.

### Task 17: Person detail + real narration player (screen 4)

**Files:** modify `lib/screens/person_detail_screen.dart`; `lib/data/api/persons_api.dart`; Test `test/screens/person_detail_screen_test.dart`.

**Produces:** the detail screen loads `repo.person(id)` (lite data from the snapshot renders instantly, full fields fill in when loaded). `InfoRow(masked:)` is driven by the server `masked` list, not client logic. Edit FAB visibility and label come from `can.update` / `can.direct`; `can.reason` is shown when denied. `_AudioCard` uses `just_audio` with `narration.url`, re-fetches the detail when the URL has expired (403). Admin and supervisor get «رفع مروية» (file_picker → multipart upload with a progress indicator) and «حذف». A super_admin sees a «السجل» section from `GET /audit-logs?person_id=`. A 404 shows the existing «هذا السجل لم يعد موجوداً (ربما تم دمجه).».

- [ ] Widget tests with `FakeFamilyRepository`: a masked phone shows «محجوب حسب الصلاحية»; `can.update=false` hides the FAB and shows the reason; 404 → the empty-state text.
- [ ] Implement, PASS, commit.

### Task 18: Person form → API (screen 5)

**Files:** modify `lib/screens/person_form_screen.dart`; Test `test/screens/person_form_screen_test.dart`.

**Produces:** `_submit` becomes async with a loading state on the button. `Applied` → toast «تمت إضافة الفرد مباشرة واعتماده في الشجرة.» / «تم حفظ التعديلات.», pop, `store.refresh()`. `Queued` → toast with the server message, pop. `ApiException` 422 → `fieldErrors` mapped onto the matching `TextFormField` (`first_name`→name, `birth_year`, `death_year`, `phone`, `father_id`); 403 → toast message; 409 → dialog «تم تعديل هذا السجل من مستخدم آخر» with «تحديث» (reload the person, keep the user's typed values). The «بطن جديد» dialog calls `repo.addMarriage` and selects the returned id. Edit sends `version`.

- [ ] Tests: server 422 on `birth_year` shows the server message under that field; 202 pops with the queued message; 409 opens the conflict dialog.
- [ ] Implement, PASS, commit.

### Task 19: Admin screen rewire + Users screen (screen 7)

**Files:** modify `lib/screens/admin_screen.dart`; create `lib/screens/users_screen.dart`, `lib/data/api/{requests_api,admin_api}.dart`; Tests `test/screens/admin_screen_test.dart`, `test/screens/users_screen_test.dart`.

**Produces** (sections in order):
1. «حسابي» — name, role pill, scope (`me.scopeLabel`), change password, «تسجيل الخروج». **Replaces** the role `SegmentedButton`.
2. Capability list — from `me.capabilities` (same `_Capability` widget).
3. «إدارة المستخدمين» tile → `UsersScreen` (super_admin only): list, invite form (name, phone, role, branch via `PersonField`, linked person, temporary password), edit, deactivate.
4. Privacy switch — `GET/PUT /settings`, super_admin only (others see the state read-only).
5. Pending queue — `GET /change-requests?status=pending`, approve/reject (reject asks for an optional note), with a diff view for edits (old → new per changed field). Members see «طلباتي» with status chips instead.
6. Merge tool — `POST /persons/{dup}/merge`, keeps the confirm dialog, then `store.refresh()`.
7. Export — JSON/GEDCOM → `POST /exports`, poll every 2 s up to 60 s with a progress sheet, then `url_launcher` opens `download_url`; failure → toast.
8. **Delete** «استعادة البيانات الأولية».
9. About card — unchanged.

- [ ] Tests: a member sees «طلباتي» and no merge/users sections; approving calls the API and removes the item; the export flow handles queued→done.
- [ ] Implement, PASS, commit.

### Task 20: Dashboard events write path (screen 2)

**Files:** modify `lib/screens/dashboard_screen.dart`; Test in `test/screens/dashboard_screen_test.dart`.

**Produces:** the «نشر إشعار» button is visible only for super_admin and supervisor. The dialog gains an optional date picker. Submit → `repo.postEvent`. The feed shows `event_date` relative («اليوم»، «أمس»، date otherwise) via `intl` with locale `ar`. Long-press on an event → delete (author/admin). Infinite scroll on the feed.

- [ ] Tests: a member doesn't see the add button; posting adds the event to the top of the list; relative date formatting for today and yesterday.
- [ ] Implement, PASS, commit.

---

## Phase C — Production

### Task 21: Deployment, security, backups, observability

**Files:** `backend/deploy/{nginx.conf, supervisor-queue.conf, backup.sh}`, `backend/config/cors.php`, `docs/operations.md`.

**Produces / checklist** (each item verified by a command in `docs/operations.md`):
- Server: Ubuntu LTS, Nginx + PHP-FPM 8.3, MySQL 8 (dedicated DB user with only the needed privileges), HTTPS (Let's Encrypt), HSTS. `APP_DEBUG=false`, `APP_ENV=production`.
- Laravel: `config:cache`, `route:cache`, queue worker under Supervisor, scheduler cron (`exports:prune`, `sanctum:prune-expired`). Sanctum token expiry 90 days.
- Security: login throttle (Task 4) plus a global API throttle of 120/min/user; CORS limited to the web app origin; upload mime sniffing; `.env` never committed.
- Backups: nightly `mysqldump --single-transaction` + narration storage sync to off-site storage, 30-day retention, and a **restore drill** documented and run once before launch.
- Observability: Sentry (or similar) on both Laravel and Flutter; Laravel log channel `daily`; uptime check on `/api/v1/health`.
- Data migration: `php artisan nasab:import-json path.json` imports a JSON export from the current app (the device's `nasab_state_v1`) so data people already entered locally isn't lost. Ids are remapped; father and marriage links are preserved.
- Privacy: a written policy screen in the app (living persons' data, who can see phones); an admin can delete a living person's phone and current place on request.

- [ ] Run the checklist on staging; the restore drill passes; `nasab:import-json` imports the 10-person seed export with an identical tree (`ancestorIds(7)` matches).
- [ ] Commit.

### Task 22: App release builds

**Files:** `nasab_app/android/app/build.gradle(.kts)` signing config, `nasab_app/android/key.properties` (git-ignored), `nasab_app/lib/core/config.dart` flavors, `docs/release.md`.

**Produces:** `flutter build appbundle --dart-define=API_BASE_URL=https://api.<domain>/api/v1` with release signing; app id `ly.baraas.nasab_app`; version from `pubspec.yaml`; iOS build documented (needs a Mac); web build served from the same domain if desired (CORS from Task 21). Network security config: HTTPS only.

- [ ] A release AAB installs on the emulator and logs in against staging; `flutter analyze` clean; all tests PASS.
- [ ] Commit.

### (Optional) Task 23: Push notifications

FCM via `firebase_messaging`; `POST /devices {token, platform}`; notify all members on a new event, and the requester when their change request is approved or rejected. Schedule only after Tasks 1–22 ship.

---

## Open decisions for you (defaults chosen so the plan stands)

1. **Login method** — default: phone + password, accounts created by an admin (D4). Alternative: SMS OTP (needs a Libyan-capable SMS provider and has a per-message cost).
2. **Hosting** — default: a single VPS (Nginx/PHP/MySQL). Alternatives: Laravel Forge or Cloud, or managed MySQL.
3. **Female lineage** — the current app is patrilineal (male children only, `mother_id` unused). The schema keeps `gender`; recording daughters would need UI work not covered here.
