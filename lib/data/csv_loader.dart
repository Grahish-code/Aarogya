import '../models/food_item.dart';

/// Parses `aarogya_foods_v2_per100g.csv` into [FoodItem] rows.
/// Supports quoted fields containing commas and escaped `""` quotes.
class V2FoodCsvLoader {
  const V2FoodCsvLoader._();

  static List<FoodItem> parseCsv(String csvContent) {
    final rows = _parseRows(csvContent);
    if (rows.length < 2) return const [];
    final header = rows.first.map((h) => h.trim()).toList();
    final items = <FoodItem>[];
    for (var i = 1; i < rows.length; i++) {
      final cols = rows[i];
      if (cols.isEmpty || (cols.length == 1 && cols.first.trim().isEmpty)) {
        continue;
      }
      final map = <String, String>{};
      for (var c = 0; c < header.length && c < cols.length; c++) {
        map[header[c]] = cols[c];
      }
      final id = (map['id'] ?? '').trim();
      final name = (map['name'] ?? '').trim();
      if (id.isEmpty || name.isEmpty) continue;
      items.add(FoodItem.fromV2CsvRow(map));
    }
    return items;
  }

  static List<List<String>> _parseRows(String input) {
    final out = <List<String>>[];
    var row = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            buf.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          buf.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          row.add(buf.toString());
          buf.clear();
        } else if (ch == '\r') {
          // Wait for \n or treat standalone \r as newline.
          if (i + 1 >= input.length || input[i + 1] != '\n') {
            row.add(buf.toString());
            buf.clear();
            out.add(row);
            row = <String>[];
          }
        } else if (ch == '\n') {
          row.add(buf.toString());
          buf.clear();
          out.add(row);
          row = <String>[];
        } else {
          buf.write(ch);
        }
      }
    }

    if (buf.isNotEmpty || row.isNotEmpty) {
      row.add(buf.toString());
      out.add(row);
    }
    return out;
  }
}
