/// A marriage of a husband; its children form one "batn" (بطن).
class Marriage {
  const Marriage({
    required this.id,
    required this.husbandId,
    required this.wifeName,
    required this.originType,
    this.order = 1,
    this.version = 1,
  });

  static const insideLabel = 'داخل العائلة/القبيلة';
  static const outsideLabel = 'من خارج العائلة/القبيلة';

  factory Marriage.fromApi(Map<String, dynamic> j) => Marriage(
        id: j['id'] as int,
        husbandId: j['husband_id'] as int,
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

  String get title => '$wifeName ($originType)';

  Map<String, dynamic> toJson() => {
        'id': id,
        'husbandId': husbandId,
        'wifeName': wifeName,
        'originType': originType,
        'order': order,
      };

  factory Marriage.fromJson(Map<String, dynamic> j) => Marriage(
        id: j['id'] as int,
        husbandId: j['husbandId'] as int,
        wifeName: j['wifeName'] as String,
        originType: j['originType'] as String,
        order: (j['order'] as int?) ?? 1,
      );
}
