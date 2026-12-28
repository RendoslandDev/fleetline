import 'package:flutter/material.dart';

import '../../core/api/transport_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/app_widgets.dart';

class AdminAttendancePage extends StatelessWidget {
  const AdminAttendancePage({required this.api, super.key});

  final TransportApi api;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: api.adminAttendance(),
      builder: (context, snapshot) {
        final records = snapshot.data ?? [];
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Shift attendance',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                color: ink,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Server-timestamped check-ins and check-outs for verification.',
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
                title: 'Could not load attendance',
                message: snapshot.error.toString(),
              )
            else if (records.isEmpty)
              const EmptyCard(
                icon: Icons.schedule,
                title: 'No attendance records',
                message: 'Driver shift activity will appear here.',
              )
            else
              ...records.map((record) {
                final checkedIn = record['event'] == 'check_in';
                final time = DateTime.parse(
                  record['recorded_at'] as String,
                ).toLocal();
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE5EAE3)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        checkedIn ? Icons.login_rounded : Icons.logout_rounded,
                        color: ink,
                        size: 20,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              record['driver_email'] as String,
                              style: const TextStyle(
                                color: ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              checkedIn ? 'Checked in' : 'Checked out',
                              style: const TextStyle(
                                color: muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${friendlyDate(time)}\n${formatClock(time)}',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          color: muted,
                          fontSize: 11,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        );
      },
    );
  }
}
