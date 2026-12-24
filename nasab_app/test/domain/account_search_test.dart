import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
import 'package:nasab_app/domain/account_search.dart';
import 'package:nasab_app/models/app_role.dart';

/// «إدارة المستخدمين»: «بحث ذكي … باي اسم او حرف او كلمة» (owner, 2026-12-24).
void main() {
  UserAccount account(int id, String name, String phone) => UserAccount(
    id: id,
    name: name,
    phone: phone,
    role: AppRole.member,
    roleLabel: 'يضيف بموافقة الإدارة',
    scopeLabel: 'يرى الشجرة كاملة',
    isActive: true,
  );

  final users = [
    account(1, 'أحمد علي سالم الفراج', '+218925550101'),
    account(2, 'عبد الله محمد المهدي', '+218915550202'),
    account(3, 'فاطمة بنت عبدالعزيز', '+218945550303'),
    account(4, 'مؤمن إبراهيم', '+218925550404'),
    account(5, 'علي أحمد', '+218935550505'),
  ];

  List<int> find(String q) => [for (final u in AccountSearch(q).apply(users)) u.id];

  test('nothing typed: every account, in its order', () {
    expect(find(''), [1, 2, 3, 4, 5]);
    expect(find('   '), [1, 2, 3, 4, 5]);
    expect(AccountSearch(' ').isEmpty, isTrue);
  });

  test('any letter or part of a word, the names that start with it first', () {
    expect(find('ع'), [2, 5, 1, 3]);
    expect(find('فراج'), [1]);
    expect(find('هدي'), [2]);
  });

  test('every word, in any order', () {
    expect(find('سالم احمد'), [1]);
    expect(find('علي'), [5, 1]);
    expect(find('علي سالم'), [1]);
    expect(find('علي خالد'), isEmpty);
  });

  test('spelling variants and spaces inside a name', () {
    expect(find('احمد'), [1, 5]);
    expect(find('فاطمه'), [3]);
    expect(find('مومن ابراهيم'), [4]);
    expect(find('عبدالله'), [2]);
    expect(find('عبد العزيز'), [3]);
    expect(find('أَحْمَد'), [1, 5]);
  });

  test('«بن» and «بنت» may be typed or not', () {
    expect(find('فاطمة عبدالعزيز'), [3]);
    expect(find('فاطمة بنت عبدالعزيز'), [3]);
    expect(find('أحمد بن علي'), [1, 5]);
  });

  test('a phone however it is written, and any part of it', () {
    expect(find('0925550101'), [1]);
    expect(find('925550101'), [1]);
    expect(find('+218925550101'), [1]);
    expect(find('00218925550101'), [1]);
    expect(find('٠٩٢٥٥٥٠١٠١'), [1]);
    expect(find('092'), [1, 4]);
    expect(find('0404'), [4]);
    expect(find('5550'), [1, 2, 3, 4, 5]);
    expect(find('0999'), isEmpty);
  });

  test('a name and a number together', () {
    expect(find('علي 0935'), [5]);
    expect(find('أحمد 0925'), [1]);
  });
}
