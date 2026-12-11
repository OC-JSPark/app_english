// 모델 fromJson에서 쓰는 작은 변환 함수들. 서버 값이 조금 달라도(int/double/문자열 숫자,
// null) 앱이 죽지 않도록 너그럽게 읽는다. 이 폴더 밖에서는 쓰지 않는다.

typedef Json = Map<String, dynamic>;

Json jsonMap(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

Json? jsonMapOrNull(Object? v) => v is Map ? Map<String, dynamic>.from(v) : null;

List<T> jsonList<T>(Object? v, T Function(Json json) f) => [
      if (v is List)
        for (final e in v)
          if (e is Map) f(Map<String, dynamic>.from(e)),
    ];

List<String> stringList(Object? v) => [
      if (v is List)
        for (final e in v)
          if (e != null) e.toString(),
    ];

List<int> intList(Object? v) => [
      if (v is List)
        for (final e in v)
          if (intOrNull(e) case final int i) i,
    ];

int? intOrNull(Object? v) => switch (v) {
      final int i => i,
      final num n => n.toInt(),
      final String s => int.tryParse(s) ?? double.tryParse(s)?.toInt(),
      _ => null,
    };

int intOr(Object? v, [int fallback = 0]) => intOrNull(v) ?? fallback;

/// Pydantic Decimal은 문자열("1.50")로 올 수 있어서 문자열 숫자도 받는다.
double? doubleOrNull(Object? v) => switch (v) {
      final num n => n.toDouble(),
      final String s => double.tryParse(s),
      _ => null,
    };

double doubleOr(Object? v, [double fallback = 0]) => doubleOrNull(v) ?? fallback;

bool boolOr(Object? v, [bool fallback = false]) => v is bool ? v : fallback;

String? stringOrNull(Object? v) => v?.toString();

String stringOr(Object? v, [String fallback = '']) => v?.toString() ?? fallback;

DateTime? dateTimeOrNull(Object? v) => v is String ? DateTime.tryParse(v) : null;

String? dateTimeToJson(DateTime? v) => v?.toUtc().toIso8601String();

/// 서버 문자열 → enum. 모르는 값은 [fallback].
T enumByWire<T extends Enum>(List<T> values, Object? wire, String Function(T) wireOf, T fallback) {
  for (final v in values) {
    if (wireOf(v) == wire) return v;
  }
  return fallback;
}
