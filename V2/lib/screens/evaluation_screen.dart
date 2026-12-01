import 'dart:async';
import '../services/marks_lock.dart';
import '../labflow_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/app_session.dart';
import '../services/batch_session.dart';

class EvaluationScreen extends StatefulWidget {
  const EvaluationScreen({super.key});

  @override
  State<EvaluationScreen> createState() => _EvaluationScreenState();
}

class _EvaluationCriterion {
  final String id;
  String name;
  int maxMarks;
  int score;

  _EvaluationCriterion({
    required this.id,
    required this.name,
    required this.maxMarks,
    this.score = 0,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'maxMarks': maxMarks,
      };

  _EvaluationCriterion copy() => _EvaluationCriterion(
        id: id,
        name: name,
        maxMarks: maxMarks,
        score: score,
      );
}

class _EvaluationScreenState extends State<EvaluationScreen> {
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


  String _selectedGroup = 'All Groups';
  String _selectedTeam = 'All Teams';
  String _selectedStudentId = '';
  String _selectedActivityId = '';

  final TextEditingController _remarksController = TextEditingController();

  bool _loadingEvaluation = false;
  bool _saving = false;
  bool _legacyLocked = false;
  bool _batchLocked = true; // fail closed until the lock document is read
  bool _activityLocked = true;
  bool get _locked => _legacyLocked || _batchLocked || _activityLocked;
  bool _savedEvaluationExists = false;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _lockSubscription;
  bool _teacherScopeReady = false;
  String _lastLoadKey = '';
  String _search = '';
  String? _evaluationError;
  late final _activityStream = _buildLabActivitiesStream();
  final Set<String> _teacherIds = <String>{};

  List<_EvaluationCriterion> _criteria = [];

  static const List<Map<String, dynamic>> _defaultCriteria = [
    {
      'id': 'technicalSkills',
      'name': 'Technical Skills',
      'maxMarks': 10,
    },
    {
      'id': 'teamwork',
      'name': 'Teamwork',
      'maxMarks': 10,
    },
    {
      'id': 'documentation',
      'name': 'Documentation',
      'maxMarks': 10,
    },
    {
      'id': 'overallPerformance',
      'name': 'Overall Performance',
      'maxMarks': 10,
    },
  ];

  @override
  void initState() {
    super.initState();
    _selectedGroup = BatchSession.selectedBatch.trim().isEmpty
        ? 'All Groups'
        : BatchSession.selectedBatch.trim();
    if (AppSession.isTeacher) {
      _loadTeacherScope();
      _lockSubscription = batchMarksLockRef(_db, AppSession.userId.trim(), BatchSession.selectedBatch.trim()).snapshots(includeMetadataChanges: true).listen((snapshot) {
        if (!mounted) return;
        final locked = snapshot.metadata.isFromCache || snapshot.data()?['locked'] == true;
        if (_batchLocked != locked) setState(() { _batchLocked = locked; _lastLoadKey = ''; });
      }, onError: (Object error) { if (mounted) setState(() => _batchLocked = true); });
    }
  }

  @override
  void dispose() {
    _lockSubscription?.cancel();
    _remarksController.dispose();
    super.dispose();
  }

  String _value(dynamic value, [String fallback = '']) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  int _number(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  String _displayActivity(Map<String, dynamic> data, String fallback) {
    return _value(
      data['title'] ??
          data['activityName'] ??
          data['name'] ??
          data['labName'] ??
          data['labNumber'],
      fallback,
    );
  }

  List<_EvaluationCriterion> _defaultCriterionList() {
    return _defaultCriteria
        .map(
          (item) => _EvaluationCriterion(
            id: item['id'] as String,
            name: item['name'] as String,
            maxMarks: item['maxMarks'] as int,
          ),
        )
        .toList();
  }

  List<_EvaluationCriterion> _criteriaFromActivity(
    Map<String, dynamic> activityData,
  ) {
    final raw = activityData['evaluationCriteria'];

    if (raw is List && raw.isNotEmpty) {
      final result = <_EvaluationCriterion>[];
      for (var i = 0; i < raw.length; i++) {
        final item = raw[i];
        if (item is! Map) continue;

        final name = _value(item['name'] ?? item['title']);
        if (name.isEmpty) continue;

        final id = _value(item['id']).isEmpty
            ? 'criterion_${i + 1}'
            : _value(item['id']);
        final maxMarks = _number(item['maxMarks']);

        if (maxMarks > 0) {
          result.add(
            _EvaluationCriterion(
              id: id,
              name: name,
              maxMarks: maxMarks,
            ),
          );
        }
      }

      if (result.isNotEmpty) return result;
    }

    return _defaultCriterionList();
  }

  List<_EvaluationCriterion> _criteriaFromEvaluation(
    Map<String, dynamic> data,
    Map<String, dynamic> activityData,
  ) {
    // A saved rubric is a snapshot: later changes to an activity must not
    // change the displayed marks of an already finalized evaluation.
    final savedCriteria = data['criteria'];
    final useSavedRubric = _locked || data['locked'] == true || data['unlockedAt'] != null;
    final criteria = useSavedRubric
        ? (savedCriteria is List && savedCriteria.isNotEmpty
            ? _criteriaFromActivity({'evaluationCriteria': savedCriteria})
            : _defaultCriterionList())
        : _criteriaFromActivity(activityData);
    final rawScores = data['criteriaScores'];
    final scores = <String, int>{};

    if (rawScores is Map) {
      rawScores.forEach((key, value) {
        scores[key.toString()] = _number(value);
      });
    }

    for (final criterion in criteria) {
      if (scores.containsKey(criterion.id)) {
        criterion.score = scores[criterion.id]!
            .clamp(0, criterion.maxMarks)
            .toInt();
      } else {
        criterion.score = _legacyScoreForCriterion(
          criterion.id,
          data,
        ).clamp(0, criterion.maxMarks).toInt();
      }
    }

    return criteria;
  }

  int _legacyScoreForCriterion(
    String id,
    Map<String, dynamic> data,
  ) {
    switch (id) {
      case 'technicalSkills':
        return _number(data['technicalSkills']);
      case 'teamwork':
        return _number(data['teamwork']);
      case 'documentation':
        return _number(data['documentation']);
      case 'overallPerformance':
        return _number(data['overallPerformance']);
      default:
        return 0;
    }
  }

  Future<void> _loadTeacherScope() async {
    if (!AppSession.isTeacher) {
      if (mounted) setState(() => _teacherScopeReady = true);
      return;
    }

    final loginId = AppSession.userId.trim();
    final ids = <String>{};
    if (loginId.isNotEmpty) ids.add(loginId);

    try {
      DocumentSnapshot<Map<String, dynamic>>? teacherDoc;

      if (loginId.isNotEmpty) {
        final directDoc = await _db.collection('teachers').doc(loginId).get();
        if (directDoc.exists) teacherDoc = directDoc;
      }

      if (teacherDoc == null && loginId.isNotEmpty) {
        final result = await _db
            .collection('teachers')
            .where('teacherId', isEqualTo: loginId)
            .limit(1)
            .get();
        if (result.docs.isNotEmpty) teacherDoc = result.docs.first;
      }

      if (teacherDoc != null) {
        ids.add(teacherDoc.id);
        final storedTeacherId = _value(teacherDoc.data()?['teacherId']);
        if (storedTeacherId.isNotEmpty) ids.add(storedTeacherId);
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _teacherIds
        ..clear()
        ..addAll(ids);
      _teacherScopeReady = true;
    });
  }

  bool _belongsToCurrentTeacher(Map<String, dynamic> data) {
    if (!AppSession.isTeacher) return false;

    final teacherId = _value(data['teacherId']);
    final teacherName = _value(data['teacherName']);

    if (_teacherIds.contains(teacherId)) return true;

    return AppSession.userName.trim().isNotEmpty &&
        teacherName == AppSession.userName.trim();
  }

  Future<void> _loadEvaluation(
    Map<String, dynamic> activityData,
  ) async {
    if (_selectedStudentId.isEmpty || _selectedActivityId.isEmpty) return;

    final key = '$_selectedStudentId|$_selectedActivityId';
    if (_lastLoadKey == key) return;
    _lastLoadKey = key;

    setState(() { _loadingEvaluation = true; _evaluationError = null; _legacyLocked = false; _savedEvaluationExists = false; });

    try {
      final doc = await _db
          .collection('evaluations')
          .doc('${_selectedActivityId}_$_selectedStudentId')
          .get(const GetOptions(source: Source.server));

      if (!mounted || key != '$_selectedStudentId|$_selectedActivityId') return;

      if (doc.exists) {
        final data = doc.data() ?? {};
        setState(() {
          _legacyLocked = data['locked'] == true;
          _savedEvaluationExists = true;
          _criteria = _criteriaFromEvaluation(data, activityData);
          _remarksController.text = _value(data['remarks']);
        });
      } else {
        setState(() {
          _criteria = _criteriaFromActivity(activityData);
          _remarksController.clear();
        });
      }
    } catch (e) {
      if (!mounted || key != '$_selectedStudentId|$_selectedActivityId') return;
      setState(() => _evaluationError = e.toString());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to load evaluation: $e')),
      );
    } finally {
      if (mounted && key == '$_selectedStudentId|$_selectedActivityId') setState(() => _loadingEvaluation = false);
    }
  }

  Future<void> _saveCriteriaToActivity(
    String activityId,
    List<_EvaluationCriterion> criteria,
  ) async {
    if (!AppSession.isTeacher) throw StateError('Teacher access required.');
    if (criteria.isEmpty) {
      throw Exception('Add at least one evaluation criterion.');
    }

    final teacher = AppSession.userId.trim();
    final batch = BatchSession.selectedBatch.trim();
    final ref = _db.collection('labActivities').doc(activityId);
    await _db.runTransaction((transaction) async {
      await checkMarksWritable(transaction, _db, teacher, batch, activity: ref);
      transaction.update(ref, {
        'evaluationCriteria': criteria.map((e) => e.toMap()).toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> _showCriteriaEditor(
    Map<String, dynamic> activityData,
  ) async {
    if (_locked || _saving || _loadingEvaluation) return;
    final draft = _criteria.isEmpty
        ? _criteriaFromActivity(activityData)
        : _criteria.map((e) => e.copy()).toList();

    final result = await showDialog<List<_EvaluationCriterion>>(
      context: context,
      builder: (dialogContext) {
        return _CriteriaEditorDialog(criteria: draft);
      },
    );

    if (result == null || result.isEmpty || !mounted || _locked) return;

    try {
      await _saveCriteriaToActivity(_selectedActivityId, result);
      setState(() {
        _criteria = result;
      });

      // Preserve the marks already entered when possible.
      final selectedStudent = await _db
          .collection('students')
          .doc(_selectedStudentId)
          .get();
      if (!selectedStudent.exists || !mounted) return;

      final activity = await _db
          .collection('labActivities')
          .doc(_selectedActivityId)
          .get();
      if (!activity.exists || !mounted) return;

      final current = _criteriaFromActivity(activity.data() ?? {});
      final oldScores = <String, int>{
        for (final criterion in _criteria) criterion.id: criterion.score,
      };
      for (final criterion in current) {
        criterion.score = (oldScores[criterion.id] ?? 0).clamp(0, criterion.maxMarks).toInt();
      }
      setState(() => _criteria = current);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Evaluation criteria updated.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to update criteria: $e')),
      );
    }
  }

  Future<void> _saveEvaluation(
    Map<String, dynamic> studentData,
    Map<String, dynamic> activityData,
  ) async {
    if (!AppSession.isTeacher || _locked || _saving || _loadingEvaluation) return;
    if (_lastLoadKey != '$_selectedStudentId|$_selectedActivityId' || _evaluationError != null) return;
    if (_selectedStudentId.isEmpty || _selectedActivityId.isEmpty) return;
    if (_criteria.isEmpty) return;

    for (final criterion in _criteria) {
      if (criterion.score < 0 || criterion.score > criterion.maxMarks) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Invalid score for ${criterion.name}.')),
        );
        return;
      }
    }

    FocusScope.of(context).unfocus();
    setState(() => _saving = true);

    try {
      final studentName = _value(studentData['name'], 'Unknown Student');
      final rollNumber = _value(
        studentData['rollNumber'],
        _selectedStudentId,
      );
      final teamName = _value(
        studentData['teamName'],
        'Unassigned Team',
      );
      final groupName = _value(
        studentData['groupName'],
        'Unknown Group',
      );
      final activityName = _displayActivity(activityData, 'Lab Activity');

      final totalScore = _criteria.fold<int>(
        0,
        (sum, criterion) => sum + criterion.score,
      );
      final maxScore = _criteria.fold<int>(
        0,
        (sum, criterion) => sum + criterion.maxMarks,
      );
      final averageOutOfTen = maxScore == 0
          ? 0
          : (totalScore / maxScore * 10).round();

      final criteriaScores = <String, int>{
        for (final criterion in _criteria) criterion.id: criterion.score,
      };

      final legacy = <String, int>{};
      for (final criterion in _criteria) {
        if (const {
          'technicalSkills',
          'teamwork',
          'documentation',
          'overallPerformance',
        }.contains(criterion.id)) {
          legacy[criterion.id] = criterion.score;
        }
      }

      // Keep the old fields populated for compatibility with existing reports.
      legacy['overallPerformance'] =
          legacy['overallPerformance'] ?? averageOutOfTen;

      final ref = _db
          .collection('evaluations')
          .doc('${_selectedActivityId}_$_selectedStudentId');

      final payload = <String, dynamic>{
          'evaluationId': ref.id,
          'activityId': _selectedActivityId,
          'activityName': activityName,
          'studentId': _selectedStudentId,
          'studentName': studentName,
          'rollNumber': rollNumber,
          'teacherId': _value(studentData['teacherId']),
          'teacherName': _value(studentData['teacherName']),
          'groupId': _value(studentData['groupId']),
          'groupName': groupName,
          'batchName': BatchSession.selectedBatch.trim(),
          'teamId': _value(studentData['teamId']),
          'teamName': teamName,
          'criteria': _criteria.map((e) => e.toMap()).toList(),
          'criteriaScores': criteriaScores,
          'totalScore': totalScore,
          'maxScore': maxScore,
          'technicalSkills': legacy['technicalSkills'] ?? 0,
          'teamwork': legacy['teamwork'] ?? 0,
          'documentation': legacy['documentation'] ?? 0,
          'overallPerformance': legacy['overallPerformance'] ?? 0,
          'remarks': _remarksController.text.trim(),
          'updatedAt': FieldValue.serverTimestamp(),
        };
      // Read and write atomically: an already-open teacher tab cannot
      // overwrite marks after another tab has finalized them.
      final teacher = AppSession.userId.trim();
      final batch = BatchSession.selectedBatch.trim();
      final activityRef = _db.collection('labActivities').doc(_selectedActivityId);
      await _db.runTransaction((transaction) async {
        await checkMarksWritable(transaction, _db, teacher, batch, activity: activityRef);
        final current = await transaction.get(ref);
        if (!AppSession.isTeacher) throw StateError('Teacher session ended.');
        if (current.data()?['locked'] == true) throw const MarksLockedException();
        transaction.set(ref, payload, SetOptions(merge: true));
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Evaluation saved successfully.')),
      );
    } on MarksLockedException {
      if (!mounted) return;
      setState(() { _lastLoadKey = ''; });
      await _loadEvaluation(activityData);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Marks are already locked. Ask the administrator to reopen them.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to save evaluation: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.isTeacher) {
      return Scaffold(
        appBar: AppBar(title: const Text('Lab Evaluation')),
        body: const Center(child: Text('Teacher access required.')),
      );
    }
    if (!_teacherScopeReady) {
      return Scaffold(
        appBar: AppBar(title: const Text('Lab Evaluation')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Lab Evaluation')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _studentStream,
        builder: (context, studentSnapshot) {
          if (studentSnapshot.connectionState == ConnectionState.waiting && !studentSnapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (studentSnapshot.hasError) {
            return Center(
              child: Text(
                'Unable to load students.\n\n${studentSnapshot.error}',
                textAlign: TextAlign.center,
              ),
            );
          }

          final allStudents = studentSnapshot.data?.docs ?? [];
          final students = allStudents
              .where((doc) => doc.data()['active'] != false && _belongsToCurrentTeacher(doc.data()))
              .toList();

          if (students.isEmpty) {
            return const Center(child: Text('No students found.'));
          }

          final dashboardBatch = BatchSession.selectedBatch.trim();
          if (dashboardBatch.isNotEmpty && _selectedGroup != dashboardBatch) {
            _selectedGroup = dashboardBatch;
          }

          final groupStudents = _selectedGroup == 'All Groups'
              ? students
              : students.where((doc) {
                  return _value(doc.data()['groupName'], 'Unknown Group') ==
                      _selectedGroup;
                }).toList();

          final teams = groupStudents
              .map(
                (doc) => _value(
                  doc.data()['teamName'],
                  'Unassigned Team',
                ),
              )
              .toSet()
              .toList()
            ..sort();

          final filteredStudents = _selectedTeam == 'All Teams'
              ? groupStudents
              : groupStudents.where((doc) {
                  return _value(
                        doc.data()['teamName'],
                        'Unassigned Team',
                      ) ==
                      _selectedTeam;
                }).toList();

          filteredStudents.sort((a, b) => _value(
                a.data()['rollNumber'],
                a.id,
              ).compareTo(_value(
                b.data()['rollNumber'],
                b.id,
              )));

          if (!filteredStudents.any((doc) => doc.id == _selectedStudentId)) {
            if (_selectedStudentId.isNotEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                setState(() {
                  _selectedStudentId = '';
                  _selectedActivityId = '';
                  _criteria = [];
                  _lastLoadKey = '';
                });
              });
            }
          }

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: 220,
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Batch',
                          border: OutlineInputBorder(),
                        ),
                        child: Text(
                          BatchSession.selectedBatch.trim().isEmpty
                              ? 'All Batches'
                              : BatchSession.selectedBatch.trim(),
                          style: const TextStyle(fontWeight: FontWeight.w600),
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
                        onChanged: _saving || _loadingEvaluation ? null : (value) {
                          if (value == null) return;
                          setState(() {
                            _selectedTeam = value;
                            _selectedStudentId = '';
                            _selectedActivityId = '';
                            _criteria = [];
                            _lastLoadKey = '';
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isMobile = constraints.maxWidth < 700;

                    final visibleStudents = filteredStudents.where((doc) {
                      final data = doc.data();
                      return '${_value(data['name'])} ${_value(data['rollNumber'], doc.id)}'.toLowerCase().contains(_search);
                    }).toList();
                    final studentListCard = SizedBox(
                      width: isMobile ? double.infinity : 340,
                      height: isMobile ? 300 : null,
                      child: Card(
                        margin: isMobile
                            ? const EdgeInsets.fromLTRB(12, 10, 12, 10)
                            : const EdgeInsets.fromLTRB(20, 10, 10, 20),
                        child: Column(
                          children: [
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Students',
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                            Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 10), child: TextField(
                              decoration: const InputDecoration(hintText: 'Search name or roll no.', prefixIcon: Icon(Icons.search)),
                              onChanged: (value) => setState(() => _search = value.trim().toLowerCase()),
                            )),
                            const Divider(height: 1),
                            Expanded(
                              child: ListView.builder(
                                padding: const EdgeInsets.all(10),
                                itemCount: visibleStudents.length,
                                itemBuilder: (context, index) {
                                  final doc = visibleStudents[index];
                                  final data = doc.data();
                                  final selected =
                                      doc.id == _selectedStudentId;
                                  final name =
                                      _value(data['name'], 'Unknown');
                                  final roll =
                                      _value(data['rollNumber'], doc.id);

                                  return Material(
                                    color: selected ? const Color(0xFFEEF0FF) : Colors.white,
                                    borderRadius: BorderRadius.circular(9),
                                    child: ListTile(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                                      selected: selected,
                                      leading: CircleAvatar(
                                        backgroundColor: const Color(0xFFEEECFF), child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: const TextStyle(color: LabColors.primary, fontWeight: FontWeight.w700)),
                                      ),
                                      title: Text(
                                        name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      subtitle: Text('Roll No: $roll'),
                                      trailing: data['isTeamLeader'] == true
                                          ? const Chip(
                                              label: Text('Leader'),
                                            )
                                          : null,
                                      onTap: _saving || _loadingEvaluation ? null : () {
                                        if (_selectedStudentId == doc.id) return;
                                        setState(() {
                                          _selectedStudentId = doc.id;
                                          _evaluationError = null;
                                          _criteria = [];
                                          _lastLoadKey = '';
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
                    );

                    final evaluationCard = Card(
                      margin: isMobile
                          ? const EdgeInsets.fromLTRB(12, 0, 12, 20)
                          : const EdgeInsets.fromLTRB(10, 10, 20, 20),
                      child: _buildEvaluationPanel(filteredStudents),
                    );

                    if (!isMobile) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          studentListCard,
                          Expanded(child: evaluationCard),
                        ],
                      );
                    }

                    if (_selectedStudentId.isEmpty) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: studentListCard),
                          const Padding(
                            padding: EdgeInsets.fromLTRB(20, 0, 20, 18),
                            child: Text(
                              'Select a student to continue.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      );
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                          child: OutlinedButton.icon(
                            onPressed: _saving || _loadingEvaluation ? null : () {
                              setState(() {
                                _selectedStudentId = '';
                                _selectedActivityId = '';
                                _criteria = [];
                                _lastLoadKey = '';
                              });
                            },
                            icon: const Icon(Icons.arrow_back),
                            label: const Text('Change Student'),
                          ),
                        ),
                        Expanded(child: evaluationCard),
                      ],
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

  Widget _buildEvaluationPanel(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> students,
  ) {
    if (_selectedStudentId.isEmpty) {
      return const Center(
        child: Text(
          'Select a student to evaluate.',
          style: TextStyle(fontSize: 18),
        ),
      );
    }

    QueryDocumentSnapshot<Map<String, dynamic>>? student;
    for (final doc in students) {
      if (doc.id == _selectedStudentId) {
        student = doc;
        break;
      }
    }

    if (student == null) return const Center(child: Text('Student not found.'));

    final studentData = student.data();
    final teamId = _value(studentData['teamId']);
    if (teamId.isEmpty) {
      return const Center(
        child: Text('This student is not assigned to a team.'),
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _activityStream,
      builder: (context, activitySnapshot) {
        if (activitySnapshot.connectionState == ConnectionState.waiting && !activitySnapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (activitySnapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'Unable to load lab activities.\n\n${activitySnapshot.error}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        final activities = List<
            QueryDocumentSnapshot<Map<String, dynamic>>>.from(
          activitySnapshot.data?.docs ?? [],
        );

        if (activities.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'No lab activities have been added yet.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        activities.sort((a, b) {
          final aNo = _number(a.data()['labNumber']);
          final bNo = _number(b.data()['labNumber']);
          if (aNo == 0 && bNo == 0) {
            return _displayActivity(a.data(), a.id)
                .toLowerCase()
                .compareTo(_displayActivity(b.data(), b.id).toLowerCase());
          }
          if (aNo == 0) return 1;
          if (bNo == 0) return -1;
          return aNo.compareTo(bNo);
        });

        final selected = activities.where(
          (doc) => doc.id == _selectedActivityId,
        );

        if (selected.isEmpty) {
          return _buildActivityChooser(activities, studentData);
        }

        final activity = selected.first;
        final activityLocked = activitySnapshot.data!.metadata.isFromCache || activity.data()['marksLocked'] == true;
        if (_activityLocked != activityLocked) {
          _activityLocked = activityLocked;
          _lastLoadKey = '';
        }
        final currentLoadKey = '${_selectedStudentId}|${activity.id}';

        if (_lastLoadKey != currentLoadKey && !_loadingEvaluation) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (_lastLoadKey != currentLoadKey && currentLoadKey == '$_selectedStudentId|$_selectedActivityId') {
              _loadEvaluation(activity.data());
            }
          });
        }

        return _buildScoreEditor(studentData, activity.data());
      },
    );
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _buildLabActivitiesStream() {
    Query<Map<String, dynamic>> query = _db.collection('labActivities');
    final batch = BatchSession.selectedBatch.trim();

    if (AppSession.isTeacher) {
      query = query.where(
        'teacherId',
        isEqualTo: AppSession.userId.trim(),
      );
    }
    if (batch.isNotEmpty) {
      query = query.where('batchName', isEqualTo: batch);
    }
    return query.snapshots(includeMetadataChanges: true);
  }

  Widget _buildActivityChooser(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> activities,
    Map<String, dynamic> studentData,
  ) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.person_outline),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _value(studentData['name'], 'Student'),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Roll No: ${_value(studentData['rollNumber'], _selectedStudentId)}',
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          const Text(
            'Choose Activity',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView.builder(
              itemCount: activities.length,
              itemBuilder: (context, index) {
                final doc = activities[index];
                final data = doc.data();
                final number = _number(data['labNumber']);
                final title = _displayActivity(
                  data,
                  'Lab Activity ${index + 1}',
                );
                final criteria = _criteriaFromActivity(data);
                final max = criteria.fold<int>(
                  0,
                  (sum, criterion) => sum + criterion.maxMarks,
                );

                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      child: Text(number > 0 ? '$number' : '${index + 1}'),
                    ),
                    title: Text(title),
                    subtitle: Text('${criteria.length} criteria • $max marks${_batchLocked || data["marksLocked"] == true ? " • Locked" : ""}'),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 18),
                    onTap: () {
                      setState(() {
                        _selectedActivityId = doc.id;
                        _criteria = [];
                        _lastLoadKey = '';
                      });
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScoreEditor(
    Map<String, dynamic> studentData,
    Map<String, dynamic> activityData,
  ) {
    final activityName = _displayActivity(activityData, 'Lab Activity');
    final total = _criteria.fold<int>(
      0,
      (sum, criterion) => sum + criterion.score,
    );
    final max = _criteria.fold<int>(
      0,
      (sum, criterion) => sum + criterion.maxMarks,
    );

    if (_loadingEvaluation || _lastLoadKey != '$_selectedStudentId|$_selectedActivityId') {
      return const Center(child: CircularProgressIndicator());
    }
    if (_evaluationError != null) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Could not load the saved evaluation.'),
        TextButton(onPressed: () { _lastLoadKey = ''; _loadEvaluation(activityData); }, child: const Text('Retry')),
      ]));
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Evaluation',
                      style: TextStyle(fontSize: 14, color: Colors.grey),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      activityName,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${_value(studentData['name'], 'Unknown')}  •  Roll No: ${_value(studentData['rollNumber'], _selectedStudentId)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Change activity',
                onPressed: _saving || _loadingEvaluation ? null : () {
                  setState(() {
                    _selectedActivityId = '';
                    _criteria = [];
                    _lastLoadKey = '';
                  });
                },
                icon: const Icon(Icons.swap_horiz),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Chip(
                avatar: const Icon(Icons.rule, size: 18),
                label: Text('${_criteria.length} criteria'),
              ),
              if (!_locked || _savedEvaluationExists) Chip(
                avatar: const Icon(Icons.score, size: 18),
                label: Text('$total / $max'),
              ),
              OutlinedButton.icon(
                onPressed: _saving || _locked ? null : () => _showCriteriaEditor(activityData),
                icon: const Icon(Icons.tune),
                label: const Text('Edit Criteria'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_locked) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: const Color(0xFFFFF4D8), borderRadius: BorderRadius.circular(10)),
              child: Row(children: [
                const Icon(Icons.lock_outline, color: Color(0xFF92400E)),
                const SizedBox(width: 10),
                const Expanded(child: Text('Marks locked or lock status unavailable • Only the administrator can reopen finalized marks.', style: TextStyle(color: Color(0xFF92400E), fontWeight: FontWeight.w600))),
                IconButton(tooltip: 'Refresh lock status', onPressed: _saving ? null : () { _lastLoadKey = ''; _loadEvaluation(activityData); }, icon: const Icon(Icons.refresh)),
              ]),
            ),
            const SizedBox(height: 12),
          ],
          if (_locked && !_savedEvaluationExists)
            const Padding(padding: EdgeInsets.all(16), child: Text('No saved evaluation for this student. Marks cannot be entered while locked.'))
          else ...[
          Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: const Color(0xFFEEECFF), borderRadius: BorderRadius.circular(12)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const Expanded(child: Text('TOTAL SCORE', style: TextStyle(color: LabColors.primary, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: .6))), Text('$total / $max', style: const TextStyle(color: LabColors.primary, fontWeight: FontWeight.w800, fontSize: 25))]),
            const SizedBox(height: 10), ClipRRect(borderRadius: BorderRadius.circular(6), child: TweenAnimationBuilder<double>(tween: Tween(end: max == 0 ? 0.0 : (total / max).clamp(0.0, 1.0).toDouble()), duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 180), builder: (_, value, __) => LinearProgressIndicator(value: value, minHeight: 7, color: LabColors.primary, backgroundColor: const Color(0xFFDCD9FA)))),
          ])),
          const SizedBox(height: 18),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('ASSESSMENT RUBRIC', style: TextStyle(color: LabColors.muted, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .5))),
          if (_criteria.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text('No criteria configured.'),
            ),
          ..._criteria.map(_buildCriterionEditor),
          const SizedBox(height: 10),
          TextField(
            controller: _remarksController,
            maxLines: 3,
            enabled: !_saving && !_locked,
            decoration: const InputDecoration(
              labelText: 'Remarks',
              hintText: 'Enter teacher remarks...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _saving || _loadingEvaluation || _locked
                  ? null
                  : () => _saveEvaluation(studentData, activityData),
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save),
              label: Text(_locked ? 'Evaluation Locked' : _saving ? 'Saving...' : 'Save Evaluation'),
            ),
          ),
          ],
        ],
      ),
    );
  }

  Widget _buildCriterionEditor(_EvaluationCriterion criterion) {
    return _CriterionScoreInput(
      key: ObjectKey(criterion),
      criterion: criterion,
      enabled: !_saving && !_locked,
      onChanged: (score) => setState(() => criterion.score = score),
    );
  }
}

// Keep both input methods synchronized. A separate widget owns each text
// controller so switching students or activities cannot retain old marks.
class _CriterionScoreInput extends StatefulWidget {
  final _EvaluationCriterion criterion;
  final bool enabled;
  final ValueChanged<int> onChanged;

  const _CriterionScoreInput({
    super.key,
    required this.criterion,
    required this.enabled,
    required this.onChanged,
  });

  @override
  State<_CriterionScoreInput> createState() => _CriterionScoreInputState();
}

class _CriterionScoreInputState extends State<_CriterionScoreInput> {
  late final TextEditingController _controller;
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.criterion.score}');
    _focus.addListener(_normalizeOnBlur);
  }

  void _normalizeOnBlur() {
    if (!_focus.hasFocus) _setText(widget.criterion.score);
  }

  void _setText(int score) {
    final text = '$score';
    if (_controller.text == text) return;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  void dispose() {
    _focus.removeListener(_normalizeOnBlur);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final criterion = widget.criterion;
    final field = SizedBox(width: 110, child: TextField(
                  controller: _controller,
                  focusNode: _focus,
                  enabled: widget.enabled,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  textAlign: TextAlign.center,
                  decoration: InputDecoration(
                    labelText: 'Marks',
                    suffixText: '/ ${criterion.maxMarks}',
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                  inputFormatters: [
                    TextInputFormatter.withFunction((oldValue, newValue) {
                      if (newValue.text.isEmpty) return newValue;
                      if (!RegExp(r'^[0-9]+$').hasMatch(newValue.text)) return oldValue;
                      final score = int.tryParse(newValue.text);
                      return score != null && score <= criterion.maxMarks
                          ? newValue : oldValue;
                    }),
                  ],
                  onChanged: (text) => widget.onChanged(int.tryParse(text) ?? 0),
                  onSubmitted: (_) => _setText(criterion.score),
                  onTap: () {
                    if (_controller.text == '0') {
                      _controller.selection = const TextSelection(baseOffset: 0, extentOffset: 1);
                    }
                  },
                ));
    final slider = Slider(
            value: criterion.score.toDouble().clamp(0.0, criterion.maxMarks.toDouble()).toDouble(),
            min: 0,
            max: criterion.maxMarks.toDouble(),
            divisions: criterion.maxMarks,
            label: '${criterion.score}',
            onChanged: widget.enabled ? (value) {
              final score = value.round();
              _setText(score);
              widget.onChanged(score);
            } : null,
          );
    final label = Text(criterion.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14));
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: LabColors.border))),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      child: LayoutBuilder(builder: (context, constraints) {
        if (constraints.maxWidth < 480) return Column(children: [Row(children: [Expanded(child: label), field]), slider]);
        return Row(children: [Expanded(flex: 3, child: label), Expanded(flex: 4, child: slider), const SizedBox(width: 12), field]);
      }),
    );
  }
}

class _CriteriaEditorDialog extends StatefulWidget {
  final List<_EvaluationCriterion> criteria;

  const _CriteriaEditorDialog({required this.criteria});

  @override
  State<_CriteriaEditorDialog> createState() => _CriteriaEditorDialogState();
}

class _CriteriaEditorDialogState extends State<_CriteriaEditorDialog> {
  late List<_EvaluationCriterion> _criteria;

  @override
  void initState() {
    super.initState();
    _criteria = widget.criteria.map((e) => e.copy()).toList();
  }

  void _addCriterion() {
    setState(() {
      final number = _criteria.length + 1;
      _criteria.add(
        _EvaluationCriterion(
          id: 'criterion_${DateTime.now().microsecondsSinceEpoch}',
          name: 'Criterion $number',
          maxMarks: 10,
        ),
      );
    });
  }

  Future<void> _editCriterion(_EvaluationCriterion criterion) async {
    final nameController = TextEditingController(text: criterion.name);
    final marksController = TextEditingController(
      text: '${criterion.maxMarks}',
    );

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit Criterion'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(
                labelText: 'Criterion Name',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: marksController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Maximum Marks',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final name = nameController.text.trim();
              final maxMarks = int.tryParse(marksController.text.trim()) ?? 0;
              if (name.isEmpty || maxMarks <= 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Enter a name and a maximum mark above 0.'),
                  ),
                );
                return;
              }
              criterion.name = name;
              criterion.maxMarks = maxMarks;
              if (criterion.score > maxMarks) criterion.score = maxMarks;
              Navigator.of(context).pop(true);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );

    nameController.dispose();
    marksController.dispose();

    if (result == true && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final total = _criteria.fold<int>(
      0,
      (sum, criterion) => sum + criterion.maxMarks,
    );

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.tune),
          SizedBox(width: 10),
          Text('Evaluation Criteria'),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 520),
          child: Column(
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Configure the criteria and maximum marks for this activity. The settings apply to all students evaluated for this activity.',
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _criteria.isEmpty
                    ? const Center(child: Text('No criteria. Add one below.'))
                    : ListView.separated(
                        itemCount: _criteria.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final criterion = _criteria[index];
                          return Card(
                            child: ListTile(
                              leading: CircleAvatar(
                                child: Text('${index + 1}'),
                              ),
                              title: Text(
                                criterion.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                'Maximum: ${criterion.maxMarks} marks',
                              ),
                              trailing: Wrap(
                                children: [
                                  IconButton(
                                    tooltip: 'Edit',
                                    onPressed: () => _editCriterion(criterion),
                                    icon: const Icon(Icons.edit_outlined),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete',
                                    onPressed: () {
                                      setState(() => _criteria.removeAt(index));
                                    },
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Total Maximum: $total',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  OutlinedButton.icon(
                    onPressed: _addCriterion,
                    icon: const Icon(Icons.add),
                    label: const Text('Add Criterion'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _criteria.isEmpty
              ? null
              : () => Navigator.of(context).pop(_criteria),
          child: const Text('Save Criteria'),
        ),
      ],
    );
  }
}
