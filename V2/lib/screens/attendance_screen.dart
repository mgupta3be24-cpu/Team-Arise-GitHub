import '../labflow_ui.dart';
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
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _studentStream = _createStudentStream();
  Stream<QuerySnapshot<Map<String, dynamic>>> _createStudentStream() {
    Query<Map<String, dynamic>> query = _db.collection('students');
    final batch = BatchSession.selectedBatch.trim();
    if (AppSession.isTeacher && batch.isNotEmpty) {
      query = query.where('groupName', isEqualTo: batch);
    }
    return query.snapshots();
  }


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
  bool _loadingAttendance = false;
  String? _attendanceLoadError;
  String _search = '';
  final TextEditingController _searchController = TextEditingController();
  String _statusFilter = 'All';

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

    if (picked == null || !mounted || _saving) return;

    setState(() {
      _selectedDate = picked;
      _attendance.clear();
    });
  }

  Future<void> _loadSavedAttendance(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> students,
  ) async {
    if (students.isEmpty) { if (mounted) setState(() => _loadingAttendance = false); return; }

    final date = _dateKey;
    final loadKey = _lastLoadedKey;
    final ids = students.map((doc) => doc.id).toList();

    // Firestore whereIn supports a limited number of values.
    // We therefore read the attendance documents in chunks.
    final Map<String, bool> saved = {};
    try {

    for (int i = 0; i < ids.length; i += 30) {
      final end = (i + 30 < ids.length) ? i + 30 : ids.length;
      final chunk = ids.sublist(i, end);

      final result = await _db
          .collection('attendance')
          .where('dateKey', isEqualTo: date)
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

    if (!mounted || _dateKey != date || _lastLoadedKey != loadKey) return;


    for (final student in students) {
      final studentId = student.id;

      final newValue = saved.containsKey(studentId)
          ? saved[studentId]!
          : (_attendance[studentId] ?? false);


      _attendance[studentId] = newValue;
    }

    if (mounted) setState(() { _loadingAttendance = false; _attendanceLoadError = null; });
    } catch (e) {
      if (mounted && _lastLoadedKey == loadKey && _dateKey == date) {
        setState(() { _loadingAttendance = false; _attendanceLoadError = e.toString(); });
      }
    }
  }

  Future<void> _saveAttendance(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> students,
  ) async {
    if (students.isEmpty || _loadingAttendance || _saving || _attendanceLoadError != null) return;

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
    _searchController.dispose();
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
            onPressed: _saving ? null : _pickDate,
            icon: const Icon(Icons.calendar_month),
          ),
        ],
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

          final allStudents = snapshot.data?.docs ?? [];

          // IMPORTANT:
          // Firestore stream is still global, but the UI list is
          // strictly scoped to the logged-in teacher unless this
          // is the admin session.
          final scopedStudents = allStudents
              .where((doc) => doc.data()['active'] != false && _belongsToCurrentUser(doc))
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
            _loadingAttendance = true;
            _attendanceLoadError = null;

            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _lastLoadedKey == loadKey) {
                _loadSavedAttendance(filteredStudents);
              }
            });
          }

          final presentCount = filteredStudents.where((doc) {
            return _attendance[doc.id] == true;
          }).length;

          final absentCount =
              filteredStudents.length - presentCount;

          final canEdit = !_saving && !_loadingAttendance && _attendanceLoadError == null;
          final fraction = filteredStudents.isEmpty ? 0.0 : presentCount / filteredStudents.length;
          final displayed = filteredStudents.where((student) {
            final d = student.data();
            final matches = '${_value(d['name'])} ${_value(d['rollNumber'], student.id)} ${_value(d['teamName'])}'.toLowerCase().contains(_search);
            final present = _attendance[student.id] == true;
            return matches && (_statusFilter == 'All' || (_statusFilter == 'Present' ? present : !present));
          }).toList();
          return LayoutBuilder(builder: (context, size) {
            final wide = size.maxWidth >= 800;
            final toolbar = Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
              OutlinedButton.icon(onPressed: _saving ? null : _pickDate, icon: const Icon(Icons.calendar_today_outlined, size: 18), label: Text(_dateKey)),
              SizedBox(width: 180, child: DropdownButtonFormField<String>(
                value: teams.contains(_selectedTeam) ? _selectedTeam : 'All Teams',
                isExpanded: true, decoration: const InputDecoration(labelText: 'Team'),
                items: [const DropdownMenuItem(value: 'All Teams', child: Text('All Teams')), ...teams.map((team) => DropdownMenuItem(value: team, child: Text(team, overflow: TextOverflow.ellipsis)))],
                onChanged: _saving ? null : (value) { if (value != null) setState(() { _selectedTeam = value; _attendance.clear(); }); },
              )),
            ]);
            final stats = Wrap(spacing: 10, runSpacing: 10, children: [
              for (final stat in [
                LabStat(label: 'Students', value: '${filteredStudents.length}', icon: Icons.groups_outlined),
                LabStat(label: 'Present', value: (_loadingAttendance || _attendanceLoadError != null) ? '—' : '$presentCount', icon: Icons.check_circle_outline, color: LabColors.green),
                LabStat(label: 'Absent', value: (_loadingAttendance || _attendanceLoadError != null) ? '—' : '$absentCount', icon: Icons.cancel_outlined, color: const Color(0xFFB42318)),
              ]) SizedBox(width: wide ? (size.maxWidth - 48 - 20) / 3 : (size.maxWidth - 32 - 10) / 2, child: stat),
            ]);
            final progress = Card(child: Padding(padding: const EdgeInsets.all(15), child: Row(children: [
              SizedBox(width: 48, height: 48, child: TweenAnimationBuilder<double>(tween: Tween(end: _loadingAttendance ? 0.0 : fraction), duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 240), builder: (_, value, __) => CircularProgressIndicator(value: value, strokeWidth: 5, backgroundColor: const Color(0xFFE7EBF3), color: LabColors.green))),
              const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_loadingAttendance ? 'Loading attendance…' : _attendanceLoadError != null ? 'Attendance unavailable' : '${(fraction * 100).round()}% present', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
                Text('Current register • ${filteredStudents.length} students', style: const TextStyle(color: LabColors.muted, fontSize: 12)),
              ])),
              if (wide) const Text('Save to commit changes', style: TextStyle(color: LabColors.muted, fontSize: 12)),
            ])));
            final register = Card(clipBehavior: Clip.antiAlias, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(padding: const EdgeInsets.all(14), child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                SizedBox(width: wide ? 260 : 210, child: TextField(controller: _searchController, decoration: const InputDecoration(hintText: 'Search name, roll or team', prefixIcon: Icon(Icons.search, size: 18)), onChanged: (value) => setState(() => _search = value.trim().toLowerCase()))),
                for (final filter in ['All', 'Present', 'Absent']) ChoiceChip(label: Text(filter), selected: _statusFilter == filter, onSelected: (_) => setState(() => _statusFilter = filter)),
                Text('${displayed.length} shown', style: const TextStyle(color: LabColors.muted, fontSize: 12)),
              ])),
              Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 10), child: Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(onPressed: !canEdit || filteredStudents.isEmpty ? null : () => setState(() { for (final s in filteredStudents) { _attendance[s.id] = true; } }), icon: const Icon(Icons.done_all, size: 18), label: const Text('Mark all present')),
                OutlinedButton.icon(onPressed: !canEdit || filteredStudents.isEmpty ? null : () => setState(() { for (final s in filteredStudents) { _attendance[s.id] = false; } }), icon: const Icon(Icons.clear_all, size: 18), label: const Text('Mark all absent')),
                const Text('Bulk actions and Save apply to the selected team, not just search results.', style: TextStyle(fontSize: 11, color: LabColors.muted)),
              ])),
              if (_loadingAttendance) const LinearProgressIndicator(minHeight: 2),
              if (_attendanceLoadError != null) Padding(padding: const EdgeInsets.all(10), child: Row(children: [const Expanded(child: Text('Could not load saved attendance. Retry before editing.')), TextButton(onPressed: () => setState(() => _lastLoadedKey = ''), child: const Text('Retry'))])),
              Container(color: const Color(0xFFF1F4FA), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), child: Row(children: [
                Expanded(flex: 3, child: _header('STUDENT')), if (wide) Expanded(flex: 2, child: _header('ROLL NUMBER')), if (wide) Expanded(flex: 2, child: _header('TEAM')), SizedBox(width: 160, child: _header('ATTENDANCE')),
              ])),
              if (displayed.isEmpty) const Padding(padding: EdgeInsets.all(28), child: Center(child: Text('No students match these filters.'))),
            ]));
            Widget studentRow(int index) {
              final student = displayed[index];
                final data = student.data(); final name = _value(data['name'], 'Unknown Student');
                final roll = _value(data['rollNumber'], student.id); final team = _value(data['teamName'], 'Unassigned');
                final present = _attendance[student.id] == true;
                return Material(color: Colors.white, child: Column(children: [Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9), child: Row(children: [
                  Expanded(flex: 3, child: Row(children: [if (wide) ...[CircleAvatar(radius: 17, backgroundColor: const Color(0xFFEEECFF), child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: const TextStyle(color: LabColors.primary, fontWeight: FontWeight.w700))), const SizedBox(width: 10)], Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)), if (!wide) Text('$roll • $team', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: LabColors.muted))]))])),
                  if (wide) Expanded(flex: 2, child: Text(roll, overflow: TextOverflow.ellipsis)), if (wide) Expanded(flex: 2, child: Text(team, overflow: TextOverflow.ellipsis)),
                  SizedBox(width: 160, child: Align(alignment: Alignment.centerLeft, child: LabStatusChoice(present: present, onChanged: canEdit ? (value) => setState(() => _attendance[student.id] = value) : null))),
                 ])), const Divider()]));
            }
            return Column(children: [Expanded(child: ListView.builder(controller: _scrollController, padding: EdgeInsets.all(wide ? 24 : 12), itemCount: 1 + displayed.length, itemBuilder: (context, index) {
              if (index > 0) return studentRow(index - 1);
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                LabSectionHeading(title: 'Attendance register', subtitle: 'Batch ${_selectedGroup.isEmpty ? 'not selected' : _selectedGroup} • Record daily attendance'),
                const SizedBox(height: 16), toolbar, const SizedBox(height: 12), stats, const SizedBox(height: 10), progress, const SizedBox(height: 14), register,
              ]);
            })),
              Container(decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: LabColors.border))), padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10), child: SafeArea(top: false, child: Row(children: [
                Expanded(child: Text('${filteredStudents.length} students • $_dateKey', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: LabColors.muted, fontSize: 12))),
                FilledButton.icon(onPressed: !canEdit || filteredStudents.isEmpty ? null : () => _saveAttendance(filteredStudents), icon: const Icon(Icons.save_outlined, size: 18), label: Text(_saving ? 'Saving…' : 'Save attendance')),
              ]))),
            ]);
          });
        },
      ),
    );
  }
  Widget _header(String text) => Text(text, style: const TextStyle(fontSize: 11, color: LabColors.muted, fontWeight: FontWeight.w700, letterSpacing: .3));
}
