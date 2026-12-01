import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart' show Excel, Sheet, CellValue, TextCellValue, IntCellValue, DoubleCellValue, CellIndex, CellStyle;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../models/report_evaluation.dart';
import '../services/app_session.dart';

typedef ReportStudent = QueryDocumentSnapshot<Map<String, dynamic>>;

/// Receives only students already filtered by ReportsScreen (teacher, batch, team).
class ReportExportDialog extends StatefulWidget {
  final List<ReportStudent> students;
  final ReportStudent? selectedStudent;
  final String batch;
  final String team;

  const ReportExportDialog({super.key, required this.students,
    required this.selectedStudent, required this.batch, required this.team});

  @override
  State<ReportExportDialog> createState() => _ReportExportDialogState();
}

class _ReportExportDialogState extends State<ReportExportDialog> {
  final _db = FirebaseFirestore.instance;
  final _evaluations = <String, List<ReportEvaluation>>{};
  final _activities = <String, String>{};
  late final String _userId = AppSession.userId;
  late final UserRole? _role = AppSession.role;
  late final Future<void> _loading = _loadEvaluations();
  bool _single = false;
  bool _attendance = false;
  bool _includeCriteria = true;
  bool _busy = false;
  String? _activity;
  String? _error;
  final _excludedCriteria = <String>{};

  List<ReportStudent> get _scope => _single && widget.selectedStudent != null
      ? [widget.selectedStudent!] : widget.students;

  bool get _sameSession => AppSession.isLoggedIn && AppSession.userId == _userId && AppSession.role == _role;

  @override
  void initState() {
    super.initState();
    // Initialize session before any async reads.
    _single = widget.students.isEmpty && widget.selectedStudent != null;
  }

  Future<void> _loadEvaluations() async {
    if (!_sameSession) throw StateError('Please sign in again.');
    final unique = <String, ReportStudent>{for (final s in widget.students) s.id: s};
    final selected = widget.selectedStudent;
    if (selected != null) unique[selected.id] = selected;
    final students = unique.values.toList();
    // Use the same per-student query as the existing reports, in small batches.
    for (var i = 0; i < students.length; i += 10) {
      await Future.wait(students.skip(i).take(10).map((student) async {
        final result = await _db.collection('evaluations')
            .where('studentId', isEqualTo: student.id).get();
        final records = result.docs.map((d) => ReportEvaluation.fromMap(d.data())).toList()
          ..sort((a, b) => a.activityName.compareTo(b.activityName));
        _evaluations[student.id] = records;
        for (final record in records) {
          _activities[record.activityKey] = record.activityName;
        }
      }));
    }
    if (!_sameSession) throw StateError('Session changed. Please open Reports again.');
  }

  List<ReportEvaluation> _records(ReportStudent student) =>
      (_evaluations[student.id] ?? []).where((e) => _activity == null || e.activityKey == _activity).toList();

  Map<String, ReportCriterion> get _columns {
    final result = <String, ReportCriterion>{};
    for (final student in _scope) {
      for (final evaluation in _records(student)) {
        for (final criterion in evaluation.criteria) {
          result[criterion.columnKey] = criterion;
        }
      }
    }
    return result;
  }

  List<CellValue?> _studentCells(ReportStudent student) => [
    TextCellValue(reportText(student.data()['rollNumber'], student.id)),
    TextCellValue(reportText(student.data()['name'])),
    TextCellValue(reportText(student.data()['groupName'], 'Unknown Batch')),
    TextCellValue(reportText(student.data()['teamName'], 'Unassigned Team')),
  ];

  CellValue? _numeric(double? value) => value == null ? null
      : value == value.roundToDouble() ? IntCellValue(value.toInt()) : DoubleCellValue(value);

  void _header(Sheet sheet, List<String> labels) {
    sheet.appendRow(labels.map<CellValue?>((s) => TextCellValue(s)).toList());
    for (var i = 0; i < labels.length; i++) {
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0)).cellStyle =
          CellStyle(bold: true);
      sheet.setColumnWidth(i, (labels[i].length + 4).clamp(16, 48).toDouble());
    }
  }

  Future<void> _export() async {
    if (_busy || _scope.isEmpty) return;
    setState(() { _busy = true; _error = null; });
    try {
      if (!_sameSession) throw StateError('Please sign in again.');
      final students = List<ReportStudent>.of(_scope);
      final columns = _includeCriteria
          ? _columns.entries.where((e) => !_excludedCriteria.contains(e.key)).toList()
          : <MapEntry<String, ReportCriterion>>[];
      final excel = Excel.createExcel();
      final sheet = excel['Evaluations'];
      final labelCounts = <String, int>{};
      for (final c in columns) {
        labelCounts.update(c.value.label, (count) => count + 1, ifAbsent: () => 1);
      }
      _header(sheet, [
        'Roll Number', 'Student Name', 'Batch', 'Team', 'Lab Activity', 'Status',
        ...columns.map((c) => labelCounts[c.value.label]! > 1
            ? '${c.value.label} [${c.value.id}]' : c.value.label),
        'Total Marks', 'Maximum Marks', 'Percentage (%)', 'Remarks',
      ]);
      for (final student in students) {
        final records = _records(student);
        if (records.isEmpty) {
          sheet.appendRow([..._studentCells(student),
            TextCellValue(_activity == null ? 'All recorded activities' : _activities[_activity]!),
            TextCellValue('Not evaluated'), ...List<CellValue?>.filled(columns.length + 4, null)]);
          continue;
        }
        for (final record in records) {
          final marks = {for (final criterion in record.criteria) criterion.columnKey: criterion.score};
          final total = record.total;
          final max = record.maximum;
          sheet.appendRow([
            ..._studentCells(student), TextCellValue(record.activityName), TextCellValue('Evaluated'),
            ...columns.map((c) => _numeric(marks[c.key])),
            _numeric(total), _numeric(max),
            _numeric(total != null && max != null && max > 0 ? double.parse((total / max * 100).toStringAsFixed(2)) : null),
            TextCellValue(reportText(record.data['remarks'])),
          ]);
        }
      }
      if (_attendance) {
        final attendance = excel['Attendance'];
        _header(attendance, ['Roll Number', 'Student Name', 'Batch', 'Team',
          'Recorded Classes', 'Present', 'Absent', 'Attendance (%)']);
        for (var i = 0; i < students.length; i += 10) {
          final chunk = students.skip(i).take(10).toList();
          final results = await Future.wait(chunk.map((s) => _db.collection('attendance').where('studentId', isEqualTo: s.id).get()));
          for (var j = 0; j < chunk.length; j++) {
            final records = results[j].docs;
            final present = records.where((d) => d.data()['present'] == true).length;
            attendance.appendRow([..._studentCells(chunk[j]), IntCellValue(records.length),
              IntCellValue(present), IntCellValue(records.length - present),
              _numeric(records.isEmpty ? null : double.parse((100 * present / records.length).toStringAsFixed(2)))]);
          }
        }
      }
      excel.setDefaultSheet('Evaluations');
      if (excel.tables.containsKey('Sheet1')) excel.delete('Sheet1');
      if (!mounted) return;
      if (!_sameSession) throw StateError('Session changed. Please open Reports again.');
      final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
      final fileName = 'Lab_Report_$stamp.xlsx';
      final bytes = excel.encode();
      if (bytes == null || bytes.isEmpty) throw StateError('Unable to generate workbook.');
      final result = await FilePicker.saveFile(fileName: fileName,
        bytes: Uint8List.fromList(bytes),
        mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
      if (!mounted) return;
      if (result != null || kIsWeb) {
        setState(() => _busy = false);
        Navigator.of(context).pop(true);
      } else {
        setState(() => _busy = false);
      }
    } catch (e) {
      if (mounted) setState(() { _busy = false; _error = 'Export failed: $e'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: const Text('Export Excel Report'),
        content: SizedBox(width: 460, child: FutureBuilder<void>(
          future: _loading,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
            }
            if (snapshot.hasError) return Text('Unable to load evaluations: ${snapshot.error}');
            final activityKeys = <String>{for (final s in _scope) for (final e in _evaluations[s.id] ?? <ReportEvaluation>[]) e.activityKey}.toList()
              ..sort((a, b) => _activities[a]!.compareTo(_activities[b]!));
            final columns = _columns;
            return SingleChildScrollView(child: Column(
              mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Batch: ${widget.batch.isEmpty ? 'All Batches' : widget.batch} • ${widget.team}'),
                const SizedBox(height: 16),
                DropdownButtonFormField<bool>(
                  value: _single,
                  decoration: const InputDecoration(labelText: 'Students', border: OutlineInputBorder()),
                  items: [
                    DropdownMenuItem(value: false, child: Text('Filtered students (${widget.students.length})')),
                    if (widget.selectedStudent != null)
                      DropdownMenuItem(value: true, child: Text('Selected student')),
                  ],
                  onChanged: _busy ? null : (v) => setState(() { _single = v ?? false; _activity = null; _excludedCriteria.clear(); }),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey(_single),
                  value: _activity ?? '', isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Lab activity', border: OutlineInputBorder()),
                  items: [const DropdownMenuItem(value: '', child: Text('All recorded activities')),
                    ...activityKeys.map((key) => DropdownMenuItem(value: key, child: Text(_activities[key]!, overflow: TextOverflow.ellipsis)))],
                  onChanged: _busy ? null : (v) => setState(() { _activity = v == null || v.isEmpty ? null : v; _excludedCriteria.clear(); }),
                ),
                CheckboxListTile(contentPadding: EdgeInsets.zero, title: const Text('Include criterion-wise marks'),
                  value: _includeCriteria, onChanged: _busy ? null : (v) => setState(() => _includeCriteria = v ?? false)),
                if (_includeCriteria && columns.isNotEmpty)
                  ...columns.entries.map((c) => CheckboxListTile(dense: true,
                    contentPadding: const EdgeInsets.only(left: 16), title: Text(c.value.label),
                    value: !_excludedCriteria.contains(c.key), onChanged: _busy ? null : (v) => setState(() {
                      if (v == true) { _excludedCriteria.remove(c.key); } else { _excludedCriteria.add(c.key); }
                    }))),
                CheckboxListTile(contentPadding: EdgeInsets.zero, title: const Text('Include attendance summary'),
                  subtitle: const Text('All recorded dates, on a separate worksheet'),
                  value: _attendance, onChanged: _busy ? null : (v) => setState(() => _attendance = v ?? false)),
                const Text('Totals always include the full saved rubric. Blank marks mean not recorded, not zero.'),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
              ],
            ));
          },
        )),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FutureBuilder<void>(future: _loading, builder: (context, snapshot) => FilledButton.icon(
            onPressed: _busy || snapshot.connectionState != ConnectionState.done || snapshot.hasError || _scope.isEmpty ? null : _export,
            icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.download),
            label: Text(_busy ? 'Exporting...' : 'Export .xlsx'),
          )),
        ],
      ),
    );
  }
}
