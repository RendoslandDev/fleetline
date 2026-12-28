import 'package:flutter/material.dart';

import '../../core/api/transport_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/app_widgets.dart';
import '../account/account_page.dart';
import '../admin/admin_attendance_page.dart';
import '../admin/admin_overview_page.dart';
import '../admin/admin_review_page.dart';
import '../driver/driver_dashboard.dart';
import '../reports/driver_records_page.dart';
import '../reports/report_form_page.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    required this.api,
    required this.user,
    required this.onSignOut,
    super.key,
  });

  final TransportApi api;
  final Map<String, dynamic> user;
  final VoidCallback onSignOut;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  late final bool _isAdmin = widget.user['role'] == 'admin';

  @override
  Widget build(BuildContext context) {
    final destinations = _isAdmin
        ? const [
            NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard),
              label: 'Overview',
            ),
            NavigationDestination(
              icon: Icon(Icons.schedule_outlined),
              selectedIcon: Icon(Icons.schedule),
              label: 'Attendance',
            ),
            NavigationDestination(
              icon: Icon(Icons.fact_check_outlined),
              selectedIcon: Icon(Icons.fact_check),
              label: 'Review',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Account',
            ),
          ]
        : const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Today',
            ),
            NavigationDestination(
              icon: Icon(Icons.add_circle_outline),
              selectedIcon: Icon(Icons.add_circle),
              label: 'New entry',
            ),
            NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long),
              label: 'My records',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Account',
            ),
          ];
    final page = _isAdmin
        ? switch (_index) {
            0 => AdminOverview(
              api: widget.api,
              onReview: () => setState(() => _index = 2),
            ),
            1 => AdminAttendancePage(api: widget.api),
            2 => AdminReviewPage(api: widget.api),
            _ => AccountPage(user: widget.user, onSignOut: widget.onSignOut),
          }
        : switch (_index) {
            0 => DriverDashboard(api: widget.api, user: widget.user),
            1 => ReportFormPage(api: widget.api),
            2 => DriverRecordsPage(api: widget.api),
            _ => AccountPage(user: widget.user, onSignOut: widget.onSignOut),
          };

    return Scaffold(
      appBar: AppBar(
        title: const BrandMark(compact: true),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: CircleAvatar(
              radius: 19,
              backgroundColor: green,
              child: Text(
                initials(widget.user['email'] as String),
                style: const TextStyle(color: ink, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: page,
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (index) => setState(() => _index = index),
        destinations: destinations,
      ),
    );
  }
}
