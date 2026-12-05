/// §AUTOREAD.LINE.HISTORY_GUARD - 0.2.3 H1: the headless Parse's gate for its read-only history look-up
/// (FfiHistoryReader reads the live database file through its own SQLite copy, see there). Kotlin's SharedLine answers
/// `lineEnter` with true only when NO app engine exists in the process and no other background job holds the file; the
/// look-up then holds the lock until it has closed its handle (`lineLeave`). Any other answer, or any error, means "do not
/// read": the caller falls back to the preferences summary. Autoread build only; no data crosses (only the held id).
library;

import 'package:flutter/services.dart';

abstract class HistoryLineGuard {
  /// True = the file may be read now; the caller must then call [leave] after closing its handle.
  Future<bool> enter();

  Future<void> leave();
}

/// The real guard over the Parse engine's channel (kBackgroundChannel). Fails closed.
class ChannelHistoryGuard implements HistoryLineGuard {
  ChannelHistoryGuard(this._channel, this._id);
  final MethodChannel _channel;
  final String _id;

  @override
  Future<bool> enter() async {
    try {
      return await _channel.invokeMethod<bool>('lineEnter', <String, Object?>{'id': _id}) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> leave() async {
    try {
      await _channel.invokeMethod<void>('lineLeave', <String, Object?>{'id': _id});
    } catch (_) {}
  }
}
