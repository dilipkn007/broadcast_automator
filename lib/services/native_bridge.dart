import 'dart:convert';

import 'package:flutter/services.dart';

/// Bridges Flutter <-> native Android for WhatsApp automation, system
/// overlay, CSV import and attachment picking.
class NativeBridge {
  NativeBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.makhanchor.broadcastautomator/native');

  /// Starts an automated WhatsApp broadcast for [campaignId].
  /// Returns a map with `started`, `accessibilityEnabled`, `overlayPermission`
  /// and optionally `error`.
  static Future<Map<String, dynamic>> startBroadcast(String campaignId) async {
    final result = await _channel.invokeMethod('startBroadcast', {
      'campaignId': campaignId,
    });
    return _toMap(result);
  }

  static Future<void> stopBroadcast() async {
    await _channel.invokeMethod('stopBroadcast');
  }

  static Future<void> pauseBroadcast() async {
    await _channel.invokeMethod('pauseBroadcast');
  }

  static Future<void> pauseBroadcastAndExit() async {
    await _channel.invokeMethod('pauseBroadcastAndExit');
  }

  static Future<void> resumeBroadcast() async {
    await _channel.invokeMethod('resumeBroadcast');
  }

  /// Live status of the running broadcast job (read from native prefs).
  static Future<Map<String, dynamic>> getBroadcastStatus() async {
    final result = await _channel.invokeMethod('getBroadcastStatus');
    return _toMap(result);
  }

  /// Full report of the last broadcast job including duration and contact results.
  static Future<Map<String, dynamic>> getBroadcastReport() async {
    final result = await _channel.invokeMethod('getBroadcastReport');
    return _toMap(result);
  }

  /// Opens WhatsApp directly to [phone] with [message] prefilled for manual sending.
  /// Automatically returns to the app when the user taps Send (if accessibility service is active).
  static Future<bool> openManualWhatsAppChat({
    required String phone,
    required String message,
    String? contactId,
  }) async {
    try {
      final result = await _channel.invokeMethod('openManualWhatsAppChat', {
        'phone': phone,
        'message': message,
        'contactId': contactId ?? '',
      });
      return result == true;
    } catch (_) {
      return false;
    }
  }

  /// Shares a formatted text report via Android Share Sheet or directly to WhatsApp ([target] = 'whatsapp').
  static Future<bool> shareReportText({
    required String text,
    required String subject,
    String target = '',
  }) async {
    try {
      final result = await _channel.invokeMethod('shareReportText', {
        'text': text,
        'subject': subject,
        'target': target,
      });
      return result == true;
    } catch (_) {
      return false;
    }
  }

  /// Generates a real .xlsx Excel report natively and shares it via Android Share Sheet or WhatsApp.
  static Future<bool> shareReportExcel({
    required String fileName,
    required String subject,
    required List<List<String>> summaryRows,
    required List<String> contactHeaders,
    required List<List<String>> contactRows,
    String target = '',
  }) async {
    try {
      final result = await _channel.invokeMethod('shareReportExcel', {
        'fileName': fileName,
        'subject': subject,
        'summaryRows': summaryRows,
        'contactHeaders': contactHeaders,
        'contactRows': contactRows,
        'target': target,
      });
      return result == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isAccessibilityEnabled() async {
    final result = await _channel.invokeMethod('isAccessibilityEnabled');
    return result == true;
  }

  static Future<void> openAccessibilitySettings() async {
    await _channel.invokeMethod('openAccessibilitySettings');
  }

  static Future<bool> canDrawOverlays() async {
    final result = await _channel.invokeMethod('canDrawOverlays');
    return result == true;
  }

  static Future<void> openOverlaySettings() async {
    await _channel.invokeMethod('openOverlaySettings');
  }

  /// Picks a .csv file and returns `{content, name}`.
  /// Throws [MissingPluginException] / [PlatformException] when unavailable
  /// or cancelled (error code `cancelled`).
  static Future<Map<String, dynamic>> pickCsv() async {
    final result = await _channel.invokeMethod('pickCsv');
    return _toMap(result);
  }

  /// Picks a media/document attachment, copies it into app storage and
  /// returns `{path, mimeType, name}`.
  static Future<Map<String, dynamic>> pickAttachment() async {
    final result = await _channel.invokeMethod('pickAttachment');
    return _toMap(result);
  }

  /// Checks whether READ_CONTACTS permission has been granted.
  static Future<bool> hasContactsPermission() async {
    final result = await _channel.invokeMethod('hasContactsPermission');
    return result == true;
  }

  /// Retrieves all contacts from the Android phonebook that have phone numbers.
  /// Automatically prompts for permission if not yet granted.
  /// Throws [PlatformException] with code `permission_denied` if denied by user.
  static Future<List<Map<String, String>>> getPhoneContacts() async {
    final result = await _channel.invokeMethod('getDeviceContacts');
    if (result is List) {
      return result.map((item) {
        if (item is Map) {
          return {
            'name': item['name']?.toString() ?? '',
            'phone': item['phone']?.toString() ?? '',
          };
        }
        return <String, String>{};
      }).where((c) => (c['phone'] ?? '').isNotEmpty).toList();
    }
    return [];
  }

  /// Opens the system contact picker to select a single contact without requiring permissions.
  static Future<Map<String, String>?> pickSingleContact() async {
    final result = await _channel.invokeMethod('pickSingleContact');
    if (result is Map) {
      return {
        'name': result['name']?.toString() ?? '',
        'phone': result['phone']?.toString() ?? '',
      };
    }
    return null;
  }

  /// Persists the automation job (contacts + message + settings + attachments) natively so
  /// the accessibility service can run it.
  static Future<void> saveJob({
    required String campaignId,
    required String campaignName,
    required String message,
    required int delaySeconds,
    int? preSendDelaySeconds,
    required bool randomizeDelay,
    required bool autoRetry,
    required bool skipInvalid,
    required List<Map<String, dynamic>> contacts,
    String? attachmentPath,
    String? attachmentMime,
    List<Map<String, String>>? attachments,
    int? autoPauseMinutes,
    int? pauseAfterMessages,
    int? autoResumeMinutes,
  }) async {
    await _channel.invokeMethod('saveJob', {
      'campaignId': campaignId,
      'campaignName': campaignName,
      'message': message,
      'delaySeconds': delaySeconds,
      'preSendDelaySeconds': preSendDelaySeconds ?? 2,
      'randomizeDelay': randomizeDelay,
      'autoRetry': autoRetry,
      'skipInvalid': skipInvalid,
      'contacts': contacts,
      'attachmentPath': attachmentPath,
      'attachmentMime': attachmentMime,
      'attachments': attachments,
      'autoPauseMinutes': autoPauseMinutes,
      'pauseAfterMessages': pauseAfterMessages,
      'autoResumeMinutes': autoResumeMinutes,
    });
  }

  static Map<String, dynamic> _toMap(dynamic value) {
    if (value is Map) {
      return value.map((key, value) => MapEntry(key.toString(), value));
    }
    return const {};
  }
}

/// Sanitizes a phone number for WhatsApp deep links (Indian format default).
String normalizeWhatsAppNumber(String phone) {
  var digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return digits;
  if (digits.startsWith('0')) digits = digits.substring(1);
  if (digits.length == 10) digits = '91$digits';
  return digits;
}

/// Replaces `{Placeholder}` or `{{Placeholder}}` tokens in [message] with contact values (case-insensitive).
String resolveMessageTemplate(String message, Map<String, String> values) {
  var resolved = message;
  values.forEach((key, value) {
    final pattern = RegExp(
      '\\{\\{\\s*${RegExp.escape(key)}\\s*\\}\\}|\\{\\s*${RegExp.escape(key)}\\s*\\}',
      caseSensitive: false,
    );
    resolved = resolved.replaceAll(pattern, value);
  });
  return resolved;
}

List<String> _parseCsvRow(String line) {
  final cells = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < line.length && line[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        buffer.write(ch);
      }
    } else {
      if (ch == '"') {
        inQuotes = true;
      } else if (ch == ',') {
        cells.add(buffer.toString().trim());
        buffer.clear();
      } else {
        buffer.write(ch);
      }
    }
  }
  cells.add(buffer.toString().trim());
  return cells;
}

/// Parses [csvText] into rows of cells, handling quoted fields and
/// embedded commas/newlines.
List<List<String>> parseCsv(String csvText) {
  final rows = <List<String>>[];
  final lines = csvText.split(RegExp(r'\r?\n'));
  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    rows.add(_parseCsvRow(line));
  }
  return rows;
}

/// Result of parsing CSV rows with dynamic custom columns.
class ParsedCsvData {
  final List<String> customColumns;
  final List<Map<String, dynamic>> contacts;

  const ParsedCsvData({
    required this.customColumns,
    required this.contacts,
  });
}

/// Converts parsed CSV rows into contacts with dynamic custom columns.
/// Extra columns (such as age, class, etc.) are captured in 'extra_fields' Map<String, String>.
ParsedCsvData parseCsvToContactsWithColumns(List<List<String>> rows) {
  if (rows.isEmpty) {
    return const ParsedCsvData(customColumns: [], contacts: []);
  }

  final headerRaw = rows.first;
  final headerLower = headerRaw.map((h) => h.trim().toLowerCase()).toList();

  var nameIdx = headerLower.indexWhere((h) => h.contains('name'));
  var phoneIdx = headerLower.indexWhere((h) =>
      h.contains('phone') ||
      h.contains('number') ||
      h.contains('mobile') ||
      h.contains('contact'));

  var startRow = 0;
  final hasHeader = nameIdx != -1 || phoneIdx != -1;
  final actualNameIdx = nameIdx != -1 ? nameIdx : 0;
  final actualPhoneIdx = phoneIdx != -1 ? phoneIdx : 1;

  final customColumns = <String>[];
  if (hasHeader) {
    startRow = 1;
    for (var i = 0; i < headerRaw.length; i++) {
      if (i != actualNameIdx && i != actualPhoneIdx) {
        final col = headerRaw[i].trim();
        if (col.isNotEmpty && !customColumns.contains(col)) {
          customColumns.add(col);
        }
      }
    }
  }

  final contacts = <Map<String, dynamic>>[];
  for (var r = startRow; r < rows.length; r++) {
    final row = rows[r];
    if (row.isEmpty) continue;
    final name = actualNameIdx < row.length ? row[actualNameIdx].trim() : '';
    final phone = actualPhoneIdx < row.length ? row[actualPhoneIdx].trim() : '';
    if (phone.isEmpty) continue;

    final extraFields = <String, String>{};
    if (hasHeader) {
      for (var i = 0; i < row.length; i++) {
        if (i != actualNameIdx && i != actualPhoneIdx && i < headerRaw.length) {
          final col = headerRaw[i].trim();
          if (col.isNotEmpty) {
            extraFields[col] = row[i].trim();
          }
        }
      }
    }

    contacts.add({
      'name': name,
      'phone': phone,
      'extra_fields': extraFields,
    });
  }

  // Deduplicate contacts by normalized phone number, keeping the first occurrence.
  final seenNumbers = <String>{};
  final uniqueContacts = <Map<String, dynamic>>[];
  for (final contact in contacts) {
    final normalized = normalizeWhatsAppNumber(contact['phone']?.toString() ?? '');
    if (normalized.isNotEmpty && seenNumbers.add(normalized)) {
      uniqueContacts.add(contact);
    }
  }

  // Sort contacts in alphabetical order by name
  uniqueContacts.sort((a, b) {
    final nameA = (a['name']?.toString() ?? '').trim().toLowerCase();
    final nameB = (b['name']?.toString() ?? '').trim().toLowerCase();
    if (nameA.isEmpty && nameB.isEmpty) return 0;
    if (nameA.isEmpty) return 1;
    if (nameB.isEmpty) return -1;
    return nameA.compareTo(nameB);
  });

  return ParsedCsvData(
    customColumns: customColumns,
    contacts: uniqueContacts,
  );
}

/// Converts parsed CSV rows into `{name, phone}` contact maps, using the
/// header row (Name/Phone, case-insensitive) to locate columns. Falls back
/// to column order when no header matches.
List<Map<String, String>> csvRowsToContacts(List<List<String>> rows) {
  final parsed = parseCsvToContactsWithColumns(rows);
  return parsed.contacts.map((c) => {
    'name': c['name']?.toString() ?? '',
    'phone': c['phone']?.toString() ?? '',
  }).toList();
}

String encodeJson(Object? value) => json.encode(value);

/// Parses raw pasted text (e.g. from WhatsApp, Notes, or Sheets) into contacts with
/// name, phone, and optional dynamic extra columns (`extra_fields`).
///
/// Supports formats:
/// - Plain numbers: "9876543210" or "+91 98765 43210"
/// - "Name - Number": "John - +91 9876543210"
/// - "Name: Number": "Alice: 9876543211"
/// - "Name, Number[, Extra...]": "Bob, 9876543212, 25"
/// - "Number - Name": "9876543210 - David"
/// - Numbered lists: "1. Rahul: 9876543210"
/// - Tab-separated (TSV): "Keerthan Hitesh\t9380421337\t18"
/// - Mixed space & tab: "Shubham 8604633451\t27"
/// - Space-separated with 3rd column: "Dilip 9019820651 25"
ParsedCsvData parseRawTextContactsWithColumns(
  String rawText, {
  List<String> existingCustomColumns = const [],
}) {
  if (rawText.trim().isEmpty) {
    return const ParsedCsvData(customColumns: [], contacts: []);
  }

  final rawEntries = <Map<String, dynamic>>[];
  final seenPhones = <String>{};
  final detectedHeaders = <String>[];
  var maxExtraCols = 0;

  final lines = rawText.split(RegExp(r'\r?\n'));
  // Matches standard phone formats without greedily swallowing space-separated trailing columns (e.g. "9019820651 25").
  final phonePattern = RegExp(
    r'(?<!\d)(?:'
    r'(?:\+|00)\d{1,3}[\s\-\.]?(?:\(\d{2,5}\)[\s\-\.]?\d{3,5}[\s\-\.]\d{3,6}|\d{7,13}|\d{3,5}[\s\-\.]\d{3,6}|(?:\d{2,4}[\s\-\.]){2}\d{3,6})'
    r'|\(\d{2,5}\)[\s\-\.]?\d{3,5}[\s\-\.]\d{3,6}'
    r'|\d{3,5}[\-\.]\d{3,5}(?:[\-\.]\d{3,6})?'
    r'|\d{5}\s+\d{5}'
    r'|\d{3,4}\s+\d{3,4}\s+\d{3,4}'
    r'|\d{7,15}'
    r')(?!\d)',
  );

  for (final rawLine in lines) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;

    // 1. Tab-separated (TSV) lines (including mixed space + tab like "Shubham 8604633451\t27")
    if (line.contains('\t')) {
      final parts = line.split('\t').map((p) => p.trim()).toList();
      if (rawEntries.isEmpty && detectedHeaders.isEmpty && _looksLikeHeaderParts(parts, phonePattern)) {
        _captureHeaderColumns(parts, detectedHeaders);
        continue;
      }
      final added = _extractFromDelimitedParts(parts, phonePattern, rawEntries, seenPhones);
      if (added != null) {
        final extras = added['extra_list'] as List<String>;
        if (extras.length > maxExtraCols) maxExtraCols = extras.length;
      }
      continue;
    }

    final allMatches = phonePattern.allMatches(line).toList();

    // 2. Comma/semicolon-separated lines
    if (line.contains(',') || line.contains(';')) {
      final commaParts = line.split(RegExp(r'[,;]')).map((p) => p.trim()).toList();
      if (allMatches.isEmpty && rawEntries.isEmpty && detectedHeaders.isEmpty && _looksLikeHeaderParts(commaParts, phonePattern)) {
        _captureHeaderColumns(commaParts, detectedHeaders);
        continue;
      }
      if (allMatches.length > 1) {
        final allPhones = commaParts.every((p) {
          final digits = p.replaceAll(RegExp(r'[^\d]'), '');
          return digits.length >= 7 && digits.length <= 16;
        });

        if (allPhones) {
          for (final p in commaParts) {
            _addRawContact('', p, const [], rawEntries, seenPhones);
          }
          continue;
        }
      }
      if (allMatches.isNotEmpty) {
        final added = _extractFromDelimitedParts(commaParts, phonePattern, rawEntries, seenPhones);
        if (added != null) {
          final extras = added['extra_list'] as List<String>;
          if (extras.length > maxExtraCols) maxExtraCols = extras.length;
        }
        continue;
      }
    }

    // 3. Space-separated header check (only if first line has explicit Name + Phone keywords)
    if (allMatches.isEmpty) {
      if (rawEntries.isEmpty && detectedHeaders.isEmpty) {
        final spaceParts = line.split(RegExp(r'\s+'));
        if (spaceParts.length >= 3 && _looksLikeExplicitSpaceHeader(spaceParts)) {
          _captureHeaderColumns(spaceParts, detectedHeaders);
        }
      }
      continue;
    }

    // 4. Space or punctuation separated line (e.g. "Dilip 9019820651 25" or "1. Rahul: 9876543210")
    final match = allMatches.first;
    final phoneString = match.group(0)!;
    final cleanDigits = phoneString.replaceAll(RegExp(r'[^\d]'), '');

    if (cleanDigits.length >= 7 && cleanDigits.length <= 16) {
      final rawBefore = line.substring(0, match.start).trim();
      final rawAfter = line.substring(match.end).trim();

      final cleanBefore = _cleanContactText(rawBefore, stripListPrefix: true);
      final cleanAfter = _cleanContactText(rawAfter, stripListPrefix: false);

      var name = '';
      final extraValues = <String>[];

      if (cleanBefore.isNotEmpty) {
        name = cleanBefore;
        if (cleanAfter.isNotEmpty) {
          // Preserve single-space multi-word values (e.g. "Batch A"), split on 2+ spaces if present
          final afterParts = cleanAfter.contains(RegExp(r'\s{2,}'))
              ? cleanAfter.split(RegExp(r'\s{2,}')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList()
              : [cleanAfter];
          extraValues.addAll(afterParts);
        }
      } else if (cleanAfter.isNotEmpty) {
        // Number came first (e.g. "9876543214 - Charlie Brown" vs "9876543210 25")
        if (RegExp(r'^\d+$').hasMatch(cleanAfter)) {
          extraValues.add(cleanAfter);
        } else {
          name = cleanAfter;
        }
      }

      final added = _addRawContact(name, phoneString, extraValues, rawEntries, seenPhones);
      if (added != null) {
        final extras = added['extra_list'] as List<String>;
        if (extras.length > maxExtraCols) maxExtraCols = extras.length;
      }
    }
  }

  // Resolve final column names for any extracted extra columns
  final customColumns = <String>[];
  for (var i = 0; i < maxExtraCols; i++) {
    String colName;
    if (i < detectedHeaders.length && detectedHeaders[i].isNotEmpty) {
      colName = detectedHeaders[i];
    } else if (i < existingCustomColumns.length && existingCustomColumns[i].trim().isNotEmpty) {
      colName = existingCustomColumns[i].trim();
    } else {
      colName = 'Column ${i + 3}';
      var suffix = 2;
      while (customColumns.any((c) => c.toLowerCase() == colName.toLowerCase())) {
        colName = 'Column ${i + 3} ($suffix)';
        suffix++;
      }
    }
    if (!customColumns.contains(colName)) {
      customColumns.add(colName);
    }
  }

  final contacts = <Map<String, dynamic>>[];
  for (final entry in rawEntries) {
    final extraList = entry['extra_list'] as List<String>;
    final extraFields = <String, String>{};
    for (var i = 0; i < extraList.length && i < customColumns.length; i++) {
      final val = extraList[i].trim();
      if (val.isNotEmpty) {
        extraFields[customColumns[i]] = val;
      }
    }
    contacts.add({
      'name': entry['name'] as String,
      'phone': entry['phone'] as String,
      'extra_fields': extraFields,
    });
  }

  return ParsedCsvData(
    customColumns: customColumns,
    contacts: contacts,
  );
}

List<Map<String, String>> parseRawTextContacts(String rawText) {
  final parsed = parseRawTextContactsWithColumns(rawText);
  return parsed.contacts
      .map((c) => {
            'name': c['name']?.toString() ?? '',
            'phone': c['phone']?.toString() ?? '',
          })
      .toList();
}

String _cleanContactText(String raw, {required bool stripListPrefix}) {
  var text = raw.trim();
  if (stripListPrefix) {
    text = text.replaceAll(RegExp(r'^[0-9]+[\.\)\-]\s*'), '');
  }
  text = text
      .replaceAll(RegExp(r'\(\s*\)'), '')
      .replaceAll(RegExp(r'^[\s\-:,|~<>"]+|[\s\-:,|~<>"]+$'), '')
      .trim();
  // Strip unmatched boundary parentheses left over from removing "(9876543210)"
  // while preserving valid paired parentheses like "Keerthan Hitesh(Bhuvan)".
  if (text.startsWith('(') && !text.contains(')')) {
    text = text.substring(1).trim();
  }
  if (text.endsWith(')') && !text.contains('(')) {
    text = text.substring(0, text.length - 1).trim();
  }
  return text;
}

bool _looksLikeHeaderParts(List<String> parts, RegExp phonePattern) {
  if (parts.length < 2) return false;
  if (parts.any((p) => phonePattern.hasMatch(p))) return false;
  final lower = parts.map((p) => p.toLowerCase()).toList();
  return lower.any((h) =>
      h.contains('name') ||
      h.contains('phone') ||
      h.contains('mobile') ||
      h.contains('number') ||
      h.contains('contact'));
}

bool _looksLikeExplicitSpaceHeader(List<String> parts) {
  final lower = parts.map((p) => p.toLowerCase()).toList();
  final hasName = lower.any((h) => h == 'name' || h == 'contact');
  final hasPhone = lower.any((h) =>
      h == 'phone' || h == 'mobile' || h == 'number' || h == 'tel');
  return hasName && hasPhone;
}

void _captureHeaderColumns(List<String> parts, List<String> detectedHeaders) {
  final lower = parts.map((p) => p.trim().toLowerCase()).toList();
  var nameIdx = lower.indexWhere((h) => h.contains('name'));
  var phoneIdx = lower.indexWhere((h) =>
      h.contains('phone') ||
      h.contains('number') ||
      h.contains('mobile') ||
      h.contains('contact'));
  if (nameIdx == -1) nameIdx = 0;
  if (phoneIdx == -1) phoneIdx = nameIdx == 0 ? 1 : 0;

  for (var i = 0; i < parts.length; i++) {
    if (i == nameIdx || i == phoneIdx) continue;
    final col = parts[i].trim();
    if (col.isNotEmpty) {
      detectedHeaders.add(col);
    }
  }
}

Map<String, dynamic>? _addRawContact(
  String name,
  String rawPhone,
  List<String> extraValues,
  List<Map<String, dynamic>> rawEntries,
  Set<String> seenPhones,
) {
  final trimmed = rawPhone.trim();
  final hasPlus = trimmed.startsWith('+');
  final digits = trimmed.replaceAll(RegExp(r'[^\d]'), '');
  if (digits.length < 7 || digits.length > 16) return null;

  final cleanPhone = hasPlus ? '+$digits' : digits;
  if (seenPhones.add(cleanPhone)) {
    final entry = <String, dynamic>{
      'name': name.trim(),
      'phone': cleanPhone,
      'extra_list': extraValues,
    };
    rawEntries.add(entry);
    return entry;
  }
  return null;
}

Map<String, dynamic>? _extractFromDelimitedParts(
  List<String> parts,
  RegExp phonePattern,
  List<Map<String, dynamic>> rawEntries,
  Set<String> seenPhones,
) {
  if (parts.isEmpty) return null;

  var phonePartIdx = -1;
  RegExpMatch? phoneMatch;

  for (var i = 0; i < parts.length; i++) {
    final m = phonePattern.firstMatch(parts[i]);
    if (m != null) {
      final digits = m.group(0)!.replaceAll(RegExp(r'[^\d]'), '');
      if (digits.length >= 7 && digits.length <= 16) {
        phonePartIdx = i;
        phoneMatch = m;
        break;
      }
    }
  }

  if (phonePartIdx == -1 || phoneMatch == null) return null;

  final phonePart = parts[phonePartIdx];
  final phoneString = phoneMatch.group(0)!;
  final inPartBefore = _cleanContactText(
    phonePart.substring(0, phoneMatch.start),
    stripListPrefix: true,
  );
  final inPartAfter = _cleanContactText(
    phonePart.substring(phoneMatch.end),
    stripListPrefix: false,
  );

  // Collect name parts from columns before the phone column (plus any leftover text in phonePart)
  final nameSegments = <String>[];
  for (var i = 0; i < phonePartIdx; i++) {
    final cleaned = _cleanContactText(parts[i], stripListPrefix: i == 0);
    if (cleaned.isNotEmpty) {
      nameSegments.add(cleaned);
    }
  }
  if (inPartBefore.isNotEmpty) {
    nameSegments.add(inPartBefore);
  }

  var name = nameSegments.join(' ').trim();
  final extraValues = <String>[];

  if (inPartAfter.isNotEmpty) {
    if (name.isEmpty && !RegExp(r'^\d+$').hasMatch(inPartAfter)) {
      name = inPartAfter;
    } else {
      extraValues.add(inPartAfter);
    }
  }

  // Remaining columns after phonePartIdx
  for (var i = phonePartIdx + 1; i < parts.length; i++) {
    final val = parts[i].replaceAll(RegExp(r'^"+|"+$'), '').trim();
    if (name.isEmpty && i == phonePartIdx + 1 && val.isNotEmpty && !RegExp(r'^\d+$').hasMatch(val)) {
      name = val;
    } else {
      extraValues.add(val);
    }
  }

  // Trim trailing empty extra values so blank trailing tabs don't create phantom columns
  while (extraValues.isNotEmpty && extraValues.last.isEmpty) {
    extraValues.removeLast();
  }

  return _addRawContact(name, phoneString, extraValues, rawEntries, seenPhones);
}
