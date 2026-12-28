import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/app_widgets.dart';

class ReportCard extends StatelessWidget {
  const ReportCard({required this.report, this.showDriver = false, super.key});

  final Map<String, dynamic> report;
  final bool showDriver;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE5EAE3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  report['title'] as String,
                  style: const TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              StatusPill(status: report['status'] as String),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            '${categoryName(report['category'] as String)}${showDriver ? ' • ${report['driver_email']}' : ''}',
            style: const TextStyle(color: muted, fontSize: 12),
          ),
          if (report['has_audio'] == true) ...[
            const SizedBox(height: 8),
            const LabelWithIcon(
              icon: Icons.mic_none,
              text: 'Voice evidence attached',
            ),
          ],
          if (report['admin_note'] != null &&
              (report['admin_note'] as String).isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Admin note: ${report['admin_note']}',
              style: const TextStyle(color: muted, fontSize: 12),
            ),
          ],
          const SizedBox(height: 7),
          Text(
            friendlyDate(
              DateTime.parse(report['submitted_at'] as String).toLocal(),
            ),
            style: const TextStyle(color: muted, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
