import '../labflow_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../services/app_session.dart';
import '../services/batch_session.dart';
import '../models/report_evaluation.dart';
import 'report_export_dialog.dart';

class ReportsScreen extends StatefulWidget {
  final String? initialStudentId;

  const ReportsScreen({
    super.key,
    this.initialStudentId,
  });

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _studentStream = _createStudentStream();
  Stream<QuerySnapshot<Map<String, dynamic>>> _createStudentStream() {
    Query<Map<String, dynamic>> query = _db.collection('students');
    final batch = BatchSession.selectedBatch.trim();
    if (AppSession.isTeacher && batch.isNotEmpty) {
      query = query.where('groupName', isEqualTo: batch);
    }
    return query.snapshots();
  }


  // Teacher scope: keep a small set of valid teacher identifiers so
  // older and newer student imports both work.
  final Set<String> _teacherIds = <String>{};
  bool _teacherScopeReady = false;

  String _selectedTeam = 'All Teams';
  String _adminSelectedBatch = '';
  String? _selectedStudentId;

  String _value(dynamic value, [String fallback = '']) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  @override
  void initState() {
    super.initState();
    _selectedStudentId = widget.initialStudentId;
    _loadTeacherScope();
  }

  Future<void> _loadTeacherScope() async {
    if (!AppSession.isTeacher) {
      if (mounted) {
        setState(() => _teacherScopeReady = true);
      }
      return;
    }

    final ids = <String>{AppSession.userId.trim()};
    final loginId = AppSession.userId.trim();

    try {
      // Support both teachers/{teacherId} and auto-ID teacher documents
      // that contain a teacherId field.
      DocumentSnapshot<Map<String, dynamic>> teacherDoc =
          await _db.collection('teachers').doc(loginId).get();

      if (!teacherDoc.exists && loginId.isNotEmpty) {
        final result = await _db
            .collection('teachers')
            .where('teacherId', isEqualTo: loginId)
            .limit(1)
            .get();

        if (result.docs.isNotEmpty) {
          teacherDoc = result.docs.first;
        }
      }

      if (teacherDoc.exists) {
        ids.add(teacherDoc.id);
        final storedId = _value(teacherDoc.data()?['teacherId']);
        if (storedId.isNotEmpty) ids.add(storedId);
      }
    } catch (_) {
      // Keep the login ID as the primary scope if teacher lookup fails.
    }

    if (!mounted) return;

    setState(() {
      _teacherIds
        ..clear()
        ..addAll(ids.where((e) => e.isNotEmpty));
      _teacherScopeReady = true;
    });
  }

  bool _belongsToCurrentTeacher(Map<String, dynamic> data) {
    if (!AppSession.isTeacher) return true;

    final teacherId = _value(data['teacherId']);
    final teacherName = _value(data['teacherName']);

    if (_teacherIds.contains(teacherId)) return true;

    // Compatibility with older student imports that stored only teacherName.
    return AppSession.userName.trim().isNotEmpty &&
        teacherName == AppSession.userName.trim();
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    if (AppSession.isTeacher && !_teacherScopeReady) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Student Reports'),
        ),
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: _selectedStudentId != null
            ? IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                onPressed: () {
                  if (widget.initialStudentId != null) {
                    Navigator.of(context).pop();
                  } else {
                    setState(() {
                      _selectedStudentId = null;
                    });
                  }
                },
              )
            : null,
        title: const Text('Student Reports'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _studentStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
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

          final allStudents = (snapshot.data?.docs ?? []).where((doc) => doc.data()['active'] != false).toList();

          // ADMIN: all students.
          // TEACHER: only students assigned to the logged-in teacher.
          final students = AppSession.isAdmin
              ? allStudents
              : allStudents
                  .where((doc) => _belongsToCurrentTeacher(doc.data()))
                  .toList();

          if (students.isEmpty) {
            final emptyMessage = AppSession.isTeacher
                ? 'No students assigned to you.'
                : 'No students found.';

            return Center(
              child: Text(
                emptyMessage,
                style: const TextStyle(fontSize: 18),
              ),
            );
          }

          // ------------------------------------------------------
          // BATCHES
          // ------------------------------------------------------

          final batches = students
              .map(
                (doc) => _value(
                  doc.data()['groupName'],
                  'Unknown Batch',
                ),
              )
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList()
            ..sort();

          // TEACHER: always use the batch selected on Dashboard.
          // Do not ask the teacher to select a batch again in Reports.
          // ADMIN: keep the existing ability to view all batches or choose one.
          final dashboardBatch = BatchSession.selectedBatch.trim();

          final effectiveBatch = AppSession.isTeacher
              ? dashboardBatch
              : (_adminSelectedBatch.isEmpty
                  ? 'All Batches'
                  : _adminSelectedBatch);

          // ------------------------------------------------------
          // BATCH FILTER
          // ------------------------------------------------------

          final batchStudents =
              effectiveBatch == 'All Batches' || effectiveBatch.isEmpty
                  ? students
                  : students.where((doc) {
                      return _value(
                            doc.data()['groupName'],
                            'Unknown Batch',
                          ) ==
                          effectiveBatch;
                    }).toList();

          // ------------------------------------------------------
          // TEAMS
          // ------------------------------------------------------

          final teams = batchStudents
              .map(
                (doc) => _value(
                  doc.data()['teamName'],
                  'Unassigned Team',
                ),
              )
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList()
            ..sort();

          // ------------------------------------------------------
          // TEAM FILTER
          // ------------------------------------------------------

          final filteredStudents =
              _selectedTeam == 'All Teams'
                  ? batchStudents
                  : batchStudents.where((doc) {
                      return _value(
                            doc.data()['teamName'],
                            'Unassigned Team',
                          ) ==
                          _selectedTeam;
                    }).toList();

          filteredStudents.sort((a, b) {
            final rollA = _value(
              a.data()['rollNumber'],
              a.id,
            );

            final rollB = _value(
              b.data()['rollNumber'],
              b.id,
            );

            return rollA.compareTo(rollB);
          });

          final isMobile = MediaQuery.sizeOf(context).width < 700;

          // ------------------------------------------------------
          // SELECTED STUDENT
          // ------------------------------------------------------
          //
          // When Reports is opened from the Students screen, the exact
          // student document ID is supplied. In that case, open that
          // student directly instead of forcing the mobile report view
          // through the Batch/Team filters again.
          //
          // This is important because the student has already been
          // selected from a valid, teacher-scoped Students list.
          QueryDocumentSnapshot<Map<String, dynamic>>? selectedStudent;

          if (isMobile && widget.initialStudentId != null) {
            for (final student in students) {
              if (student.id == widget.initialStudentId) {
                selectedStudent = student;
                break;
              }
            }

            // Fallback for a teacher-scoped query where the student is
            // present in the current Firestore snapshot but the selected
            // Batch/Team filter would otherwise hide it.
            if (selectedStudent == null) {
              for (final student in allStudents) {
                if (student.id == widget.initialStudentId &&
                    (AppSession.isAdmin ||
                        _belongsToCurrentTeacher(student.data()))) {
                  selectedStudent = student;
                  break;
                }
              }
            }

            final directStudent = selectedStudent;
            if (directStudent != null &&
                _selectedStudentId != directStudent.id) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                if (_selectedStudentId != directStudent.id) {
                  setState(() {
                    _selectedStudentId = directStudent.id;
                  });
                }
              });
            }
          } else {
            final selectedExists = filteredStudents.any(
              (doc) => doc.id == _selectedStudentId,
            );

            if (!selectedExists && _selectedStudentId != null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;

                setState(() {
                  _selectedStudentId = null;
                });
              });
            }

            for (final student in filteredStudents) {
              if (student.id == _selectedStudentId) {
                selectedStudent = student;
                break;
              }
            }
          }

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: !AppSession.isLoggedIn ||
                        (filteredStudents.isEmpty && selectedStudent == null)
                        ? null : () async {
                      final exported = await showDialog<bool>(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) => ReportExportDialog(
                          students: List.of(filteredStudents),
                          selectedStudent: selectedStudent,
                          batch: effectiveBatch,
                          team: _selectedTeam,
                        ),
                      );
                      if (!mounted || exported != true) return;
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        const SnackBar(content: Text('Excel report exported.')),
                      );
                    },
                    icon: const Icon(Icons.download),
                    label: const Text('Export Excel'),
                  ),
                ),
              ),
              // ==================================================
              // FILTERS
              // ==================================================

              if (!(isMobile && selectedStudent != null))
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    20,
                    20,
                    20,
                    12,
                  ),
                  child: Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: 230,
                      child: AppSession.isTeacher
                          ? InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Batch (Dashboard)',
                                border: OutlineInputBorder(),
                              ),
                              child: Text(
                                effectiveBatch.isEmpty
                                    ? 'No batch selected on Dashboard'
                                    : effectiveBatch,
                                overflow: TextOverflow.ellipsis,
                              ),
                            )
                          : DropdownButtonFormField<String>(
                              value: _adminSelectedBatch.isEmpty
                                  ? 'All Batches'
                                  : _adminSelectedBatch,
                              decoration: const InputDecoration(
                                labelText: 'Batch',
                                border: OutlineInputBorder(),
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: 'All Batches',
                                  child: Text('All Batches'),
                                ),
                                ...batches.map(
                                  (batch) => DropdownMenuItem(
                                    value: batch,
                                    child: Text(batch),
                                  ),
                                ),
                              ],
                              onChanged: (value) {
                                if (value == null) return;

                                setState(() {
                                  _adminSelectedBatch =
                                      value == 'All Batches' ? '' : value;
                                  _selectedTeam = 'All Teams';
                                  _selectedStudentId = null;
                                });
                              },
                            ),
                    ),

                    SizedBox(
                      width: 230,
                      child: DropdownButtonFormField<String>(
                        value: teams.contains(_selectedTeam)
                            ? _selectedTeam
                            : 'All Teams',
                        decoration: const InputDecoration(
                          labelText: 'Team',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: 'All Teams',
                            child: Text('All Teams'),
                          ),
                          ...teams.map(
                            (team) => DropdownMenuItem(
                              value: team,
                              child: Text(team),
                            ),
                          ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;

                          setState(() {
                            _selectedTeam = value;
                            _selectedStudentId = null;
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ),

              // ==================================================
              // MAIN AREA
              // ==================================================

              if (isMobile)
                Expanded(
                  child: selectedStudent == null
                      ? Card(
                          margin: const EdgeInsets.fromLTRB(
                            14,
                            0,
                            14,
                            14,
                          ),
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.stretch,
                            children: [
                              const Padding(
                                padding: EdgeInsets.fromLTRB(
                                  20,
                                  18,
                                  20,
                                  12,
                                ),
                                child: Text(
                                  'Students',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const Divider(height: 1),
                              Expanded(
                                child: ListView.builder(
                                  itemCount: filteredStudents.length,
                                  itemBuilder: (context, index) {
                                    final student =
                                        filteredStudents[index];
                                    final data = student.data();

                                    final name = _value(
                                      data['name'],
                                      'Unknown Student',
                                    );
                                    final roll = _value(
                                      data['rollNumber'],
                                      student.id,
                                    );

                                    return ListTile(
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        horizontal: 20,
                                        vertical: 6,
                                      ),
                                      leading: CircleAvatar(
                                        child: Text('${index + 1}'),
                                      ),
                                      title: Text(
                                        name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      subtitle: Text(
                                        'Roll No: $roll',
                                      ),
                                      trailing: const Icon(
                                        Icons.chevron_right,
                                      ),
                                      onTap: () {
                                        setState(() {
                                          _selectedStudentId =
                                              student.id;
                                        });
                                      },
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        )
                      : _StudentReport(
                          key: ValueKey(selectedStudent.id),
                          db: _db,
                          student: selectedStudent,
                          onBack: () {
                            setState(() {
                              _selectedStudentId = null;
                            });
                          },
                        ),
                )
              else
                Expanded(
                  child: Flex(
                    direction: Axis.horizontal,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 330,
                        child: Card(
                          margin: const EdgeInsets.fromLTRB(
                            20,
                            0,
                            10,
                            20,
                          ),
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.all(18),
                                child: Text(
                                  'Students',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const Divider(height: 1),
                              Expanded(
                                child: ListView.builder(
                                  padding: const EdgeInsets.all(10),
                                  itemCount: filteredStudents.length,
                                  itemBuilder: (context, index) {
                                    final student =
                                        filteredStudents[index];
                                    final data = student.data();

                                    final name = _value(
                                      data['name'],
                                      'Unknown Student',
                                    );
                                    final roll = _value(
                                      data['rollNumber'],
                                      student.id,
                                    );
                                    final isSelected =
                                        student.id ==
                                            _selectedStudentId;

                                    return Material(
                                      color: isSelected ? const Color(0xFFEEECFF) : Colors.white,
                                      borderRadius: BorderRadius.circular(9),
                                      child: ListTile(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                                        selected: isSelected,
                                        selectedTileColor:
                                            Theme.of(context)
                                                .colorScheme
                                                .primaryContainer,
                                        leading: CircleAvatar(
                                          backgroundColor: const Color(0xFFEEECFF), child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: const TextStyle(color: LabColors.primary, fontWeight: FontWeight.w700)),
                                        ),
                                        title: Text(
                                          name,
                                          style: const TextStyle(
                                            fontWeight:
                                                FontWeight.bold,
                                          ),
                                        ),
                                        subtitle: Text(
                                          'Roll No: $roll',
                                        ),
                                        onTap: () {
                                          setState(() {
                                            _selectedStudentId =
                                                student.id;
                                          });
                                        },
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: selectedStudent == null
                            ? _emptyReport()
                            : _StudentReport(
                                key: ValueKey(selectedStudent.id),
                                db: _db,
                                student: selectedStudent,
                              ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  // ============================================================
  // EMPTY REPORT
  // ============================================================

  Widget _emptyReport() {
    return Card(
      margin: const EdgeInsets.fromLTRB(
        10,
        0,
        20,
        20,
      ),
      child: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.assessment_outlined,
              size: 70,
            ),
            SizedBox(height: 16),
            Text(
              'Select a student',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 8),
            Text(
              'Choose a student to view the complete performance report.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

// ==================================================================
// STUDENT REPORT
// ==================================================================

class _StudentReport extends StatelessWidget {
  final FirebaseFirestore db;
  final QueryDocumentSnapshot<Map<String, dynamic>> student;
  final VoidCallback? onBack;

  const _StudentReport({
    super.key,
    required this.db,
    required this.student,
    this.onBack,
  });

  String _value(dynamic value, [String fallback = '']) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  @override
  Widget build(BuildContext context) {
    final data = student.data();

    final studentId = student.id;

    final name = _value(
      data['name'],
      'Unknown Student',
    );

    final rollNumber = _value(
      data['rollNumber'],
      studentId,
    );

    final groupName = _value(
      data['groupName'],
      'Unknown Group',
    );

    final teamName = _value(
      data['teamName'],
      'Unassigned Team',
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (onBack != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back),
                label: const Text('Back to Students'),
              ),
            ),
          ),
        Expanded(
          child: Card(
            margin: const EdgeInsets.fromLTRB(
              10,
              0,
              14,
              14,
            ),
            child: Column(
        children: [
          // ========================================================
          // REPORT HEADER
          // ========================================================

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [LabColors.navy, Color(0xFF3C358C)]),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 30, backgroundColor: const Color(0xFFEEECFF),
                  child: Text(
                    name.isNotEmpty
                        ? name[0].toUpperCase()
                        : '?',
                    style: const TextStyle(
                      fontSize: 24, color: LabColors.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          fontSize: 25, color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'Roll No: $rollNumber',
                        style: const TextStyle(
                          fontSize: 15, color: Color(0xFFD6DDF0),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ========================================================
          // SCROLLABLE REPORT
          // ========================================================

          Expanded(
            child: StreamBuilder<
                QuerySnapshot<Map<String, dynamic>>>(
              stream: db
                  .collection('attendance')
                  .where(
                    'studentId',
                    isEqualTo: studentId,
                  )
                  .snapshots(),
              builder: (
                context,
                attendanceSnapshot,
              ) {
                if (attendanceSnapshot.connectionState ==
                    ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(),
                  );
                }

                final attendanceDocs =
                    attendanceSnapshot.data?.docs ?? [];

                return StreamBuilder<
                    QuerySnapshot<Map<String, dynamic>>>(
                  stream: db
                      .collection('evaluations')
                      .where(
                        'studentId',
                        isEqualTo: studentId,
                      )
                      .snapshots(),
                  builder: (
                    context,
                    evaluationSnapshot,
                  ) {
                    if (evaluationSnapshot
                            .connectionState ==
                        ConnectionState.waiting) {
                      return const Center(
                        child: CircularProgressIndicator(),
                      );
                    }

                    final evaluationDocs =
                        evaluationSnapshot.data?.docs ??
                            [];

                    final isMobile = MediaQuery.sizeOf(context).width < 700;

                    return ListView(
                      padding: EdgeInsets.all(isMobile ? 14 : 24),
                      children: [
                        // =================================================
                        // STUDENT INFORMATION
                        // =================================================

                        _ReportScoreChart(records: evaluationDocs.map((doc) => ReportEvaluation.fromMap(doc.data())).toList()),
                        const SizedBox(height: 18),
                        _sectionTitle(
                          context,
                          'Student Details',
                          Icons.person,
                        ),

                        _infoGrid(
                          context,
                          [
                            _InfoItem(
                              'Student',
                              name,
                            ),
                            _InfoItem(
                              'Roll No.',
                              rollNumber,
                            ),
                            _InfoItem(
                              'Batch',
                              groupName,
                            ),
                            _InfoItem(
                              'Team',
                              teamName,
                            ),
                          ],
                        ),

                        const SizedBox(height: 28),

                        // =================================================
                        // ATTENDANCE
                        // =================================================

                        _sectionTitle(
                          context,
                          'Attendance',
                          Icons.event_available,
                        ),

                        _AttendanceSummary(
                          attendanceDocs:
                              attendanceDocs,
                        ),

                        const SizedBox(height: 28),

                        // =================================================
                        // EVALUATION
                        // =================================================

                        _sectionTitle(
                          context,
                          'Lab Evaluation',
                          Icons.fact_check,
                        ),

                        if (evaluationDocs.isEmpty)
                          Card(
                            child: Padding(
                              padding:
                                  const EdgeInsets.all(24),
                              child: Center(
                                child: Text(
                                  'No evaluations recorded yet.',
                                  style:
                                      TextStyle(
                                    color: Colors
                                        .grey[700],
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                            ),
                          )
                        else
                          ...evaluationDocs.map(
                            (doc) => _EvaluationCard(
                              data: doc.data(),
                            ),
                          ),

                        const SizedBox(height: 28),

                        // =================================================
                        // OVERALL SUMMARY
                        // =================================================

                        _sectionTitle(
                          context,
                          'Overall Performance',
                          Icons.analytics,
                        ),

                        _OverallSummary(
                          evaluationDocs:
                              evaluationDocs,
                          attendanceDocs:
                              attendanceDocs,
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  ),
  ],
);
  }

  // ============================================================
  // SECTION TITLE
  // ============================================================

  Widget _sectionTitle(
    BuildContext context,
    String title,
    IconData icon,
  ) {
    return Padding(
      padding: const EdgeInsets.only(
        bottom: 12,
      ),
      child: Row(
        children: [
          Icon(
            icon,
            color: Theme.of(context)
                .colorScheme
                .primary,
          ),
          const SizedBox(width: 10),
          Text(
            title,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // INFO GRID
  // ============================================================

  Widget _infoGrid(
    BuildContext context,
    List<_InfoItem> items,
  ) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: items.map(
        (item) {
          return SizedBox(
            width: MediaQuery.sizeOf(context).width < 700
                ? (MediaQuery.sizeOf(context).width - 72) / 2
                : 230,
            child: Card(
              child: Padding(
                padding:
                    const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      item.value,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight:
                            FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ).toList(),
    );
  }
}

// ==================================================================
// ATTENDANCE SUMMARY
// ==================================================================

class _AttendanceSummary extends StatelessWidget {
  final List<QueryDocumentSnapshot<Map<String, dynamic>>>
      attendanceDocs;

  const _AttendanceSummary({
    required this.attendanceDocs,
  });

  @override
  Widget build(BuildContext context) {
    final total = attendanceDocs.length;

    final present = attendanceDocs.where(
      (doc) {
        return doc.data()['present'] == true;
      },
    ).length;

    final absent = total - present;

    final percentage =
        total == 0 ? 0.0 : (present / total) * 100;

    final isMobile = MediaQuery.sizeOf(context).width < 700;

    final cards = <Widget>[
      _metricCard(
        context,
        'Total Classes',
        '$total',
        Icons.calendar_month,
      ),
      _metricCard(
        context,
        'Present',
        '$present',
        Icons.check_circle,
      ),
      _metricCard(
        context,
        'Absent',
        '$absent',
        Icons.cancel,
      ),
      _metricCard(
        context,
        'Attendance',
        '${percentage.toStringAsFixed(1)}%',
        Icons.percent,
      ),
    ];

    if (isMobile) {
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: cards.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 1.35,
        ),
        itemBuilder: (context, index) => cards[index],
      );
    }

    return Row(
      children: [
        for (int i = 0; i < cards.length; i++) ...[
          Expanded(child: cards[i]),
          if (i != cards.length - 1) const SizedBox(width: 12),
        ],
      ],
    );
  }

  Widget _metricCard(
    BuildContext context,
    String title,
    String value,
    IconData icon,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: 8,
          vertical: 12,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 26),
            const SizedBox(height: 6),
            Text(
              value,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

// ==================================================================
// EVALUATION CARD
// ==================================================================

class _EvaluationCard extends StatelessWidget {
  final Map<String, dynamic> data;
  const _EvaluationCard({required this.data});

  @override
  Widget build(BuildContext context) {
    final evaluation = ReportEvaluation.fromMap(data);
    final total = evaluation.total;
    final max = evaluation.maximum;
    final totalText = total == null ? '—' : formatReportNumber(total);
    final maxText = max == null ? '' : ' / ${formatReportNumber(max)}';
    final remarks = reportText(data['remarks']);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.science),
              const SizedBox(width: 10),
              Expanded(child: Text(evaluation.activityName,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
            ]),
            const SizedBox(height: 8),
            Text('Total: $totalText$maxText', style: const TextStyle(fontWeight: FontWeight.bold)),
            const Divider(height: 24),
            for (final criterion in evaluation.criteria)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(children: [
                  Expanded(child: Text(criterion.name)),
                  Text('${criterion.score == null ? '—' : formatReportNumber(criterion.score!)}'
                    '${criterion.maxMarks == null ? '' : ' / ${formatReportNumber(criterion.maxMarks!)}'}',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                ]),
              ),
            if (remarks.isNotEmpty) Text('Remarks: $remarks'),
          ],
        ),
      ),
    );
  }
}

// ==================================================================
// OVERALL SUMMARY
// ==================================================================

class _OverallSummary extends StatelessWidget {
  final List<QueryDocumentSnapshot<Map<String, dynamic>>>
      evaluationDocs;

  final List<QueryDocumentSnapshot<Map<String, dynamic>>>
      attendanceDocs;

  const _OverallSummary({
    required this.evaluationDocs,
    required this.attendanceDocs,
  });

  @override
  Widget build(BuildContext context) {
    final evaluations = evaluationDocs.map((doc) => ReportEvaluation.fromMap(doc.data())).toList();
    final count = evaluations.length;
    final totalKnown = evaluations.every((e) => e.total != null);
    final maxKnown = evaluations.every((e) => e.maximum != null);
    final totalScore = evaluations.fold<double>(0, (sum, e) => sum + (e.total ?? 0));
    final totalMax = evaluations.fold<double>(0, (sum, e) => sum + (e.maximum ?? 0));
    final scores = <String, double>{};
    final occurrences = <String, int>{};
    final criteria = <String, ReportCriterion>{};
    for (final evaluation in evaluations) {
      for (final criterion in evaluation.criteria) {
        if (criterion.score == null) continue;
        final key = criterion.columnKey;
        criteria[key] = criterion;
        scores.update(key, (v) => v + criterion.score!, ifAbsent: () => criterion.score!);
        occurrences.update(key, (v) => v + 1, ifAbsent: () => 1);
      }
    }

    final attendanceTotal =
        attendanceDocs.length;

    final attendancePresent =
        attendanceDocs.where(
      (doc) {
        return doc.data()['present'] == true;
      },
    ).length;

    final double attendancePercentage =
        attendanceTotal == 0
            ? 0.0
            : (attendancePresent / attendanceTotal) * 100.0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final metrics = <Widget>[
                  _summaryMetric(
                    'Evaluated Labs',
                    '$count',
                  ),
                  _summaryMetric(
                    'Attendance',
                    '${attendancePercentage.toStringAsFixed(1)}%',
                  ),
                  _summaryMetric(
                    'Total Score',
                    totalKnown ? '${_format(totalScore)}${maxKnown ? ' / ${_format(totalMax)}' : ''}' : '—',
                  ),
                ];

                if (constraints.maxWidth < 420) {
                  return Wrap(
                    alignment: WrapAlignment.spaceAround,
                    runSpacing: 14,
                    children: metrics
                        .map(
                          (metric) => SizedBox(
                            width: (constraints.maxWidth - 20) / 3,
                            child: metric,
                          ),
                        )
                        .toList(),
                  );
                }

                return Row(
                  children: metrics
                      .map(
                        (metric) => Expanded(child: metric),
                      )
                      .toList(),
                );
              },
            ),

            const Divider(height: 35),

            for (final entry in criteria.entries)
              _averageRow('Average ${entry.value.label}', scores[entry.key]! / occurrences[entry.key]!),
          ],
        ),
      ),
    );
  }

  Widget _summaryMetric(
    String title,
    String value,
  ) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 5),
        Text(title),
      ],
    );
  }

  Widget _averageRow(
    String title,
    double value,
  ) {
    return Padding(
      padding:
          const EdgeInsets.symmetric(
        vertical: 8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(title),
          ),
          Text(
            _format(value),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  String _format(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }

    return value.toStringAsFixed(1);
  }
}

// ==================================================================
// SMALL MODEL
// ==================================================================

class _InfoItem {
  final String title;
  final String value;

  const _InfoItem(
    this.title,
    this.value,
  );
}


class _ReportScoreChart extends StatelessWidget {
  const _ReportScoreChart({required this.records});
  final List<ReportEvaluation> records;
  @override
  Widget build(BuildContext context) {
    final available = records.where((e) => e.total != null && e.maximum != null && e.maximum! > 0 && e.total! >= 0 && e.total! <= e.maximum!).toList();
    available.sort((a,b) => a.activityName.toLowerCase().compareTo(b.activityName.toLowerCase()));
    return Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Recorded performance', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      const SizedBox(height: 4), const Text('Percentage of maximum marks for each saved evaluation', style: TextStyle(color: LabColors.muted, fontSize: 12)), const SizedBox(height: 14),
      if (available.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('No evaluations with valid totals and maximum marks yet.', style: TextStyle(color: LabColors.muted))),
      for (final record in available) Padding(padding: const EdgeInsets.only(bottom: 13), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text(record.activityName, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))), Text('${(record.total! / record.maximum! * 100).toStringAsFixed(1)}%', style: const TextStyle(color: LabColors.primary, fontWeight: FontWeight.w700))]),
        const SizedBox(height: 7), ClipRRect(borderRadius: BorderRadius.circular(5), child: TweenAnimationBuilder<double>(tween: Tween(begin: 0.0, end: record.total! / record.maximum!), duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 300), builder: (_, value, __) => LinearProgressIndicator(value: value, minHeight: 9, color: LabColors.primary, backgroundColor: const Color(0xFFE8EAF5)))),
      ])),
    ])));
  }
}
