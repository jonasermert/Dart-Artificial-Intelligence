/// Keep a bounded tail per stream and expose only fixed reason codes.
/// Pub sometimes splits a diagnostic across stream chunks.
class PubDiagnostic {
  final bool offline;
  PubDiagnostic({required this.offline});
  final _tails = <bool, String>{};
  String? _reason;
  void add(String chunk, {required bool stderr}) {
    final text = ('${_tails[stderr] ?? ''}$chunk').toLowerCase();
    _tails[stderr] = text.length > 256
        ? text.substring(text.length - 256)
        : text;
    if (text.contains('tls error') ||
        text.contains('certificate_verify_failed') ||
        text.contains('handshakeexception')) {
      _reason = 'pub_tls';
    } else if (_reason != 'pub_tls') {
      if (text.contains('could not find package') &&
          text.contains('in cache')) {
        _reason = 'pub_cache_miss';
      } else if (text.contains('socketexception') ||
          text.contains('failed host lookup')) {
        _reason = 'pub_connection';
      } else if (text.contains('version solving failed')) {
        _reason ??= offline ? 'pub_offline_resolution' : 'pub_resolution';
      }
    }
  }

  String? get reason => _reason;
}
