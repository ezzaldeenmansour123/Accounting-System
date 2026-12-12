// Helpers for reading rows returned by AccountingService list methods.
// The service returns List<Map<String, Object?>>; column names may vary
// slightly, so each reader tries several candidate keys.
int rowInt(Map<String, Object?> row, List<String> keys,
    [int defaultValue = 0]) {
  for (final key in keys) {
    final value = row[key];
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      final parsed = int.tryParse(value);
      if (parsed != null) {
        return parsed;
      }
    }
  }
  return defaultValue;
}

double rowDouble(Map<String, Object?> row, List<String> keys,
    [double defaultValue = 0]) {
  for (final key in keys) {
    final value = row[key];
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      final parsed = double.tryParse(value);
      if (parsed != null) {
        return parsed;
      }
    }
  }
  return defaultValue;
}

String rowStr(Map<String, Object?> row, List<String> keys,
    [String defaultValue = '']) {
  for (final key in keys) {
    final value = row[key];
    if (value == null) {
      continue;
    }
    if (value is String) {
      return value;
    }
    return value.toString();
  }
  return defaultValue;
}

bool rowBool(Map<String, Object?> row, List<String> keys,
    [bool defaultValue = false]) {
  for (final key in keys) {
    final value = row[key];
    if (value is bool) {
      return value;
    }
    if (value is num) {
      return value != 0;
    }
    if (value is String) {
      if (value == '1' || value.toLowerCase() == 'true') {
        return true;
      }
      if (value == '0' || value.toLowerCase() == 'false') {
        return false;
      }
    }
  }
  return defaultValue;
}

/// Reads a nullable int id from a row (keys 'id' by default).
int? rowId(Map<String, Object?> row, [String key = 'id']) {
  final value = row[key];
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value);
  }
  return null;
}
