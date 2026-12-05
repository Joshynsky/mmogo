/// §AUTOREAD.LINE.APP - 0.2.3 H1 ("one shared line"), the APP's end of the line. Autoread build only.
///
/// Kotlin keeps ONE gate per process (SharedLine / LineGate, in memory). This file tells it two things and answers one:
///  - BEFORE the app opens its database ([AppDatabase.beforeOpenHook]) it asks `opening`; Kotlin answers when no
///    background job holds the file (a headless write or the headless Parse's read-only look-up), then the gate marks
///    the app's line open. After the handle is closed ([AppDatabase.afterCloseHook]) it says `closed`.
///  - Kotlin may hand over a queued entry (`importQueued`): the app then runs its OWN queued import
///    ([RealWaitingRepository.importQueuedNow]: the same `_locked` queue and the same save as a resume ingest), so the
///    entry is recorded through the app's one write line, never beside it. Answer "done", or "late" when the deadline
///    Kotlin gave has passed by the time the line reaches it (nothing is then written for that call; the mark stays
///    stored and the next import takes it), or an error (Kotlin leaves it queued).
///
/// The channel is the same on every platform the autoread build runs on; a missing channel (a test, desktop, Kotlin with
/// the switch off still answers) reads as "no gate": the open simply goes on. No message text crosses.
library;

import 'dart:async';

import 'package:flutter/services.dart';

import '../../data/db/app_database.dart';
import '../data/real_waiting_repository.dart' show RealWaitingAutoRecord, RealWaitingRepository;
import 'line_channel.dart';
import 'recorded_notice.dart';

class AppLine {
  AppLine._();

  /// The repository that runs the import. Set by the running app once it has built its repository; null before that
  /// (and after dispose): a hand-off then answers "failed" and the entry stays queued.
  static RealWaitingRepository? repository;

  static bool _installed = false;
  static MethodChannel? _channel;

  /// Safe to call twice. Sets the database hooks and the hand-off handler; called from `main()` BEFORE anything can
  /// open the database.
  static void install({MethodChannel? channel}) {
    if (_installed) return;
    _installed = true;
    final ch = channel ?? const MethodChannel(kLineChannel);
    _channel = ch;
    ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case kLineImportQueued:
          return handOff(call.arguments);
        case kLineUndoRecorded:
          return handOffUndo(call.arguments);
        default:
          throw MissingPluginException();
      }
    });
    AppDatabase.beforeOpenHook = () => _ask(ch, kLineOpening);
    AppDatabase.afterCloseHook = () => _ask(ch, kLineClosed);
  }

  /// Tests: forget everything installed.
  static void uninstall() {
    _installed = false;
    _channel = null;
    repository = null;
    AppDatabase.beforeOpenHook = null;
    AppDatabase.afterCloseHook = null;
  }

  static Future<void> _ask(MethodChannel ch, String method) async {
    try {
      await ch.invokeMethod<Object?>(method);
    } on MissingPluginException {
      // No gate on this side (a test, another platform): the open goes on.
    }
  }

  /// The app's side of one hand-off ([args] is `{deadline: <ms since epoch>}`). Never throws past here except to answer
  /// "failed" by an error, which Kotlin treats as "leave it queued".
  static Future<String> handOff(Object? args) async {
    final repo = repository;
    if (repo == null) throw StateError('not ready');
    final deadline = args is Map ? (args['deadline'] as num?)?.toInt() : null;
    return repo.importQueuedNow(deadlineMs: deadline);
  }

  /// 0.2.3 H2: the app's side of an Undo tapped on the "Recorded" alert (`{rowId, deadline}`): the row goes to Recently
  /// deleted through the repository's own line. Answers "done", "gone" or "late"; a missing repository or a bad argument is
  /// an error, which Kotlin reads as "could not undo here" (nothing was changed).
  static Future<String> handOffUndo(Object? args) async {
    final repo = repository;
    if (repo == null) throw StateError('not ready');
    final map = args is Map ? args : const <Object?, Object?>{};
    final rowId = map['rowId'] is num ? (map['rowId'] as num).toInt() : null;
    if (rowId == null || rowId <= 0) throw ArgumentError('rowId');
    final deadline = map['deadline'] is num ? (map['deadline'] as num).toInt() : null;
    return repo.undoRowNow(rowId, deadlineMs: deadline);
  }

  /// 0.2.3 H2: tells Kotlin what the shared line recorded while the app is not in front (the repository's
  /// `onRecordedAway`). Kotlin posts the alert. No channel (a test, another platform): nothing happens.
  static Future<void> reportRecorded(List<RecordedNotice> notices) async {
    final ch = _channel;
    if (ch == null) return;
    for (final n in notices) {
      try {
        await ch.invokeMethod<Object?>(kLineRecorded, n.toMap());
      } on MissingPluginException {
        return;
      } catch (_) {}
    }
  }
}
