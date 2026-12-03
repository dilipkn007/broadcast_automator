import 'package:flutter_test/flutter_test.dart';
import 'package:broadcast_automator/components/share_report_sheet.dart';
import 'package:broadcast_automator/services/native_bridge.dart';

void main() {
  test('Smoke test', () {
    expect(1 + 1, equals(2));
  });

  group('CSV Parsing & Contacts', () {
    test('parseCsv handles standard commas and quoted strings', () {
      const csv = 'Name,Phone\n"John, Jr.",+123456789\nJane,+987654321';
      final rows = parseCsv(csv);
      expect(rows.length, equals(3));
      expect(rows[0], equals(['Name', 'Phone']));
      expect(rows[1], equals(['John, Jr.', '+123456789']));
      expect(rows[2], equals(['Jane', '+987654321']));
    });

    test('csvRowsToContacts maps headers correctly', () {
      final rows = [
        ['Customer Name', 'Mobile Phone', 'Notes'],
        ['Alice', '+111111111', 'VIP'],
        ['Bob', '+222222222', 'Lead'],
      ];
      final contacts = csvRowsToContacts(rows);
      expect(contacts.length, equals(2));
      expect(contacts[0], equals({'name': 'Alice', 'phone': '+111111111'}));
      expect(contacts[1], equals({'name': 'Bob', 'phone': '+222222222'}));
    });

    test('resolveMessageTemplate replaces dynamic tags', () {
      const template = 'Hi {name}, your phone is {{phone}}!';
      final resolved = resolveMessageTemplate(template, {
        'name': 'Alice',
        'phone': '+123456789',
      });
      expect(resolved, equals('Hi Alice, your phone is +123456789!'));
    });
  });

  group('Smart Quick-Paste Contacts Parsing', () {
    test('parses plain phone numbers one per line with sanitization', () {
      const input = '9876543210\n+91 98765 43211\n(555) 234-5678';
      final contacts = parseRawTextContacts(input);
      expect(contacts.length, equals(3));
      expect(contacts[0], equals({'name': '', 'phone': '9876543210'}));
      expect(contacts[1], equals({'name': '', 'phone': '+919876543211'}));
      expect(contacts[2], equals({'name': '', 'phone': '5552345678'}));
    });

    test('parses names and numbers with various separators and numbering', () {
      const input = '''
John Doe - +91 9876543210
Alice: 9876543211
Bob | +1 (555) 123-4567
1. Rahul Sharma: 9876543212
~ Vikram: +91 98765 43213
9876543214 - Charlie Brown
''';
      final contacts = parseRawTextContacts(input);
      expect(contacts.length, equals(6));
      expect(contacts[0], equals({'name': 'John Doe', 'phone': '+919876543210'}));
      expect(contacts[1], equals({'name': 'Alice', 'phone': '9876543211'}));
      expect(contacts[2], equals({'name': 'Bob', 'phone': '+15551234567'}));
      expect(contacts[3], equals({'name': 'Rahul Sharma', 'phone': '9876543212'}));
      expect(contacts[4], equals({'name': 'Vikram', 'phone': '+919876543213'}));
      expect(contacts[5], equals({'name': 'Charlie Brown', 'phone': '9876543214'}));
    });

    test('parses tab-separated text copied from Excel / Google Sheets', () {
      const input = 'Product Sales\t+919876543210\nSupport Desk\t+919876543211';
      final contacts = parseRawTextContacts(input);
      expect(contacts.length, equals(2));
      expect(contacts[0], equals({'name': 'Product Sales', 'phone': '+919876543210'}));
      expect(contacts[1], equals({'name': 'Support Desk', 'phone': '+919876543211'}));
    });

    test('parses comma-separated numbers on a single line and deduplicates', () {
      const input = '9876543210, 9876543211, 9876543210, 9876543212';
      final contacts = parseRawTextContacts(input);
      expect(contacts.length, equals(3));
      expect(contacts[0]['phone'], equals('9876543210'));
      expect(contacts[1]['phone'], equals('9876543211'));
      expect(contacts[2]['phone'], equals('9876543212'));
    });

    test('ignores non-phone text and lines with fewer than 7 digits', () {
      const input = 'Hello World!\nShort 12345\nValid: 9876543210';
      final contacts = parseRawTextContacts(input);
      expect(contacts.length, equals(1));
      expect(contacts[0], equals({'name': 'Valid', 'phone': '9876543210'}));
    });

    test('extracts 3rd column from space-separated and mixed tab/space clipboard text', () {
      const input = '''
Keerthan Hitesh(Bhuvan)\t9380421337\t18
Eranna\t9148285978\t26
Shubham 8604633451\t27
Dilip 9019820651 25
Sai Praneeth 8639396199 27
''';
      final parsed = parseRawTextContactsWithColumns(input);
      expect(parsed.customColumns, equals(['Column 3']));
      expect(parsed.contacts.length, equals(5));
      expect(parsed.contacts[0], equals({
        'name': 'Keerthan Hitesh(Bhuvan)',
        'phone': '9380421337',
        'extra_fields': {'Column 3': '18'},
      }));
      expect(parsed.contacts[1], equals({
        'name': 'Eranna',
        'phone': '9148285978',
        'extra_fields': {'Column 3': '26'},
      }));
      expect(parsed.contacts[2], equals({
        'name': 'Shubham',
        'phone': '8604633451',
        'extra_fields': {'Column 3': '27'},
      }));
      expect(parsed.contacts[3], equals({
        'name': 'Dilip',
        'phone': '9019820651',
        'extra_fields': {'Column 3': '25'},
      }));
      expect(parsed.contacts[4], equals({
        'name': 'Sai Praneeth',
        'phone': '8639396199',
        'extra_fields': {'Column 3': '27'},
      }));
    });

    test('populates existing custom columns and explicit headers for 3rd column', () {
      const input = 'Dilip 9019820651 25\nVinoth +91 74064 04556 24';
      final withExisting = parseRawTextContactsWithColumns(
        input,
        existingCustomColumns: ['Rounds'],
      );
      expect(withExisting.customColumns, equals(['Rounds']));
      expect(withExisting.contacts[0]['extra_fields'], equals({'Rounds': '25'}));
      expect(withExisting.contacts[1]['phone'], equals('+917406404556'));
      expect(withExisting.contacts[1]['extra_fields'], equals({'Rounds': '24'}));

      const withHeaderInput = 'Name\tPhone\tAge\nAlice\t9876543210\t30';
      final withHeader = parseRawTextContactsWithColumns(withHeaderInput);
      expect(withHeader.customColumns, equals(['Age']));
      expect(withHeader.contacts[0], equals({
        'name': 'Alice',
        'phone': '9876543210',
        'extra_fields': {'Age': '30'},
      }));
    });
  });

  group('Final Report Export Formatting', () {
    test('buildBroadcastReportText formats plain text and WhatsApp markdown', () {
      final contacts = [
        {'name': 'Alice', 'phone': '919876543210', 'status': 'Sent'},
        {'name': 'Bob', 'phone': '919876543211', 'status': 'Failed'},
      ];

      final plain = buildBroadcastReportText(
        campaignName: 'Weekly Update',
        durationText: '1m 20s',
        total: 2,
        sent: 1,
        failed: 1,
        skipped: 0,
        contacts: contacts,
        whatsappFormat: false,
        dateLabel: '03 Dec 2026',
      );
      expect(plain, contains('Broadcast Report: Weekly Update'));
      expect(plain, contains('1. Alice (919876543210) - Sent'));
      expect(plain, contains('2. Bob (919876543211) - Failed'));

      final wa = buildBroadcastReportText(
        campaignName: 'Weekly Update',
        durationText: '1m 20s',
        total: 2,
        sent: 1,
        failed: 1,
        skipped: 0,
        contacts: contacts,
        whatsappFormat: true,
        dateLabel: '03 Dec 2026',
      );
      expect(wa, contains('*Broadcast Report: Weekly Update*'));
      expect(wa, contains('✅ Alice (919876543210) — Sent'));
      expect(wa, contains('❌ Bob (919876543211) — Failed'));
    });

    test('buildBroadcastExcelData includes custom columns and summary rows', () {
      final contacts = [
        {
          'name': 'Dilip',
          'phone': '919019820651',
          'status': 'Sent',
          'extra_fields': {'Rounds': '25'},
        },
      ];
      final excel = buildBroadcastExcelData(
        campaignName: 'Japa Report',
        durationText: '30s',
        total: 1,
        sent: 1,
        failed: 0,
        skipped: 0,
        contacts: contacts,
        customColumns: ['Rounds'],
        messageBody: 'Hare Krishna {{Name}}',
        dateLabel: '03 Dec 2026',
      );
      expect(excel.contactHeaders, equals(['#', 'Name', 'Phone', 'Status', 'Rounds']));
      expect(excel.contactRows.first, equals(['1', 'Dilip', '919019820651', 'Sent', '25']));
      expect(excel.summaryRows.first, equals(['Campaign Name', 'Japa Report']));
    });
  });
}
