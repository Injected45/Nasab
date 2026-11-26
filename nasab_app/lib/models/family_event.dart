enum EventType {
  newBirth('مولود جديد'),
  gathering('لقاء عائلي'),
  deathNotice('نعي');

  const EventType(this.label);
  final String label;
}

class FamilyEvent {
  const FamilyEvent({
    required this.id,
    required this.type,
    required this.title,
    required this.details,
    required this.date,
  });

  final int id;
  final EventType type;
  final String title;
  final String details;
  final String date;

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'title': title,
        'details': details,
        'date': date,
      };

  factory FamilyEvent.fromJson(Map<String, dynamic> j) => FamilyEvent(
        id: j['id'] as int,
        type: EventType.values.byName(j['type'] as String),
        title: j['title'] as String,
        details: j['details'] as String,
        date: j['date'] as String,
      );
}
