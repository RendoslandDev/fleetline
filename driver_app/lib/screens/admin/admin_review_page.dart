import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../core/api/transport_api.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../widgets/app_widgets.dart';

class AdminReviewPage extends StatefulWidget {
  const AdminReviewPage({required this.api, super.key});

  final TransportApi api;

  @override
  State<AdminReviewPage> createState() => _AdminReviewPageState();
}

class _AdminReviewPageState extends State<AdminReviewPage> {
  late Future<List<Map<String, dynamic>>> _future;
  final _player = AudioPlayer();
  String? _playingId;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _future = widget.api.reports(admin: true);
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final future = widget.api.reports(admin: true);
    setState(() => _future = future);
    await future;
  }

  Future<void> _play(String id) async {
    try {
      final url = await widget.api.audioUrl(id);
      setState(() => _playingId = id);
      await _player.play(UrlSource(url));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    }
  }

  Future<void> _review(String id, String status) async {
    setState(() => _busy = true);
    try {
      await widget.api.reviewReport(id, status: status);
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Review saved.')));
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
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snapshot) {
        final reports = snapshot.data ?? [];
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'Review submissions',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Verify forms, add a follow-up status, and listen to voice evidence.',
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
                  title: 'Could not load reports',
                  message: snapshot.error.toString(),
                )
              else if (reports.isEmpty)
                const EmptyCard(
                  icon: Icons.mark_email_read_outlined,
                  title: 'No submissions yet',
                  message: 'Driver reports will appear here.',
                )
              else
                ...reports.map(
                  (report) => _AdminReportCard(
                    report: report,
                    busy: _busy,
                    playing: _playingId == report['id'],
                    onPlay: report['has_audio'] == true
                        ? () => _play(report['id'] as String)
                        : null,
                    onVerify: () => _review(report['id'] as String, 'verified'),
                    onFollowUp: () =>
                        _review(report['id'] as String, 'needs_follow_up'),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _AdminReportCard extends StatelessWidget {
  const _AdminReportCard({
    required this.report,
    required this.busy,
    required this.playing,
    required this.onPlay,
    required this.onVerify,
    required this.onFollowUp,
  });

  final Map<String, dynamic> report;
  final bool busy;
  final bool playing;
  final VoidCallback? onPlay;
  final VoidCallback onVerify;
  final VoidCallback onFollowUp;

  @override
  Widget build(BuildContext context) {
    final status = report['status'] as String;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(19),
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
                    fontSize: 16,
                  ),
                ),
              ),
              StatusPill(status: status),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${categoryName(report['category'] as String)} • ${report['driver_email']}',
            style: const TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(height: 10),
          Text(
            report['details'] as String,
            style: const TextStyle(color: Color(0xFF46564F), height: 1.4),
          ),
          const SizedBox(height: 8),
          Text(
            'Submitted ${friendlyDate(DateTime.parse(report['submitted_at'] as String).toLocal())}',
            style: const TextStyle(color: muted, fontSize: 11),
          ),
          if (report['admin_note'] != null &&
              (report['admin_note'] as String).isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Admin note: ${report['admin_note']}',
              style: const TextStyle(color: ink, fontSize: 12),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (report['has_audio'] == true)
                OutlinedButton.icon(
                  onPressed: onPlay,
                  icon: Icon(
                    playing ? Icons.graphic_eq : Icons.play_arrow_rounded,
                    size: 18,
                  ),
                  label: Text(
                    playing ? 'Playing note' : 'Listen to voice note',
                  ),
                ),
              if (status == 'pending') ...[
                FilledButton.tonalIcon(
                  onPressed: busy ? null : onVerify,
                  icon: const Icon(Icons.verified_outlined, size: 18),
                  label: const Text('Verify'),
                ),
                OutlinedButton(
                  onPressed: busy ? null : onFollowUp,
                  child: const Text('Needs follow-up'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
