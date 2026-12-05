/// §AUTOREAD.SERVICE — turns one held message into a waiting item.
///
/// Order: validate id, claim, peek, cap length, parse (the app's existing
/// parser), put, READ BACK, and only then ack. A crash between the write and
/// the ack is harmless: the next parse sees the same item and answers
/// [ParseOutcome.duplicate]. The message body is never logged or printed; the
/// only values ever reported are outcome codes.
library;

import '../../domain/parsing/parse_result.dart';
import '../../domain/parsing/parsed_sms_fields.dart';
import '../../domain/parsing/sms_parser.dart';
import '../bridge/autoread_bridge.dart';
import '../logic/held_describe.dart' show lightRead;
import '../logic/remembered_name.dart';
import '../logic/non_transaction.dart';
import '../data/pending_items_store.dart';
import '../model/held_description.dart';
import '../model/waiting_item.dart';
import '../model/waiting_repository.dart' show ParseOutcome;

export '../model/waiting_repository.dart' show ParseOutcome;

/// Why the last [AutoReadService.parse] ended as [ParseOutcome.couldNotRead].
enum ParseFailure {
  /// The text is not a recognised M-Pesa confirmation (or needs a type).
  notRecognised,

  /// More than [kAutoReadMaxChars] characters.
  tooLong,

  /// The waiting list is full; the message stays held.
  queueFull,

  /// The write could not be read back; the message stays held.
  notSaved,
}

/// Longest held message the service will parse (more than this is refused).
const int kAutoReadMaxChars = 2000;

/// Is this M-Pesa code already a saved transaction? The app wires it to saved
/// transactions later.
abstract class CodeLookup {
  Future<bool> contains(String displayCode);
}

/// A parse function with the same shape as `SmsParser.parse`.
typedef SmsParseFn = ParseResult Function(String rawMessage);

/// What [AutoReadService.inspect] found.
enum HeldLook {
  readable,
  unreadable,
  duplicate,
  gone,
  busy,

  /// A known non-transaction notice (see `isNonTransactionNotice`): dropped
  /// quietly, never listed.
  ignored,
}

class HeldInspection {
  const HeldInspection(this.look, {this.heldAt});
  final HeldLook look;

  /// Set for [HeldLook.readable] and [HeldLook.unreadable].
  final DateTime? heldAt;
}

/// What [AutoReadService.lookForDetails] found. Holds the parser's fields (a
/// readable message) or the light reader's code, amount and time ([light], an
/// unreadable one), never the body or any words of it.
class HeldDetailsLook {
  const HeldDetailsLook(this.look, {this.heldAt, this.fields, this.light});
  final HeldLook look;
  final DateTime? heldAt;
  final ParsedSmsFields? fields;
  final HeldDescription? light;
}

class AutoReadService {
  AutoReadService({
    required AutoReadBridge bridge,
    required PendingItemsStore store,
    required CodeLookup savedCodes,
    required DateTime Function() now,
    SmsParseFn? parser,
    RememberedNameLookup? rememberedName,
  })  : _bridge = bridge,
        _store = store,
        _savedCodes = savedCodes,
        _now = now,
        _parser = parser ?? SmsParser.parse,
        _remembered = rememberedName ?? rememberedNameRule;

  final AutoReadBridge _bridge;
  final PendingItemsStore _store;
  final CodeLookup _savedCodes;
  // ignore: unused_field
  final DateTime Function() _now;
  final SmsParseFn _parser;

  /// 0.2.3: the remembered answer for a name (a remembered Send Money turns a parsed Pochi into Send Money).
  final RememberedNameLookup _remembered;

  ParseFailure? _lastFailure;

  /// The parser's fields of [body] with a remembered name answer applied ([applyRememberedName]), or null when
  /// the text is not a recognised transaction. The body stays inside this method.
  Future<ParsedSmsFields?> _fieldsOf(String body) async {
    final result = _parser(body);
    if (result is! ParseSuccess) return null;
    return applyRememberedName(result.fields, _remembered);
  }

  /// The reason for the last [ParseOutcome.couldNotRead]; null after any other
  /// outcome.
  ParseFailure? get lastFailure => _lastFailure;

  Future<ParseOutcome> parse(String id) async {
    _lastFailure = null;
    if (!isValidHeldId(id)) return ParseOutcome.gone;
    if (!await _bridge.claim(id)) return ParseOutcome.gone;
    try {
      return await _parseClaimed(id);
    } finally {
      await _bridge.release(id);
    }
  }

  Future<ParseOutcome> _parseClaimed(String id) async {
    final held = await _bridge.peekHeld(id);
    if (held == null) return ParseOutcome.gone;

    if (held.body.length > kAutoReadMaxChars) {
      return _fail(ParseFailure.tooLong);
    }

    if (isNonTransactionNotice(held.body)) {
      await _bridge.ackHeld(id, generation: await _bridge.readGeneration());
      return ParseOutcome.gone;
    }
    final fields = await _fieldsOf(held.body);
    if (fields == null) return _fail(ParseFailure.notRecognised);

    final generation = await _bridge.readGeneration();

    if (await _savedCodes.contains(fields.code)) {
      await _bridge.ackHeld(id, generation: generation);
      return ParseOutcome.duplicate;
    }

    final item = WaitingItem(
      id: id,
      kind: WaitingKind.waitingCategory,
      heldAt: held.heldAt,
      parsed: fields,
    );

    switch (await _store.put(item, generation: generation)) {
      case StoreResult.stored:
      case StoreResult.storedFlagged:
        final stored = await _store.list();
        if (!stored.any((i) => i.id == id)) {
          // Not read back: keep the message held.
          return _fail(ParseFailure.notSaved);
        }
        await _bridge.ackHeld(id, generation: generation);
        return ParseOutcome.parsed;
      case StoreResult.duplicate:
        await _bridge.ackHeld(id, generation: generation);
        return ParseOutcome.duplicate;
      case StoreResult.full:
        return _fail(ParseFailure.queueFull);
      case StoreResult.staleGeneration:
        return ParseOutcome.gone;
    }
  }

  /// Looks at held message [id] WITHOUT storing anything: is it readable (the
  /// app's parser accepts it), unreadable, already a saved payment (the held
  /// copy is then acked and dropped, like a duplicate parse), gone, or being
  /// handled by someone else ([HeldLook.busy])? Used when the app lists what
  /// is held. The body is parsed and dropped; only the outcome and the
  /// held time leave this method.
  Future<HeldInspection> inspect(String id) async {
    if (!isValidHeldId(id)) return const HeldInspection(HeldLook.gone);
    if (!await _bridge.claim(id)) return const HeldInspection(HeldLook.busy);
    try {
      final held = await _bridge.peekHeld(id);
      if (held == null) return const HeldInspection(HeldLook.gone);
      if (held.body.length > kAutoReadMaxChars) {
        return HeldInspection(HeldLook.unreadable, heldAt: held.heldAt);
      }
      if (isNonTransactionNotice(held.body)) {
        // PM decision 01-11-2026: a non-transaction message is dropped quietly.
        await _bridge.ackHeld(id, generation: await _bridge.readGeneration());
        return const HeldInspection(HeldLook.ignored);
      }
      final fields = await _fieldsOf(held.body);
      if (fields == null) return HeldInspection(HeldLook.unreadable, heldAt: held.heldAt);
      final already = await _savedCodes.contains(fields.code) ||
          (await _store.list()).any((i) => i.parsed == fields);
      if (already) {
        await _bridge.ackHeld(id, generation: await _bridge.readGeneration());
        return const HeldInspection(HeldLook.duplicate);
      }
      return HeldInspection(HeldLook.readable, heldAt: held.heldAt);
    } finally {
      await _bridge.release(id);
    }
  }

  /// The one-time look the Details sheet makes at held message [id]: claim,
  /// peek, parse, release. Nothing is stored and nothing is acked. The body
  /// stays inside this method; the result holds only the parser's fields (a
  /// readable message) or the light reader's code, amount and time.
  Future<HeldDetailsLook> lookForDetails(String id) async {
    if (!isValidHeldId(id)) return const HeldDetailsLook(HeldLook.gone);
    if (!await _bridge.claim(id)) return const HeldDetailsLook(HeldLook.busy);
    try {
      final held = await _bridge.peekHeld(id);
      if (held == null) return const HeldDetailsLook(HeldLook.gone);
      if (isNonTransactionNotice(held.body)) return const HeldDetailsLook(HeldLook.ignored);
      ParsedSmsFields? fields;
      if (held.body.length <= kAutoReadMaxChars) {
        fields = await _fieldsOf(held.body);
      }
      if (fields != null) {
        return HeldDetailsLook(HeldLook.readable, heldAt: held.heldAt, fields: fields);
      }
      return HeldDetailsLook(HeldLook.unreadable,
          heldAt: held.heldAt,
          light: held.body.length <= kAutoReadMaxChars ? lightRead(held.body) : const HeldDescription());
    } finally {
      await _bridge.release(id);
    }
  }

  ParseOutcome _fail(ParseFailure why) {
    _lastFailure = why;
    return ParseOutcome.couldNotRead;
  }
}
