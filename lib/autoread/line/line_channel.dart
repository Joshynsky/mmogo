/// §AUTOREAD.LINE.CHANNEL - the names the Dart side and Kotlin's SharedLine / LineWriter share (0.2.3 H1). Each Kotlin
/// mirror is pinned by test/autoread/line/line_kotlin_pin_test.dart.
library;

/// The app's own channel: Dart -> Kotlin [kLineOpening] / [kLineClosed]; Kotlin -> Dart [kLineImportQueued].
/// Kotlin mirror: SharedLine.APP_CHANNEL.
const String kLineChannel = 'app.mmogo/line';
const String kLineOpening = 'opening';
const String kLineClosed = 'closed';
const String kLineImportQueued = 'importQueued';

/// 0.2.3 H2: Dart -> Kotlin, "I recorded these (the app is not in front)": Kotlin posts the "Recorded ... Undo" alert.
/// Also sent on the headless writer's channel. Kotlin mirror: SharedLine.APP_CHANNEL handler / LineWriter.onCall `recorded`.
const String kLineRecorded = 'recorded';

/// 0.2.3 H2: Kotlin -> Dart (hand-off of an Undo tapped on that alert): `{rowId, deadline}`; answers [kLineDone],
/// [kLineGone] or [kLineLate]. Kotlin mirror: SharedLine.handOffUndo.
const String kLineUndoRecorded = 'undoRecorded';

/// 0.2.3 H2: the headless writer's report of its Undo, Dart -> Kotlin on the writer's channel: `{result}`. Kotlin mirror:
/// LineWriter.onCall `undone`.
const String kLineUndone = 'undone';

/// The writer's second entry argument that makes it undo one row instead of importing: `[heldId, 'undo', '<rowId>']`.
/// Kotlin mirror: LineWriter.UNDO_ARG.
const String kLineUndoArg = 'undo';

/// The headless writer's channel (its own engine only). Kotlin mirror: LineWriter.CHANNEL.
const String kLineWriterChannel = 'app.mmogo/autoread_line_bg';

/// The entry function Kotlin starts by name (it lives in lib/main.dart). Kotlin mirror: LineWriter.ENTRY_FUNCTION.
const String kLineWriterEntry = 'lineRecordEntry';

/// The answers of a hand-off. Kotlin mirror: HandOff.answer ("done", "late").
const String kLineDone = 'done';
const String kLineLate = 'late';

/// H2: an Undo found the row already in Recently deleted, or no such row (nothing was changed).
const String kLineGone = 'gone';

/// Dart's own cap on a headless write (open, import, close), in ms. Kotlin mirror: LineConfig.WRITER_DART_CAP_MS.
const int kLineWriterCapMs = 4000;

/// The headless Parse's look-up channel methods ([kBackgroundChannel] engine). Kotlin mirror: ParseRunner.onCall.
const String kLineEnter = 'lineEnter';
const String kLineLeave = 'lineLeave';
