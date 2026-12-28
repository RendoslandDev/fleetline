import 'package:flutter/material.dart';

import '../../core/api/transport_api.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_widgets.dart';
import 'report_card.dart';

class DriverRecordsPage extends StatelessWidget {
  const DriverRecordsPage({required this.api, super.key});

  final TransportApi api;

  @override
  Widget build(BuildContext context) {
    return _ReportsList(api: api, admin: false);
  }
}

class _ReportsList extends StatelessWidget {
  const _ReportsList({required this.api, required this.admin});

  final TransportApi api;
  final bool admin;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: api.reports(admin: admin),
      builder: (context, snapshot) {
        final reports = snapshot.data ?? [];
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'My submissions',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                color: ink,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Forms and reports sent for company review.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 20),
            if (snapshot.connectionState == ConnectionState.waiting)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (snapshot.hasError)
              EmptyCard(
                icon: Icons.cloud_off_outlined,
                title: 'Could not load records',
                message: snapshot.error.toString(),
              )
            else if (reports.isEmpty)
              const EmptyCard(
                icon: Icons.receipt_long_outlined,
                title: 'No entries yet',
                message: 'Your submitted forms will show up here.',
              )
            else
              ...reports.map((report) => ReportCard(report: report)),
          ],
        );
      },
    );
  }
}
