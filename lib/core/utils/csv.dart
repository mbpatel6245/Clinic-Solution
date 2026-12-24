/// Reads comma separated text, including quoted cells that hold commas, line
/// breaks or doubled quotes, as the app's own export writes them.
/// Blank lines are left out.
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false, wasQuoted = false;

  void endCell() {
    row.add(wasQuoted ? '$cell' : '$cell'.trim());
    cell.clear();
    wasQuoted = false;
  }

  void endRow() {
    endCell();
    if (row.length > 1 || row.single.isNotEmpty) rows.add(row);
    row = [];
  }

  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (quoted) {
      if (char != '"') {
        cell.write(char);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (char == '"' && '$cell'.trim().isEmpty) {
      cell.clear();
      quoted = wasQuoted = true;
    } else if (char == ',') {
      endCell();
    } else if (char == '\n') {
      endRow();
    } else if (char != '\r') {
      cell.write(char);
    }
  }
  endRow();
  return rows;
}

/// One line of comma separated text that [parseCsv] reads back unchanged.
String csvLine(Iterable<Object?> cells) =>
    cells.map((c) => '"${'${c ?? ''}'.replaceAll('"', '""')}"').join(',');
