import 'package:flutter/material.dart' show DateUtils;

enum EventType {
  newBirth('مولود جديد', 'new_birth'),
  gathering('لقاء عائلي', 'gathering'),
  deathNotice('نعي', 'death_notice');

  const EventType(this.label, this.apiValue);
  final String label;
  final String apiValue;

  static EventType fromApi(String v) =>
      EventType.values.firstWhere((e) => e.apiValue == v || e.name == v, orElse: () => EventType.gathering);
}

class FamilyEvent {
  const FamilyEvent({
    required this.id,
    required this.type,
    required this.title,
    required this.details,
    required this.date,
    this.eventDate,
    this.createdAt,
    this.authorName,
    this.canDelete = false,
  });

  factory FamilyEvent.fromApi(Map<String, dynamic> j, {DateTime? now}) {
    final eventDate = j['event_date'] == null ? null : DateTime.parse(j['event_date'] as String);
    final createdAt = j['created_at'] == null ? null : DateTime.parse(j['created_at'] as String).toLocal();
    return FamilyEvent(
      id: j['id'] as int,
      type: EventType.fromApi(j['type'] as String),
      title: j['title'] as String,
      details: (j['details'] as String?) ?? '',
      date: relativeDate(eventDate ?? createdAt, now: now),
      eventDate: eventDate,
      createdAt: createdAt,
      authorName: (j['author'] as Map?)?['name'] as String?,
      canDelete: j['can_delete'] == true,
    );
  }

  /// «اليوم» / «أمس» / «غداً» / yyyy/m/d.
  static String relativeDate(DateTime? d, {DateTime? now}) {
    if (d == null) return 'إعلان اجتماعي';
    final today = DateUtils.dateOnly(now ?? DateTime.now());
    final diff = DateUtils.dateOnly(d).difference(today).inDays;
    return switch (diff) {
      0 => 'اليوم',
      -1 => 'أمس',
      1 => 'غداً',
      _ => '${d.year}/${d.month}/${d.day}',
    };
  }

  /// API shape, for the copy kept on the device. The dates are kept and not
  /// the label: «اليوم» is worked out again on the day it is read.
  Map<String, dynamic> toApi() => {
    'id': id,
    'type': type.apiValue,
    'title': title,
    'details': details,
    'event_date': eventDate?.toIso8601String(),
    'created_at': createdAt?.toUtc().toIso8601String(),
    'author': authorName == null ? null : {'name': authorName},
    'can_delete': canDelete,
  };

  final DateTime? eventDate;
  final DateTime? createdAt;
  final String? authorName;
  final bool canDelete;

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
