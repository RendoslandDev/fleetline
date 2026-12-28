import 'package:flutter/material.dart';

import '../../core/api/transport_api.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_widgets.dart';
import '../reports/report_card.dart';

class AdminOverview extends StatelessWidget {
  const AdminOverview({required this.api, required this.onReview, super.key});

  final TransportApi api;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: api.reports(admin: true),
      builder: (context, snapshot) {
        final reports = snapshot.data ?? [];
        final pending = reports
            .where((report) => report['status'] == 'pending')
            .length;
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Operations desk',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                color: ink,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Reports and evidence from your drivers.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 22),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: ink,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Row(
                children: [
                  const Icon(Icons.inbox_outlined, color: green, size: 28),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          snapshot.hasError
                              ? 'Queue unavailable'
                              : '$pending waiting for review',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${reports.length} submissions in the queue',
                          style: const TextStyle(
                            color: Color(0xFFBAC9C3),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: onReview,
                    icon: const Icon(Icons.arrow_forward, color: Colors.white),
                  ),
                ],
              ),
            ),
            if (snapshot.hasError) ...[
              const SizedBox(height: 14),
              Text(
                snapshot.error.toString(),
                style: const TextStyle(color: Colors.red),
              ),
            ],
            const SizedBox(height: 24),
            SectionHeading(
              title: 'Latest submissions',
              trailing: 'Updated live',
            ),
            const SizedBox(height: 10),
            if (snapshot.connectionState == ConnectionState.waiting)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (reports.isEmpty)
              const EmptyCard(
                icon: Icons.mark_email_read_outlined,
                title: 'All caught up',
                message: 'New driver reports will appear here.',
              )
            else
              ...reports
                  .take(4)
                  .map(
                    (report) => ReportCard(report: report, showDriver: true),
                  ),
          ],
        );
      },
    );
  }
}
