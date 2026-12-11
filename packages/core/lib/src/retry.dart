/// 실패하면 몇 번 더 시도하는 유틸. 멱등(여러 번 보내도 결과가 같은) 요청에만 쓴다.
///
/// ```dart
/// final v = await retryAsync(
///   () => api.save(x),
///   retryIf: (e) => e is NetworkFailure,
/// );
/// ```
/// - [maxAttempts]: 처음 시도를 포함한 전체 시도 횟수(기본 3).
/// - [delays]: n번째 재시도 전 기다릴 시간. 목록보다 많이 재시도하면 마지막 값을 쓴다.
/// - [retryIf]: true인 에러만 재시도한다. 나머지는 바로 다시 던진다.
Future<T> retryAsync<T>(
  Future<T> Function() action, {
  int maxAttempts = 3,
  List<Duration> delays = const [
    Duration(milliseconds: 400),
    Duration(seconds: 1),
    Duration(seconds: 2),
  ],
  required bool Function(Object error) retryIf,
}) async {
  assert(maxAttempts >= 1, 'maxAttempts는 1 이상');
  var attempt = 0;
  while (true) {
    attempt++;
    try {
      return await action();
    } catch (e) {
      if (attempt >= maxAttempts || !retryIf(e)) rethrow;
      final wait = delays.isEmpty
          ? Duration.zero
          : delays[(attempt - 1).clamp(0, delays.length - 1)];
      if (wait > Duration.zero) await Future<void>.delayed(wait);
    }
  }
}
