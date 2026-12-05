/// Utilities for splitting SQL scripts and parsing/writing CSV files.
class SqlScriptSplitter {
  /// Splits a SQL script into individual statements.
  ///
  /// - Respects single quotes, double quotes, backticks and backslash escapes.
  /// - Strips `-- ` and `#` line comments.
  /// - Keeps `/* ... */` block comments (MySQL executable comments such as
  ///   `/*!40000 ... */` must be sent to the server).
  static List<String> split(String script) {
    final statements = <String>[];
    final sb = StringBuffer();
    final len = script.length;
    String? quote; // ', ", `
    var i = 0;

    void flush() {
      final stmt = sb.toString().trim();
      if (stmt.isNotEmpty && !_isOnlyBlockComment(stmt)) {
        statements.add(stmt);
      } else if (stmt.isNotEmpty && stmt.startsWith('/*!')) {
        statements.add(stmt);
      }
      sb.clear();
    }

    while (i < len) {
      final c = script[i];
      final next = i + 1 < len ? script[i + 1] : '';

      if (quote != null) {
        sb.write(c);
        if (c == '\\' && quote != '`' && i + 1 < len) {
          sb.write(next);
          i += 2;
          continue;
        }
        if (c == quote) {
          // Doubled quote ('' or "") stays inside the literal.
          if (next == quote) {
            sb.write(next);
            i += 2;
            continue;
          }
          quote = null;
        }
        i++;
        continue;
      }

      // Line comments: "-- " (or "--" at end of line) and "#"
      if ((c == '-' &&
              next == '-' &&
              (i + 2 >= len ||
                  script[i + 2] == ' ' ||
                  script[i + 2] == '\t' ||
                  script[i + 2] == '\n' ||
                  script[i + 2] == '\r')) ||
          c == '#') {
        while (i < len && script[i] != '\n') {
          i++;
        }
        continue;
      }

      // Block comments are copied as-is.
      if (c == '/' && next == '*') {
        final end = script.indexOf('*/', i + 2);
        final stop = end == -1 ? len : end + 2;
        sb.write(script.substring(i, stop));
        i = stop;
        continue;
      }

      if (c == '\'' || c == '"' || c == '`') {
        quote = c;
        sb.write(c);
        i++;
        continue;
      }

      if (c == ';') {
        flush();
        i++;
        continue;
      }

      sb.write(c);
      i++;
    }
    flush();
    return statements;
  }

  static bool _isOnlyBlockComment(String stmt) {
    return stmt.startsWith('/*') &&
        stmt.endsWith('*/') &&
        stmt.indexOf('*/') == stmt.length - 2;
  }
}

class CsvField {
  final String value;
  final bool quoted;
  const CsvField(this.value, this.quoted);
}

class CsvUtils {
  /// Parses RFC 4180 style CSV. Quoted fields may contain commas, quotes ("")
  /// and line breaks. Each field remembers whether it was quoted so that an
  /// unquoted empty field can be treated as NULL.
  static List<List<CsvField>> parse(String content) {
    final rows = <List<CsvField>>[];
    var row = <CsvField>[];
    final field = StringBuffer();
    var inQuotes = false;
    var wasQuoted = false;
    var fieldStarted = false;
    var i = 0;
    final len = content.length;

    // Skip UTF-8 BOM
    if (len > 0 && content.codeUnitAt(0) == 0xFEFF) i = 1;

    void endField() {
      row.add(CsvField(field.toString(), wasQuoted));
      field.clear();
      wasQuoted = false;
      fieldStarted = false;
    }

    void endRow() {
      endField();
      // Ignore completely blank lines
      if (!(row.length == 1 && row.first.value.isEmpty && !row.first.quoted)) {
        rows.add(row);
      }
      row = <CsvField>[];
    }

    while (i < len) {
      final c = content[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < len && content[i + 1] == '"') {
            field.write('"');
            i += 2;
            continue;
          }
          inQuotes = false;
          i++;
          continue;
        }
        field.write(c);
        i++;
        continue;
      }

      if (c == '"' && !fieldStarted) {
        inQuotes = true;
        wasQuoted = true;
        fieldStarted = true;
        i++;
        continue;
      }
      if (c == ',') {
        endField();
        i++;
        continue;
      }
      if (c == '\r' || c == '\n') {
        endRow();
        if (c == '\r' && i + 1 < len && content[i + 1] == '\n') i++;
        i++;
        continue;
      }
      field.write(c);
      fieldStarted = true;
      i++;
    }

    if (fieldStarted || field.isNotEmpty || row.isNotEmpty) {
      endRow();
    }
    return rows;
  }
}
