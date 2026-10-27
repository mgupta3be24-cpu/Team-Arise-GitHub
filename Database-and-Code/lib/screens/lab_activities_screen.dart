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
    if (!_canManageActivities) return;

    final existing = document?.data() ?? {};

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

                    if (editing) {
                      await _db
                          .collection('labActivities')
                          .doc(document!.id)
                          .update(payload);
                    } else {
                      payload['createdAt'] =
                          FieldValue.serverTimestamp();

                      await _db
                          .collection('labActivities')
                          .add(payload);
                    }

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
    if (!_canManageActivities) return;

    final data = document.data() ?? {};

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
      await _db
          .collection('labActivities')
          .doc(document.id)
          .delete();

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
              onPressed: () => _showActivityDialog(),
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
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _db
                  .collection('labActivities')
                  .where(
                    'teacherId',
                    isEqualTo: _teacherId,
                  )
                  .snapshots(),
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
                            onPressed: () =>
                                _showActivityDialog(),
                            icon: const Icon(Icons.add),
                            label: const Text('Add Activity'),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(20),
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

                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: ListTile(
                        contentPadding:
                            const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                        leading: CircleAvatar(
                          child: Text(
                            labNumber > 0
                                ? '$labNumber'
                                : '${index + 1}',
                          ),
                        ),
                        title: Text(
                          title,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(description),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (labNumber > 0)
                              Padding(
                                padding:
                                    const EdgeInsets.only(right: 8),
                                child: Text(
                                  'Lab $labNumber',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            IconButton(
                              tooltip: 'Edit',
                              onPressed: () =>
                                  _showActivityDialog(
                                document: doc,
                              ),
                              icon: const Icon(
                                Icons.edit_outlined,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Delete',
                              onPressed: () =>
                                  _deleteActivity(doc),
                              icon: const Icon(
                                Icons.delete_outline,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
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
