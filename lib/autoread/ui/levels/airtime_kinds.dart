/// §AUTOREAD.LEVELS.AIRTIME_KINDS: the two airtime kinds as "recipients" of the 0.2.3 item 7 layout (PM signed the
/// mock 02-12-2026): which kind is set, how to switch it, and the words that are new. The storage and the ingest
/// are the old ones, unchanged: a kind is "set" when its old switch is on (`AirtimeAutoController.on` for For
/// myself, `.onOther` for For another number; keys `kAirtimeAutoPrefKey` / `kAirtimeAutoOtherPrefKey`).
/// Pure Dart, no widgets. Words that are not the app's existing ones carry `SIGNED (PM 04-12-2026)`; the PM signs them.
library;

import '../../../domain/airtime/airtime_kind.dart' show kAirtimeNameMyself, kAirtimeNameOther;
import '../../../domain/format/source_types.dart' show sourceTypeName;
import '../../logic/airtime_auto.dart';
import '../airtime_kind_copy.dart' show kAirKindMyselfLabel, kAirKindOtherLabel;
import '../auto_record_copy.dart' show autoRecordOffToast, autoRecordOnToast;

enum AirtimeKind {
  myself,
  other;

  /// The kind's name: the old switch label ("For myself" / "For another number", SIGNED 13-11).
  String get label => this == myself ? kAirKindMyselfLabel : kAirKindOtherLabel;

  /// The built-in category the kind records into (fixed by the kind; the row cannot change it).
  String get categoryName => this == myself ? kAirtimeNameMyself : kAirtimeNameOther;

  /// Widget-key suffix.
  String get id => name;
}

/// The kinds in the order they are drawn.
const List<AirtimeKind> kAirtimeKinds = [AirtimeKind.myself, AirtimeKind.other];

/// True when [k] is set (its Auto-record switch is on).
bool airtimeKindSet(AirtimeAutoController c, AirtimeKind k) => k == AirtimeKind.myself ? c.on : c.onOther;

/// The kinds that are set now, in drawing order.
List<AirtimeKind> airtimeKindsSet(AirtimeAutoController c) => [for (final k in kAirtimeKinds) if (airtimeKindSet(c, k)) k];

/// Switches [k] with the old switch's own callback (same storage, same "record what already waits" step).
/// For another number has no callback in a controller built without one: nothing happens then.
Future<void> setAirtimeKind(AirtimeAutoController c, AirtimeKind k, bool on) async {
  if (k == AirtimeKind.myself) {
    await c.onSwitch(on);
  } else {
    final f = c.onSwitchOther;
    if (f != null) await f(on);
  }
}

/// The notice after a change: the app's existing on / off words.
String airtimeKindToast(AirtimeKind k, bool on) => on ? autoRecordOnToast(k.label) : autoRecordOffToast(k.label);

// ---------------------------------------------------------------- new words (SIGNED (PM 04-12-2026))
// The identity line on the main-page row and the type under a Set up row: the type's one name (source_types.dart).
final String kAirtimeIdentity = sourceTypeName('AIRTIME');
// SIGNED (PM 04-12-2026) (mock mk-air-layout: what the main-page row says; line style of hardRowRecordsNoLimit)
const String kAirtimeRowLine = 'Records as Airtime, never asks first';
// SIGNED (PM 04-12-2026) (mock mk-air-layout: a Set up row of a kind that has no Auto-record yet)
const String kAirtimeNotSetUp = 'not set up';
// SIGNED (PM 04-12-2026) (mock mk-air-layout: the line under the chips when the A chip is chosen)
const String kAirtimeSetUpHint = 'Airtime has no names. Set up how each kind is recorded.';
// SIGNED (PM 04-12-2026) (mock mk-air-layout: the reason Suggest and Ask first are greyed)
const String kAirtimeOnlyAuto = 'Airtime is always airtime, so there is nothing to suggest or ask about. Only Auto-record applies.';
// SIGNED (PM 04-12-2026) (mock mk-air-layout: under the fixed category)
const String kAirtimeCategoryFixed = 'Set by the kind of airtime. It cannot be changed.';
// SIGNED (PM 04-12-2026) (mock mk-air-layout: the Set up button of a set kind)
const String kAirtimeTurnOff = 'Turn off Auto-record';
// SIGNED (PM 04-12-2026) (the one line on the main page while no airtime kind is set)
const String kAirtimeMainHint = 'Airtime is not set up. Tap Set up, then A, to have it recorded for you.';

// SIGNED (PM 04-12-2026) (mock mk-air-layout: How Auto-record works, for airtime). Since H3 the promise holds: a phone alert
// "Recorded Ksh N" with Undo follows every airtime auto-record made while the app is not in front (in front: the in-app pill).
String airtimeAutoHow(AirtimeKind k) =>
    'Airtime ${k == AirtimeKind.myself ? 'you buy for yourself' : 'you buy for another number'} is recorded as '
    'Airtime with no tap. You get a notice every time, and you can Undo it.';

/// What a screen reader says for a Set up row of [k].
String airtimeSetupRowSpoken(AirtimeKind k, {required bool set, required String autoRecordName}) =>
    [k.label, kAirtimeIdentity, set ? autoRecordName : kAirtimeNotSetUp].join(', ');
