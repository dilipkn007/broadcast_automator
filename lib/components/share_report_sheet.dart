import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import '/services/native_bridge.dart';

/// Builds a formatted text report (plain text or WhatsApp-formatted) for a completed broadcast.
String buildBroadcastReportText({
  required String campaignName,
  required String durationText,
  required int total,
  required int sent,
  required int failed,
  required int skipped,
  required List<Map<String, dynamic>> contacts,
  bool whatsappFormat = false,
  String? dateLabel,
}) {
  final safeName = campaignName.trim().isNotEmpty ? campaignName.trim() : 'Broadcast Campaign';
  final dateStr = dateLabel?.trim().isNotEmpty == true
      ? dateLabel!.trim()
      : DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());

  final buf = StringBuffer();
  if (whatsappFormat) {
    buf.writeln('📊 *Broadcast Report: $safeName*');
    buf.writeln('📅 Date: $dateStr');
    if (durationText.isNotEmpty) buf.writeln('⏱️ Duration: $durationText');
    buf.writeln('');
    buf.writeln('*Summary*');
    buf.writeln('• Total: $total');
    buf.writeln('• ✅ Sent: $sent');
    buf.writeln('• ❌ Failed: $failed');
    buf.writeln('• ⏭️ Skipped: $skipped');
    if (contacts.isNotEmpty) {
      buf.writeln('');
      buf.writeln('*Delivery Details*');
    }
  } else {
    buf.writeln('Broadcast Report: $safeName');
    buf.writeln('Date: $dateStr');
    if (durationText.isNotEmpty) buf.writeln('Duration: $durationText');
    buf.writeln('');
    buf.writeln('Summary:');
    buf.writeln('- Total: $total');
    buf.writeln('- Sent: $sent');
    buf.writeln('- Failed: $failed');
    buf.writeln('- Skipped: $skipped');
    if (contacts.isNotEmpty) {
      buf.writeln('');
      buf.writeln('Delivery Details:');
    }
  }

  const maxChars = 35000;
  for (var i = 0; i < contacts.length; i++) {
    final c = contacts[i];
    final name = (c['name'] ?? '').toString().trim();
    final phone = (c['phone'] ?? '').toString().trim();
    final status = (c['status'] ?? 'Pending').toString().trim();
    final stLower = status.toLowerCase();

    final displayName = name.isNotEmpty && name != 'Unknown' ? '$name ($phone)' : phone;
    final line = whatsappFormat
        ? '${i + 1}. ${_statusEmoji(stLower)} $displayName — $status'
        : '${i + 1}. $displayName - $status';

    if (buf.length + line.length + 80 > maxChars) {
      final remaining = contacts.length - i;
      buf.writeln('');
      buf.writeln('...and $remaining more contacts (share as Excel for full list).');
      break;
    }
    buf.writeln(line);
  }

  return buf.toString().trimRight();
}

String _statusEmoji(String statusLower) {
  switch (statusLower) {
    case 'sent':
      return '✅';
    case 'failed':
      return '❌';
    case 'skipped':
      return '⏭️';
    default:
      return '⏳';
  }
}

/// Builds structured rows for native Excel (.xlsx) export.
({
  List<List<String>> summaryRows,
  List<String> contactHeaders,
  List<List<String>> contactRows,
}) buildBroadcastExcelData({
  required String campaignName,
  required String durationText,
  required int total,
  required int sent,
  required int failed,
  required int skipped,
  required List<Map<String, dynamic>> contacts,
  List<String> customColumns = const [],
  String messageBody = '',
  String? dateLabel,
}) {
  final safeName = campaignName.trim().isNotEmpty ? campaignName.trim() : 'Broadcast Campaign';
  final dateStr = dateLabel?.trim().isNotEmpty == true
      ? dateLabel!.trim()
      : DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());

  final extraCols = <String>[];
  for (final col in customColumns) {
    final trimmed = col.trim();
    if (trimmed.isNotEmpty && !extraCols.contains(trimmed)) {
      extraCols.add(trimmed);
    }
  }
  for (final c in contacts) {
    final rawExtras = c['extra_fields'] ?? c['extraFields'];
    if (rawExtras is Map) {
      for (final k in rawExtras.keys) {
        final key = k.toString().trim();
        if (key.isNotEmpty && !extraCols.contains(key)) {
          extraCols.add(key);
        }
      }
    }
  }

  final summaryRows = <List<String>>[
    ['Campaign Name', safeName],
    ['Date', dateStr],
    ['Duration', durationText.isNotEmpty ? durationText : '0s'],
    ['Total Contacts', '$total'],
    ['Successfully Sent', '$sent'],
    ['Failed', '$failed'],
    ['Skipped', '$skipped'],
    if (messageBody.trim().isNotEmpty) ['Message Template', messageBody.trim()],
  ];

  final contactHeaders = <String>[
    '#',
    'Name',
    'Phone',
    'Status',
    ...extraCols,
  ];

  final contactRows = <List<String>>[];
  for (var i = 0; i < contacts.length; i++) {
    final c = contacts[i];
    final rawExtras = c['extra_fields'] ?? c['extraFields'];
    final extrasMap = <String, String>{};
    if (rawExtras is Map) {
      rawExtras.forEach((k, v) {
        if (k != null) extrasMap[k.toString().trim()] = v?.toString() ?? '';
      });
    }
    contactRows.add([
      '${i + 1}',
      (c['name'] ?? '').toString(),
      (c['phone'] ?? '').toString(),
      (c['status'] ?? 'Pending').toString(),
      for (final col in extraCols) extrasMap[col] ?? '',
    ]);
  }

  return (
    summaryRows: summaryRows,
    contactHeaders: contactHeaders,
    contactRows: contactRows,
  );
}

/// Shows a bottom sheet letting the user share the final broadcast report via
/// WhatsApp, Text Message, Excel (.xlsx), or Clipboard.
Future<void> showShareReportSheet(
  BuildContext context, {
  required String campaignName,
  required String durationText,
  required int total,
  required int sent,
  required int failed,
  required int skipped,
  required List<Map<String, dynamic>> contacts,
  List<String> customColumns = const [],
  String messageBody = '',
}) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _ShareReportSheet(
      campaignName: campaignName,
      durationText: durationText,
      total: total,
      sent: sent,
      failed: failed,
      skipped: skipped,
      contacts: contacts,
      customColumns: customColumns,
      messageBody: messageBody,
    ),
  );
}

class _ShareReportSheet extends StatefulWidget {
  const _ShareReportSheet({
    required this.campaignName,
    required this.durationText,
    required this.total,
    required this.sent,
    required this.failed,
    required this.skipped,
    required this.contacts,
    required this.customColumns,
    required this.messageBody,
  });

  final String campaignName;
  final String durationText;
  final int total;
  final int sent;
  final int failed;
  final int skipped;
  final List<Map<String, dynamic>> contacts;
  final List<String> customColumns;
  final String messageBody;

  @override
  State<_ShareReportSheet> createState() => _ShareReportSheetState();
}

class _ShareReportSheetState extends State<_ShareReportSheet> {
  bool _busy = false;

  String get _safeCampaignName =>
      widget.campaignName.trim().isNotEmpty ? widget.campaignName.trim() : 'Broadcast Report';

  Future<void> _shareWhatsApp() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final text = buildBroadcastReportText(
        campaignName: widget.campaignName,
        durationText: widget.durationText,
        total: widget.total,
        sent: widget.sent,
        failed: widget.failed,
        skipped: widget.skipped,
        contacts: widget.contacts,
        whatsappFormat: true,
      );
      final ok = await NativeBridge.shareReportText(
        text: text,
        subject: 'Broadcast Report: $_safeCampaignName',
        target: 'whatsapp',
      );
      if (mounted) {
        Navigator.of(context).pop();
        if (!ok) {
          showSnackbar(context, 'Could not open WhatsApp to share report.');
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sharePlainText() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final text = buildBroadcastReportText(
        campaignName: widget.campaignName,
        durationText: widget.durationText,
        total: widget.total,
        sent: widget.sent,
        failed: widget.failed,
        skipped: widget.skipped,
        contacts: widget.contacts,
        whatsappFormat: false,
      );
      final ok = await NativeBridge.shareReportText(
        text: text,
        subject: 'Broadcast Report: $_safeCampaignName',
      );
      if (mounted) {
        Navigator.of(context).pop();
        if (!ok) {
          showSnackbar(context, 'Could not open share sheet.');
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareExcel() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final payload = buildBroadcastExcelData(
        campaignName: widget.campaignName,
        durationText: widget.durationText,
        total: widget.total,
        sent: widget.sent,
        failed: widget.failed,
        skipped: widget.skipped,
        contacts: widget.contacts,
        customColumns: widget.customColumns,
        messageBody: widget.messageBody,
      );
      final slug = _safeCampaignName
          .replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
      final fileName = '${slug.isNotEmpty ? slug : 'Broadcast'}_Report_$stamp.xlsx';

      final ok = await NativeBridge.shareReportExcel(
        fileName: fileName,
        subject: 'Broadcast Report: $_safeCampaignName',
        summaryRows: payload.summaryRows,
        contactHeaders: payload.contactHeaders,
        contactRows: payload.contactRows,
      );
      if (mounted) {
        Navigator.of(context).pop();
        if (!ok) {
          showSnackbar(context, 'Could not export Excel report.');
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyText() async {
    final text = buildBroadcastReportText(
      campaignName: widget.campaignName,
      durationText: widget.durationText,
      total: widget.total,
      sent: widget.sent,
      failed: widget.failed,
      skipped: widget.skipped,
      contacts: widget.contacts,
      whatsappFormat: false,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      Navigator.of(context).pop();
      showSnackbar(context, 'Report copied to clipboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);

    return Container(
      decoration: BoxDecoration(
        color: theme.secondaryBackground,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24.0)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20.0, 12.0, 20.0, 24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44.0,
                  height: 4.5,
                  margin: const EdgeInsets.only(bottom: 16.0),
                  decoration: BoxDecoration(
                    color: theme.alternate,
                    borderRadius: BorderRadius.circular(999.0),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 40.0,
                    height: 40.0,
                    decoration: BoxDecoration(
                      color: theme.primary.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(10.0),
                    ),
                    child: Icon(
                      Icons.ios_share_rounded,
                      color: theme.primary,
                      size: 20.0,
                    ),
                  ),
                  const SizedBox(width: 12.0),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Share Final Report',
                          style: GoogleFonts.plusJakartaSans(
                            color: theme.primaryText,
                            fontSize: 17.0,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          '$_safeCampaignName • ${widget.total} contacts',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            color: theme.secondaryText,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: theme.secondaryText),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16.0),
              _ShareOptionTile(
                icon: Icons.chat_rounded,
                iconColor: const Color(0xFF25D366),
                title: 'Share as WhatsApp Message',
                subtitle: 'Send formatted summary & delivery list on WhatsApp',
                onTap: _busy ? null : _shareWhatsApp,
              ),
              const SizedBox(height: 10.0),
              _ShareOptionTile(
                icon: Icons.sms_rounded,
                iconColor: theme.primary,
                title: 'Share as Text Message',
                subtitle: 'Send via SMS, Email, or any messaging app',
                onTap: _busy ? null : _sharePlainText,
              ),
              const SizedBox(height: 10.0),
              _ShareOptionTile(
                icon: Icons.table_chart_rounded,
                iconColor: const Color(0xFF1D6F42),
                title: 'Share as Excel (.xlsx)',
                subtitle: 'Export Contacts & Summary sheets to Excel or WhatsApp',
                onTap: _busy ? null : _shareExcel,
              ),
              const SizedBox(height: 10.0),
              _ShareOptionTile(
                icon: Icons.copy_rounded,
                iconColor: theme.secondaryText,
                title: 'Copy Report Text',
                subtitle: 'Copy full report to clipboard',
                onTap: _busy ? null : _copyText,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShareOptionTile extends StatelessWidget {
  const _ShareOptionTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = FlutterFlowTheme.of(context);
    return Material(
      color: theme.surfaceVariant,
      borderRadius: BorderRadius.circular(14.0),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14.0),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 12.0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14.0),
            border: Border.all(color: theme.alternate, width: 1.0),
          ),
          child: Row(
            children: [
              Container(
                width: 40.0,
                height: 40.0,
                decoration: BoxDecoration(
                  color: iconColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10.0),
                ),
                child: Icon(icon, color: iconColor, size: 20.0),
              ),
              const SizedBox(width: 12.0),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.plusJakartaSans(
                        color: theme.primaryText,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2.0),
                    Text(
                      subtitle,
                      style: GoogleFonts.inter(
                        color: theme.secondaryText,
                        fontSize: 12.0,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: 14.0,
                color: theme.secondaryText,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
