import '../labflow_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../services/app_session.dart';
import '../services/batch_session.dart';
import '../services/firestore_service.dart';
import 'reports_screen.dart';

class StudentsScreen extends StatefulWidget {
  // ------------------------------------------------------------
  // OPTIONAL TEAM FILTER
  //
  // Main Students menu:
  //     teamId = null
  //     → Admin: all students
  //     → Teacher: only that teacher's students
  //
  // Opened from a Team:
  //     teamId != null
  //     → shows only that team's students
  // ------------------------------------------------------------

  final String? teamId;
  final String? teamName;

  // ------------------------------------------------------------
  // CURRENT USER CONTEXT
  // ------------------------------------------------------------

  final String? teacherId;
  final bool? isAdmin;

  const StudentsScreen({
    super.key,
    this.teamId,
    this.teamName,
    this.teacherId,
    this.isAdmin = false,
  });

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  static const String _createNewTeamValue = '__CREATE_NEW_TEAM__';
  final FirestoreService service = FirestoreService();

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  late Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _studentsFuture;

  @override
  void initState() {
    super.initState();
    selectedBatch = BatchSession.selectedBatch.trim().isEmpty
        ? 'All Batches'
        : BatchSession.selectedBatch.trim();
    _studentsFuture = _loadStudents();
  }

  String searchText = '';

  // Selected batch/group filter for the master student list.
  String selectedBatch = 'All Batches';

  // Soft-deleted students are hidden by default. Admin can reveal them.
  bool showRemoved = false;

  // ============================================================
  // TEACHER BATCH SELECTION
  // ============================================================

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final bool teamOnly = widget.teamId != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          teamOnly
              ? '${widget.teamName ?? 'Team'} - Students'
              : 'Master Student List',
        ),
        actions: [
          if (!teamOnly)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.icon(
                onPressed: _showAddStudentDialog,
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Add Student'),
              ),
            ),
        ],
      ),
      body: FutureBuilder<
          List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
        future: _studentsFuture,
        builder: (context, snapshot) {
          // ------------------------------------------------------
          // LOADING
          // ------------------------------------------------------

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          // ------------------------------------------------------
          // ERROR
          // ------------------------------------------------------

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'Unable to load students.\n\n${snapshot.error}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.red,
                    fontSize: 16,
                  ),
                ),
              ),
            );
          }

          final docs = snapshot.data ?? [];

          // ------------------------------------------------------
          // AVAILABLE BATCHES
          //
          // Batch/group name is shown once in the dropdown instead
          // of being repeated on every student card.
          // ------------------------------------------------------

          final batches = <String>{};

          for (final student in docs) {
            final value =
                student.data()['groupName']?.toString().trim() ?? '';

            if (value.isNotEmpty) {
              batches.add(value);
            }
          }

          final sortedBatches = batches.toList()..sort();

          // If the currently selected batch no longer exists,
          // safely return to All Batches.
          final sessionBatch = BatchSession.selectedBatch.trim();

          // Dashboard is the single source of truth. A teacher never
          // chooses a different batch inside this screen.
          final safeSelectedBatch =
              sessionBatch.isEmpty ? 'All Batches' : sessionBatch;

          final effectiveBatch =
              safeSelectedBatch == 'All Batches' ||
                      sortedBatches.contains(safeSelectedBatch)
                  ? safeSelectedBatch
                  : 'All Batches';

          if (docs.isEmpty) {
            return Column(
              children: [
                _buildSearchBox(),
                _buildBatchDropdown(
                  sortedBatches,
                  effectiveBatch,
                ),
                if (widget.isAdmin == true || AppSession.isAdmin)
                  _buildRemovedToggle(),
                Expanded(
                  child: Center(
                    child: Text(
                      widget.isAdmin == true
                          ? 'No students found.'
                          : 'No students assigned to you.',
                      style: const TextStyle(
                        fontSize: 17,
                      ),
                    ),
                  ),
                ),
              ],
            );
          }

          // ------------------------------------------------------
          // BATCH FILTER
          // ------------------------------------------------------

          final batchFilteredStudents = docs.where((student) {
            if (effectiveBatch == 'All Batches') {
              return true;
            }

            final batch =
                student.data()['groupName']?.toString().trim() ?? '';

            return batch == effectiveBatch;
          }).toList();

          // ------------------------------------------------------
          // SEARCH FILTER
          // ------------------------------------------------------

          final query = _normalizeSearch(searchText);

          final students = batchFilteredStudents.where((student) {
            if (query.isEmpty) return true;

            final data = student.data();

            final searchableValues = <String>[
              data['name']?.toString() ?? '',
              data['rollNumber']?.toString() ?? '',
              data['rollNo']?.toString() ?? '',
              data['roll']?.toString() ?? '',
              data['studentId']?.toString() ?? '',
              student.id,
              data['email']?.toString() ?? '',
              data['father']?.toString() ?? '',
              data['fatherName']?.toString() ?? '',
              data['mother']?.toString() ?? '',
              data['motherName']?.toString() ?? '',
              data['teamName']?.toString() ?? '',
            ];

            return searchableValues.any(
              (value) => _normalizeSearch(value).contains(query),
            );
          }).toList();

          // ------------------------------------------------------
          // SORT BY ROLL NUMBER
          // ------------------------------------------------------

          students.sort((a, b) {
            final rollA =
                a.data()['rollNumber']?.toString() ?? '';

            final rollB =
                b.data()['rollNumber']?.toString() ?? '';

            return _compareRollNumbers(rollA, rollB);
          });

          return Column(
            children: [
              _buildSearchBox(),

              _buildBatchDropdown(
                sortedBatches,
                effectiveBatch,
              ),
              if (widget.isAdmin == true || AppSession.isAdmin)
                _buildRemovedToggle(),

              Expanded(
                child: students.isEmpty
                    ? const Center(
                        child: Text(
                          'No students found.',
                          style: TextStyle(
                            fontSize: 17,
                          ),
                        ),
                      )
                    : _buildMasterStudentList(students),
              ),
            ],
          );
        },
      ),
    );
  }

  // ============================================================
  // SEARCH BOX
  // ============================================================

  Widget _buildSearchBox() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        20,
        20,
        20,
        8,
      ),
      child: TextField(
        decoration: InputDecoration(
          hintText: 'Search by name, roll number or student ID',
          prefixIcon: const Icon(
            Icons.search,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onChanged: (value) {
          setState(() {
            searchText = _normalizeSearch(value);
          });
        },
      ),
    );
  }

  // ============================================================
  // BATCH DROPDOWN
  // ============================================================

  Widget _buildBatchDropdown(
    List<String> sortedBatches,
    String currentBatch,
  ) {
    final sessionBatch = BatchSession.selectedBatch.trim();
    final displayBatch =
        sessionBatch.isEmpty ? 'All Batches' : sessionBatch;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        20,
        0,
        20,
        10,
      ),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Current Batch',
          prefixIcon: const Icon(
            Icons.groups_rounded,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 12,
          ),
        ),
        child: Text(
          displayBatch,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildRemovedToggle() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: SwitchListTile.adaptive(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        title: const Text('Show removed students'),
        subtitle: const Text('Admin only • removed students remain stored'),
        value: showRemoved,
        onChanged: (value) {
          setState(() {
            showRemoved = value;
            _studentsFuture = _loadStudents();
          });
        },
      ),
    );
  }

  // ============================================================
  // LOAD STUDENTS
  //
  // We intentionally do NOT use a single teacherId query here.
  // Older imported records may contain either:
  //
  //   1. the login teacherId (example: T001)
  //   2. the Firebase teacher document ID
  //   3. only teacherName
  //
  // The Dashboard already supports this data structure, so the
  // Master Student List uses the same compatibility logic.
  // ============================================================

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      _loadStudents() async {
    // ----------------------------------------------------------
    // TEAM VIEW
    // ----------------------------------------------------------

    if (widget.teamId != null) {
      final result = await _db
          .collection('students')
          .where(
            'teamId',
            isEqualTo: widget.teamId!.trim(),
          )
          .get();

      return result.docs.where((doc) {
        return doc.data()['active'] != false;
      }).toList();
    }

    // ----------------------------------------------------------
    // ADMIN
    // ----------------------------------------------------------

    if (widget.isAdmin == true || AppSession.isAdmin) {
      final result = await _db
          .collection('students')
          .get();

      return result.docs.where((doc) {
        return showRemoved || doc.data()['active'] != false;
      }).toList();
    }

    // ----------------------------------------------------------
    // TEACHER
    // ----------------------------------------------------------

    final loginTeacherId =
        widget.teacherId?.trim() ?? '';

    final loginTeacherName =
        AppSession.userName.toString().trim();

    if (loginTeacherId.isEmpty &&
        loginTeacherName.isEmpty) {
      return [];
    }

    // All IDs that may identify this teacher.
    final teacherIds = <String>{};

    if (loginTeacherId.isNotEmpty) {
      teacherIds.add(loginTeacherId);
    }

    // ----------------------------------------------------------
    // FIND TEACHER DOCUMENT
    // ----------------------------------------------------------

    DocumentSnapshot<Map<String, dynamic>>? teacherDoc;

    // First try the value as a Firestore document ID.
    if (loginTeacherId.isNotEmpty) {
      final directDoc = await _db
          .collection('teachers')
          .doc(loginTeacherId)
          .get();

      if (directDoc.exists) {
        teacherDoc = directDoc;
      }
    }

    // If it isn't the document ID, search by teacherId field.
    if (teacherDoc == null &&
        loginTeacherId.isNotEmpty) {
      final result = await _db
          .collection('teachers')
          .where(
            'teacherId',
            isEqualTo: loginTeacherId,
          )
          .limit(1)
          .get();

      if (result.docs.isNotEmpty) {
        teacherDoc = result.docs.first;
      }
    }

    // ----------------------------------------------------------
    // ADD BOTH POSSIBLE TEACHER IDENTIFIERS
    // ----------------------------------------------------------

    if (teacherDoc != null) {
      // Firebase document ID
      teacherIds.add(teacherDoc.id);

      // teacherId field
      final storedTeacherId =
          teacherDoc.data()?['teacherId']
                  ?.toString()
                  .trim() ??
              '';

      if (storedTeacherId.isNotEmpty) {
        teacherIds.add(storedTeacherId);
      }
    }

    // ----------------------------------------------------------
    // FETCH STUDENTS USING ALL POSSIBLE IDS
    // ----------------------------------------------------------

    final Map<
        String,
        QueryDocumentSnapshot<Map<String, dynamic>>> uniqueStudents = {};

    for (final id in teacherIds) {
      if (id.isEmpty) continue;

      final result = await _db
          .collection('students')
          .where(
            'teacherId',
            isEqualTo: id,
          )
          .get();

      for (final doc in result.docs) {
        uniqueStudents[doc.id] = doc;
      }
    }

    // ----------------------------------------------------------
    // COMPATIBILITY FALLBACK
    //
    // Some older records may not contain the matching teacherId
    // but do contain teacherName.
    // ----------------------------------------------------------

    if (uniqueStudents.isEmpty &&
        loginTeacherName.isNotEmpty) {
      final result = await _db
          .collection('students')
          .where(
            'teacherName',
            isEqualTo: loginTeacherName,
          )
          .get();

      for (final doc in result.docs) {
        uniqueStudents[doc.id] = doc;
      }
    }

    return uniqueStudents.values.where((doc) {
      return showRemoved || doc.data()['active'] != false;
    }).toList();
  }

  // ============================================================
  // TEAM CREATION
  // ============================================================

  Future<String?> _createTeamForBatch({
    required String groupId,
    required String batch,
  }) async {
    final controller = TextEditingController();
    try {
      final name = await showDialog<String>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text('Create New Team'),
            content: TextField(
              controller: controller,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Team Name *',
                hintText: 'e.g. Team 11',
                prefixIcon: Icon(Icons.group_add_outlined),
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) {
                final value = controller.text.trim();
                if (value.isNotEmpty) Navigator.of(dialogContext).pop(value);
              },
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                onPressed: () {
                  final value = controller.text.trim();
                  if (value.isNotEmpty) Navigator.of(dialogContext).pop(value);
                },
                icon: const Icon(Icons.add),
                label: const Text('Create'),
              ),
            ],
          );
        },
      );

      if (name == null || name.trim().isEmpty) return null;

      final cleanName = name.trim();
      final teacherId = widget.teacherId?.trim().isNotEmpty == true
          ? widget.teacherId!.trim()
          : AppSession.userId.trim();

      final existing = await _db
          .collection('teams')
          .where('groupId', isEqualTo: groupId)
          .where('name', isEqualTo: cleanName)
          .limit(1)
          .get();

      if (existing.docs.isNotEmpty) {
        return existing.docs.first.id;
      }

      final ref = _db.collection('teams').doc();
      await ref.set({
        'name': cleanName,
        'teamName': cleanName,
        'groupId': groupId,
        'groupName': batch,
        'teacherId': teacherId,
        'teacherName': AppSession.userName.trim(),
        'teamLeaderId': null,
        'teamLeaderName': null,
        'leaderStudentId': null,
        'leaderName': null,
        'active': true,
        'createdAt': FieldValue.serverTimestamp(),
      });

      return ref.id;
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      controller.dispose();
    }
  }

  // ============================================================
  // SOFT DELETE / RESTORE
  // ============================================================

  Future<void> _softDeleteStudent(
    QueryDocumentSnapshot<Map<String, dynamic>> student,
  ) async {
    final data = student.data();
    final name = _displayValue(data['name'], 'this student');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove Student?'),
        content: Text(
          'Remove $name from the student list?\n\n'
          'The student data will NOT be permanently deleted. It will be hidden from normal views and can be restored by an admin.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            icon: const Icon(Icons.visibility_off_outlined),
            label: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await _db.collection('students').doc(student.id).update({
      'active': false,
      'deletedAt': FieldValue.serverTimestamp(),
      'deletedBy': AppSession.userId.trim(),
      'deletedByName': AppSession.userName.trim(),
    });

    if (!mounted) return;
    setState(() {
      _studentsFuture = _loadStudents();
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$name removed. Student data is still safely stored.'),
      ),
    );
  }

  Future<void> _restoreStudent(
    QueryDocumentSnapshot<Map<String, dynamic>> student,
  ) async {
    if (!(widget.isAdmin == true || AppSession.isAdmin)) return;

    await _db.collection('students').doc(student.id).update({
      'active': true,
      'restoredAt': FieldValue.serverTimestamp(),
      'restoredBy': AppSession.userId.trim(),
      'restoredByName': AppSession.userName.trim(),
    });

    if (!mounted) return;
    setState(() {
      _studentsFuture = _loadStudents();
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Student restored successfully.')),
    );
  }

  // ============================================================
  // MANUAL STUDENT ENTRY
  // ============================================================

  Future<String?> _resolveCurrentGroupId(String batch) async {
    final cleanBatch = batch.trim();
    if (cleanBatch.isEmpty) return null;

    final teacherId =
        (widget.teacherId?.trim().isNotEmpty == true
                ? widget.teacherId!.trim()
                : AppSession.userId.trim());

    QuerySnapshot<Map<String, dynamic>> result;

    if (teacherId.isNotEmpty) {
      result = await _db
          .collection('groups')
          .where('name', isEqualTo: cleanBatch)
          .where('teacherId', isEqualTo: teacherId)
          .limit(1)
          .get();

      if (result.docs.isEmpty) {
        result = await _db
            .collection('groups')
            .where('groupName', isEqualTo: cleanBatch)
            .where('teacherId', isEqualTo: teacherId)
            .limit(1)
            .get();
      }
    } else {
      result = await _db
          .collection('groups')
          .where('name', isEqualTo: cleanBatch)
          .limit(1)
          .get();

      if (result.docs.isEmpty) {
        result = await _db
            .collection('groups')
            .where('groupName', isEqualTo: cleanBatch)
            .limit(1)
            .get();
      }
    }

    if (result.docs.isNotEmpty) {
      return result.docs.first.id;
    }

    if (teacherId.isEmpty) return null;

    final created = await service.findOrCreateGroup(
      groupName: cleanBatch,
      teacherId: teacherId,
    );
    return created.id;
  }

  Future<void> _showAddStudentDialog() async {
    final nameController = TextEditingController();
    final rollController = TextEditingController();
    final emailController = TextEditingController();
    bool isTeamLeader = false;
    bool saving = false;

    final batch = BatchSession.selectedBatch.trim();

    if (batch.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a batch from the Dashboard first.'),
        ),
      );
      return;
    }

    try {
      // Resolve the Dashboard-selected batch once, then load only the teams
      // belonging to that batch. The teacher/admin does not type team names.
      final groupId = await _resolveCurrentGroupId(batch);
      if (groupId == null || groupId.isEmpty) {
        throw Exception('Unable to resolve the selected batch.');
      }

      final teamsSnapshot = await _db
          .collection('teams')
          .where('groupId', isEqualTo: groupId)
          .get();

      final teams = teamsSnapshot.docs.toList();
      teams.sort((a, b) {
        final aName = (a.data()['teamName'] ?? a.data()['name'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        final bName = (b.data()['teamName'] ?? b.data()['name'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        return aName.compareTo(bName);
      });

      String? selectedTeamId;
      String? selectedTeamName;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              return AlertDialog(
                title: const Row(
                  children: [
                    Icon(Icons.person_add_alt_1),
                    SizedBox(width: 10),
                    Text('Add Student'),
                  ],
                ),
                content: SizedBox(
                  width: 460,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: nameController,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Student Name *',
                            prefixIcon: Icon(Icons.person_outline),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: rollController,
                          decoration: const InputDecoration(
                            labelText: 'Roll Number / Student ID *',
                            prefixIcon: Icon(Icons.badge_outlined),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: emailController,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: 'Email (optional)',
                            prefixIcon: Icon(Icons.email_outlined),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Batch',
                            prefixIcon: Icon(Icons.groups_outlined),
                            border: OutlineInputBorder(),
                          ),
                          child: Text(
                            batch,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          value: selectedTeamId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Team',
                            prefixIcon: Icon(Icons.group_work_outlined),
                            border: OutlineInputBorder(),
                            helperText: 'Choose an existing team or create a new one',
                          ),
                          items: [
                            const DropdownMenuItem<String>(
                              value: null,
                              child: Text('No Team / Unassigned'),
                            ),
                            ...teams.map((team) {
                              final data = team.data();
                              final name = (data['teamName'] ?? data['name'] ?? '')
                                  .toString()
                                  .trim();
                              return DropdownMenuItem<String>(
                                value: team.id,
                                child: Text(
                                  name.isEmpty ? 'Unnamed Team' : name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }),
                            const DropdownMenuItem<String>(
                              value: _createNewTeamValue,
                              child: Row(
                                children: [
                                  Icon(Icons.group_add_outlined),
                                  SizedBox(width: 10),
                                  Text(
                                    '＋ Create New Team',
                                    style: TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          onChanged: saving
                              ? null
                              : (value) async {
                                  if (value == _createNewTeamValue) {
                                    final newTeamId = await _createTeamForBatch(
                                      groupId: groupId,
                                      batch: batch,
                                    );
                                    if (newTeamId == null || !context.mounted) {
                                      return;
                                    }
                                    final refreshedTeams = await _db
                                        .collection('teams')
                                        .where('groupId', isEqualTo: groupId)
                                        .get();
                                    if (!context.mounted) return;

                                    teams
                                      ..clear()
                                      ..addAll(refreshedTeams.docs)
                                      ..sort((a, b) {
                                        final aName =
                                            (a.data()['teamName'] ?? a.data()['name'] ?? '')
                                                .toString()
                                                .trim()
                                                .toLowerCase();
                                        final bName =
                                            (b.data()['teamName'] ?? b.data()['name'] ?? '')
                                                .toString()
                                                .trim()
                                                .toLowerCase();
                                        return aName.compareTo(bName);
                                      });

                                    final createdTeam = teams.firstWhere(
                                      (team) => team.id == newTeamId,
                                    );
                                    final data = createdTeam.data();
                                    setDialogState(() {
                                      selectedTeamId = newTeamId;
                                      selectedTeamName =
                                          (data['teamName'] ?? data['name'] ?? '')
                                              .toString()
                                              .trim();
                                    });
                                    return;
                                  }

                                  setDialogState(() {
                                    selectedTeamId = value;
                                    if (value == null) {
                                      selectedTeamName = null;
                                      isTeamLeader = false;
                                    } else {
                                      final selected = teams.firstWhere(
                                        (team) => team.id == value,
                                      );
                                      final data = selected.data();
                                      selectedTeamName =
                                          (data['teamName'] ?? data['name'] ?? '')
                                              .toString()
                                              .trim();
                                    }
                                  });
                                },
                        ),
                        const SizedBox(height: 4),
                        CheckboxListTile(
                          value: isTeamLeader,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Team Leader'),
                          subtitle: selectedTeamId == null
                              ? const Text('Select a team first')
                              : null,
                          controlAffinity: ListTileControlAffinity.leading,
                          onChanged: saving || selectedTeamId == null
                              ? null
                              : (value) {
                                  setDialogState(() {
                                    isTeamLeader = value ?? false;
                                  });
                                },
                        ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: saving
                        ? null
                        : () => Navigator.of(dialogContext).pop(),
                    child: const Text('Cancel'),
                  ),
                  FilledButton.icon(
                    onPressed: saving
                        ? null
                        : () async {
                            final name = nameController.text.trim();
                            final roll = rollController.text.trim();
                            final email = emailController.text.trim();

                            if (name.isEmpty || roll.isEmpty) {
                              ScaffoldMessenger.of(dialogContext).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Student name and roll number are required.',
                                  ),
                                ),
                              );
                              return;
                            }

                            setDialogState(() => saving = true);

                            try {
                              final teacherId =
                                  (widget.teacherId?.trim().isNotEmpty == true
                                          ? widget.teacherId!.trim()
                                          : AppSession.userId.trim());

                              if (teacherId.isEmpty) {
                                throw Exception(
                                  'Unable to identify the current teacher.',
                                );
                              }

                              await service.addStudent(
                                rollNumber: roll,
                                name: name,
                                teacherId: teacherId,
                                groupId: groupId,
                                groupName: batch,
                                teacherName: AppSession.userName.trim(),
                                email: email.isEmpty ? null : email,
                                teamId: selectedTeamId,
                                teamName: selectedTeamName,
                                isTeamLeader: selectedTeamId != null &&
                                    isTeamLeader,
                              );

                              if (!mounted) return;
                              setState(() {
                                _studentsFuture = _loadStudents();
                              });
                              Navigator.of(dialogContext).pop();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    selectedTeamName == null
                                        ? 'Student added as unassigned.'
                                        : 'Student added to $selectedTeamName successfully.',
                                  ),
                                ),
                              );
                            } catch (e) {
                              setDialogState(() => saving = false);
                              ScaffoldMessenger.of(dialogContext).showSnackBar(
                                SnackBar(
                                  content: Text('Unable to add student: $e'),
                                ),
                              );
                            }
                          },
                    icon: saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add),
                    label: Text(saving ? 'Adding...' : 'Add Student'),
                  ),
                ],
              );
            },
          );
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to load teams: $e')),
        );
      }
    }
  }

  // ============================================================
  // MASTER STUDENT LIST
  // ============================================================

  Widget _buildMasterStudentList(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> students,
  ) {
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 740) {
        return ListView.builder(padding: const EdgeInsets.all(16), itemCount: students.length,
          itemBuilder: (_, index) => _buildStudentCard(students[index], index + 1));
      }
      return Card(margin: const EdgeInsets.fromLTRB(20, 8, 20, 20), child: Column(children: [
        Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13), color: const Color(0xFFF1F4FA), child: const Row(children: [
          SizedBox(width: 44, child: Text('#')), Expanded(flex: 3, child: Text('STUDENT')), Expanded(flex: 2, child: Text('ROLL NUMBER')), Expanded(flex: 2, child: Text('TEAM / BATCH')), SizedBox(width: 96, child: Text('ACTIONS')),
        ])),
        Expanded(child: ListView.separated(itemCount: students.length, separatorBuilder: (_, __) => const Divider(), itemBuilder: (context, index) {
          final doc = students[index]; final d = doc.data();
          final name = _displayValue(d['name'], 'Unknown Student');
          return Material(color: index.isEven ? Colors.white : const Color(0xFFFAFBFE), child: InkWell(onTap: () => _showStudentSummary(doc), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: Row(children: [
            SizedBox(width: 44, child: Text('${index + 1}')),
            Expanded(flex: 3, child: Row(children: [CircleAvatar(radius: 17, backgroundColor: const Color(0xFFEEECFF), child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: const TextStyle(color: LabColors.primary, fontWeight: FontWeight.w700))), const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)), if (d['isTeamLeader'] == true) const Text('Team leader', style: TextStyle(fontSize: 11, color: Color(0xFF4F46E5))), if (d['active'] == false) const Text('Removed', style: TextStyle(color: Colors.red)), Text(_displayValue(d['email'], ''), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey))]))])),
            Expanded(flex: 2, child: Text(_displayValue(d['rollNumber'], doc.id), overflow: TextOverflow.ellipsis)),
            Expanded(flex: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(_displayValue(d['teamName'], 'Unassigned'), overflow: TextOverflow.ellipsis), Text(_displayValue(d['groupName'], '-'), style: const TextStyle(fontSize: 11, color: Colors.grey))])),
            SizedBox(width: 96, child: Row(children: [IconButton(tooltip: 'View student', onPressed: () => _showStudentSummary(doc), icon: const Icon(Icons.open_in_new, size: 18)), PopupMenuButton<String>(tooltip: 'Student actions', onSelected: (action) { if (action == 'edit') _showEditStudentDialog(doc); if (action == 'remove') _softDeleteStudent(doc); if (action == 'restore') _restoreStudent(doc); }, itemBuilder: (_) => [const PopupMenuItem(value: 'edit', child: Text('Edit student')), if (d['active'] == false && (widget.isAdmin == true || AppSession.isAdmin)) const PopupMenuItem(value: 'restore', child: Text('Restore student')) else const PopupMenuItem(value: 'remove', child: Text('Remove student'))])])),
          ]))));
        })),
      ]));
    });
  }

  // ============================================================
  // STUDENT CARD
  // ============================================================

  Widget _buildStudentCard(
    QueryDocumentSnapshot<Map<String, dynamic>> student,
    int serialNumber,
  ) {
    final data = student.data();
    final name = _displayValue(data['name'], 'Unknown Student');
    final rollNumber = _displayValue(data['rollNumber'], '-');
    final email = data['email']?.toString().trim() ?? '';
    final batch = _displayValue(
      data['groupName'],
      BatchSession.selectedBatch.trim().isEmpty
          ? '-'
          : BatchSession.selectedBatch.trim(),
    );
    final team = _displayValue(data['teamName'], 'Unassigned');
    final isTeamLeader = data['isTeamLeader'] == true;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _showStudentSummary(student),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 22,
                child: Text(
                  '$serialNumber',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text('Roll No: $rollNumber'),
                    const SizedBox(height: 3),
                    Text(
                      '$batch • $team',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey.shade700,
                      ),
                    ),
                    if (email.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey.shade700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (data['active'] == false)
                const Padding(
                  padding: EdgeInsets.only(left: 8, top: 2),
                  child: Chip(
                    avatar: Icon(Icons.visibility_off_outlined, size: 16),
                    label: Text('Removed'),
                  ),
                ),
              if (isTeamLeader)
                const Padding(
                  padding: EdgeInsets.only(left: 8, top: 2),
                  child: Chip(label: Text('Leader')),
                ),
              PopupMenuButton<String>(
                tooltip: 'Student actions',
                onSelected: (action) {
                  if (action == 'edit') {
                    _showEditStudentDialog(student);
                  } else if (action == 'remove') {
                    _softDeleteStudent(student);
                  } else if (action == 'restore') {
                    _restoreStudent(student);
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem<String>(
                    value: 'edit',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Edit Student'),
                    ),
                  ),
                  if (data['active'] == false &&
                      (widget.isAdmin == true || AppSession.isAdmin))
                    const PopupMenuItem<String>(
                      value: 'restore',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.restore),
                        title: Text('Restore Student'),
                      ),
                    )
                  else
                    const PopupMenuItem<String>(
                      value: 'remove',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.person_remove_outlined),
                        title: Text('Remove Student'),
                      ),
                    ),
                ],
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showEditStudentDialog(
    QueryDocumentSnapshot<Map<String, dynamic>> student,
  ) async {
    final data = student.data();
    final nameController = TextEditingController(
      text: data['name']?.toString() ?? '',
    );
    final emailController = TextEditingController(
      text: data['email']?.toString() ?? '',
    );

    try {
      final batch = data['groupName']?.toString().trim() ??
          BatchSession.selectedBatch.trim();
      final groupId = data['groupId']?.toString().trim() ?? '';
      List<QueryDocumentSnapshot<Map<String, dynamic>>> teams = [];
      if (groupId.isNotEmpty) {
        final snap = await _db
            .collection('teams')
            .where('groupId', isEqualTo: groupId)
            .get();
        teams = snap.docs.toList();
        teams.sort((a, b) =>
            ((a.data()['teamName'] ?? a.data()['name'] ?? '')
                    .toString()
                    .toLowerCase())
                .compareTo((b.data()['teamName'] ?? b.data()['name'] ?? '')
                    .toString()
                    .toLowerCase()));
      }

      String? selectedTeamId = data['teamId']?.toString().trim();
      String? selectedTeamName = data['teamName']?.toString().trim();
      bool isTeamLeader = data['isTeamLeader'] == true;
      bool saving = false;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Edit Student'),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Student Name *',
                        prefixIcon: Icon(Icons.person_outline),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Roll Number / Student ID',
                        prefixIcon: Icon(Icons.badge_outlined),
                        border: OutlineInputBorder(),
                      ),
                      child: Text(data['rollNumber']?.toString() ?? student.id),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: emailController,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email (optional)',
                        prefixIcon: Icon(Icons.email_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Batch',
                        prefixIcon: Icon(Icons.groups_outlined),
                        border: OutlineInputBorder(),
                      ),
                      child: Text(
                        batch.isEmpty ? '-' : batch,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (teams.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: teams.any((t) => t.id == selectedTeamId)
                            ? selectedTeamId
                            : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Team',
                          prefixIcon: Icon(Icons.group_work_outlined),
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('No Team / Unassigned'),
                          ),
                          ...teams.map((team) {
                            final d = team.data();
                            final n = (d['teamName'] ?? d['name'] ?? '')
                                .toString()
                                .trim();
                            return DropdownMenuItem<String>(
                              value: team.id,
                              child: Text(n.isEmpty ? 'Unnamed Team' : n),
                            );
                          }),
                        ],
                        onChanged: saving
                            ? null
                            : (value) {
                                setDialogState(() {
                                  selectedTeamId = value;
                                  if (value == null) {
                                    selectedTeamName = null;
                                    isTeamLeader = false;
                                  } else {
                                    final team = teams.firstWhere((t) => t.id == value);
                                    final d = team.data();
                                    selectedTeamName =
                                        (d['teamName'] ?? d['name'] ?? '').toString().trim();
                                  }
                                });
                              },
                      ),
                      CheckboxListTile(
                        value: isTeamLeader,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Team Leader'),
                        onChanged: saving || selectedTeamId == null
                            ? null
                            : (value) => setDialogState(() => isTeamLeader = value ?? false),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                onPressed: saving
                    ? null
                    : () async {
                        final name = nameController.text.trim();
                        if (name.isEmpty) return;
                        setDialogState(() => saving = true);
                        try {
                          await service.updateStudent(
                            studentId: student.id,
                            name: name,
                            email: emailController.text.trim(),
                            teamId: selectedTeamId,
                            teamName: selectedTeamName,
                            isTeamLeader: selectedTeamId != null && isTeamLeader,
                          );
                          if (!mounted) return;
                          setState(() => _studentsFuture = _loadStudents());
                          Navigator.of(dialogContext).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Student updated successfully.')),
                          );
                        } catch (e) {
                          setDialogState(() => saving = false);
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(content: Text('Unable to update student: $e')),
                          );
                        }
                      },
                icon: saving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_outlined),
                label: Text(saving ? 'Saving...' : 'Save Changes'),
              ),
            ],
          ),
        ),
      );
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      nameController.dispose();
      emailController.dispose();
    }
  }

  Future<void> _showStudentSummary(
    QueryDocumentSnapshot<Map<String, dynamic>> student,
  ) async {
    final data = student.data();
    final name = _displayValue(data['name'], 'Unknown Student');
    final roll = _displayValue(data['rollNumber'], '-');
    final batch = _displayValue(
      data['groupName'],
      BatchSession.selectedBatch.trim().isEmpty
          ? '-'
          : BatchSession.selectedBatch.trim(),
    );
    final team = _displayValue(data['teamName'], 'Unassigned');
    final email = data['email']?.toString().trim() ?? '';

    if (!mounted) return;

    bool openedFullReport = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) {
        return NotificationListener<DraggableScrollableNotification>(
          onNotification: (notification) {
            if (!openedFullReport && notification.extent >= 0.88) {
              openedFullReport = true;

              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!sheetContext.mounted) return;

                Navigator.of(sheetContext).pop();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ReportsScreen(
                      initialStudentId: student.id,
                    ),
                  ),
                );
              });
            }
            return false;
          },
          child: DraggableScrollableSheet(
            initialChildSize: 0.68,
            minChildSize: 0.55,
            maxChildSize: 0.94,
            snap: true,
            snapSizes: const [0.68, 0.94],
            expand: false,
            builder: (sheetScrollContext, scrollController) {
              return SafeArea(
                child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: SingleChildScrollView(
              controller: scrollController,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 28,
                        child: Text(
                          name.isEmpty ? '?' : name[0].toUpperCase(),
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          name,
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _summaryChip('Roll No.', roll, Icons.format_list_numbered),
                      _summaryChip('Batch', batch, Icons.groups),
                      _summaryChip('Team', team, Icons.group_work),
                    ],
                  ),
                  if (email.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _summaryLine(Icons.email_outlined, 'Email', email),
                  ],
                  const SizedBox(height: 22),
                  const Text(
                    'Performance',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  FutureBuilder<_StudentQuickStats>(
                    future: _loadStudentQuickStats(student.id),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Padding(
                          padding: EdgeInsets.all(18),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      final stats = snapshot.data ?? const _StudentQuickStats();
                      return Row(
                        children: [
                          Expanded(
                            child: _statCard(
                              'Attendance',
                              '${stats.attendance.toStringAsFixed(1)}%',
                              Icons.event_available,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _statCard(
                              'Evaluations',
                              '${stats.evaluations}',
                              Icons.fact_check_outlined,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _statCard(
                              'Avg. Score',
                              stats.averageScore.toStringAsFixed(1),
                              Icons.analytics_outlined,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.assessment_outlined),
                      label: const Text('View Full Report'),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ReportsScreen(
                              initialStudentId: student.id,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _summaryChip(String title, String value, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 7),
          Text(
            '$title: $value',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _summaryLine(IconData icon, String title, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            '$title: $value',
            style: const TextStyle(fontSize: 15),
          ),
        ),
      ],
    );
  }

  Widget _statCard(String title, String value, IconData icon) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Icon(icon, size: 25),
            const SizedBox(height: 6),
            Text(
              value,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 3),
            Text(title, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Future<_StudentQuickStats> _loadStudentQuickStats(String studentId) async {
    final attendance = await _db
        .collection('attendance')
        .where('studentId', isEqualTo: studentId)
        .get();

    final evaluations = await _db
        .collection('evaluations')
        .where('studentId', isEqualTo: studentId)
        .get();

    final total = attendance.docs.length;
    final present = attendance.docs
        .where((doc) => doc.data()['present'] == true)
        .length;

    final attendancePercentage =
        total == 0 ? 0.0 : (present / total) * 100.0;

    double totalScore = 0;
    int scoreCount = 0;

    for (final doc in evaluations.docs) {
      final data = doc.data();
      for (final key in [
        'overallPerformance',
        'overall',
        'performance',
      ]) {
        final value = data[key];
        final number = value is num
            ? value.toDouble()
            : double.tryParse(value?.toString() ?? '');

        if (number != null) {
          totalScore += number;
          scoreCount++;
          break;
        }
      }
    }

    return _StudentQuickStats(
      attendance: attendancePercentage,
      evaluations: evaluations.docs.length,
      averageScore: scoreCount == 0 ? 0 : totalScore / scoreCount,
    );
  }


  String _normalizeSearch(String value) {
    return value
        .toLowerCase()
        .trim()
        .replaceAll(RegExp(r'\\s+'), ' ');
  }

  // ============================================================
  // ROLL NUMBER SORT
  // ============================================================

  int _compareRollNumbers(
    String a,
    String b,
  ) {
    final intA = int.tryParse(a);
    final intB = int.tryParse(b);

    // Both numeric
    if (intA != null && intB != null) {
      return intA.compareTo(intB);
    }

    // Numeric comes before non-numeric
    if (intA != null && intB == null) {
      return -1;
    }

    if (intA == null && intB != null) {
      return 1;
    }

    // Normal alphabetical comparison
    return a.compareTo(b);
  }

  // ============================================================
  // DISPLAY VALUE
  // ============================================================

  String _displayValue(
    dynamic value,
    String fallback,
  ) {
    final text =
        value?.toString().trim() ?? '';

    return text.isEmpty
        ? fallback
        : text;
  }
}

class _StudentQuickStats {
  final double attendance;
  final int evaluations;
  final double averageScore;

  const _StudentQuickStats({
    this.attendance = 0,
    this.evaluations = 0,
    this.averageScore = 0,
  });
}
