import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';

/// Lets a player report another player's name or behaviour. Reports are reviewed manually.
Future<void> showReportDialog(
  BuildContext context,
  WidgetRef ref, {
  required String playerId,
  required String displayName,
  String? matchId,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final details = TextEditingController();
  var reason = 'name';

  final send = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text('Report $displayName'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          RadioGroup<String>(
            groupValue: reason,
            onChanged: (v) => setState(() => reason = v!),
            child: const Column(children: [
              RadioListTile(value: 'name', title: Text('Offensive name')),
              RadioListTile(value: 'cheating', title: Text('Cheating')),
              RadioListTile(value: 'other', title: Text('Something else')),
            ]),
          ),
          TextField(
            controller: details,
            maxLength: 300,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Details (optional)', border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Report')),
        ],
      ),
    ),
  );
  final text = details.text.trim();
  details.dispose();
  if (send != true) return;

  try {
    await ref.read(apiProvider).post('/players/$playerId/report', {
      'reason': reason,
      if (text.isNotEmpty) 'details': text,
      'matchId': ?matchId,
    });
    messenger.showSnackBar(const SnackBar(content: Text('Thanks. We\'ll review this report.')));
  } on ApiException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.code == 'too_many_reports' ? 'Too many reports today.' : e.friendly)));
  }
}
