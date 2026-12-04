import 'package:flutter/material.dart';
import '../../network/api_envelope.dart';
import 'sentry_ui.dart';

/// Loads a secondary operator view only after its inspector opens.
Future<void> showRecordInspector<T>(
  BuildContext context, {
  required String title,
  required Future<ApiEnvelope<T>> Function() load,
  required Widget Function(BuildContext, T) content,
}) async {
  await showDetailsSheet<void>(context,
      title: title,
      builder: (_) => _RecordInspector<T>(load: load, content: content));
}

class _RecordInspector<T> extends StatefulWidget {
  final Future<ApiEnvelope<T>> Function() load;
  final Widget Function(BuildContext, T) content;
  const _RecordInspector({required this.load, required this.content});
  @override
  State<_RecordInspector<T>> createState() => _RecordInspectorState<T>();
}

class _RecordInspectorState<T> extends State<_RecordInspector<T>> {
  late Future<ApiEnvelope<T>> request = widget.load();
  @override
  Widget build(BuildContext context) => FutureBuilder<ApiEnvelope<T>>(
        future: request,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator(
                semanticsLabel: 'Loading records');
          }
          final response = snapshot.data;
          final data = response?.data;
          if (response?.ok != true || data == null) {
            return EmptyState(
                icon: Icons.cloud_off_outlined,
                title: 'Records unavailable',
                message: response?.error?.message ??
                    'Check the connection and try again.',
                action: OutlinedButton(
                    onPressed: () => setState(() => request = widget.load()),
                    child: const Text('Retry')));
          }
          return widget.content(context, data);
        },
      );
}

Widget recordList(Iterable<Widget> rows, {required String empty}) {
  final entries = rows.toList();
  if (entries.isEmpty) {
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16), child: Text(empty));
  }
  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    for (var i = 0; i < entries.length; i++) ...[
      if (i > 0) const Divider(height: 1),
      entries[i]
    ],
  ]);
}
