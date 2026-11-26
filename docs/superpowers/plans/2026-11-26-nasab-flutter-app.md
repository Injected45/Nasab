# Nasab Baraas Flutter App Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Port the single-file React prototype `index (2).html` ("نسب برعاص") into a complete, redesigned, Arabic-first (RTL) Flutter app.

**Architecture:** Pure-Dart domain layer (models + genealogy algorithms + permissions + exporters) fully unit-tested; one `FamilyStore` ChangeNotifier (via `provider`) owns state and persists it to `shared_preferences` as JSON; UI is Material 3 with an emerald/gold theme, 4-tab shell plus pushed detail/form screens.

**Tech Stack:** Flutter 3.41 / Dart 3.11, `provider`, `shared_preferences`, `google_fonts` (Cairo + Amiri), `flutter_localizations`.

**Spec:** `index (2).html` (the prototype is the spec — all data, roles, labels and features come from it).

## Global Constraints

- Project lives in `nasab_app/`, package name `nasab_app`.
- Whole app is RTL, locale `ar`; all user-facing copy in Arabic, reusing prototype wording where it exists.
- Palette (from prototype): emerald-950 `#052319`, emerald-900 `#083828`, emerald-800 `#0C4D37`, emerald-700 `#116649`, emerald-100 `#E6F4EE`, gold-600 `#B88A28`, gold-500 `#D4A63A`, gold-400 `#E7BE5B`, gold-100 `#FBF4E2`, sand-50 `#F8F7F3`, ink-900 `#12201A`, ink-500 `#687B72`, danger `#B42318`.
- Fonts: Cairo (body), Amiri 700 (brand/headings).
- Seed data: the 10 persons, 4 marriages, 3 events and 3 roles exactly as in the prototype.
- No financial records (prototype's "about" promise).

## Review Focus

1. Merging a duplicate that has children / is selected / is referenced in kinship → children re-parented, selection falls back to target, nothing crashes.
2. Cycles in `fatherId` (bad data) → ancestor walks terminate.
3. Member role adds a person → goes to pending queue, not the tree; approve moves it in.
4. Branch supervisor editing outside Salim (id 4) branch or a locked ancestor → refused with the prototype's reason text.
5. Restarting the app → state restored from storage; corrupt storage → falls back to seed.

---

### Task 1: Scaffold + models + seed data

**Files:** Create `nasab_app/` via `flutter create --org ly.baraas --project-name nasab_app --platforms android,ios,web,windows nasab_app`; `lib/models/{person,marriage,family_event,app_role}.dart`; `lib/data/seed_data.dart`; Test `test/models_test.dart`.

**Interfaces — Produces:**
- `enum Verification { documented, oralTradition, historicalSource }` with `.label` (موثق / متواتر / مصدر تاريخي).
- `class Person` immutable, fields mirroring prototype (`id:int, firstName, nickname?, gender, isAlive, fatherId?, marriageId?, birthYear?, deathYear?, birthPlace?, currentPlace?, burialPlace?, verification, verificationSource?, isLocked, bio?, phone?, audioTitle?, audioDuration?`), `copyWith`, `toJson`/`fromJson`.
- `class Marriage {id, husbandId, wifeName, originType, order}` + json.
- `class FamilyEvent {id, type: EventType(newBirth, gathering, deathNotice), title, details, date}` + json.
- `enum AppRole { superAdmin, branchSupervisor, member }` with `label, canDirectEdit, canEditLocked, canApprove, canMerge, canViewSensitive, scopeLabel` (values from `ROLES_CONFIG`).
- `seedPersons`, `seedMarriages`, `seedEvents`.

- [ ] Test: `Person.fromJson(p.toJson()) == p` field-wise for every seed person; `seedPersons.length == 10`.
- [ ] Implement, run `flutter test test/models_test.dart` → PASS. Commit.

### Task 2: Genealogy domain

**Files:** Create `lib/domain/genealogy.dart`; Test `test/genealogy_test.dart`.

**Interfaces — Produces** (class `Genealogy(List<Person>, List<Marriage>)`):
- `List<Person> ancestorsOf(int id)` — self first, up to root; cycle-safe.
- `List<Person> childrenOf(int id)`; `List<BatnGroup> childrenByBatn(int id)` (`BatnGroup{Marriage? marriage, String title, List<Person> children}` sorted by birth year, null last; title `"${wifeName} (${originType})"` or `ذرية غير مصنفة ببطن`).
- `bool isUnder(int id, int ancestorId)`.
- `KinshipResult? kinship(int a, int b)` → `{Person common, int stepsA, int stepsB, String relationAr}`; relationAr: 0/0 نفس الشخص, 0/1 أب/ابن direction, 0/2 جد/حفيد, 1/1 أخ, 1/2 عم/ابن أخ, 2/2 ابن عم, else `قريب من الدرجة (a+b)`.
- `List<Person> search(String q)` on name/nickname/currentPlace.
- `Map<String,int> locations()` (`غير محدد` for null).
- `int generationDepth(int id)`.

- [ ] Tests: ancestors of 7 = [7,6,4,3,2,1]; childrenByBatn(3) has 2 groups (101: سالم + مكرر, 102: مختار); kinship(7,9) common=3, steps 3/3; kinship(6,7) relation `أب`… ; cycle data terminates; search('طرابلس') returns 8,9.
- [ ] Implement, test PASS, commit.

### Task 3: Permissions + merge + exporters

**Files:** `lib/domain/permissions.dart`, `lib/domain/exporters.dart`; Tests `test/permissions_test.dart`, `test/exporters_test.dart`.

**Interfaces — Produces:**
- `EditDecision canModify(AppRole role, Person target, Genealogy g)` → `{bool ok, bool direct, String? reason}`; reasons verbatim from prototype; supervisor branch root `kSupervisorBranchRootId = 4`.
- `List<Person> mergePersons(List<Person>, {required int duplicateId, required int targetId})` — re-parents children, drops duplicate; throws `ArgumentError` if equal ids.
- `String exportJson(List<Person>, {required bool includeSensitive})`, `String exportGedcom(List<Person>, List<Marriage>)` (valid `0 HEAD`…`0 TRLR`, `INDI` with `NAME`, `BIRT/DATE`, `FAMC`; `FAM` per father with `HUSB`/`CHIL`).

- [ ] Tests for Review Focus 1, 4; JSON masks phone as `محجوب للخصوصية` when not sensitive; GEDCOM starts `0 HEAD`, ends `0 TRLR`, contains `1 NAME سالم`.
- [ ] Implement, PASS, commit.

### Task 4: FamilyStore (state + persistence)

**Files:** `lib/state/family_store.dart`; Test `test/family_store_test.dart`.

**Interfaces — Produces** `FamilyStore extends ChangeNotifier`:
`persons, marriages, events, pending (List<PendingRequest{id, Person record, String by}>), role, hideSensitiveForMembers, selectedId, genealogy, showSensitive`;
`static Future<FamilyStore> load(SharedPreferences)`; `String? addPerson(Person)` returns toast message (direct vs pending); `updatePerson(Person)`; `approve(int reqId)`; `reject(int reqId)`; `String merge(int dup, int target)`; `setRole`, `toggleSensitive`, `select(int)`, `postEvent(FamilyEvent)`, `resetToSeed()`. Persists after each mutation under key `nasab_state_v1`.

- [ ] Tests (with `SharedPreferences.setMockInitialValues`): Review Focus 3, 5; merge selected duplicate → selection = target.
- [ ] Implement, PASS, commit.

### Task 5: Theme + shared widgets

**Files:** `lib/theme/app_theme.dart` (`AppColors`, `AppTheme.light()`), `lib/widgets/{logo.dart (CustomPainter port of SVG), section_card.dart, pill_badge.dart, person_avatar.dart, verification_chip.dart}`.

- [ ] Port logo SVG paths to `NasabLogo({double size})` CustomPainter. Commit.

### Task 6: Screens (redesign)

**Files:** `lib/main.dart`, `lib/app.dart`, `lib/screens/{home_shell, dashboard_screen, tree_screen, person_detail_screen, person_form_screen, kinship_screen, admin_screen}.dart`; Test `test/widget_smoke_test.dart`.

Redesign layout:
- **الرئيسية**: hero header with logo + greeting + role pill, stat tiles (أفراد، أجيال، بطون، مواطن), search, events feed with post action.
- **الشجرة**: segmented toggle — "عمود النسب" (vertical timeline of ancestors with connector line) / "الذرية" (batn groups of selected person); tap → person detail.
- **القرابة**: two person pickers (bottom-sheet searchable), result card with visual two-branch path to common ancestor + Arabic relation; map-of-locations bars below.
- **الإدارة**: role switcher (segmented), privacy switch, pending queue (approve/reject), merge tool, export (JSON/GEDCOM → dialog with copy-to-clipboard), reset data, about.
- **Person detail**: SliverAppBar, info grid, masked sensitive fields, audio-narration card, children, ancestors chain chips, edit FAB (gated by `canModify`).
- **Person form**: add/edit with validation (name required, year numeric), father picker, marriage picker filtered to father's marriages (fallback all), verification dropdown.

- [ ] Smoke test: app pumps, shows `نسب برعاص`, tapping each nav tab shows its title. PASS.
- [ ] `flutter analyze` → no issues. `flutter build web` succeeds. Commit.
