import '../../desktop/lib/delivery/delivery_support.dart' show TransientModelError;

/// Replay only explicit rejections of read-only retrieval chat requests.
/// Leave scheduling to the caller if the server provided Retry-After.
Future<T> retryRetrievalChat<T>(Future<T> Function() send) async {
  for (var attempt = 0; ; attempt++) {
    try {
      return await send();
    } on TransientModelError catch (error) {
      if (attempt >= 2 || error.hasRetryAfter) rethrow;
      await Future<void>.delayed(Duration(milliseconds: 250 << attempt));
    }
  }
}
