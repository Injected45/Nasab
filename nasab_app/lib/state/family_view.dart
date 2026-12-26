import '../data/offline_pack.dart';
import '../data/repositories/family_repository.dart';
import '../domain/accounts.dart';
import '../models/app_role.dart';
import '../models/family_document.dart';
import '../models/family_event.dart';
import '../models/marriage.dart';
import '../models/person.dart';
import '../models/suggestion.dart';
import 'outbox.dart';

/// What the app shows: the server's rows and lists, with the writes that are
/// still on this device laid over them ([apply]). Each rule does what the
/// server will do with the same write, and doing it twice changes nothing.
class FamilyView {
  FamilyView({
    required Map<int, Person> persons,
    required Map<int, Marriage> marriages,
    List<FamilyEvent> events = const [],
    OfflinePack? pack,
    this.hideSensitive = true,
    this.author,
    this.authorId,
  }) : persons = {...persons},
       marriages = {...marriages},
       events = [...events],
       private = {...?pack?.private},
       media = {...?pack?.media},
       requests = [...?pack?.requests],
       users = [...?pack?.users],
       suggestions = [...?pack?.suggestions],
       documents = [...?pack?.documents];

  final Map<int, Person> persons;
  final Map<int, Marriage> marriages;
  final List<FamilyEvent> events;

  /// Person id → the private fields known here. One that is missing is unknown.
  final Map<int, Map<String, dynamic>> private;
  final Map<int, PersonMedia> media;
  final List<ChangeRequestItem> requests;
  final List<UserAccount> users;

  /// A super admin: every suggestion. Anyone else: his own. Newest first.
  final List<Suggestion> suggestions;

  /// «الوثائق والمصادر», newest first.
  final List<FamilyDocument> documents;
  bool hideSensitive;

  /// The signed-in account's name, for the events posted here.
  final String? author;

  /// The signed-in account, for the suggestions sent here.
  final int? authorId;

  /// Whether the local record [id] made here is on show: a write that hangs on
  /// one that is not (refused, or a proposal) is not shown either.
  bool _has(int id) =>
      persons.containsKey(id) ||
      marriages.containsKey(id) ||
      events.any((e) => e.id == id) ||
      users.any((u) => u.id == id) ||
      suggestions.any((s) => s.id == id) ||
      documents.any((d) => d.id == id) ||
      media.values.any((m) => m.images.any((i) => i.id == id));

  /// Ids of [id] and everyone beneath it (through fathers, and through mothers
  /// for children recorded under their mother alone).
  Set<int> branchIds(int id) {
    final ids = <int>{id};
    var grew = true;
    while (grew) {
      grew = false;
      for (final p in persons.values) {
        final under = (p.fatherId != null && ids.contains(p.fatherId)) ||
            (p.fatherId == null && p.motherId != null && ids.contains(p.motherId));
        if (under && ids.add(p.id)) grew = true;
      }
    }
    return ids;
  }

  /// [rows]: false when the tree already comes from after the write, and only
  /// the lists beside it do not.
  void apply(PendingOp op, {bool rows = true}) {
    if (!op.needs.every(_has)) return;
    final f = op.fields;
    switch (op.kind) {
      case OpKind.createPerson || OpKind.approveAdd:
        if (rows) persons[op.id] = _row({...f, 'id': op.id, 'version': op.version});
        _typed(op);
      case OpKind.updatePerson || OpKind.approveEdit:
        final p = persons[op.id];
        if (p == null) break;
        if (rows) persons[op.id] = _row({...p.toApiLite(), ...f});
        _typed(op);
      case OpKind.addMarriage || OpKind.approveWifeAdd:
        if (!rows) break;
        final husband = f['husband_id'] as int;
        final last = marriages.values.where((m) => m.husbandId == husband).fold(0, (n, m) => m.order > n ? m.order : n);
        marriages[op.id] = Marriage.fromApi({...f, 'id': op.id, 'order': last + 1});
      case OpKind.updateMarriage || OpKind.approveWifeEdit:
        final m = marriages[op.id];
        if (rows && m != null) marriages[op.id] = Marriage.fromApi({...m.toApi(), ...f});
      case OpKind.addFather:
        final child = persons[f['child_id']];
        if (!rows || child == null || child.fatherId != null) break;
        persons[op.id] ??= _row({
          'id': op.id,
          'first_name': f['first_name'],
          'nickname': f['nickname'],
          'is_alive': false,
          'stage': child.stage,
        });
        persons[child.id] = child.copyWith(fatherId: op.id);
      case OpKind.deleteMarriage:
        // As MarriageWriter::delete: her own record goes when it was hers
        // alone, and what was proposed about her is closed.
        final wifeId = marriages[op.id]?.wifeId ?? f['wife_id'] as int?;
        final lonely = wifeId != null && (rows ? lonelyWife(wifeId, op.id) : !persons.containsKey(wifeId));
        if (rows) {
          marriages.remove(op.id);
          if (lonely) persons.remove(wifeId);
        }
        requests.removeWhere((r) => r.payload['marriage_id'] == op.id || (lonely && r.personId == wifeId));
      case OpKind.deletePerson:
        _delete({...?(f['known'] as List?)?.cast<int>(), if (rows) ...branchIds(op.id)}, rows: rows);
      case OpKind.mergePerson:
        _merge(op.id, f['target_id'] as int, rows: rows);
      case OpKind.postEvent:
        if (_has(op.id)) break;
        events.insert(
          0,
          FamilyEvent.fromApi({
            ...f,
            'id': op.id,
            'author': author == null ? null : {'name': author},
            'can_delete': true,
            'created_at': op.createdAt.toIso8601String(),
          }),
        );
      case OpKind.deleteEvent:
        events.removeWhere((e) => e.id == op.id);
      case OpKind.createUser || OpKind.updateUser:
        final i = users.indexWhere((u) => u.id == op.id);
        if (i < 0 && op.kind == OpKind.updateUser) break;
        final account = _account(op.id, f, i < 0 ? null : users[i]);
        i < 0 ? users.add(account) : users[i] = account;
        users.sort((a, b) => a.name.compareTo(b.name));
      case OpKind.deleteUser:
        users.removeWhere((u) => u.id == op.id);
      case OpKind.setPrivacy:
        hideSensitive = f['hide_sensitive_for_members'] as bool;
      case OpKind.uploadImage:
        final m = media[op.personId] ?? const PersonMedia();
        if (_has(op.id) || !persons.containsKey(op.personId)) break;
        media[op.personId!] = m.copyWith(
          images: [...m.images, SourceImage(id: op.id, title: f['title'] as String, file: f['file'] as String?)],
        );
      case OpKind.deleteImage:
        final m = media[op.personId];
        if (m == null) break;
        media[op.personId!] = m.copyWith(images: [for (final i in m.images) if (i.id != op.id) i]);
      case OpKind.uploadNarration:
        _narration(op.id, NarrationInfo(title: f['title'] as String, file: f['file'] as String?));
      case OpKind.deleteNarration:
        _narration(op.id, null);
      case OpKind.sendSuggestion:
        // Its id, once sent, may also be a person's or an account's.
        if (suggestions.any((s) => s.id == op.id)) break;
        suggestions.insert(
          0,
          Suggestion(
            id: op.id,
            title: f['title'] as String,
            body: f['body'] as String,
            createdAt: op.createdAt,
            authorId: authorId,
            authorName: author,
          ),
        );
      case OpKind.markSuggestion:
        final i = suggestions.indexWhere((s) => s.id == op.id);
        if (i < 0) break;
        suggestions[i] = suggestions[i].marked(
          status: f['status'] as String?,
          replies: f.containsKey('reply'),
          reply: f['reply'] as String?,
          at: op.createdAt,
        );
      case OpKind.uploadDocument:
        // Its id, once sent, may also be a person's or a picture's.
        if (documents.any((d) => d.id == op.id)) break;
        final name = f['filename'] as String? ?? '';
        documents.insert(
          0,
          FamilyDocument(
            id: op.id,
            title: f['title'] as String,
            note: f['note'] as String?,
            personIds: FamilyDocument.idsOf(f['person_ids']),
            ext: name.contains('.') ? name.split('.').last.toLowerCase() : '',
            createdAt: op.createdAt,
            file: f['file'] as String?,
          ),
        );
      case OpKind.updateDocument:
        final i = documents.indexWhere((d) => d.id == op.id);
        if (i >= 0) documents[i] = documents[i].edited(f);
      case OpKind.deleteDocument:
        documents.removeWhere((d) => d.id == op.id);
      case OpKind.rejectRequest || OpKind.changePassword:
        break;
    }
    // Decided: it waits for nobody any more.
    final decided = op.kind == OpKind.rejectRequest ? op.id : op.request;
    if (decided != null) requests.removeWhere((r) => r.id == decided);
  }

  void _typed(PendingOp op) {
    final typed = {
      for (final k in const ['phone', 'national_id'])
        if (op.fields.containsKey(k)) k: op.fields[k],
    };
    if (typed.isNotEmpty) private[op.id] = {...?private[op.id], ...typed};
  }

  void _narration(int personId, NarrationInfo? n) {
    final p = persons[personId];
    if (p == null) return;
    persons[personId] = p.copyWith(hasNarration: n != null);
    media[personId] = (media[personId] ?? const PersonMedia()).copyWith(narration: () => n);
  }

  /// Links into the branch from outside it are dropped, not followed.
  /// Whether the record [wifeId] is the wife of marriage [marriageId] and
  /// nothing else: no parents, no other marriage, nobody whose parent she is.
  /// Such a record goes with the marriage; kept, it would stand alone as the
  /// first name of a line.
  bool lonelyWife(int wifeId, int marriageId) {
    final w = persons[wifeId];
    return w != null &&
        w.fatherId == null &&
        w.motherId == null &&
        !marriages.values.any((m) => m.id != marriageId && (m.wifeId == wifeId || m.husbandId == wifeId)) &&
        !persons.values.any((p) => p.motherId == wifeId || p.fatherId == wifeId);
  }

  void _delete(Set<int> ids, {required bool rows}) {
    if (rows) {
      persons.removeWhere((id, _) => ids.contains(id));
      for (final p in persons.values.where((p) => ids.contains(p.motherId)).toList()) {
        persons[p.id] = p.copyWith(motherId: null);
      }
      marriages.removeWhere((_, m) => ids.contains(m.husbandId));
      for (final m in marriages.values.where((m) => ids.contains(m.wifeId)).toList()) {
        marriages[m.id] = Marriage.fromApi({...m.toApi(), 'wife_id': null});
      }
    }
    requests.removeWhere(
      (r) => ids.contains(r.personId) || ids.contains(r.payload['father_id']) || ids.contains(r.payload['mother_id']),
    );
  }

  void _merge(int dup, int target, {required bool rows}) {
    if (rows && persons.containsKey(dup) && persons.containsKey(target)) {
      for (final p in persons.values.where((p) => p.fatherId == dup || p.motherId == dup).toList()) {
        persons[p.id] = p.copyWith(
          fatherId: p.fatherId == dup ? target : p.fatherId,
          motherId: p.motherId == dup ? target : p.motherId,
        );
      }
      for (final m in marriages.values.where((m) => m.husbandId == dup || m.wifeId == dup).toList()) {
        marriages[m.id] = Marriage.fromApi({
          ...m.toApi(),
          if (m.husbandId == dup) 'husband_id': target,
          if (m.wifeId == dup) 'wife_id': target,
        });
      }
      if (persons[dup]!.hasNarration) persons[target] = persons[target]!.copyWith(hasNarration: true);
      persons.remove(dup);
    }
    final moved = media.remove(dup);
    if (moved != null) {
      final kept = media[target] ?? const PersonMedia();
      media[target] = PersonMedia(narration: kept.narration ?? moved.narration, images: [...kept.images, ...moved.images]);
    }
    for (final (i, r) in requests.indexed) {
      if (r.payload['father_id'] == dup) requests[i] = r.withPayload({...r.payload, 'father_id': target});
      // His wives move to the kept record: so do the ones proposed.
      if (r.kind.isWife && r.personId == dup) requests[i] = r.withPerson(target);
    }
    // The merge moves the columns as they are (MergeService), not through the form.
    for (final (i, u) in users.indexed) {
      final links = [u.branchRootPersonId, u.linkedPersonId, u.viewRootPersonId, u.viewBranchPersonId];
      if (!links.contains(dup)) continue;
      users[i] = _account(u.id, {
        if (u.branchRootPersonId == dup) 'branch_root_person_id': target,
        if (u.linkedPersonId == dup) 'linked_person_id': target,
        if (u.viewRootPersonId == dup) 'view_root_person_id': target,
        if (u.viewBranchPersonId == dup) 'view_branch_person_id': target,
      }, u, placed: false);
    }
  }

  /// The account as the server will describe it: a change of what it is
  /// ([AccountRules.fields]) is [placed] like UserController::place.
  UserAccount _account(int id, Map<String, dynamic> f, UserAccount? old, {bool placed = true}) {
    T pick<T>(String k, T now) => f.containsKey(k) ? f[k] as T : now;
    final role = f['role'] == null ? old!.role : AppRole.fromApi(f['role'] as String);
    final linked = pick<int?>('linked_person_id', old?.linkedPersonId);
    var scope = pick<String?>('view_scope', old?.viewScope) ?? 'all';
    var ceiling = pick<int?>('view_root_person_id', old?.viewRootPersonId);
    var wide = pick<int?>('view_branch_person_id', old?.viewBranchPersonId);
    var branch = pick<int?>('branch_root_person_id', old?.branchRootPersonId);
    if (placed && (old == null || AccountRules.fields.any(f.containsKey))) {
      if (role == AppRole.superAdmin) scope = 'all';
      if (scope != 'line') ceiling = null;
      wide = AccountRules.branchFor(viewScope: scope, linked: linked, ceiling: ceiling, branch: wide, byId: (id) => persons[id]);
      // He adds in his own branch: him and his descendants.
      branch = role == AppRole.superAdmin || role == AppRole.viewer ? null : linked;
    }
    return UserAccount(
      id: id,
      name: f['name'] as String? ?? old!.name,
      phone: f['phone'] as String? ?? old!.phone,
      role: role,
      roleLabel: role.label,
      scopeLabel: AccountRules.scopeLabel(
        role: role,
        viewScope: scope,
        linked: linked,
        viewRoot: ceiling,
        viewBranch: wide,
        branch: branch,
        byId: (id) => persons[id],
      ),
      isActive: f['is_active'] as bool? ?? old?.isActive ?? true,
      branchRootPersonId: branch,
      linkedPersonId: linked,
      viewScope: scope,
      viewRootPersonId: ceiling,
      viewBranchPersonId: wide,
      // A new account gets the shorter app unless told otherwise (owner, 2026-12-23).
      simpleUi: f['simple_ui'] as bool? ?? old?.simpleUi ?? true,
      lastLoginAt: old?.lastLoginAt,
      firstLoginAt: old?.firstLoginAt,
      lastSeenAt: old?.lastSeenAt,
    );
  }

  /// A row like the server's: never the phone or the national id, and the
  /// living have no death year or burial place.
  static Person _row(Map<String, dynamic> j) => Person.fromApi({
    ...j,
    'phone': null,
    'national_id': null,
    if ((j['is_alive'] as bool?) ?? true) ...{'death_year': null, 'burial_place': null},
  });
}
