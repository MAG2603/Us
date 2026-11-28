/// Kategori tanggal penting pada aplikasi Us.
enum MomentCategory {
  anniversary('anniversary', 'Anniversary'),
  birthday('birthday', 'Ulang Tahun'),
  custom('custom', 'Momen Penting');

  final String value;
  final String label;
  const MomentCategory(this.value, this.label);

  static MomentCategory fromString(String raw) {
    return MomentCategory.values.firstWhere(
      (e) => e.value == raw,
      orElse: () => MomentCategory.custom,
    );
  }
}

/// Model tanggal penting bersama (`couples/{coupleId}/importantDates/{dateId}`).
/// Menyimpan tanggal sebagai string kalender `YYYY-MM-DD` sesuai PRD Section 5.3.
class ImportantDateItem {
  final String dateId;
  final String title;
  final String date; // YYYY-MM-DD
  final MomentCategory category;
  final bool isRecurringYearly;
  final List<int> reminderDaysBefore; // contoh: [7, 3, 1, 0]
  final String? note;
  final bool isArchived;
  final String createdByUid;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ImportantDateItem({
    required this.dateId,
    required this.title,
    required this.date,
    required this.category,
    this.isRecurringYearly = true,
    this.reminderDaysBefore = const [7, 3, 1, 0],
    this.note,
    this.isArchived = false,
    required this.createdByUid,
    required this.createdAt,
    required this.updatedAt,
  });

  ImportantDateItem copyWith({
    String? title,
    String? date,
    MomentCategory? category,
    bool? isRecurringYearly,
    List<int>? reminderDaysBefore,
    String? note,
    bool? isArchived,
    DateTime? updatedAt,
  }) {
    return ImportantDateItem(
      dateId: dateId,
      title: title ?? this.title,
      date: date ?? this.date,
      category: category ?? this.category,
      isRecurringYearly: isRecurringYearly ?? this.isRecurringYearly,
      reminderDaysBefore: reminderDaysBefore ?? this.reminderDaysBefore,
      note: note ?? this.note,
      isArchived: isArchived ?? this.isArchived,
      createdByUid: createdByUid,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'dateId': dateId,
      'title': title,
      'date': date,
      'category': category.value,
      'isRecurringYearly': isRecurringYearly,
      'reminderDaysBefore': reminderDaysBefore,
      'note': note,
      'isArchived': isArchived,
      'createdByUid': createdByUid,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory ImportantDateItem.fromMap(Map<String, dynamic> map) {
    final rawReminders = (map['reminderDaysBefore'] as List<dynamic>? ?? [7, 1, 0])
        .map((e) => (e as num).toInt())
        .toList();

    return ImportantDateItem(
      dateId: map['dateId'] as String,
      title: map['title'] as String? ?? 'Momen Penting',
      date: map['date'] as String? ?? '2026-01-01',
      category: MomentCategory.fromString(
        map['category'] as String? ?? 'custom',
      ),
      isRecurringYearly: map['isRecurringYearly'] as bool? ?? true,
      reminderDaysBefore: rawReminders,
      note: map['note'] as String?,
      isArchived: map['isArchived'] as bool? ?? false,
      createdByUid: map['createdByUid'] as String? ?? '',
      createdAt: _parseDate(map['createdAt']),
      updatedAt: _parseDate(map['updatedAt']),
    );
  }

  static DateTime _parseDate(dynamic value) {
    if (value == null) return DateTime.now();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
    try {
      return (value as dynamic).toDate() as DateTime;
    } catch (_) {
      return DateTime.now();
    }
  }
}
