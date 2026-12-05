/// 0.2.3 F1: the arrival "peek" (design (a), DESIGN-F1-ALERTS-2026-12-01.md, approved by the PM 01-12-2026).
///
/// Kotlin's cheap gate (ArrivalParse.shouldParse) starts the headless parse on arrival when ANY Ask first or
/// Auto-record rule is stored. Only the person's own level may decide what happens, so before anything is
/// stored this file looks at the held message: it reads the text over the channel (peekHeld), parses it in
/// memory and asks ONLY the person's stored level (RuleLabeler.levelOnly: no history, no Auto-record decision).
///
/// - Ask first or Auto-record person -> [ArrivalRoute.parse]: the normal parse, store, read back and ack.
/// - A code the user just undid -> [ArrivalRoute.parse] too: the normal path drops it as a duplicate (no alert).
/// - The held copy is already gone -> [ArrivalRoute.parse]: the normal path reports it gone (no alert).
/// - Everything else (Suggested, no rule, a new person, unreadable, too long, airtime, withdrawal,
///   "Record receiver details" off, no labeller, any failure) -> [ArrivalRoute.suggested]: nothing is stored,
///   nothing is acked; Kotlin posts the normal "Tap Parse" pop-up and the message stays held.
///
/// The text lives only in a local variable here; it is never stored, logged, printed or put in an error.
library;

import '../../domain/parsing/parse_result.dart';
import '../../domain/parsing/parsed_sms_fields.dart';
import '../../domain/parsing/sms_parser.dart';
import '../bridge/autoread_bridge.dart';
import '../history/rule_labeler.dart';
import '../logic/non_transaction.dart';
import '../logic/remembered_name.dart';
import '../model/waiting_item.dart' show isValidHeldId;
import '../rules/rule_model.dart' show RuleLevel;
import '../service/autoread_service.dart' show CodeLookup, SmsParseFn, kAutoReadMaxChars;

/// The second entry argument Kotlin passes for a parse started on arrival. Kotlin mirror:
/// ParsePolicy.ARRIVAL_ARG (a test pins them).
const String kArrivalArg = 'arrival';

/// What the arrival peek decided.
enum ArrivalRoute {
  /// Run today's normal parse (store, read back, ack); the alert follows from its outcome.
  parse,

  /// Store nothing, ack nothing: Kotlin posts the "Tap Parse" pop-up and the message stays held.
  suggested,
}

/// True for the levels that are parsed on arrival (the person asked for it).
bool parsesOnArrival(RuleLevel? level) => level == RuleLevel.askFirst || level == RuleLevel.autoRecord;

/// The arrival decision for held message [id]. Never throws: any doubt is [ArrivalRoute.suggested]
/// (the safe side: nothing written, the user still gets the Tap Parse alert).
Future<ArrivalRoute> arrivalRoute({
  required String id,
  required AutoReadBridge bridge,
  required RuleLabeler? labeler,
  CodeLookup? undone,
  SmsParseFn? parser,
  RememberedNameLookup? rememberedName,
}) async {
  try {
    if (!isValidHeldId(id)) return ArrivalRoute.parse; // the normal path answers "gone"
    final held = await bridge.peekHeld(id);
    if (held == null) return ArrivalRoute.parse; // gone: the normal path answers "gone" (no alert)
    if (held.body.length > kAutoReadMaxChars) return ArrivalRoute.suggested;
    if (isNonTransactionNotice(held.body)) return ArrivalRoute.parse; // the normal path drops it
    final result = (parser ?? SmsParser.parse)(held.body);
    final ParsedSmsFields? parsed = switch (result) {
      ParseSuccess(:final fields) => fields,
      _ => null,
    };
    if (parsed == null) return ArrivalRoute.suggested; // unreadable: Tap Parse (PM Q1)
    // 0.2.3: the same remembered name answer the normal parse applies, so the level is looked up for the person
    // the item will be stored as (a name remembered as Send Money has no rule key: Tap Parse).
    final fields = await applyRememberedName(parsed, rememberedName ?? rememberedNameRule);
    // A code the user just undid: the normal path drops it as a duplicate, so no alert comes back (PM Q11).
    if (undone != null && await undone.contains(fields.code)) return ArrivalRoute.parse;
    if (labeler == null) return ArrivalRoute.suggested;
    return parsesOnArrival(await labeler.levelOnly(fields)) ? ArrivalRoute.parse : ArrivalRoute.suggested;
  } catch (_) {
    return ArrivalRoute.suggested;
  }
}
