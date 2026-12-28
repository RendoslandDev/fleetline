import 'package:flutter/material.dart';

import '../../core/api/transport_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/app_widgets.dart';
import '../reports/report_form_page.dart';

class DriverDashboard extends StatefulWidget {
  const DriverDashboard({required this.api, required this.user, super.key});

  final TransportApi api;
  final Map<String, dynamic> user;

  @override
  State<DriverDashboard> createState() => _DriverDashboardState();
}

class _DriverDashboardState extends State<DriverDashboard> {
  List<Map<String, dynamic>> _attendance = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  bool get _checkedIn =>
      _attendance.isNotEmpty && _attendance.first['event'] == 'check_in';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final records = await widget.api.attendance();
      if (mounted) setState(() => _attendance = records);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleAttendance() async {
    final startingShift = !_checkedIn;
    setState(() => _saving = true);
    try {
      await widget.api.markAttendance(startingShift ? 'check_in' : 'check_out');
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              startingShift
                  ? 'Shift started and recorded.'
                  : 'Shift ended and recorded.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.user['email'] as String;
    final name = email.split('@').first.split(RegExp(r'[._-]')).first;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Text(
            'Good day, ${name[0].toUpperCase()}${name.substring(1)}',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              color: ink,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            friendlyDate(DateTime.now()),
            style: const TextStyle(color: muted),
          ),
          const SizedBox(height: 22),
          _AttendanceCard(
            checkedIn: _checkedIn,
            loading: _loading,
            saving: _saving,
            error: _error,
            onPressed: _toggleAttendance,
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: _QuickAction(
                  icon: Icons.fact_check_outlined,
                  title: 'Pre-start',
                  subtitle: 'Vehicle check',
                  color: const Color(0xFFE4F5D7),
                  onTap: () => _openReport(context, 'prestart'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _QuickAction(
                  icon: Icons.warning_amber_rounded,
                  title: 'Incident',
                  subtitle: 'Report an issue',
                  color: const Color(0xFFFFE7D7),
                  onTap: () => _openReport(context, 'incident'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          SectionHeading(
            title: 'Attendance history',
            trailing: 'Verified by server',
          ),
          const SizedBox(height: 10),
          if (_attendance.isEmpty && !_loading)
            const EmptyCard(
              icon: Icons.schedule,
              title: 'No attendance yet',
              message: 'Check in when you begin your shift.',
            )
          else
            ..._attendance
                .take(4)
                .map((record) => AttendanceRow(record: record)),
        ],
      ),
    );
  }

  void _openReport(BuildContext context, String category) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text(
              category == 'prestart'
                  ? 'Pre-start inspection'
                  : 'Report an incident',
            ),
          ),
          body: ReportFormPage(
            api: widget.api,
            initialCategory: category,
            embedded: true,
          ),
        ),
      ),
    );
  }
}

class _AttendanceCard extends StatelessWidget {
  const _AttendanceCard({
    required this.checkedIn,
    required this.loading,
    required this.saving,
    required this.error,
    required this.onPressed,
  });

  final bool checkedIn;
  final bool loading;
  final bool saving;
  final String? error;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: ink,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_user_outlined, color: green, size: 19),
              const SizedBox(width: 8),
              Text(
                checkedIn ? 'ON SHIFT' : 'SHIFT ATTENDANCE',
                style: const TextStyle(
                  color: green,
                  fontSize: 11,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            checkedIn ? 'You’re checked in.' : 'Ready to start your shift?',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 22,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Every check-in is timestamped in the company record.',
            style: TextStyle(color: Color(0xFFB8C6C1), fontSize: 13),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton(
              onPressed: loading || saving ? null : onPressed,
              style: FilledButton.styleFrom(
                backgroundColor: green,
                foregroundColor: ink,
              ),
              child: saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      checkedIn ? 'Check out' : 'Check in for shift',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
            ),
          ),
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(error!, style: const TextStyle(color: Color(0xFFFFB4AB))),
          ],
        ],
      ),
    );
  }
}

class AttendanceRow extends StatelessWidget {
  const AttendanceRow({required this.record, super.key});

  final Map<String, dynamic> record;

  @override
  Widget build(BuildContext context) {
    final checkedIn = record['event'] == 'check_in';
    final timestamp = DateTime.parse(record['recorded_at'] as String).toLocal();
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        children: [
          Icon(
            checkedIn ? Icons.login_rounded : Icons.logout_rounded,
            color: ink,
            size: 19,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              checkedIn ? 'Shift check-in' : 'Shift check-out',
              style: const TextStyle(color: ink, fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            '${friendlyDate(timestamp)} • ${formatClock(timestamp)}',
            style: const TextStyle(color: muted, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: ink),
            const SizedBox(height: 13),
            Text(
              title,
              style: const TextStyle(color: ink, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: const TextStyle(color: Color(0xFF5C6B63), fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
