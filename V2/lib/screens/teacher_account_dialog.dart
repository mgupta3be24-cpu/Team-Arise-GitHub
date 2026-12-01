import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_session.dart';

typedef TeacherDocument = QueryDocumentSnapshot<Map<String, dynamic>>;

String teacherRecordId(DocumentSnapshot<Map<String, dynamic>> doc) {
  final id = doc.data()?['teacherId']?.toString().trim() ?? '';
  return id.isEmpty ? doc.id : id;
}

final _sequentialTeacherId = RegExp(r'^T[0-9]{3,}$');

String teacherLoginId(DocumentSnapshot<Map<String, dynamic>> doc) {
  final alias = doc.data()?['loginId']?.toString().trim() ?? '';
  return alias.isEmpty ? teacherRecordId(doc) : alias;
}

String teacherIdLabel(DocumentSnapshot<Map<String, dynamic>> doc) {
  final id = teacherLoginId(doc);
  return _sequentialTeacherId.hasMatch(id) ? id : 'Short ID not assigned';
}

String teacherDisplayName(DocumentSnapshot<Map<String, dynamic>> doc) {
  final data = doc.data() ?? <String, dynamic>{};
  final name = (data['name'] ?? data['teacherName'] ?? '').toString().trim();
  return name.isEmpty ? 'Unnamed teacher' : name;
}

bool teacherHasCredentials(DocumentSnapshot<Map<String, dynamic>> doc) =>
    (doc.data()?['password']?.toString() ?? '').trim().isNotEmpty;

class TeacherAccountResult {
  const TeacherAccountResult(this.id, this.name);
  final String id;
  final String name;
}

/// Shared account creation/reset dialog for admin management and Excel import.
/// Existing records retain their document ID and ownership key.
Future<TeacherAccountResult?> showTeacherAccountDialog(
  BuildContext context, {
  TeacherDocument? existing,
}) async {
  if (!AppSession.isAdmin) return null;
  final result = await showDialog<TeacherAccountResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _TeacherAccountDialog(existing: existing),
  );
  return result;
}

class _TeacherAccountDialog extends StatefulWidget {
  const _TeacherAccountDialog({this.existing});
  final TeacherDocument? existing;

  @override
  State<_TeacherAccountDialog> createState() => _TeacherAccountDialogState();
}

class _TeacherAccountDialogState extends State<_TeacherAccountDialog> {
  final _db = FirebaseFirestore.instance;
  final _form = GlobalKey<FormState>();
  String? _loginId;
  String? _recordId;
  late final TextEditingController _name;
  late final TextEditingController _password;
  bool _saving = false;
  bool _saved = false;
  bool _visible = true;
  String? _error;

  String _generatePassword() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#%';
    final random = Random.secure();
    return List.generate(16, (_) => chars[random.nextInt(chars.length)]).join();
  }

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final oldId = existing == null ? '' : teacherLoginId(existing);
    _loginId = _sequentialTeacherId.hasMatch(oldId) ? oldId : null;
    _name = TextEditingController(text: existing == null ? '' : teacherDisplayName(existing));
    _password = TextEditingController(text: _generatePassword());
  }

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || _saved || !AppSession.isAdmin || !_form.currentState!.validate()) return;
    setState(() { _saving = true; _error = null; });
    try {
      final teachers = _db.collection('teachers');
      final existing = widget.existing;
      final name = _name.text.trim();
      final password = _password.text;
      // Seed the counter from existing IDs, including disabled and legacy accounts.
      final all = await teachers.get();
      final occupied = <String>{};
      int highest = 0;
      for (final doc in all.docs) {
        if (existing == null && teacherDisplayName(doc).toLowerCase() == name.toLowerCase()) {
          throw StateError('A teacher with this name already exists. Use the existing account.');
        }
        for (final id in [doc.id, teacherRecordId(doc), teacherLoginId(doc)]) {
          if (doc.id != existing?.id) occupied.add(id);
          if (_sequentialTeacherId.hasMatch(id)) {
            highest = max(highest, int.parse(id.substring(1)));
          }
        }
      }
      if (!AppSession.isAdmin) throw StateError('Admin session ended.');
      final counter = _db.collection('teacherCounters').doc('sequence');
      final saved = await _db.runTransaction<List<String>>((transaction) async {
        final current = existing == null ? null : await transaction.get(existing.reference);
        if (existing != null && current?.exists != true) {
          throw StateError('This teacher account no longer exists.');
        }
        final oldId = current == null ? '' : teacherLoginId(current);
        final keepId = _sequentialTeacherId.hasMatch(oldId);
        final counterDoc = await transaction.get(counter);
        final last = (counterDoc.data()?['lastNumber'] as num?)?.toInt() ?? 0;
        int next = max(highest, last);
        String loginId = oldId;
        if (!keepId) {
          // The transaction serializes allocations from both admin entry points.
          while (true) {
            next++;
            loginId = 'T${next.toString().padLeft(3, '0')}';
            if (occupied.contains(loginId)) continue;
            final direct = await transaction.get(teachers.doc(loginId));
            final admin = await transaction.get(_db.collection('admins').doc(loginId));
            if (!direct.exists && !admin.exists) break;
          }
        } else {
          final direct = await transaction.get(teachers.doc(loginId));
          final admin = await transaction.get(_db.collection('admins').doc(loginId));
          if (occupied.contains(loginId) || admin.exists || (direct.exists && direct.id != existing?.id)) {
            throw StateError('This login ID is already used by another account.');
          }
        }
        final ref = existing?.reference ?? teachers.doc(loginId);
        final recordId = current == null ? loginId : teacherRecordId(current);
        if (!AppSession.isAdmin) throw StateError('Admin session ended.');
        transaction.set(ref, {
          // Keep legacy ownership references unchanged. loginId is the public sign-in ID.
          'teacherId': recordId,
          'loginId': loginId,
          'password': password,
          if (existing == null) ...{
            'name': name,
            'teacherName': name,
            'active': true,
            'createdAt': FieldValue.serverTimestamp(),
          },
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        if (!keepId || last < highest) {
          transaction.set(counter, {'lastNumber': next}, SetOptions(merge: true));
        }
        return [loginId, recordId];
      });
      _loginId = saved[0];
      _recordId = saved[1];
      if (!mounted) return;
      setState(() { _saved = true; _saving = false; _visible = true; });
    } catch (e) {
      if (mounted) setState(() { _saving = false; _error = 'Unable to save teacher: $e'; });
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: 'Teacher: ${_name.text.trim()}\nTeacher ID: $_loginId\nPassword: ${_password.text}'));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Login credentials copied. Share privately.')));
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return PopScope(
      canPop: !_saving && !_saved,
      child: AlertDialog(
        title: Text(_saved ? 'Teacher login saved' : editing ? 'Set / reset password' : 'Add Teacher'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_saved) ...[
                    const Text('Copy these credentials and share them privately with the teacher.'),
                    const SizedBox(height: 16),
                    SelectableText('Teacher: ${_name.text.trim()}'),
                    const SizedBox(height: 8),
                    SelectableText('Teacher ID: $_loginId'),
                    const SizedBox(height: 8),
                    SelectableText('Password: ${_password.text}'),
                  ] else ...[
                    TextFormField(
                      controller: _name,
                      readOnly: editing || _saving,
                      decoration: const InputDecoration(labelText: 'Teacher name', border: OutlineInputBorder()),
                      validator: (value) => (value ?? '').trim().isEmpty ? 'Enter teacher name' : null,
                    ),
                    const SizedBox(height: 16),
                    const Text('Teacher ID'),
                    const SizedBox(height: 4),
                    SelectableText(_loginId ?? 'Assigned automatically on save (e.g. T002)', style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _password,
                      readOnly: _saving,
                      obscureText: !_visible,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: 'Password', border: const OutlineInputBorder(),
                        suffixIcon: IconButton(onPressed: () => setState(() => _visible = !_visible), icon: Icon(_visible ? Icons.visibility_off : Icons.visibility)),
                      ),
                      validator: (value) {
                        final p = value ?? '';
                        if (p.trim().isEmpty) return 'Enter password';
                        if (p.trim() != p) return 'Remove leading or trailing spaces';
                        return null;
                      },
                    ),
                    TextButton.icon(onPressed: _saving ? null : () => setState(() { _password.text = _generatePassword(); _visible = true; }), icon: const Icon(Icons.refresh), label: const Text('Generate password')),
                    if (editing) const Text('Student records will stay unchanged. A short login ID will be assigned if needed.'),
                    if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: _saved ? [
          TextButton.icon(onPressed: _copy, icon: const Icon(Icons.copy), label: const Text('Copy credentials')),
          FilledButton(onPressed: () => Navigator.of(context).pop(TeacherAccountResult(_recordId!, _name.text.trim())), child: const Text('Done')),
        ] : [
          TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : editing ? 'Save password' : 'Create teacher')),
        ],
      ),
    );
  }
}

