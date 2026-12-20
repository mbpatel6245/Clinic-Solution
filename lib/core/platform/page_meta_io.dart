/// Native apps have no document head to update.
void applyPageMeta({
  required String title,
  String? description,
  String? canonicalPath,
  Map<String, Object?>? structuredData,
  bool indexable = false,
}) {}
