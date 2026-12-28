import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../core/api/transport_api.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/app_widgets.dart';

class ReportFormPage extends StatefulWidget {
  const ReportFormPage({
    required this.api,
    this.initialCategory,
    this.embedded = false,
    super.key,
  });

  final TransportApi api;
  final String? initialCategory;
  final bool embedded;

  @override
  State<ReportFormPage> createState() => _ReportFormPageState();
}

class _ReportFormPageState extends State<ReportFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _details = TextEditingController();
  final _recorder = AudioRecorder();
  String _category = 'report';
  String? _audioPath;
  bool _recording = false;
  bool _saving = false;
  final Map<String, String> _checks = {
    'Brakes': 'Not checked',
    'Lights and indicators': 'Not checked',
    'Tyres and wheels': 'Not checked',
    'Mirrors and windscreen': 'Not checked',
    'Safety equipment': 'Not checked',
    // 'any other recoded problem': 'checked?'
  };

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory ?? 'report';
  }

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _toggleRecording() async {
    try {
      if (_recording) {
        final path = await _recorder.stop();
        if (mounted) {
          setState(() {
            _recording = false;
            _audioPath = path;
          });
        }
      } else {
        if (!await _recorder.hasPermission()) {
          throw Exception('Microphone permission is required to record audio.');
        }
        final directory = await getTemporaryDirectory();
        final path =
            '${directory.path}/voice-${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _recorder.start(
          const RecordConfig(encoder: AudioEncoder.aacLc),
          path: path,
        );
        if (mounted) {
          setState(() {
            _recording = true;
            _audioPath = null;
          });
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_category == 'prestart' &&
        _checks.values.any((value) => value == 'Not checked')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Complete every vehicle check before submitting.'),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    final checkSummary = _category == 'prestart'
        ? '\n\nPre-start checks:\n${_checks.entries.map((entry) => '- ${entry.key}: ${entry.value}').join('\n')}'
        : '';
    try {
      await widget.api.submitReport(
        category: _category,
        title: _title.text.trim(),
        details: '${_details.text.trim()}$checkSummary',
        audioPath: _audioPath,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Your entry was submitted for admin review.'),
        ),
      );
      if (widget.embedded) {
        Navigator.of(context).pop();
      } else {
        _formKey.currentState!.reset();
        _title.clear();
        _details.clear();
        setState(() {
          _category = 'report';
          _audioPath = null;
          for (final check in _checks.keys.toList()) {
            _checks[check] = 'Not checked';
          }
        });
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
      children: [
        if (!widget.embedded) ...[
          Text(
            'Send an update',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: ink,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Choose a form and add a voice note if it helps.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 22),
        ],
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FormLabel('ENTRY TYPE'),
              const SizedBox(height: 9),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _CategoryChip(
                    label: 'Daily report',
                    value: 'report',
                    selected: _category,
                    onSelected: (value) => setState(() => _category = value),
                  ),
                  _CategoryChip(
                    label: 'Pre-start',
                    value: 'prestart',
                    selected: _category,
                    onSelected: (value) => setState(() => _category = value),
                  ),
                  _CategoryChip(
                    label: 'Incident',
                    value: 'incident',
                    selected: _category,
                    onSelected: (value) => setState(() => _category = value),
                  ),
                ],
              ),
              if (_category == 'prestart') ...[
                const SizedBox(height: 22),
                const FormLabel('VEHICLE CHECKLIST'),
                const SizedBox(height: 5),
                const Text(
                  'Mark each item as OK or needing attention.',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
                const SizedBox(height: 8),
                ..._checks.keys.map(
                  (item) => _PrestartCheck(
                    label: item,
                    value: _checks[item]!,
                    onChanged: (value) => setState(() => _checks[item] = value),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              TextFormField(
                controller: _title,
                decoration: const InputDecoration(
                  labelText: 'Title',
                  hintText: 'A short summary',
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Add a short title'
                    : null,
              ),
              const SizedBox(height: 13),
              TextFormField(
                controller: _details,
                minLines: 4,
                maxLines: 7,
                decoration: const InputDecoration(
                  labelText: 'Details',
                  hintText:
                      'What happened? Include route, vehicle, or follow-up details.',
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Add details before submitting'
                    : null,
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFE5EAE3)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: _recording
                            ? const Color(0xFFFFE7D7)
                            : const Color(0xFFE8F1E5),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        _recording ? Icons.mic : Icons.mic_none,
                        color: _recording ? Colors.deepOrange : ink,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _recording
                                ? 'Recording voice note…'
                                : _audioPath == null
                                ? 'Add voice evidence'
                                : 'Voice note ready',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: ink,
                            ),
                          ),
                          const SizedBox(height: 3),
                          const Text(
                            'Optional audio • up to 20 MB',
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: _saving ? null : _toggleRecording,
                      child: Text(
                        _recording
                            ? 'Stop'
                            : _audioPath == null
                            ? 'Record'
                            : 'Re-record',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _submit,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.send_rounded, size: 18),
                  label: Text(_saving ? 'Submitting…' : 'Submit for review'),
                  style: FilledButton.styleFrom(
                    backgroundColor: ink,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              const Center(
                child: Text(
                  'Submissions are stored securely and reviewed by an administrator.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PrestartCheck extends StatelessWidget {
  const _PrestartCheck({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5EAE3)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: ink,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: value,
              items: const [
                DropdownMenuItem(value: 'Not checked', child: Text('Select')),
                DropdownMenuItem(value: 'OK', child: Text('OK')),
                DropdownMenuItem(
                  value: 'Needs attention',
                  child: Text('Issue'),
                ),
              ],
              onChanged: (next) {
                if (next != null) onChanged(next);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.value,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final String value;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final isSelected = selected == value;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => onSelected(value),
      selectedColor: green,
      labelStyle: TextStyle(
        color: ink,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
      ),
      side: BorderSide(color: isSelected ? green : const Color(0xFFDCE3D9)),
      backgroundColor: Colors.white,
    );
  }
}
