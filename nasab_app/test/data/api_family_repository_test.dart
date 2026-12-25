import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:nasab_app/core/api_client.dart';
import 'package:nasab_app/core/api_exception.dart';
import 'package:nasab_app/core/token_store.dart';
import 'package:nasab_app/data/offline_pack.dart';
import 'package:nasab_app/data/repositories/api_family_repository.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';

/// Shapes copied from the Laravel resources (PersonLiteResource etc.): the
/// snapshot row carries the biography, the places and the source too (the
/// Prophet's chart reads his foster brothers from `bio`), never the phone.
const lite = {
  'id': 66,
  'first_name': 'محمد',
  'nickname': 'برعاص',
  'gender': 'male',
  'is_alive': false,
  'father_id': 65,
  'mother_id': null,
  'marriage_id': null,
  'birth_year': null,
  'death_year': null,
  'birth_place': 'مكة المكرمة',
  'current_place': null,
  'burial_place': 'المدينة المنورة',
  'verification': 'oral_tradition',
  'verification_source': 'مصدر الاختبار',
  'is_locked': true,
  'bio': 'الحسيب النسيب الشريف محمد الملقب «برعاص»، الجد الجامع للأشراف البراعصة.',
  'stage': 2,
  'has_narration': false,
  'version': 3,
  'masked': <String>[],
};

void main() {
  late DioAdapter server;
  late ApiFamilyRepository repo;

  setUp(() {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'));
    server = DioAdapter(dio: dio);
    repo = ApiFamilyRepository(ApiClient(dio: dio, tokens: MemoryTokenStore()));
  });

  test('snapshot parses persons and marriages', () async {
    server.onGet('/tree/snapshot', (s) => s.reply(200, {
          'version': 9,
          'persons': [lite],
          'marriages': [
            {'id': 101, 'husband_id': 2, 'wife_name': 'فاطمة بنت عمرو', 'origin_type': 'outside', 'order': 1, 'version': 1},
          ],
        }));
    final snap = await repo.snapshot();
    expect(snap.version, 9);
    expect(snap.persons.single.nickname, 'برعاص');
    expect(snap.persons.single.verification, Verification.oralTradition);
    expect(snap.persons.single.version, 3);
    expect(snap.marriages.single.originType, Marriage.outsideLabel);
    // the text the chart and the info panel read straight from the cached row
    final p = snap.persons.single;
    expect(p.bio, contains('الجد الجامع للأشراف البراعصة'));
    expect(p.birthPlace, 'مكة المكرمة');
    expect(p.burialPlace, 'المدينة المنورة');
    expect(p.verificationSource, 'مصدر الاختبار');
    expect(p.stage, 2);
    expect(p.phone, isNull);
  });

  test('delta carries deletions', () async {
    server.onGet('/tree/changes', (s) => s.reply(200, {
          'version': 12,
          'persons': [lite],
          'marriages': [],
          'deleted': {'persons': [10], 'marriages': []},
        }), queryParameters: {'since': 9});
    final d = await repo.changes(9);
    expect(d.version, 12);
    expect(d.deletedPersons, [10]);
  });

  test('410 surfaces as isGone', () async {
    server.onGet('/tree/changes', (s) => s.reply(410, {'message': 'x'}), queryParameters: {'since': 1});
    await expectLater(repo.changes(1), throwsA(isA<ApiException>().having((e) => e.isGone, 'gone', isTrue)));
  });

  test('201 is Applied, 202 is Queued with the server message', () async {
    server.onPost('/persons', (s) => s.reply(201, {...lite, 'id': 300}), data: Matchers.any);
    final applied = await repo.createPerson({'first_name': 'يوسف', 'father_id': 66});
    expect(applied, isA<Applied>());
    expect((applied as Applied).person.id, 300);

    server.onPut('/persons/66', (s) => s.reply(202, {
          'change_request': {'id': 4, 'status': 'pending'},
          'message': 'تم إرسال التعديل إلى قائمة الاعتماد المركزي.',
        }), data: {'bio': 'x', 'version': 3});
    final queued = await repo.updatePerson(66, {'bio': 'x'}, 3);
    expect(queued, isA<Queued>());
    expect(queued.message, 'تم إرسال التعديل إلى قائمة الاعتماد المركزي.');
  });

  test('a wife from outside is sent with what is written about her; one without, without the key', () async {
    const row = {'id': 9, 'husband_id': 66, 'wife_id': null, 'wife_name': 'سعاد', 'origin_type': 'outside', 'order': 1, 'version': 1};
    const info = 'القبيلة: العواقير';
    server.onPost('/persons/66/marriages', (s) => s.reply(201, {...row, 'wife_info': info}),
        data: {'wife_name': 'سعاد', 'origin_type': 'outside', 'wife_info': info});
    expect((await repo.addMarriage(66, 'سعاد', inside: false, wifeInfo: info)).marriage!.wifeInfo, info);
    server.onPost('/persons/66/marriages', (s) => s.reply(201, {...row, 'wife_info': null}),
        data: {'wife_name': 'سعاد', 'origin_type': 'outside'});
    expect((await repo.addMarriage(66, 'سعاد', inside: false)).marriage!.wifeInfo, isNull);
  });

  test('a member\'s wife, or her name, comes back as a proposal', () async {
    server.onPost('/persons/66/marriages', (s) => s.reply(202, {
          'change_request': {'id': 7, 'status': 'pending'},
          'message': 'تم إرسال الطلب إلى قائمة الاعتماد المركزي.',
        }), data: {'wife_name': 'سعاد', 'origin_type': 'outside'});
    final added = await repo.addMarriage(66, 'سعاد', inside: false);
    expect(added.marriage, isNull);
    expect(added.queued!.requestId, 7);
    expect(added.queued!.message, 'تم إرسال الطلب إلى قائمة الاعتماد المركزي.');

    server.onPut('/marriages/9', (s) => s.reply(202, {
          'change_request': {'id': 8, 'status': 'pending'},
          'message': 'تم إرسال التعديل إلى قائمة الاعتماد المركزي.',
        }), data: {'wife_name': 'سعدية', 'version': 2});
    final renamed = await repo.updateMarriage(9, {'wife_name': 'سعدية'}, 2);
    expect(renamed.marriage, isNull);
    expect(renamed.queued!.requestId, 8);
  });

  test('person card parses masked fields, can flags and narration', () async {
    server.onGet('/persons/6', (s) => s.reply(200, {
          ...lite,
          'id': 6,
          'is_alive': true,
          'phone': null,
          'bio': 'نبذة',
          'masked': ['phone', 'current_place'],
          'narration': {'title': 'وصية', 'duration_sec': 75, 'url': 'https://api.test/n?signature=a'},
          'can': {'update': true, 'direct': false, 'add_child': true, 'reason': null},
        }));
    final p = await repo.person(6);
    expect(p.isMasked('phone'), isTrue);
    expect(p.can!.direct, isFalse);
    expect(p.audioDuration, '01:15');
    expect(p.narrationUrl, contains('signature='));
  });

  test('source pictures are uploaded, deleted and read from the card', () async {
    final card = {
      ...lite,
      'images': [
        {'id': 3, 'title': 'مجلة', 'url': 'https://api.test/person-images/3?signature=a'},
      ],
    };
    server.onPost('/persons/6/images', (s) => s.reply(200, card), data: Matchers.any);
    server.onDelete('/persons/6/images/3', (s) => s.reply(200, {...lite, 'images': <Object>[]}));
    final saved = await repo.uploadImage(6, [1, 2, 3], 'page.jpg', 'مجلة');
    expect(saved.images.single.title, 'مجلة');
    expect(saved.images.single.url, contains('signature='));
    expect((await repo.deleteImage(6, 3)).images, isEmpty);
  });

  test('«الوثائق والمصادر»: listed, uploaded as a form, edited, deleted and kept', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'));
    final sent = <RequestOptions>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
      sent.add(o);
      h.next(o);
    }));
    final server = DioAdapter(dio: dio);
    final repo = ApiFamilyRepository(ApiClient(dio: dio, tokens: MemoryTokenStore()));
    const doc = {
      'id': 4,
      'title': 'مشجرة',
      'note': 'بخط الجد',
      'ext': 'jpg',
      'person_ids': [6, 66],
      'created_at': '2026-12-24T10:00:00+00:00',
      'url': 'https://api.test/api/v1/document-files/4?signature=a',
    };
    server.onGet('/documents', (s) => s.reply(200, {'data': [doc]}));
    final listed = (await repo.documents()).single;
    expect((listed.title, listed.note, listed.ext), ('مشجرة', 'بخط الجد', 'jpg'));
    expect(listed.personIds, [6, 66]);
    expect(listed.url, contains('signature='));
    expect(listed.fileName, 'doc_4');

    server.onPost('/documents', (s) => s.reply(201, doc), data: Matchers.any);
    final saved = await repo.uploadDocument([1, 2, 3], 'tree.jpg', {'title': 'مشجرة', 'note': 'بخط الجد', 'person_ids': [6, 66]}, key: 'k1');
    expect(saved.id, 4);
    final form = sent.last.data as FormData;
    // As PHP reads a list from a form.
    expect([for (final f in form.fields) '${f.key}=${f.value}'], ['title=مشجرة', 'note=بخط الجد', 'person_ids[]=6', 'person_ids[]=66']);
    expect(form.files.single.key, 'file');
    expect(form.files.single.value.filename, 'tree.jpg');
    expect(sent.last.headers['Idempotency-Key'], 'k1');

    server.onPut('/documents/4', (s) => s.reply(200, {...doc, 'person_ids': <int>[]}), data: {'person_ids': <int>[]});
    expect((await repo.updateDocument(4, {'person_ids': <int>[]})).personIds, isEmpty);
    server.onDelete('/documents/4', (s) => s.reply(200, {'message': 'تم حذف الوثيقة.'}));
    await repo.deleteDocument(4);

    server.onGet('/documents/4/file', (s) => s.reply(200, 'x'));
    expect(await repo.file(const MediaFile.document(4)), isNotEmpty);
    expect(sent.last.path, '/documents/4/file');
    expect(sent.last.queryParameters, isEmpty, reason: 'the reading copy');
    server.onGet('/documents/4/file', (s) => s.reply(200, 't'), queryParameters: {'size': 'thumb'});
    expect(await repo.file(const MediaFile.document(4, thumb: true)), isNotEmpty);
    expect(sent.last.queryParameters, {'size': 'thumb'});
  });

  test('locations and pending count', () async {
    server.onGet('/stats/locations', (s) => s.reply(200, {
          'data': [
            {'place': 'البيضاء', 'count': 4},
          ],
        }));
    server.onGet('/change-requests/count', (s) => s.reply(200, {'count': 2}), queryParameters: {'status': 'pending'});
    expect(await repo.locations(), {'البيضاء': 4});
    expect(await repo.pendingCount(), 2);
  });

  test('approve returns the person who resulted and the warning', () async {
    server.onPost('/change-requests/5/approve', (s) => s.reply(200, {
          'id': 5,
          'type': 'edit',
          'status': 'approved',
          'person_id': 9,
          'resulting_person_id': 9,
          'payload': {'bio': 'x'},
          'current': null,
          'requested_by': {'id': 2, 'name': 'عضو'},
          'warning': 'تم تعديل السجل بعد تقديم الطلب',
        }));
    final (id, warning) = await repo.approve(5);
    expect(id, 9);
    expect(warning, 'تم تعديل السجل بعد تقديم الطلب');
  });

  test('approving a wife\'s request returns her marriage', () async {
    server.onPost('/change-requests/6/approve', (s) => s.reply(200, {
          'id': 6,
          'type': 'wife_add',
          'status': 'approved',
          'person_id': 9,
          'resulting_person_id': null,
          'resulting_marriage_id': 140,
          'payload': {'wife_name': 'سعاد', 'origin_type': 'outside'},
          'current': null,
          'requested_by': {'id': 2, 'name': 'عضو'},
          'warning': null,
        }));
    expect(await repo.approve(6), (140, null));
    expect(ChangeRequestItem.fromApi({
      'id': 6,
      'type': 'wife_edit',
      'status': 'pending',
      'person_id': 9,
      'payload': {'marriage_id': 104, 'wife_name': 'سعاد'},
    }).kind, RequestKind.wifeEdit);
  });

  test('a deletion says whom the branch held, and a refusal keeps the body', () async {
    server.onDelete('/persons/6', (s) => s.reply(200, {'message': 'تم'}), data: {'known': [6, 7]}, headers: {
      'Idempotency-Key': 'k1',
      'content-type': 'application/json',
    });
    expect(await repo.deletePerson(6, known: [6, 7], key: 'k1'), 'تم');
    server.onPost('/change-requests/5/approve', (s) => s.reply(409, {
          'message': 'تمت معالجة هذا الطلب مسبقاً.',
          'status': 'approved',
          'resulting_person_id': 9,
        }));
    await expectLater(
      repo.approve(5),
      throwsA(isA<ApiException>().having((e) => e.body?['resulting_person_id'], 'result', 9)),
    );
  });

  test('the lists: the device says what it holds and keeps what did not change', () async {
    server.onGet('/offline', (s) => s.reply(200, {
          'sections': {
            'private': {
              'hash': 'a',
              'data': [
                {'id': 6, 'phone': '+218910000009', 'national_id': null},
              ],
            },
            'users': {'hash': 'b', 'data': <Object>[]},
          },
        }));
    final first = await repo.offlinePack(null);
    expect(first.private[6]!['phone'], '+218910000009');
    expect(first.hasUsers, isTrue);

    server.onGet('/offline', (s) => s.reply(200, {
          'sections': {
            'private': {'hash': 'a'},
          },
        }), queryParameters: {'known': {'private': 'a', 'users': 'b'}});
    final second = await repo.offlinePack(first);
    expect(second.private[6]!['phone'], '+218910000009');
    expect(second.hasUsers, isFalse, reason: 'no longer for this account');
  });

  test('memory snapshot cache round-trips and clears', () async {
    final cache = MemorySnapshotCache();
    await cache.write({'version': 1, 'persons': [lite]});
    expect((await cache.read())!['version'], 1);
    await cache.clear();
    expect(await cache.read(), isNull);
  });

  test('a created user parses even without is_active', () async {
    server.onPost('/users', (s) => s.reply(201, {
          'id': 4,
          'name': 'QA',
          'phone': '+218915550123',
          'role': 'member',
          'role_label': 'عضو عائلة',
          'scope_label': 'عرض واقتراح للمراجعة',
          'is_active': null,
          'branch_root_person_id': null,
          'linked_person_id': null,
          'last_login_at': null,
        }), data: Matchers.any);
    final u = await repo.createUser({'name': 'QA'});
    expect(u.isActive, isTrue);
  });

  test('a user\'s activity parses direct changes and proposed ones', () {
    final pack = OfflinePack({
      'activity': {
        'hash': 'a',
        'data': [
          {
          'user_id': 4,
          'data': [
            {
              'action': 'request.edit',
              'person_id': 7,
              'person_name': 'محمد بن علي',
              'fields': ['nickname', 'unknown_column'],
              'status': 'rejected',
              'note': 'مكرر',
              'detail': null,
              'created_at': '2026-12-03T09:05:00+00:00',
            },
            {'action': 'event.posted', 'person_id': null, 'person_name': null, 'fields': [], 'status': null, 'note': null, 'detail': 'ملتقى', 'created_at': null},
          ],
          'meta': {'added': 3, 'edited': 1, 'pending': 0, 'truncated': true},
          },
        ],
      },
    });
    final activity = pack.activity[4]!;
    expect((activity.added, activity.edited, activity.pending, activity.truncated), (3, 1, 0, true));
    final items = activity.items;
    expect(items.first.actionLabel, 'طلب تعديل');
    expect(items.first.changedLabels, ['الكنية']);
    expect(items.first.status, RequestStatus.rejected);
    expect(items.last.detail, 'ملتقى');
  });
}
