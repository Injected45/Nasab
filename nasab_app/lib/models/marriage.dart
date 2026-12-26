/// A marriage of a husband; its children form one "batn" (بطن).
///
/// [wifeName] is always the text shown. When the wife herself is a person in
/// the tree (e.g. a daughter of the Prophet), [wifeId] links to her record so
/// her chart can show her husband and children.
class Marriage {
  const Marriage({
    required this.id,
    required this.husbandId,
    required this.wifeName,
    required this.originType,
    this.order = 1,
    this.wifeId,
    this.wifeInfo,
    this.version = 1,
  });

  static const insideLabel = 'داخل العائلة/القبيلة';
  static const outsideLabel = 'من خارج العائلة/القبيلة';

  factory Marriage.fromApi(Map<String, dynamic> j) => Marriage(
    id: j['id'] as int,
    husbandId: j['husband_id'] as int,
    wifeId: j['wife_id'] as int?,
    wifeName: j['wife_name'] as String,
    wifeInfo: j['wife_info'] as String?,
    originType: j['origin_type'] == 'outside' ? outsideLabel : insideLabel,
    order: j['order'] as int? ?? 1,
    version: j['version'] as int? ?? 1,
  );

  final int version;

  bool get inside => originType == insideLabel;

  Map<String, dynamic> toApi() => {
    'id': id,
    'husband_id': husbandId,
    'wife_id': wifeId,
    'wife_name': wifeName,
    'wife_info': wifeInfo,
    'origin_type': inside ? 'inside' : 'outside',
    'order': order,
    'version': version,
  };

  final int id;
  final int husbandId;
  final String wifeName;
  final String originType;
  final int order;
  final int? wifeId;

  /// What is written about a wife from outside the family who has no record of
  /// her own: her four-part name, her tribe. With a record it is the record's
  /// biography. Never on the tree's boxes or the card images; a tap on her box
  /// on a card opens it in a screen of its own (WifeInfoScreen, owner 2026-12-26).
  final String? wifeInfo;

  /// [wifeInfo] from what the new-wife dialog asks for; null when all is empty.
  static String? composeInfo({String fullName = '', String tribe = '', String other = ''}) {
    final lines = [
      if (fullName.trim().isNotEmpty) 'الاسم الرباعي: ${fullName.trim()}',
      if (tribe.trim().isNotEmpty) 'القبيلة: ${tribe.trim()}',
      if (other.trim().isNotEmpty) other.trim(),
    ];
    return lines.isEmpty ? null : lines.join('\n');
  }

  String get title => '$wifeName ($originType)';

  /// Same marriage with the link to the wife's own record removed.
  Marriage withoutWifeLink() => Marriage(
    id: id,
    husbandId: husbandId,
    wifeName: wifeName,
    wifeInfo: wifeInfo,
    originType: originType,
    order: order,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'husbandId': husbandId,
    'wifeName': wifeName,
    'wifeInfo': wifeInfo,
    'originType': originType,
    'order': order,
    'wifeId': wifeId,
    'version': version,
  };

  factory Marriage.fromJson(Map<String, dynamic> j) => Marriage(
    id: j['id'] as int,
    husbandId: j['husbandId'] as int,
    wifeName: j['wifeName'] as String,
    wifeInfo: j['wifeInfo'] as String?,
    originType: j['originType'] as String,
    order: (j['order'] as int?) ?? 1,
    wifeId: j['wifeId'] as int?,
    version: (j['version'] as int?) ?? 1,
  );
}
