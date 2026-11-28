import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../services/app_session.dart';
import '../services/batch_session.dart';

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  DateTime _selectedDate = DateTime.now();

  // Attendance must always be opened for one batch at a time.
  // We never default to "All Groups", because that would show students
  // from multiple batches together.
  // Batch is controlled by Dashboard/BatchSession.
  // Attendance never asks the teacher to select a batch again.
  String _selectedGroup = '';
  String _selectedTeam = 'All Teams';

  // student document id -> present/absent
  final Map<String, bool> _attendance = {};

  bool _saving = false;

  // Keeps the attendance list at the same scroll position when
  // a Present/Absent switch is changed.
  final ScrollController _scrollController = ScrollController();

  // Prevent the attendance loader from running after every rebuild.
  String _lastLoadedKey = '';

  String get _dateKey {
    final y = _selectedDate.year.toString().padLeft(4, '0');
    final m = _selectedDate.month.toString().padLeft(2, '0');
    final d = _selectedDate.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _value(dynamic value, [String fallback = '']) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  String _attendanceDocId(String studentId) {
    return '${_dateKey}_$studentId';
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );

    if (picked == null) return;

    setState(() {
      _selectedDate = picked;
      _attendance.clear();
    });
  }

  Future<void> _loadSavedAttendance(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> students,
  ) async {
    if (students.isEmpty) return;

    final ids = students.map((doc) => doc.id).toList();

    // Firestore whereIn supports a limited number of values.
    // We therefore read the attendance documents in chunks.
    final Map<String, bool> saved = {};

    for (int i = 0; i < ids.length; i += 30) {
      final end = (i + 30 < ids.length) ? i + 30 : ids.length;
      final chunk = ids.sublist(i, end);

      final result = await _db
          .collection('attendance')
          .where('dateKey', isEqualTo: _dateKey)
          .where('studentId', whereIn: chunk)
          .get();

      for (final doc in result.docs) {
        final data = doc.data();
        final studentId = _value(data['studentId']);

        if (studentId.isNotEmpty) {
          saved[studentId] = data['present'] == true;
        }
      }
    }

    if (!mounted) return;

    bool changed = false;

    for (final student in students) {
      final studentId = student.id;

      final newValue = saved.containsKey(studentId)
          ? saved[studentId]!
          : (_attendance[studentId] ?? false);

      if (_attendance[studentId] != newValue) {
        changed = true;
      }

      _attendance[studentId] = newValue;
    }

    if (changed && mounted) {
      setState(() {});
    }
  }

  Future<void> _saveAttendance(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> students,
  ) async {
    if (students.isEmpty) return;

    setState(() {
      _saving = true;
    });

    try {
      // Firestore batch limit is 500 writes.
      // Save in chunks so large groups also work.
      for (int start = 0; start < students.length; start += 450) {
        final end =
            (start + 450 < students.length) ? start + 450 : students.length;

        final batch = _db.batch();

        for (final student in students.sublist(start, end)) {
          final data = student.data();
          final studentId = student.id;

          final ref = _db
              .collection('attendance')
              .doc(_attendanceDocId(studentId));

          batch.set(
            ref,
            {
              'attendanceId': ref.id,
              'dateKey': _dateKey,
              'date': Timestamp.fromDate(
                DateTime(
                  _selectedDate.year,
                  _selectedDate.month,
                  _selectedDate.day,
                ),
              ),
              'studentId': studentId,
              'rollNumber': _value(
                data['rollNumber'],
                studentId,
              ),
              'studentName': _value(
                data['name'],
                'Unknown',
              ),
              'teacherId': _value(data['teacherId']),
              'teacherName': _value(data['teacherName']),
              'groupId': _value(data['groupId']),
              'groupName': _value(
                data['groupName'],
                'Unknown Group',
              ),
              'teamId': _value(data['teamId']),
              'teamName': _value(
                data['teamName'],
                'Unassigned Team',
              ),
              'present': _attendance[studentId] == true,
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        }

        await batch.commit();
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Attendance saved successfully.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to save attendance: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();

    // Dashboard is the single source of truth for the batch.
    _selectedGroup = BatchSession.selectedBatch.trim();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  // ----------------------------------------------------------
  // ACCESS CONTROL
  // ----------------------------------------------------------
  // Read the logged-in session directly. This avoids passing a nullable
  // isAdmin value from main.dart and therefore prevents the
  // "Null is not a subtype of bool" runtime error.

  bool get _isAdmin => AppSession.isAdmin == true;
  String get _currentTeacherId => AppSession.userId.trim();
  String get _currentTeacherName => AppSession.userName.trim();

  bool _belongsToCurrentUser(
    QueryDocumentSnapshot<Map<String, dynamic>> student,
  ) {
    if (_isAdmin) return true;

    final loggedInTeacherId = _currentTeacherId;
    final loggedInTeacherName = _currentTeacherName;

    // Fail closed: a teacher without a valid identity sees no students.
    if (loggedInTeacherId.isEmpty && loggedInTeacherName.isEmpty) {
      return false;
    }

    final data = student.data();
    final studentTeacherId = _value(data['teacherId']);
    final studentTeacherName = _value(data['teacherName']);

    // Primary: teacher ID.
    if (loggedInTeacherId.isNotEmpty &&
        studentTeacherId.isNotEmpty &&
        studentTeacherId == loggedInTeacherId) {
      return true;
    }

    // Compatibility for older student records.
    if (loggedInTeacherName.isNotEmpty &&
        studentTeacherName.isNotEmpty &&
        studentTeacherName.toLowerCase() ==
            loggedInTeacherName.toLowerCase()) {
      return true;
    }

    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Attendance'),
        actions: [
          IconButton(
            tooltip: 'Select date',
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_month),
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _db.collection('students').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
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

          final allStudents = snapshot.data?.docs ?? [];

          // IMPORTANT:
          // Firestore stream is still global, but the UI list is
          // strictly scoped to the logged-in teacher unless this
          // is the admin session.
          final scopedStudents = allStudents
              .where(_belongsToCurrentUser)
              .toList();

          if (scopedStudents.isEmpty) {
            return Center(
              child: Text(
                _isAdmin
                    ? 'No students found in Firestore.'
                    : 'No students assigned to this teacher.',
                style: const TextStyle(fontSize: 17),
              ),
            );
          }

          // ----------------------------------------------------------
          // DASHBOARD BATCH
          // ----------------------------------------------------------
          // Dashboard/BatchSession is the single source of truth.
          // If Dashboard has no selected batch, do not show students.
          final dashboardBatch = BatchSession.selectedBatch.trim();

          if (_selectedGroup != dashboardBatch) {
            _selectedGroup = dashboardBatch;
          }

          final visibleGroupStudents = _selectedGroup.isEmpty
              ? <QueryDocumentSnapshot<Map<String, dynamic>>>[]
              : scopedStudents.where((doc) {
                  return _value(
                        doc.data()['groupName'],
                        'Unknown Group',
                      ) ==
                      _selectedGroup;
                }).toList();

          final teams = visibleGroupStudents
              .map(
                (doc) => _value(
                  doc.data()['teamName'],
                  'Unassigned Team',
                ),
              )
              .where((name) => name.isNotEmpty)
              .toSet()
              .toList()
            ..sort();

          // If current team is not available after changing group,
          // reset it.
          if (_selectedTeam != 'All Teams' &&
              !teams.contains(_selectedTeam)) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              setState(() {
                _selectedTeam = 'All Teams';
              });
            });
          }

          final filteredStudents = visibleGroupStudents.where((doc) {
            if (_selectedTeam == 'All Teams') return true;

            return _value(
                  doc.data()['teamName'],
                  'Unassigned Team',
                ) ==
                _selectedTeam;
          }).toList();

          filteredStudents.sort((a, b) {
            final rollA = _value(a.data()['rollNumber'], a.id);
            final rollB = _value(b.data()['rollNumber'], b.id);
            return rollA.compareTo(rollB);
          });

          // Load saved attendance only when the selected date/filter
          // changes. The old implementation called this after EVERY
          // rebuild; _loadSavedAttendance() calls setState(), which
          // caused an endless rebuild/reload loop.
          final loadKey =
              '$_dateKey|$_selectedGroup|$_selectedTeam|'
              '${filteredStudents.map((e) => e.id).join(',')}';

          if (_lastLoadedKey != loadKey) {
            _lastLoadedKey = loadKey;

            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                _loadSavedAttendance(filteredStudents);
              }
            });
          }

          final presentCount = filteredStudents.where((doc) {
            return _attendance[doc.id] == true;
          }).length;

          final absentCount =
              filteredStudents.length - presentCount;

          final isMobile = MediaQuery.sizeOf(context).width < 700;

          return Column(
            children: [
              // ------------------------------------------------------
              // DATE + FILTERS
              // ------------------------------------------------------

              Padding(
                padding: const EdgeInsets.fromLTRB(
                  20,
                  20,
                  20,
                  10,
                ),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today),
                      label: Text(
                        _dateKey,
                      ),
                    ),

                    SizedBox(
                      width: 220,
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Batch (Dashboard)',
                          border: OutlineInputBorder(),
                        ),
                        child: Text(
                          _selectedGroup.isEmpty
                              ? 'No batch selected on Dashboard'
                              : _selectedGroup,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),

                    SizedBox(
                      width: 220,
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
                            _attendance.clear();
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ),

              // ------------------------------------------------------
              // SUMMARY
              // ------------------------------------------------------

              Padding(
                padding: EdgeInsets.fromLTRB(
                  isMobile ? 12 : 20,
                  5,
                  isMobile ? 12 : 20,
                  10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _summaryCard(
                        'Students',
                        '${filteredStudents.length}',
                        Icons.people,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _summaryCard(
                        'Present',
                        '$presentCount',
                        Icons.check_circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _summaryCard(
                        'Absent',
                        '$absentCount',
                        Icons.cancel,
                      ),
                    ),
                  ],
                ),
              ),

              // ------------------------------------------------------
              // ACTIONS
              // ------------------------------------------------------

              Padding(
                padding: const EdgeInsets.fromLTRB(
                  20,
                  0,
                  20,
                  10,
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.start,
                  children: [
                    OutlinedButton.icon(
                      onPressed: filteredStudents.isEmpty
                          ? null
                          : () {
                              setState(() {
                                for (final student
                                    in filteredStudents) {
                                  _attendance[student.id] = true;
                                }
                              });
                            },
                      icon: const Icon(Icons.done_all),
                      label: const Text('Mark All Present'),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: filteredStudents.isEmpty
                          ? null
                          : () {
                              setState(() {
                                for (final student
                                    in filteredStudents) {
                                  _attendance[student.id] = false;
                                }
                              });
                            },
                      icon: const Icon(Icons.clear_all),
                      label: const Text('Mark All Absent'),
                    ),
                    FilledButton.icon(
                      onPressed: filteredStudents.isEmpty || _saving
                          ? null
                          : () => _saveAttendance(
                                filteredStudents,
                              ),
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(Icons.save),
                      label: Text(
                        _saving
                            ? 'Saving...'
                            : 'Save Attendance',
                      ),
                    ),
                  ],
                ),
              ),

              const Divider(height: 1),

              // ------------------------------------------------------
              // STUDENTS
              // ------------------------------------------------------

              Expanded(
                child: filteredStudents.isEmpty
                    ? const Center(
                        child: Text(
                          'No students in this selection.',
                          style: TextStyle(fontSize: 17),
                        ),
                      )
                    : ListView.builder(
                        key: const PageStorageKey<String>(
                          'attendance_student_list',
                        ),
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(
                          20,
                          10,
                          20,
                          30,
                        ),
                        itemCount: filteredStudents.length,
                        itemBuilder: (context, index) {
                          final student =
                              filteredStudents[index];

                          final data = student.data();

                          final studentId = student.id;

                          final name = _value(
                            data['name'],
                            'Unknown Student',
                          );

                          final roll = _value(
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

                          final present =
                              _attendance[studentId] == true;

                          return Card(
                            margin: const EdgeInsets.only(
                              bottom: 10,
                            ),
                            child: ListTile(
                              contentPadding:
                                  const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 6,
                              ),
                              leading: CircleAvatar(
                                child: Text(
                                  '${index + 1}',
                                ),
                              ),
                              title: Text(
                                name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                '$roll  •  $groupName  •  $teamName',
                              ),
                              trailing: Switch(
                                value: present,
                                onChanged: (value) {
                                  setState(() {
                                    _attendance[studentId] =
                                        value;
                                  });
                                },
                              ),
                              onTap: () {
                                setState(() {
                                  _attendance[studentId] =
                                      !present;
                                });
                              },
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _summaryCard(
    String title,
    String value,
    IconData icon,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 135;

        return Card(
          child: Padding(
            padding: EdgeInsets.all(compact ? 8 : 14),
            child: compact
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: 22),
                      const SizedBox(height: 4),
                      Text(
                        value,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  )
                : Row(
                    children: [
                      CircleAvatar(
                        child: Icon(icon),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            value,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(title),
                        ],
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}
