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
    this.version = 1,
  });

  static const insideLabel = 'داخل العائلة/القبيلة';
  static const outsideLabel = 'من خارج العائلة/القبيلة';

  factory Marriage.fromApi(Map<String, dynamic> j) => Marriage(
    id: j['id'] as int,
    husbandId: j['husband_id'] as int,
    wifeId: j['wife_id'] as int?,
    wifeName: j['wife_name'] as String,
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

  String get title => '$wifeName ($originType)';

  /// Same marriage with the link to the wife's own record removed.
  Marriage withoutWifeLink() => Marriage(
    id: id,
    husbandId: husbandId,
    wifeName: wifeName,
    originType: originType,
    order: order,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'husbandId': husbandId,
    'wifeName': wifeName,
    'originType': originType,
    'order': order,
    'wifeId': wifeId,
    'version': version,
  };

  factory Marriage.fromJson(Map<String, dynamic> j) => Marriage(
    id: j['id'] as int,
    husbandId: j['husbandId'] as int,
    wifeName: j['wifeName'] as String,
    originType: j['originType'] as String,
    order: (j['order'] as int?) ?? 1,
    wifeId: j['wifeId'] as int?,
    version: (j['version'] as int?) ?? 1,
  );
}
