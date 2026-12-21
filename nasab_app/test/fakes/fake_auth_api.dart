import 'package:nasab_app/core/api_client.dart';
import 'package:nasab_app/core/api_exception.dart';
import 'package:nasab_app/core/token_store.dart';
import 'package:nasab_app/data/api/auth_api.dart';
import 'package:nasab_app/models/me.dart';
import 'package:nasab_app/state/auth_store.dart';

const meJson = {
  'id': 1,
  'name': 'مدير',
  'phone': '+218910000000',
  'role': 'super_admin',
  'role_label': 'الإدارة العليا',
  'scope_label': 'كامل الشجرة',
  'branch_root_person_id': null,
  'linked_person_id': 66,
  'capabilities': {'direct_edit': true, 'edit_locked': true, 'approve': true, 'merge': true, 'view_sensitive': true},
};

/// No real I/O: widget tests run in a fake-async zone.
class FakeAuthApi implements AuthApi {
  String? validPassword = 'password';
  bool tokenValid = true;
  Map<String, dynamic>? meOverride;
  bool offline = false;

  /// The registered phone and the code the server would send to it.
  String registered = meJson['phone']! as String;
  String validCode = '123456';

  /// The phones codes were asked for, as the server got them.
  final codesFor = <String>[];

  @override
  ApiClient get api => throw UnimplementedError();

  @override
  Future<CodeSent> requestCode(String phone) async {
    if (offline) throw const ApiException(0, ApiException.connection);
    codesFor.add(phone);
    if (phone != registered) {
      const why = 'هذا الرقم غير مسجل في التطبيق. تواصل مع إدارة التطبيق لتسجيلك.';
      throw const ApiException(422, why, fieldErrors: {'phone': [why]});
    }
    return (maskedPhone: '091••••000', expiresIn: 120, digits: 6);
  }

  @override
  Future<(String, Me)> verify(String phone, String code, {String deviceName = 'nasab-app'}) async {
    if (phone != registered || code != validCode) {
      const why = 'رمز التحقق غير صحيح. بقيت لك محاولتان.';
      throw const ApiException(422, why, fieldErrors: {'code': [why]});
    }
    return ('t1', Me.fromJson(meJson));
  }

  @override
  Future<(String, Me)> login(String phone, String password, {String deviceName = 'nasab-app'}) async {
    if (password != validPassword) throw const ApiException(422, 'بيانات الدخول غير صحيحة.');
    return ('t1', Me.fromJson(meJson));
  }

  @override
  Future<Me> me() async {
    if (offline) throw const ApiException(0, ApiException.connection);
    if (!tokenValid) throw const ApiException(401, 'يرجى تسجيل الدخول.');
    return Me.fromJson(meOverride ?? meJson);
  }

  @override
  Future<void> logout() async {}
}

/// A signed-in AuthStore with no I/O, for widget tests.
Future<AuthStore> signedInAuth({Map<String, dynamic> me = meJson}) async {
  final tokens = MemoryTokenStore();
  await tokens.write('t');
  final api = FakeAuthApi()..meOverride = me;
  final auth = AuthStore(api, tokens);
  await auth.bootstrap();
  return auth;
}

/// `/me` payloads per role, for widget tests.
Map<String, dynamic> meFor(String role, {int? branchRoot}) {
  final editor = role == 'super_admin' || role == 'branch_supervisor';
  return {
    ...meJson,
    'role': role,
    'role_label': switch (role) {
      'super_admin' => 'الإدارة العليا',
      'branch_supervisor' => 'يضيف مباشرة',
      'viewer' => 'عرض فقط',
      _ => 'يضيف بموافقة الإدارة',
    },
    'scope_label': role == 'super_admin' ? 'كامل الشجرة' : 'يرى الشجرة كاملة',
    'branch_root_person_id': branchRoot,
    'capabilities': {
      'direct_edit': editor,
      'edit_locked': role == 'super_admin',
      'approve': role == 'super_admin',
      'merge': role == 'super_admin',
      'view_sensitive': editor,
    },
  };
}
