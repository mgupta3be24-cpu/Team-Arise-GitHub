import '../labflow_ui.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' as zip;
import 'package:xml/xml.dart' as xml;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../services/app_session.dart';
import 'teacher_account_dialog.dart';

class ExcelImportScreen extends StatefulWidget {
  const ExcelImportScreen({
    super.key,
    this.teacherId,
    this.teacherName,
  });

  // Optional: if your main.dart already knows the teacher, pass these.
  // If not passed, this screen will ask/select the teacher from Firebase.
  final String? teacherId;
  final String? teacherName;

  @override
  State<ExcelImportScreen> createState() => _ExcelImportScreenState();
}

class _ExcelImportScreenState extends State<ExcelImportScreen> {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Uint8List? _excelBytes;
  String? _fileName;

  String? _selectedTeacherId;
  String? _selectedTeacherName;

  String? _selectedGroupId;
  String? _selectedGroupName;

  bool _reading = false;
  bool _uploading = false;

  List<Map<String, dynamic>> _students = [];

  final TextEditingController _groupController = TextEditingController();

  @override
  void initState() {
    super.initState();

    // ADMIN: may select any teacher.
    // TEACHER: the logged-in teacher is always used. A teacher must
    // never be able to import students under another teacher.
    if (AppSession.isTeacher) {
      _selectedTeacherId =
          widget.teacherId?.trim().isNotEmpty == true
              ? widget.teacherId!.trim()
              : AppSession.userId.trim();

      _selectedTeacherName =
          widget.teacherName?.trim().isNotEmpty == true
              ? widget.teacherName!.trim()
              : AppSession.userName.trim();
    } else {
      _selectedTeacherId = widget.teacherId;
      _selectedTeacherName = widget.teacherName;
    }
  }

  bool get _isAdmin => AppSession.isAdmin;
  bool get _isTeacher => AppSession.isTeacher;

  void _ensureTeacherSession() {
    if (!_isTeacher) return;

    final id = AppSession.userId.trim();
    final name = AppSession.userName.trim();

    if ((_selectedTeacherId ?? '').trim().isEmpty && id.isNotEmpty) {
      _selectedTeacherId = id;
    }

    if ((_selectedTeacherName ?? '').trim().isEmpty && name.isNotEmpty) {
      _selectedTeacherName = name;
    }
  }

  @override
  void dispose() {
    _groupController.dispose();
    super.dispose();
  }

  // ============================================================
  // TEACHER SELECTION
  // ============================================================

  void _applyTeacher(TeacherAccountResult result) {
    if (!mounted) return;
    setState(() {
      _selectedTeacherId = result.id;
      _selectedTeacherName = result.name;
      _selectedGroupId = null;
      _selectedGroupName = null;
    });
  }

  Future<void> _selectTeacher() async {
    if (_isTeacher) {
      _ensureTeacherSession();
      if (mounted) setState(() {});
      return;
    }
    if (!_isAdmin) return;
    try {
      final snapshot = await _db.collection('teachers').get();
      if (!mounted) return;
      final docs = snapshot.docs.toList()..sort((a, b) => teacherDisplayName(a).toLowerCase().compareTo(teacherDisplayName(b).toLowerCase()));
      final result = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Select Teacher'),
          content: SizedBox(width: 450, child: ListView(shrinkWrap: true, children: [
            if (docs.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No teachers found. Create a teacher below.')),
            for (final doc in docs) ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person)),
              title: Text(teacherDisplayName(doc)),
              subtitle: Text('Teacher ID: ${teacherIdLabel(doc)}${doc.data()['active'] == false ? ' • Disabled' : !teacherHasCredentials(doc) ? ' • Password setup required' : ''}'),
              enabled: doc.data()['active'] != false,
              onTap: doc.data()['active'] == false ? null : () => Navigator.pop(context, doc.id),
            ),
            const Divider(),
            ListTile(leading: const Icon(Icons.person_add), title: const Text('Create New Teacher'), onTap: () => Navigator.pop(context, '__CREATE__')),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
        ),
      );
      if (!mounted || result == null || !_isAdmin) return;
      if (result == '__CREATE__') {
        final account = await showTeacherAccountDialog(context);
        if (account != null) _applyTeacher(account);
        return;
      }
      final doc = docs.firstWhere((d) => d.id == result);
      if (!teacherHasCredentials(doc)) {
        final account = await showTeacherAccountDialog(context, existing: doc);
        if (account != null) _applyTeacher(account);
        return;
      }
      _applyTeacher(TeacherAccountResult(teacherRecordId(doc), teacherDisplayName(doc)));
    } catch (e) {
      if (mounted) _showError('Unable to load teachers:\n$e');
    }
  }

  // ============================================================
  // EXCEL PICKER
  // ============================================================

  Future<void> _pickExcel() async {
    try {
      setState(() {
        _reading = true;
        _students.clear();
        _fileName = null;
      });

      // file_picker 12.x API:
      // pickFiles() returns List<PlatformFile>.
      // PlatformFile.readAsBytes() works on Web and Android.
      final List<PlatformFile> result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
      );

      if (result.isEmpty) {
        if (mounted) {
          setState(() {
            _reading = false;
          });
        }
        return;
      }

      final PlatformFile file = result.first;

      final Uint8List bytes = await file.readAsBytes();

      _excelBytes = bytes;
      _fileName = file.name;

      await _readExcel(bytes);

      if (mounted) {
        setState(() {
          _reading = false;
        });
      }
    } catch (e, stackTrace) {
      debugPrint('Excel import failed: $e');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) {
        setState(() {
          _reading = false;
          _students.clear();
          _excelBytes = null;
        });
        _showError('Excel error:\n$e');
      }
    }
  }

  // ============================================================
  // READ EXCEL
  //
  // Expected sheet:
  // TeamDetails
  //
  // Required columns:
  // Team Name | TL? | Roll No. | Name
  //
  // Email is optional.
  // ============================================================

  // XLSX files may use package-absolute relationship targets such as
  // /xl/worksheets/sheet1.xml. excel 4.0.6 expects workbook-relative
  // targets and can fail with a null check when resolving the sheet.
  // Normalize only the relationship metadata, in memory. The source file
  // and all student cells are left unchanged.
  Uint8List _normaliseWorkbookRelationships(Uint8List bytes) {
    final archive = zip.ZipDecoder().decodeBytes(bytes);
    const relPath = 'xl/_rels/workbook.xml.rels';
    final relFile = archive.findFile(relPath);
    if (relFile == null) return bytes;

    final document = xml.XmlDocument.parse(
      utf8.decode(relFile.content as List<int>),
    );
    var changed = false;
    for (final relation in document.descendants.whereType<xml.XmlElement>()) {
      if (relation.name.local != 'Relationship') continue;
      if (relation.getAttribute('TargetMode') == 'External') continue;
      final target = relation.getAttribute('Target');
      if (target != null && target.startsWith('/xl/')) {
        relation.setAttribute('Target', target.substring(4));
        changed = true;
      }
    }
    if (!changed) return bytes;

    final updated = zip.Archive();
    for (final file in archive.files) {
      if (file.name == relPath) {
        final content = utf8.encode(document.toXmlString());
        updated.addFile(zip.ArchiveFile(relPath, content.length, content));
      } else {
        updated.addFile(file);
      }
    }
    final encoded = zip.ZipEncoder().encode(updated);
    if (encoded == null) {
      throw const FormatException('Unable to normalize the Excel workbook.');
    }
    return Uint8List.fromList(encoded);
  }

  Future<void> _readExcel(Uint8List bytes) async {
    final excel = Excel.decodeBytes(_normaliseWorkbookRelationships(bytes));

    String? sheetName;

    if (excel.tables.containsKey('TeamDetails')) {
      sheetName = 'TeamDetails';
    } else if (excel.tables.isNotEmpty) {
      // Fallback: use the first sheet if TeamDetails is not present.
      sheetName = excel.tables.keys.first;
    }

    if (sheetName == null) {
      throw Exception('No worksheet was found in the Excel file.');
    }

    final sheet = excel.tables[sheetName];

    if (sheet == null) {
      throw Exception('The Excel sheet is empty.');
    }
    final rows = sheet.rows;
    if (rows.isEmpty) {
      throw Exception('The Excel sheet is empty.');
    }

    // ------------------------------------------------------------
    // AUTOMATIC COLUMN MAPPING
    // ------------------------------------------------------------
    // We do NOT depend on a fixed row number.
    // Any title/instruction rows such as:
    // "(Don't alter these; they get filled automatically!)"
    // are ignored automatically.
    //
    // The first row containing the required column names is treated
    // as the header. Therefore the instruction row is NOT required
    // in every Excel file.
    //
    // Supported mappings include:
    // Team Name / Team
    // TL? / Team Leader / Leader
    // Roll No. / Roll Number / Roll
    // Name / Student Name / Full Name
    // Email / Email ID / Email Address
    // ------------------------------------------------------------

    int headerRowIndex = -1;

    for (int i = 0; i < rows.length; i++) {
      final headers = rows[i]
          .map(
            (cell) => _normaliseHeader(
              cell?.value?.toString() ?? '',
            ),
          )
          .toList();

      final hasTeam = _containsAny(headers, [
        'teamname',
        'team',
        'teamtitle',
        'teamnameid',
      ]);

      final hasRoll = _containsAny(headers, [
        'rollno',
        'rollnumber',
        'roll',
        'studentid',
        'studentnumber',
        'universityrollno',
        'universityrollnumber',
      ]);

      final hasName = _containsAny(headers, [
        'name',
        'studentname',
        'fullname',
        'studentfullname',
      ]);

      if (hasTeam && hasRoll && hasName) {
        headerRowIndex = i;
        break;
      }
    }

    if (headerRowIndex == -1) {
      throw Exception(
        'Required Excel headers were not found.\n\n'
        'Use this format:\n'
        'Team Name | TL? | Roll No. | Name | Email',
      );
    }

    final headers = rows[headerRowIndex]
        .map(
          (cell) => _normaliseHeader(
            cell?.value?.toString() ?? '',
          ),
        )
        .toList();

    final teamIndex = _findHeader(headers, [
      'teamname',
      'team',
      'teamtitle',
      'teamnameid',
    ]);

    final leaderIndex = _findHeader(headers, [
      'tl',
      'teamleader',
      'isteamleader',
      'leader',
      'teamlead',
    ]);

    final rollIndex = _findHeader(headers, [
      'rollno',
      'rollnumber',
      'roll',
      'studentid',
      'studentnumber',
      'universityrollno',
      'universityrollnumber',
    ]);

    final nameIndex = _findHeader(headers, [
      'name',
      'studentname',
      'fullname',
      'studentfullname',
    ]);

    final emailIndex = _findHeader(headers, [
      'email',
      'emailid',
      'emailaddress',
      'mail',
      'studentemail',
    ]);

    if (teamIndex == -1 || rollIndex == -1 || nameIndex == -1) {
      throw Exception(
        'Could not identify the required columns.\n\n'
        'Required:\n'
        'Team Name\n'
        'Roll No.\n'
        'Name\n\n'
        'Optional:\n'
        'TL?\n'
        'Email',
      );
    }

    // ------------------------------------------------------------
    // READ STUDENTS
    // ------------------------------------------------------------

    final List<Map<String, dynamic>> students = [];

    for (int i = headerRowIndex + 1; i < rows.length; i++) {
      final row = rows[i];

      if (row.isEmpty) continue;

      String valueAt(int index) {
        if (index < 0 || index >= row.length) return '';

        final value = row[index]?.value;
        if (value is DoubleCellValue && value.value.isFinite &&
            value.value == value.value.truncateToDouble()) {
          return value.value.toStringAsFixed(0);
        }
        return value?.toString().trim() ?? '';
      }

      final teamName = valueAt(teamIndex);
      final rollNumber = valueAt(rollIndex);
      final name = valueAt(nameIndex);
      final email = emailIndex >= 0 ? valueAt(emailIndex) : '';

      final leaderRaw =
          leaderIndex >= 0 ? valueAt(leaderIndex).trim() : '';
      final leader = leaderRaw.toUpperCase();

      if (teamName.isEmpty && rollNumber.isEmpty && name.isEmpty) {
        continue;
      }

      if (teamName.isEmpty || rollNumber.isEmpty || name.isEmpty) {
        continue;
      }

      final isLeader = leader == 'Y' ||
          leader == 'YES' ||
          leader == 'TRUE' ||
          leader == '1' ||
          leader == 'TL' ||
          leader == 'LEADER' ||
          leader == '✓' ||
          leader == '✔' ||
          leader == 'X';

      students.add({
        // College roll number is also the permanent student ID.
        'studentId': rollNumber,
        'rollNumber': rollNumber,
        'name': name,
        'email': email,
        'teamName': teamName,
        'isTeamLeader': isLeader,
      });
    }

    if (students.isEmpty) {
      throw Exception('No valid student records were found.');
    }

    if (!mounted) return;

    setState(() {
      _students = students;
    });
  }

  String _normaliseHeader(String value) {
    return value
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '');
  }

  bool _containsAny(List<String> headers, List<String> names) {
    for (final name in names) {
      if (headers.contains(name)) return true;
    }
    return false;
  }

  int _findHeader(List<String> headers, List<String> possibleNames) {
    for (final name in possibleNames) {
      final index = headers.indexOf(name);
      if (index != -1) return index;
    }
    return -1;
  }

  // ============================================================
  // GROUP
  // ============================================================

  Future<void> _selectOrCreateGroup() async {
    _ensureTeacherSession();

    if (_selectedTeacherId == null ||
        _selectedTeacherId!.trim().isEmpty) {
      await _selectTeacher();
    }

    if (_selectedTeacherId == null ||
        _selectedTeacherId!.trim().isEmpty) {
      return;
    }

    try {
      final groupsSnapshot = await _db
          .collection('groups')
          .where(
            'teacherId',
            isEqualTo: _selectedTeacherId,
          )
          .get();

      if (!mounted) return;

      await showDialog(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: const Text('Select Academic Group'),
            content: SizedBox(
              width: 450,
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (groupsSnapshot.docs.isNotEmpty)
                    ...groupsSnapshot.docs.map((doc) {
                      final data = doc.data();
                      final name =
                          (data['name'] ?? 'Unnamed Group').toString();

                      return ListTile(
                        leading: const Icon(Icons.groups),
                        title: Text(name),
                        subtitle: Text(
                          'Teacher: ${data['teacherName'] ?? _selectedTeacherName ?? '-'}',
                        ),
                        onTap: () {
                          setState(() {
                            _selectedGroupId = doc.id;
                            _selectedGroupName = name;
                          });

                          Navigator.pop(context);
                        },
                      );
                    })
                  else
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                        'No groups found for this teacher.',
                      ),
                    ),
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.add_circle_outline),
                    title: const Text('Create New Group'),
                    onTap: () {
                      Navigator.pop(context);
                      _createNewGroup();
                    },
                  ),
                ],
              ),
            ),
          );
        },
      );
    } catch (e) {
      _showError('Unable to load groups:\n$e');
    }
  }

  Future<void> _createNewGroup() async {
    _ensureTeacherSession();

    if (_selectedTeacherId == null ||
        _selectedTeacherId!.trim().isEmpty) {
      await _selectTeacher();
    }

    if (_selectedTeacherId == null ||
        _selectedTeacherId!.trim().isEmpty) {
      return;
    }

    _groupController.clear();

    final name = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('New Academic Group'),
          content: TextField(
            controller: _groupController,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Group Name',
              hintText: 'Example: 3Q11',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final value = _groupController.text.trim();

                if (value.isNotEmpty) {
                  Navigator.pop(context, value);
                }
              },
              child: const Text('Create'),
            ),
          ],
        );
      },
    );

    if (name == null || name.trim().isEmpty) return;

    final cleanName = name.trim();

    final existing = await _db
        .collection('groups')
        .where(
          'name',
          isEqualTo: cleanName,
        )
        .where(
          'teacherId',
          isEqualTo: _selectedTeacherId,
        )
        .limit(1)
        .get();

    if (existing.docs.isNotEmpty) {
      final doc = existing.docs.first;

      if (!mounted) return;

      setState(() {
        _selectedGroupId = doc.id;
        _selectedGroupName = cleanName;
      });

      _showMessage(
        'Group already exists. Existing group selected.',
      );

      return;
    }

    final ref = _db.collection('groups').doc();

    await ref.set({
      'name': cleanName,
      'teacherId': _selectedTeacherId,
      'teacherName': _selectedTeacherName,
      'active': true,
      'createdAt': FieldValue.serverTimestamp(),
    });

    if (!mounted) return;

    setState(() {
      _selectedGroupId = ref.id;
      _selectedGroupName = cleanName;
    });

    _showMessage('Group "$cleanName" created.');
  }

  // ============================================================
  // UPLOAD
  // ============================================================

  Future<void> _uploadData() async {
    if (!_isAdmin && !_isTeacher) return;
    _ensureTeacherSession();

    if (_students.isEmpty) {
      _showError('Please select an Excel file first.');
      return;
    }

    if (_isTeacher) {
      // Never accept a teacher selected from the UI for a teacher login.
      _selectedTeacherId = AppSession.userId.trim();
      _selectedTeacherName = AppSession.userName.trim();
    } else if (_selectedTeacherId == null ||
        _selectedTeacherId!.trim().isEmpty) {
      await _selectTeacher();
    }

    if (_selectedTeacherId == null ||
        _selectedTeacherId!.trim().isEmpty) {
      _showError('Please select a teacher.');
      return;
    }

    if (_selectedGroupId == null) {
      await _selectOrCreateGroup();
    }

    if (_selectedGroupId == null) {
      _showError('Please select or create a group.');
      return;
    }

    setState(() {
      _uploading = true;
    });

    try {
      final teacherId = _selectedTeacherId!;
      if (_isAdmin) {
        final direct = await _db.collection('teachers').doc(teacherId).get();
        final candidates = await _db.collection('teachers').where('teacherId', isEqualTo: teacherId).get();
        final matches = <String, DocumentSnapshot<Map<String, dynamic>>>{
          if (direct.exists) direct.id: direct,
          for (final doc in candidates.docs) doc.id: doc,
        };
        if (matches.length != 1 || matches.values.single.data()?['active'] == false || !teacherHasCredentials(matches.values.single)) {
          throw StateError('Select an enabled teacher with configured login credentials.');
        }
      }
      final teacherName = _selectedTeacherName ?? '';
      final groupId = _selectedGroupId!;
      final groupName = _selectedGroupName!;

      // ----------------------------------------------------------
      // GROUP STUDENTS BY TEAM
      // ----------------------------------------------------------

      final Map<String, List<Map<String, dynamic>>> teamMap = {};

      for (final student in _students) {
        final teamName = student['teamName'].toString().trim();

        teamMap.putIfAbsent(teamName, () => []);
        teamMap[teamName]!.add(student);
      }

      int added = 0;
      int skipped = 0;
      int replaced = 0;

      // ----------------------------------------------------------
      // PROCESS TEAMS
      // ----------------------------------------------------------

      for (final entry in teamMap.entries) {
        final teamName = entry.key;
        final teamStudents = entry.value;

        // Find existing team inside this group.
        final existingTeam = await _db
            .collection('teams')
            .where(
              'groupId',
              isEqualTo: groupId,
            )
            .where(
              'name',
              isEqualTo: teamName,
            )
            .limit(1)
            .get();

        String teamId;

        if (existingTeam.docs.isNotEmpty) {
          teamId = existingTeam.docs.first.id;
        } else {
          final teamRef = _db.collection('teams').doc();

          teamId = teamRef.id;

          await teamRef.set({
            'name': teamName,
            'teamName': teamName,
            'groupId': groupId,
            'groupName': groupName,
            'teacherId': teacherId,
            'teacherName': teacherName,
            'teamLeaderId': null,
            'teamLeaderName': null,
            'leaderStudentId': null,
            'leaderName': null,
            'active': true,
            'createdAt': FieldValue.serverTimestamp(),
          });
        }

        // --------------------------------------------------------
        // FIND TEAM LEADER
        // --------------------------------------------------------

        String? leaderStudentId;

        for (final student in teamStudents) {
          if (student['isTeamLeader'] == true) {
            leaderStudentId = student['studentId'].toString();
            break;
          }
        }

        // --------------------------------------------------------
        // STUDENTS
        // --------------------------------------------------------

        for (final student in teamStudents) {
          final studentId = student['studentId'].toString();

          // Student ID = college roll number.
          final studentRef = _db
              .collection('students')
              .doc(studentId);

          final existingStudent = await studentRef.get();

          Map<String, dynamic> existingData = {};

          if (existingStudent.exists) {
            existingData = existingStudent.data() ?? {};
            if (existingData['active'] == false) {
              // Only the admin recovery screen may restore removed students.
              skipped++;
              continue;
            }

            final action = await _askDuplicateAction(
              student,
              existingData,
              currentTeacherName: teacherName,
              currentGroupName: groupName,
              currentTeamName: teamName,
            );

            if (action == null || action == false) {
              skipped++;
              continue;
            }

            replaced++;
          } else {
            added++;
          }

          final oldCreatedAt = existingData['createdAt'];

          final wasWritten = await _db.runTransaction<bool>((transaction) async {
            final latest = await transaction.get(studentRef);
            if (latest.data()?['active'] == false || latest.exists != existingStudent.exists) return false;
            transaction.set(studentRef, {
            'studentId': studentId,
            'rollNumber': student['rollNumber'],
            'name': student['name'],
            'email': student['email'],

            'teacherId': teacherId,
            'teacherName': teacherName,

            'groupId': groupId,
            'groupName': groupName,

            'teamId': teamId,
            'teamName': teamName,

            'active': true,

            'isTeamLeader': student['isTeamLeader'] == true,

            // Created time is automatic and is preserved on replacement.
            'createdAt': existingStudent.exists && oldCreatedAt != null
                ? oldCreatedAt
                : FieldValue.serverTimestamp(),

            'updatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
            return true;
          });
          if (!wasWritten) {
            if (existingStudent.exists) { replaced--; } else { added--; }
            skipped++;
          }
        }

        // --------------------------------------------------------
        // TEAM LEADER
        // --------------------------------------------------------

        String? leaderName;
        // Do not designate a removed or skipped student as team leader.
        if (leaderStudentId != null) {
          final leader = await _db.collection('students').doc(leaderStudentId).get();
          final data = leader.data();
          if (leader.exists && data?['active'] != false && data?['teamId'] == teamId) {
            leaderName = data?['name']?.toString();
          } else {
            leaderStudentId = null;
          }
        }

        await _db.collection('teams').doc(teamId).set(
          {
            'teamLeaderId': leaderStudentId,
            'teamLeaderName': leaderName,
            'leaderStudentId': leaderStudentId,
            'leaderName': leaderName,
            'teamName': teamName,
            'groupId': groupId,
            'groupName': groupName,
            'teacherId': teacherId,
            'teacherName': teacherName,
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }

      if (!mounted) return;

      setState(() {
        _uploading = false;
      });

      await showDialog(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: const Text('Import Completed'),
            content: Text(
              'Teacher: $teacherName\n'
              'Group: $groupName\n\n'
              'Teams: ${teamMap.length}\n'
              'Students added: $added\n'
              'Students replaced: $replaced\n'
              'Students skipped: $skipped',
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done'),
              ),
            ],
          );
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _uploading = false;
        });
      }

      _showError('Upload failed:\n$e');
    }
  }

  // ============================================================
  // DUPLICATE STUDENT
  // ============================================================

  Future<bool?> _askDuplicateAction(
    Map<String, dynamic> newStudent,
    Map<String, dynamic> existing, {
    required String currentTeacherName,
    required String currentGroupName,
    required String currentTeamName,
  }) async {
    if (!mounted) return null;

    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          title: const Text('Student Already Exists'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  newStudent['name'].toString(),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Roll / Student ID: ${newStudent['studentId']}',
                ),
                const SizedBox(height: 18),
                const Text(
                  'Existing record:',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Teacher: ${existing['teacherName'] ?? '-'}',
                ),
                Text(
                  'Group: ${existing['groupName'] ?? '-'}',
                ),
                Text(
                  'Team: ${existing['teamName'] ?? '-'}',
                ),
                const SizedBox(height: 16),
                const Text(
                  'New record:',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text('Teacher: $currentTeacherName'),
                Text('Group: $currentGroupName'),
                Text('Team: $currentTeamName'),
                const SizedBox(height: 18),
                const Text(
                  'Do you want to skip the old record or replace it with this new record?',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Skip'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Replace'),
            ),
          ],
        );
      },
    );
  }

  // ============================================================
  // HELPERS
  // ============================================================

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
      ),
    );
  }

  void _showError(String message) {
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Error'),
          content: SelectableText(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  Widget _statCard(
    String title,
    String value,
    IconData icon,
  ) {
    return Container(
      width: 170,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: Theme.of(context).colorScheme.primaryContainer,
      ),
      child: Row(
        children: [
          Icon(icon),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(title),
            ],
          ),
        ],
      ),
    );
  }

  // ============================================================
  // UI
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final teamNames = _students
        .map((student) => student['teamName'].toString())
        .toSet()
        .toList();

    final leaders = _students
        .where((student) => student['isTeamLeader'] == true)
        .length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Import Students & Teams'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 980), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: double.infinity, padding: const EdgeInsets.all(24), decoration: BoxDecoration(gradient: const LinearGradient(colors: [LabColors.navy, Color(0xFF40359B)]), borderRadius: BorderRadius.circular(16)), child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.upload_file_rounded, size: 30, color: Color(0xFFC7D2FE)), SizedBox(height: 12),
              Text('Import student data', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)), SizedBox(height: 6),
              Text('Choose a teacher and batch, upload your Excel file, then review the preview before importing.', style: TextStyle(color: Color(0xFFD6DDF0))),
            ])),
            const SizedBox(height: 18),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Chip(avatar: Icon(_selectedTeacherName != null ? Icons.check_circle : Icons.looks_one_outlined, size: 18), label: const Text('Teacher')),
              Chip(avatar: Icon(_selectedGroupName != null ? Icons.check_circle : Icons.looks_two_outlined, size: 18), label: const Text('Batch')),
              Chip(avatar: Icon(_students.isNotEmpty ? Icons.check_circle : Icons.looks_3_outlined, size: 18), label: const Text('Upload')),
              const Chip(avatar: Icon(Icons.fact_check_outlined, size: 18), label: Text('Review & import')),
            ]),
            const SizedBox(height: 16),
            // ------------------------------------------------------
            // TEACHER
            // ------------------------------------------------------

            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '1. Teacher',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _isTeacher
                          ? 'Students will be imported only under your teacher account.'
                          : 'Admin can select any teacher and import students for that teacher.',
                      style: TextStyle(
                        color: Colors.grey.shade700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _selectedTeacherName ??
                                'No teacher selected',
                            style: TextStyle(
                              fontSize: 16,
                              color: _selectedTeacherName == null
                                  ? Colors.grey
                                  : null,
                            ),
                          ),
                        ),
                        if (_isAdmin)
                          ElevatedButton.icon(
                            onPressed: _selectTeacher,
                            icon: const Icon(Icons.person),
                            label: const Text('Select / Add Teacher'),
                          )
                        else
                          const Chip(
                            avatar: Icon(Icons.lock_outline, size: 18),
                            label: Text('Locked to logged-in teacher'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            // ------------------------------------------------------
            // GROUP
            // ------------------------------------------------------

            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '2. Academic Group',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _selectedGroupName ??
                                'No group selected',
                            style: TextStyle(
                              fontSize: 16,
                              color: _selectedGroupName == null
                                  ? Colors.grey
                                  : null,
                            ),
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: _selectOrCreateGroup,
                          icon: const Icon(Icons.groups),
                          label: const Text('Select / Create Group'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            // ------------------------------------------------------
            // EXCEL
            // ------------------------------------------------------

            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '3. Excel File',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Worksheet: TeamDetails',
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Automatic mapping: Team | TL | Roll No. | Name | Email',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Extra title/instruction rows are ignored. The column headings are detected automatically, so the note “Don\'t alter these; they get filled automatically!” is not required.',
                      style: TextStyle(
                        color: Colors.grey.shade700,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        ElevatedButton.icon(
                          onPressed: _reading ? null : _pickExcel,
                          icon: const Icon(Icons.upload_file),
                          label: Text(
                            _reading
                                ? 'Reading...'
                                : 'Choose Excel',
                          ),
                        ),
                        const SizedBox(width: 16),
                        if (_fileName != null)
                          Expanded(
                            child: Text(
                              _fileName!,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            // ------------------------------------------------------
            // PREVIEW
            // ------------------------------------------------------

            if (_students.isNotEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '4. Import Preview',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          _statCard(
                            'Students',
                            '${_students.length}',
                            Icons.people,
                          ),
                          _statCard(
                            'Teams',
                            '${teamNames.length}',
                            Icons.groups,
                          ),
                          _statCard(
                            'Team Leaders',
                            '$leaders',
                            Icons.star,
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      const Divider(),
                      const SizedBox(height: 10),

                      ...teamNames.map((teamName) {
                        final members = _students
                            .where(
                              (student) =>
                                  student['teamName'] == teamName,
                            )
                            .toList();

                        final leader = members.where(
                          (student) =>
                              student['isTeamLeader'] == true,
                        );

                        return ExpansionTile(
                          leading: const Icon(Icons.groups),
                          title: Text(
                            teamName,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          subtitle: Text(
                            '${members.length} students'
                            '${leader.isNotEmpty ? ' • Team Leader: ${leader.first['name']}' : ''}',
                          ),
                          children: [
                            ...members.map((student) {
                              final roll =
                                  student['rollNumber'].toString();

                              return ListTile(
                                leading: CircleAvatar(
                                  child: Text(
                                    roll.length > 3
                                        ? roll.substring(roll.length - 3)
                                        : roll,
                                  ),
                                ),
                                title: Text(
                                  student['name'].toString(),
                                ),
                                subtitle: Text(
                                  'Roll: $roll'
                                  '${student['email'].toString().isNotEmpty ? '\n${student['email']}' : ''}',
                                ),
                                trailing:
                                    student['isTeamLeader'] == true
                                        ? const Chip(
                                            avatar: Icon(
                                              Icons.star,
                                              size: 16,
                                            ),
                                            label: Text('TL'),
                                          )
                                        : null,
                              );
                            }),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
              ),

            const SizedBox(height: 24),

            // ------------------------------------------------------
            // UPLOAD
            // ------------------------------------------------------

            if (_students.isNotEmpty)
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton.icon(
                  onPressed: _uploading ? null : _uploadData,
                  icon: _uploading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(Icons.cloud_upload),
                  label: Text(
                    _uploading
                        ? 'Uploading...'
                        : 'Upload to Firebase',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          ],
        ))),
      ),
    );
  }
}
