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
  });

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
  };

  factory Marriage.fromJson(Map<String, dynamic> j) => Marriage(
    id: j['id'] as int,
    husbandId: j['husbandId'] as int,
    wifeName: j['wifeName'] as String,
    originType: j['originType'] as String,
    order: (j['order'] as int?) ?? 1,
    wifeId: j['wifeId'] as int?,
  );
}
