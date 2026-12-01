import 'dart:async';
import '../services/marks_lock.dart';
import '../labflow_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/app_session.dart';
import '../services/batch_session.dart';

class LabActivitiesScreen extends StatefulWidget {
  const LabActivitiesScreen({super.key});

  @override
  State<LabActivitiesScreen> createState() => _LabActivitiesScreenState();
}

class _LabActivitiesScreenState extends State<LabActivitiesScreen> {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  late final _activitiesStream = _db.collection('labActivities').where('teacherId', isEqualTo: _teacherId).where('batchName', isEqualTo: _selectedBatch).snapshots();

  bool _batchLocked = true;
  bool _lockReady = false;
  bool _locking = false;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _lockSubscription;
  @override
  void initState() {
    super.initState();
    if (_canManageActivities) {
      _lockSubscription = batchMarksLockRef(_db, _teacherId, _selectedBatch)
          .snapshots(includeMetadataChanges: true).listen((snapshot) {
        if (!mounted) return;
        setState(() {
          _lockReady = !snapshot.metadata.isFromCache;
          _batchLocked = !_lockReady || snapshot.data()?['locked'] == true;
        });
      }, onError: (Object error) {
        if (mounted) setState(() { _lockReady = false; _batchLocked = true; });
      });
    }
  }

  @override
  void dispose() {
    _lockSubscription?.cancel();
    super.dispose();
  }

  Future<void> _finalize([DocumentSnapshot<Map<String, dynamic>>? activity]) async {
    if (!_canManageActivities || !_lockReady || _batchLocked || _locking) return;
    final teacher = _teacherId;
    final batch = _selectedBatch;
    final all = activity == null;
    final title = all ? 'all activities in $batch' : _activityTitle(activity!.data() ?? {}, 0);
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(all ? 'Finalize all activity marks?' : 'Finalize activity marks?'),
      content: Text('Lock $title for every student? Only saved marks will be finalized. Missing evaluations will remain missing and cannot be entered after locking. Check that grading is complete. Only an admin can reopen marks.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton.icon(onPressed: () => Navigator.pop(ctx, true), icon: const Icon(Icons.lock_outline), label: Text(all ? 'Lock all activities' : 'Lock activity'))],
    ));
    if (!mounted || confirmed != true || !_canManageActivities || _locking) return;
    setState(() => _locking = true);
    try {
      final batchRef = batchMarksLockRef(_db, teacher, batch);
      await _db.runTransaction((transaction) async {
        await checkMarksWritable(transaction, _db, teacher, batch, activity: activity?.reference);
        final metadata = <String, dynamic>{
          'lockedAt': FieldValue.serverTimestamp(), 'lockedBy': teacher, 'lockedByName': _teacherName,
        };
        if (activity == null) {
          transaction.set(batchRef, {...metadata, 'locked': true, 'teacherId': teacher, 'teacherName': _teacherName, 'batchName': batch}, SetOptions(merge: true));
        } else {
          transaction.update(activity.reference, {...metadata, 'marksLocked': true});
        }
      });
      _message('Finalized $title.');
    } catch (e) { _message('Unable to lock marks: $e', error: true); }
    finally { if (mounted) setState(() => _locking = false); }
  }

  String _text(dynamic value, [String fallback = '']) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  int _number(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  String _activityTitle(Map<String, dynamic> data, int index) {
    return _text(
      data['title'] ??
          data['activityName'] ??
          data['name'] ??
          data['labName'],
      'Lab ${_number(data['labNumber']) > 0 ? data['labNumber'] : index + 1}',
    );
  }

  // ============================================================
  // TEACHER OWNERSHIP
  //
  // Every activity belongs to the teacher who created it.
  // Admin is NOT the owner of teacher activities.
  // ============================================================

  String get _teacherId => AppSession.userId.trim();
  String get _teacherName => AppSession.userName.trim();

  // The Dashboard controls the active batch for the whole teacher session.
  // Activities created here belong to this selected batch only.
  String get _selectedBatch => BatchSession.selectedBatch.trim();

  bool get _canManageActivities =>
      AppSession.isTeacher &&
      _teacherId.isNotEmpty &&
      _selectedBatch.isNotEmpty;

  // ============================================================
  // ADD / EDIT
  // ============================================================

  Future<void> _showActivityDialog({
    DocumentSnapshot<Map<String, dynamic>>? document,
  }) async {
    if (!_canManageActivities || !_lockReady || _batchLocked || _locking) return;

    final existing = document?.data() ?? {};
    if (existing['marksLocked'] == true) return;

    // Extra ownership protection: a teacher can edit only their
    // own activity.
    if (document != null &&
        (_text(existing['teacherId']) != _teacherId ||
         _text(existing['batchName']) != _selectedBatch)) {
      _message(
        'You can edit only your own activity from the selected batch.',
        error: true,
      );
      return;
    }

    final numberController = TextEditingController(
      text: _number(existing['labNumber']) > 0
          ? _number(existing['labNumber']).toString()
          : '',
    );

    final titleController = TextEditingController(
      text: _text(
        existing['title'] ??
            existing['activityName'] ??
            existing['name'] ??
            existing['labName'],
      ),
    );

    final descriptionController = TextEditingController(
      text: _text(
        existing['description'] ??
            existing['details'] ??
            existing['instructions'],
      ),
    );

    final editing = document != null;

    // Prevent a double-click on Save from popping the dialog twice.
    bool saveInProgress = false;

    await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: Text(
              editing ? 'Edit Lab Activity' : 'Add Lab Activity',
            ),
            content: SizedBox(
              width: 500,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: numberController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Lab Number',
                        hintText: 'Example: 1',
                        prefixIcon: Icon(Icons.numbers),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: 'Activity Title',
                        hintText: 'Example: Binary Search Tree',
                        prefixIcon: Icon(Icons.science),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: descriptionController,
                      minLines: 3,
                      maxLines: 6,
                      decoration: const InputDecoration(
                        labelText: 'Description / Instructions',
                        alignLabelWithHint: true,
                        prefixIcon: Icon(Icons.description_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.save),
                label: Text(editing ? 'Update' : 'Save'),
                onPressed: () async {
                  if (saveInProgress) return;
                  saveInProgress = true;

                  final labNumber =
                      int.tryParse(numberController.text.trim()) ?? 0;

                  final title = titleController.text.trim();
                  final description =
                      descriptionController.text.trim();

                  if (labNumber <= 0) {
                    saveInProgress = false;
                    _message('Enter a valid Lab Number.');
                    return;
                  }

                  if (title.isEmpty) {
                    saveInProgress = false;
                    _message('Enter an Activity Title.');
                    return;
                  }

                  try {
                    final payload = <String, dynamic>{
                      'labNumber': labNumber,
                      'title': title,
                      'activityName': title,
                      'description': description,

                      // ------------------------------------------------
                      // OWNER
                      // ------------------------------------------------
                      'teacherId': _teacherId,
                      'teacherName': _teacherName,

                      // ------------------------------------------------
                      // ACTIVE DASHBOARD BATCH
                      // ------------------------------------------------
                      'batchName': _selectedBatch,

                      'updatedAt': FieldValue.serverTimestamp(),
                    };

                    final teacher = _teacherId;
                    final batch = _selectedBatch;
                    final ref = editing ? document!.reference : _db.collection('labActivities').doc();
                    await _db.runTransaction((transaction) async {
                      await checkMarksWritable(transaction, _db, teacher, batch, activity: editing ? ref : null);
                      if (editing) {
                        transaction.update(ref, payload);
                      } else {
                        payload['createdAt'] = FieldValue.serverTimestamp();
                        transaction.set(ref, payload);
                      }
                    });

                    if (!dialogContext.mounted) return;
                    Navigator.of(dialogContext).pop();

                    _message(
                      editing
                          ? 'Lab activity updated.'
                          : 'Lab activity added.',
                    );
                  } catch (e) {
                    saveInProgress = false;
                    _message(
                      'Unable to save activity.\n$e',
                      error: true,
                    );
                  }
                },
              ),
            ],
          );
        },
      );
  }

  // ============================================================
  // DELETE OWN ACTIVITY
  // ============================================================

  Future<void> _deleteActivity(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) async {
    if (!_canManageActivities || !_lockReady || _batchLocked || _locking) return;

    final data = document.data() ?? {};
    if (data['marksLocked'] == true) return;

    if (_text(data['teacherId']) != _teacherId ||
        _text(data['batchName']) != _selectedBatch) {
      _message(
        'You can delete only your own activity from the selected batch.',
        error: true,
      );
      return;
    }

    final title = _activityTitle(data, 0);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete Lab Activity?'),
          content: Text(
            'Delete "$title"?\n\n'
            'This activity will no longer be available for your new evaluations.',
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    try {
      final teacher = _teacherId;
      final batch = _selectedBatch;
      await _db.runTransaction((transaction) async {
        await checkMarksWritable(transaction, _db, teacher, batch, activity: document.reference);
        transaction.delete(document.reference);
      });

      _message('Lab activity deleted.');
    } catch (e) {
      _message(
        'Unable to delete activity.\n$e',
        error: true,
      );
    }
  }

  // ============================================================
  // MESSAGE
  // ============================================================

  void _message(
    String message, {
    bool error = false,
  }) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    if (!AppSession.isTeacher || _teacherId.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Lab Activities'),
        ),
        body: const Center(
          child: Text(
            'Lab activities are available for teacher accounts.',
            style: TextStyle(fontSize: 16),
          ),
        ),
      );
    }

    if (_selectedBatch.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('My Lab Activities'),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'No batch is selected. Please select a batch from the Dashboard first.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('My Lab Activities • $_selectedBatch'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _batchLocked || _locking ? null : () => _showActivityDialog(),
              icon: const Icon(Icons.add),
              label: const Text('Add Activity'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            decoration: BoxDecoration(
              border: Border.all(
                color: Theme.of(context).dividerColor,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(Icons.groups_outlined),
                const SizedBox(width: 10),
                const Text(
                  'Selected Batch:',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 8),
                Text(
                  _selectedBatch,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 0), child: Card(child: Padding(
            padding: const EdgeInsets.all(14), child: Wrap(spacing: 16, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Icon(_batchLocked ? Icons.lock_outline : Icons.lock_open, color: LabColors.primary),
              Text(!_lockReady ? 'Checking marks lock status…' : _batchLocked ? 'Batch finalized • All activities locked' : 'Finalize marks for the semester', style: const TextStyle(fontWeight: FontWeight.w600)),
              if (_lockReady && !_batchLocked) FilledButton.icon(onPressed: _locking ? null : () => _finalize(), icon: const Icon(Icons.lock_outline), label: const Text('Lock all activities')),
              if (_lockReady && _batchLocked) const Text('Only the administrator can reopen this batch.'),
            ]),
          ))),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _activitiesStream,
              builder: (context, snapshot) {
                if (snapshot.connectionState ==
                    ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Unable to load your lab activities.\n\n'
                        '${snapshot.error}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }

                final docs = (snapshot.data?.docs ?? [])
                    .where(
                      (doc) =>
                          _text(doc.data()['batchName']) ==
                          _selectedBatch,
                    )
                    .toList();

                docs.sort((a, b) {
                  final aNumber =
                      _number(a.data()['labNumber']);
                  final bNumber =
                      _number(b.data()['labNumber']);

                  if (aNumber != 0 || bNumber != 0) {
                    return aNumber.compareTo(bNumber);
                  }

                  return _activityTitle(
                    a.data(),
                    0,
                  ).compareTo(
                    _activityTitle(
                      b.data(),
                      0,
                    ),
                  );
                });

                if (docs.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.science_outlined,
                            size: 64,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'No lab activities for $_selectedBatch yet.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Create an activity for the selected batch.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            onPressed: _batchLocked || _locking ? null : () =>
                                _showActivityDialog(),
                            icon: const Icon(Icons.add),
                            label: const Text('Add Activity'),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return GridView.builder(
          padding: const EdgeInsets.all(20),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 350, mainAxisExtent: 250, crossAxisSpacing: 14, mainAxisSpacing: 14),
          itemCount: docs.length,
                  itemBuilder: (context, index) {
                    final doc = docs[index];
                    final data = doc.data();

                    final labNumber =
                        _number(data['labNumber']);

                    final title =
                        _activityTitle(data, index);

                    final description = _text(
                      data['description'] ??
                          data['details'] ??
                          data['instructions'],
                      'Lab activity',
                    );

                    final locked = _batchLocked || data['marksLocked'] == true;
                    return LabModuleTile(title: title, subtitle: description, icon: locked ? Icons.lock_outline : Icons.science_outlined, eyebrow: 'LAB ${labNumber > 0 ? labNumber : index + 1} ${locked ? '• LOCKED' : ''}', actions: [
                      if (!locked) ...[
                        TextButton.icon(onPressed: _locking ? null : () => _finalize(doc), icon: const Icon(Icons.lock_outline, size: 17), label: const Text('Lock marks')),
                        PopupMenuButton<String>(enabled: !_locking, tooltip: 'Manage activity', onSelected: (value) {
                          if (value == 'edit') { _showActivityDialog(document: doc); }
                          if (value == 'delete') { _deleteActivity(doc); }
                        }, itemBuilder: (_) => const [PopupMenuItem(value: 'edit', child: Text('Edit activity')), PopupMenuItem(value: 'delete', child: Text('Delete activity'))]),
                      ] else const Text('Read only'),
                    ],);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
