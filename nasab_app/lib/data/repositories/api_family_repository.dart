import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/api_client.dart';
import '../../models/family_document.dart';
import '../../models/family_event.dart';
import '../../models/marriage.dart';
import '../../models/person.dart';
import '../../models/suggestion.dart';
import '../offline_pack.dart';
import 'family_repository.dart';

/// [FamilyRepository] over the Laravel API (`/api/v1`).
class ApiFamilyRepository implements FamilyRepository {
  ApiFamilyRepository(this.api);
  final ApiClient api;

  static List<Map<String, dynamic>> _list(dynamic v) =>
      [for (final e in (v as List? ?? const [])) (e as Map).cast<String, dynamic>()];

  @override
  Future<TreeSnapshot> snapshot() async {
    final j = (await api.get('/tree/snapshot')).json;
    return TreeSnapshot(
      version: j['version'] as int,
      persons: _list(j['persons']).map(Person.fromApi).toList(),
      marriages: _list(j['marriages']).map(Marriage.fromApi).toList(),
      scope: TreeScopeInfo.maybe(j['scope']),
    );
  }

  @override
  Future<TreeDelta> changes(int since, {String? scope}) async {
    final j = (await api.get('/tree/changes', query: {'since': since, 'scope': ?scope})).json;
    final deleted = (j['deleted'] as Map?)?.cast<String, dynamic>() ?? const {};
    return TreeDelta(
      version: j['version'] as int,
      persons: _list(j['persons']).map(Person.fromApi).toList(),
      marriages: _list(j['marriages']).map(Marriage.fromApi).toList(),
      deletedPersons: [for (final id in (deleted['persons'] as List? ?? const [])) id as int],
      deletedMarriages: [for (final id in (deleted['marriages'] as List? ?? const [])) id as int],
      scope: TreeScopeInfo.maybe(j['scope']),
    );
  }

  @override
  Future<OfflinePack> offlinePack(OfflinePack? held) async {
    final j = (await api.get('/offline', query: {'known': ?held?.hashes})).json;
    return (held ?? OfflinePack(const {})).updatedWith((j['sections'] as Map).cast<String, dynamic>());
  }

  @override
  Future<Uint8List> file(MediaFile f) => api.download(
    switch (f.kind) {
      MediaKind.image => '/person-images/${f.id}/file',
      MediaKind.narration => '/persons/${f.id}/narration/file',
      MediaKind.document => '/documents/${f.id}/file',
    },
    query: f.thumb ? const {'size': 'thumb'} : null,
  );

  @override
  Future<Person> person(int id) async => Person.fromApi((await api.get('/persons/$id')).json);

  WriteResult _write(ApiResponse res) {
    final j = res.json;
    if (res.status == 202) {
      return Queued((j['change_request'] as Map)['id'] as int, j['message'] as String);
    }
    return Applied(Person.fromApi(j), res.status == 201 ? 'تمت إضافة الفرد مباشرة واعتماده في الشجرة.' : 'تم حفظ التعديلات.');
  }

  @override
  Future<WriteResult> createPerson(Map<String, dynamic> fields, {String? key}) async =>
      _write(await api.post('/persons', data: fields, key: key));

  @override
  Future<WriteResult> updatePerson(int id, Map<String, dynamic> fields, int version, {String? key}) async =>
      _write(await api.put('/persons/$id', data: {...fields, 'version': version}, key: key));

  MarriageWrite _marriage(ApiResponse res) {
    final j = res.json;
    if (res.status == 202) {
      return (marriage: null, queued: Queued((j['change_request'] as Map)['id'] as int, j['message'] as String));
    }
    return (marriage: Marriage.fromApi(j), queued: null);
  }

  @override
  Future<MarriageWrite> addMarriage(int fatherId, String wifeName, {required bool inside, int? wifeId, String? wifeInfo, String? key}) async =>
      _marriage(await api.post('/persons/$fatherId/marriages', key: key, data: {
        'wife_name': wifeName,
        'origin_type': inside ? 'inside' : 'outside',
        'wife_id': ?wifeId,
        'wife_info': ?wifeInfo,
      }));

  @override
  Future<MarriageWrite> updateMarriage(int id, Map<String, dynamic> fields, int version, {String? key}) async =>
      _marriage(await api.put('/marriages/$id', data: {...fields, 'version': version}, key: key));

  @override
  Future<String> deleteMarriage(int id, {String? key}) async =>
      (await api.delete('/marriages/$id', key: key)).json['message'] as String;

  @override
  Future<WriteResult> addFatherOf(int childId, String name, {String? nickname, String? key}) async {
    final j = (await api.post('/persons/$childId/father', key: key, data: {
      'first_name': name,
      'nickname': ?nickname,
    }))
        .json;
    return Applied(Person.fromApi(j), j['message'] as String? ?? 'تمت إضافة الأب.');
  }

  @override
  Future<String> deletePerson(int id, {List<int>? known, String? key}) async =>
      (await api.delete('/persons/$id', data: {'known': ?known}, key: key)).json['message'] as String;

  @override
  Future<Person> uploadNarration(int personId, List<int> bytes, String filename, String title,
      {int? durationSec, void Function(double progress)? onProgress, String? key}) async {
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: filename),
      'title': title,
      'duration_sec': ?durationSec,
    });
    final res = await api.upload(
      '/persons/$personId/narration',
      form,
      key: key,
      onProgress: onProgress == null ? null : (sent, total) => onProgress(total <= 0 ? 0 : sent / total),
    );
    return Person.fromApi(res.json);
  }

  @override
  Future<Person> deleteNarration(int personId, {String? key}) async =>
      Person.fromApi((await api.delete('/persons/$personId/narration', key: key)).json);

  @override
  Future<Person> uploadImage(int personId, List<int> bytes, String filename, String title,
      {void Function(double progress)? onProgress, String? key}) async {
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: filename),
      'title': title,
    });
    final res = await api.upload(
      '/persons/$personId/images',
      form,
      key: key,
      onProgress: onProgress == null ? null : (sent, total) => onProgress(total <= 0 ? 0 : sent / total),
    );
    return Person.fromApi(res.json);
  }

  @override
  Future<Person> deleteImage(int personId, int imageId, {String? key}) async =>
      Person.fromApi((await api.delete('/persons/$personId/images/$imageId', key: key)).json);

  @override
  Future<List<FamilyEvent>> events() async =>
      _list((await api.get('/events')).json['data']).map((e) => FamilyEvent.fromApi(e)).toList();

  @override
  Future<FamilyEvent> postEvent(Map<String, dynamic> fields, {String? key}) async =>
      FamilyEvent.fromApi((await api.post('/events', data: fields, key: key)).json);

  @override
  Future<void> deleteEvent(int id, {String? key}) async => api.delete('/events/$id', key: key);

  @override
  Future<Suggestion> sendSuggestion(Map<String, dynamic> fields, {String? key}) async =>
      Suggestion.fromApi((await api.post('/suggestions', data: fields, key: key)).json);

  @override
  Future<Suggestion> markSuggestion(int id, Map<String, dynamic> fields, {String? key}) async =>
      Suggestion.fromApi((await api.put('/suggestions/$id', data: fields, key: key)).json);

  @override
  Future<Map<String, int>> locations() async => {
        for (final row in _list((await api.get('/stats/locations')).json['data'])) row['place'] as String: row['count'] as int,
      };

  @override
  Future<int> pendingCount() async =>
      (await api.get('/change-requests/count', query: {'status': 'pending'})).json['count'] as int;

  @override
  Future<(int, String?)> approve(int id, {String? key}) async {
    final j = (await api.post('/change-requests/$id/approve', key: key)).json;
    return ((j['resulting_marriage_id'] ?? j['resulting_person_id']) as int, j['warning'] as String?);
  }

  @override
  Future<void> reject(int id, {String? note, String? key}) async =>
      api.post('/change-requests/$id/reject', data: {'note': note}, key: key);

  @override
  Future<Person> merge(int duplicateId, int targetId, {String? key}) async => Person.fromApi(
        ((await api.post('/persons/$duplicateId/merge', data: {'target_id': targetId}, key: key)).json['target'] as Map)
            .cast<String, dynamic>(),
      );

  @override
  Future<bool> hideSensitiveForMembers() async =>
      (await api.get('/settings')).json['hide_sensitive_for_members'] as bool;

  @override
  Future<bool> setHideSensitiveForMembers(bool hide, {String? key}) async =>
      (await api.put('/settings', data: {'hide_sensitive_for_members': hide}, key: key))
          .json['hide_sensitive_for_members'] as bool;

  @override
  Future<ExportJob> startExport(String format) async =>
      ExportJob.fromApi((await api.post('/exports', data: {'format': format})).json);

  @override
  Future<ExportJob> exportStatus(int id) async => ExportJob.fromApi((await api.get('/exports/$id')).json);

  @override
  Future<UserAccount> createUser(Map<String, dynamic> fields, {String? key}) async =>
      UserAccount.fromApi((await api.post('/users', data: fields, key: key)).json);

  @override
  Future<UserAccount> updateUser(int id, Map<String, dynamic> fields, {String? key}) async =>
      UserAccount.fromApi((await api.put('/users/$id', data: fields, key: key)).json);

  @override
  Future<void> deleteUser(int id, {String? key}) async => api.delete('/users/$id', key: key);

  @override
  Future<List<FamilyDocument>> documents() async =>
      _list((await api.get('/documents')).json['data']).map(FamilyDocument.fromApi).toList();

  @override
  Future<FamilyDocument> uploadDocument(List<int> bytes, String filename, Map<String, dynamic> fields,
      {void Function(double progress)? onProgress, String? key}) async {
    // `person_ids[]` one by one, as PHP reads a list from a form.
    final form = FormData()
      ..files.add(MapEntry('file', MultipartFile.fromBytes(bytes, filename: filename)))
      ..fields.addAll([
        MapEntry('title', fields['title'] as String),
        if (fields['note'] case final String note) MapEntry('note', note),
        for (final id in FamilyDocument.idsOf(fields['person_ids'])) MapEntry('person_ids[]', '$id'),
      ]);
    final res = await api.upload(
      '/documents',
      form,
      key: key,
      onProgress: onProgress == null ? null : (sent, total) => onProgress(total <= 0 ? 0 : sent / total),
    );
    return FamilyDocument.fromApi(res.json);
  }

  @override
  Future<FamilyDocument> updateDocument(int id, Map<String, dynamic> fields, {String? key}) async =>
      FamilyDocument.fromApi((await api.put('/documents/$id', data: fields, key: key)).json);

  @override
  Future<void> deleteDocument(int id, {String? key}) async => api.delete('/documents/$id', key: key);
}
