/// §AUTOREAD.REMEMBERED_NAME (0.2.3, PM 01-12-2026): auto-read follows a remembered answer for a NAME.
///
/// The parser reads a name-only message (no phone, no "for account") as Pochi (F3). When the user once told
/// mmogo on the paste screen that this name is Send Money (the recipient memory, "Remember this choice"), that
/// answer wins here too: the item becomes Send Money, built exactly as the paste screen builds it
/// ([resolveNameOnly]: no phone, no name, so it shows as Unnamed). A name remembered as Pochi, or not remembered
/// at all, stays Pochi. Nothing is ever written to the memory here (a default Pochi is NOT remembered).
///
/// Looked up whatever "Record receiver details" says, like the paste screen. Any failure or a slow memory
/// keeps the parser's Pochi. Only fields are handled here; no message text.
library;

import '../../data/prefs/recipient_memory.dart';
import '../../domain/parsing/name_only_fields.dart';
import '../../domain/parsing/name_only_resolver.dart';
import '../../domain/parsing/parsed_sms_fields.dart';

/// The remembered answer for a receiver name, or null (not remembered, or unreadable).
typedef RememberedNameLookup = Future<RecipientRule?> Function(String name);

/// The longest the memory may take before the parser's Pochi is kept.
const Duration kRememberedNameBound = Duration(seconds: 2);

/// The real lookup: the recipient memory under the name's key. Never throws.
Future<RecipientRule?> rememberedNameRule(String name, {RecipientMemory? memory}) async {
  try {
    return await (memory ?? RecipientMemory()).lookup(deriveRecipientNameKey(name)).timeout(kRememberedNameBound);
  } catch (_) {
    return null;
  }
}

/// [fields] with a remembered answer applied: a Pochi with a name, no phone and no account whose name is
/// remembered as Send Money comes back as Send Money; anything else comes back unchanged. Never throws.
Future<ParsedSmsFields> applyRememberedName(ParsedSmsFields fields, RememberedNameLookup lookup) async {
  final name = fields.counterpartyLabel;
  if (fields.sourceType != SmsSourceType.pochi ||
      name == null ||
      name.trim().isEmpty ||
      fields.counterpartyPhone != null ||
      fields.paybillAccountNumber != null) {
    return fields;
  }
  RecipientRule? rule;
  try {
    rule = await lookup(name);
  } catch (_) {
    return fields;
  }
  if (rule?.type != SmsSourceType.sendMoney) return fields; // Pochi stays Pochi (remembered or default)
  final r = resolveNameOnly(
    NameOnlyFields(
      code: fields.code,
      amountCents: fields.amountCents,
      transactionCostCents: fields.transactionCostCents,
      name: name,
      transactionOccurredAt: fields.transactionOccurredAt,
    ),
    rule,
  );
  return r is Resolved ? r.fields : fields;
}
