import '../../core/store/store.dart';

/// One correction of a saved vaccination or lab value: who changed it, why,
/// and what it said before. Kept on the record and never removed.
class RecordCorrection {
  const RecordCorrection({
    required this.at,
    required this.by,
    required this.reason,
    required this.before,
  });

  final DateTime at;
  final String by, reason;

  /// The changed fields only, with the values they had.
  final Map<String, dynamic> before;

  static List<RecordCorrection> listFrom(Object? data) => [
    for (final item in data is Iterable ? data : const [])
      if (item is Map)
        RecordCorrection(
          at: dateOf(item['at']) ?? DateTime(1970),
          by: '${item['by'] ?? ''}',
          reason: '${item['reason'] ?? ''}',
          before: Map<String, dynamic>.from(item['before'] as Map? ?? const {}),
        ),
  ];

  static DateTime? dateOf(Object? value) => switch (value) {
    final Timestamp t => t.toDate(),
    final DateTime d => d,
    _ => null,
  };

  /// Fields of [after] that differ from [before], ignoring the save time.
  static Set<String> changes(
    Map<String, dynamic> before,
    Map<String, dynamic> after,
  ) => {
    for (final key in after.keys)
      if (key != 'updated_at' && before[key] != after[key]) key,
  };
}
