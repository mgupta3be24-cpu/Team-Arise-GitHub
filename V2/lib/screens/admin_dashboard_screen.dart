import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/app_session.dart';
import '../labflow_ui.dart';
import 'excel_import_screen.dart';
import 'teacher_account_dialog.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key, required this.onLogout});
  final VoidCallback onLogout;

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final _db = FirebaseFirestore.instance;
  String _search = '';
  late final _teachersStream = _db.collection('teachers').snapshots();
  final Set<String> _busy = {};

  Future<void> _setActive(TeacherDocument doc, bool active) async {
    if (!AppSession.isAdmin || _busy.contains(doc.id)) return;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(active ? 'Enable teacher?' : 'Disable teacher?'),
      content: Text(active ? 'Allow ${teacherDisplayName(doc)} to sign in again.' : 'Prevent new logins for ${teacherDisplayName(doc)}. Their records will not be deleted.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm'))],
    ));
    if (!mounted || confirmed != true || !AppSession.isAdmin) return;
    setState(() => _busy.add(doc.id));
    try {
      await doc.reference.update({'active': active, 'updatedAt': FieldValue.serverTimestamp()});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Unable to update account: $e')));
    } finally {
      if (mounted) setState(() => _busy.remove(doc.id));
    }
  }

  void _import([TeacherDocument? doc]) {
    if (!AppSession.isAdmin) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExcelImportScreen(
      teacherId: doc == null ? null : teacherRecordId(doc),
      teacherName: doc == null ? null : teacherDisplayName(doc),
    )));
  }

  void _deletedStudents() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _RemovedStudentsScreen()));

  void _lockedMarks() {
    if (!AppSession.isAdmin) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _LockedMarksScreen()));
  }

  Widget _sidebar({VoidCallback? close}) => LabSidebar(
    name: 'Admin', role: 'Administrator', onLogout: widget.onLogout,
    items: [
      LabNavItem('Manage teachers', Icons.people_outline, () { close?.call(); }, selected: true),
      LabNavItem('Add teacher', Icons.person_add_outlined, () { close?.call(); showTeacherAccountDialog(context); }),
      LabNavItem('Import Excel', Icons.upload_file_outlined, () { close?.call(); _import(); }),
      LabNavItem('Deleted students', Icons.restore_from_trash_outlined, () { close?.call(); _deletedStudents(); }),
      LabNavItem('Locked marks', Icons.lock_outline, () { close?.call(); _lockedMarks(); }),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (!AppSession.isAdmin) return const Scaffold(body: Center(child: Text('Administrator access required.')));
    return LayoutBuilder(builder: (context, constraints) {
      final desktop = constraints.maxWidth >= 850;
      return Scaffold(
        drawer: desktop ? null : Drawer(width: 232, child: Builder(builder: (ctx) => _sidebar(close: () => Navigator.of(ctx).pop()))),
        body: Row(children: [
          if (desktop) _sidebar(),
          Expanded(child: Column(children: [
            Container(color: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: SafeArea(bottom: false, child: Row(children: [
              if (!desktop) Builder(builder: (ctx) => IconButton(tooltip: 'Open navigation', icon: const Icon(Icons.menu), onPressed: () => Scaffold.of(ctx).openDrawer())),
              const Expanded(child: Text('Admin workspace', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
              const CircleAvatar(radius: 16, backgroundColor: Color(0xFFEEF0FF), child: Icon(Icons.admin_panel_settings_outlined, size: 19, color: LabColors.primary)),
              const SizedBox(width: 9), const Text('Admin', style: TextStyle(fontWeight: FontWeight.w600)),
            ]))),
            const Divider(),
            Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _teachersStream,
              builder: (context, snapshot) {
                if (snapshot.hasError) return Center(child: Text('Unable to load teachers: ${snapshot.error}'));
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final all = snapshot.data!.docs.toList()..sort((a,b) => teacherDisplayName(a).toLowerCase().compareTo(teacherDisplayName(b).toLowerCase()));
                final active = all.where((d) => d.data()['active'] != false).length;
                final incomplete = all.where((d) => !teacherHasCredentials(d)).length;
                final filtered = all.where((d) => '${teacherDisplayName(d)} ${teacherLoginId(d)}'.toLowerCase().contains(_search)).toList();
                return ListView(padding: const EdgeInsets.all(22), children: [
                  Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Admin dashboard', style: Theme.of(context).textTheme.headlineSmall), const SizedBox(height: 5), const Text('Manage teacher accounts and recover deleted students.', style: TextStyle(color: LabColors.muted))]),
                    FilledButton.icon(onPressed: () async { await showTeacherAccountDialog(context); }, icon: const Icon(Icons.person_add_outlined), label: const Text('Add teacher')),
                  ]),
                  const SizedBox(height: 22),
                  LabStatGrid(children: [
                    LabStat(label: 'Total teachers', value: '${all.length}', icon: Icons.people_outline),
                    LabStat(label: 'Enabled accounts', value: '$active', icon: Icons.check_circle_outline, color: LabColors.green),
                    LabStat(label: 'Disabled accounts', value: '${all.length-active}', icon: Icons.block_outlined, color: const Color(0xFF64748B)),
                    LabStat(label: 'Setup required', value: '$incomplete', icon: Icons.key_outlined, color: const Color(0xFFD97706)),
                  ]),
                  const SizedBox(height: 18),
                  Wrap(spacing: 9, runSpacing: 9, children: [OutlinedButton.icon(onPressed: () => _import(), icon: const Icon(Icons.upload_file_outlined), label: const Text('Import Excel')), OutlinedButton.icon(onPressed: _deletedStudents, icon: const Icon(Icons.restore_from_trash_outlined), label: const Text('Deleted students')), OutlinedButton.icon(onPressed: _lockedMarks, icon: const Icon(Icons.lock_outline), label: const Text('Locked marks'))]),
                  const SizedBox(height: 22),
                  Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [Text('Manage teachers', style: Theme.of(context).textTheme.titleLarge), SizedBox(width: 260, child: TextField(onChanged: (value) => setState(() => _search = value.trim().toLowerCase()), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search teacher name or ID')))]),
                    const SizedBox(height: 12), const Divider(),
                    if (filtered.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('No teachers found.')),
                    for (final doc in filtered) ...[_teacherRow(doc), const Divider()],
                  ]))),
                ]);
              },
            )),
          ])),
        ]),
      );
    });
  }

  Widget _teacherRow(TeacherDocument doc) {
    final active = doc.data()['active'] != false;
    final ready = teacherHasCredentials(doc);
    final name = teacherDisplayName(doc);
    final profile = Row(children: [
      CircleAvatar(radius: 20, backgroundColor: const Color(0xFFEEF0FF), child: Text(name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(), style: const TextStyle(color: LabColors.primary, fontWeight: FontWeight.w700))),
      const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(name, style: const TextStyle(fontWeight: FontWeight.w700)), const SizedBox(height: 3), SelectableText(teacherIdLabel(doc), style: const TextStyle(color: LabColors.muted, fontSize: 12))])),
    ]);
    final status = Wrap(spacing: 6, runSpacing: 5, children: [
      _status(active ? 'Enabled' : 'Disabled', active ? LabColors.green : LabColors.muted),
      _status(ready ? 'Login ready' : 'Setup required', ready ? LabColors.green : const Color(0xFFD97706)),
    ]);
    final actions = Wrap(spacing: 6, runSpacing: 7, children: [
      OutlinedButton.icon(onPressed: _busy.contains(doc.id) ? null : () async { await showTeacherAccountDialog(context, existing: doc); }, icon: const Icon(Icons.key, size: 17), label: Text(ready ? 'Reset password' : 'Set password')),
      OutlinedButton(onPressed: _busy.contains(doc.id) ? null : () => _setActive(doc, !active), child: Text(active ? 'Disable' : 'Enable')),
      if (active && ready) OutlinedButton.icon(onPressed: () => _import(doc), icon: const Icon(Icons.upload_file_outlined, size: 17), label: const Text('Import')),
    ]);
    return Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 900) return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [profile, const SizedBox(height: 9), status, const SizedBox(height: 9), actions]);
      return Row(children: [Expanded(flex: 3, child: profile), const SizedBox(width: 10), Expanded(flex: 2, child: status), const SizedBox(width: 10), Expanded(flex: 5, child: actions)]);
    }));
  }

  Widget _status(String label, Color color) => Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: color.withOpacity(.09), borderRadius: BorderRadius.circular(6)), child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 11)));
}


/// Recovery only: no editing, evaluation or permanent deletion.
class _RemovedStudentsScreen extends StatefulWidget {
  const _RemovedStudentsScreen();

  @override
  State<_RemovedStudentsScreen> createState() => _RemovedStudentsScreenState();
}

class _RemovedStudentsScreenState extends State<_RemovedStudentsScreen> {
  final _db = FirebaseFirestore.instance;
  late final _removedStream = _db.collection('students').where('active', isEqualTo: false).snapshots();
  final _busy = <String>{};
  String _search = '';

  Future<void> _restore(QueryDocumentSnapshot<Map<String, dynamic>> doc) async {
    if (!AppSession.isAdmin || _busy.contains(doc.id)) return;
    final name = doc.data()['name']?.toString() ?? doc.id;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Restore student?'),
      content: Text('Restore $name to the original student list? Existing records will be retained.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Restore'))],
    ));
    if (!mounted || confirmed != true || !AppSession.isAdmin) return;
    setState(() => _busy.add(doc.id));
    try {
      await _db.runTransaction((transaction) async {
        final current = await transaction.get(doc.reference);
        if (!AppSession.isAdmin) throw StateError('Admin session ended.');
        if (!current.exists || current.data()?['active'] != false) throw StateError('Student is no longer in the recovery list.');
        transaction.update(doc.reference, {
          'active': true,
          'restoredAt': FieldValue.serverTimestamp(),
          'restoredBy': AppSession.userId,
          'restoredByName': AppSession.userName,
        });
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$name restored.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Unable to restore student: $e')));
    } finally {
      if (mounted) setState(() => _busy.remove(doc.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.isAdmin) return const Scaffold(body: Center(child: Text('Administrator access required.')));
    return Scaffold(
      appBar: AppBar(title: const Text('Deleted Students')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _removedStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Center(child: Text('Unable to load deleted students: ${snapshot.error}'));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final docs = snapshot.data!.docs.where((doc) {
            final d = doc.data();
            return '${d['name']} ${d['rollNumber']} ${d['teacherName']} ${d['groupName']} ${doc.id}'.toLowerCase().contains(_search);
          }).toList()..sort((a, b) => (a.data()['name'] ?? '').toString().compareTo((b.data()['name'] ?? '').toString()));
          return ListView(padding: const EdgeInsets.all(24), children: [
            const Text('Removed students can only be restored by the administrator.'),
            const SizedBox(height: 12),
            TextField(onChanged: (value) => setState(() => _search = value.trim().toLowerCase()), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search name, roll number, teacher or batch', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            if (docs.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No deleted students found.')),
            for (final doc in docs) Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text((doc.data()['name'] ?? doc.id).toString(), style: Theme.of(context).textTheme.titleMedium),
              Text('Roll No: ${doc.data()['rollNumber'] ?? doc.id}'),
              Text('Teacher: ${doc.data()['teacherName'] ?? doc.data()['teacherId'] ?? "—"} • Batch: ${doc.data()['groupName'] ?? "—"}'),
              Text('Removed by: ${doc.data()['deletedByName'] ?? doc.data()['deletedBy'] ?? "—"}'),
              const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: _busy.contains(doc.id) ? null : () => _restore(doc), icon: const Icon(Icons.restore), label: const Text('Restore Student')),
            ]))),
          ]);
        },
      ),
    );
  }
}


/// Reopen only. Admin never edits grades. Legacy student locks are shown
/// only if an older version already created them, so no lock is orphaned.
class _LockedMarksScreen extends StatefulWidget {
  const _LockedMarksScreen();

  @override
  State<_LockedMarksScreen> createState() => _LockedMarksScreenState();
}

class _LockedMarksScreenState extends State<_LockedMarksScreen> {
  final _db = FirebaseFirestore.instance;
  late final _batches = _db.collection('marksLocks').where('locked', isEqualTo: true).snapshots();
  late final _activities = _db.collection('labActivities').where('marksLocked', isEqualTo: true).snapshots();
  late final _legacy = _db.collection('evaluations').where('locked', isEqualTo: true).snapshots();
  bool _busy = false;
  String _search = '';

  String _text(Object? value, [String fallback = '—']) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  String _title(Map<String, dynamic> data, String kind) {
    if (kind == 'batch') return 'All activities • ${_text(data['batchName'])}';
    final activity = _text(data['title'] ?? data['activityName'], 'Lab activity');
    if (kind == 'legacy') return '${_text(data['studentName'])} • $activity';
    return activity;
  }

  Future<void> _reopen(QueryDocumentSnapshot<Map<String, dynamic>> doc, String kind) async {
    if (!AppSession.isAdmin || _busy) return;
    final adminId = AppSession.userId;
    final adminName = AppSession.userName;
    final data = doc.data();
    final title = _title(data, kind);
    final field = kind == 'activity' ? 'marksLocked' : 'locked';
    final controller = TextEditingController();
    String? password;
    try {
      password = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Authorize marks unlock'),
        content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(kind == 'batch' ? 'Reopen batch-wide grading. Any separately locked activities remain locked until individually reopened by an admin.' : kind == 'activity' ? 'Reopen this activity for every student. A batch-wide lock, if present, will still apply.' : 'Remove a legacy student-level lock. Activity and batch locks will still apply.'),
          const SizedBox(height: 12),
          const Text('Saved marks will not change. Enter the current admin password.'),
          const SizedBox(height: 14),
          TextField(controller: controller, obscureText: true, autofocus: true, decoration: const InputDecoration(labelText: 'Admin password', prefixIcon: Icon(Icons.lock_outline)), onSubmitted: (value) { if (value.isNotEmpty) Navigator.pop(ctx, value); }),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton.icon(onPressed: () { if (controller.text.isNotEmpty) Navigator.pop(ctx, controller.text); }, icon: const Icon(Icons.lock_open), label: const Text('Authorize unlock'))],
      ));
    } finally {
      Future<void>.delayed(const Duration(milliseconds: 350), controller.dispose);
    }
    if (!mounted || password == null || password.isEmpty || !AppSession.isAdmin || AppSession.userId != adminId || _busy) return;
    final enteredPassword = password;
    setState(() => _busy = true);
    try {
      await _db.runTransaction((transaction) async {
        final admin = await transaction.get(_db.collection('admins').doc(adminId));
        final current = await transaction.get(doc.reference);
        final adminData = admin.data();
        if (!AppSession.isAdmin || AppSession.userId != adminId || !admin.exists || adminData?['active'] == false || adminData?['password']?.toString() != enteredPassword) throw const _InvalidAdminPassword();
        if (!current.exists || current.data()?[field] != true) throw StateError('This lock is no longer active.');
        if (current.data()?['lockedAt'] != data['lockedAt']) throw StateError('This lock changed. Refresh and authorize the current lock.');
        transaction.update(doc.reference, {field: false, 'unlockedAt': FieldValue.serverTimestamp(), 'unlockedBy': adminId, 'unlockedByName': adminName});
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Reopened: $title. Other active locks still apply.')));
    } on _InvalidAdminPassword {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Incorrect admin password or inactive account. Marks remain locked.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Unable to unlock marks: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _section(String heading, Stream<QuerySnapshot<Map<String, dynamic>>> stream, String kind) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(stream: stream, builder: (context, snapshot) {
      if (snapshot.hasError) return Padding(padding: const EdgeInsets.all(12), child: Text('Unable to load $heading: ${snapshot.error}'));
      if (!snapshot.hasData) return const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator());
      final all = snapshot.data!.docs;
      if (kind == 'legacy' && all.isEmpty) return const SizedBox.shrink();
      final docs = all.where((doc) {
        final d = doc.data();
        return '${_title(d, kind)} ${d['teacherId']} ${d['teacherName']} ${d['batchName']} ${d['groupName']}'.toLowerCase().contains(_search);
      }).toList()..sort((a,b) => _title(a.data(),kind).compareTo(_title(b.data(),kind)));
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 18),
        Text('$heading (${all.length})', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        if (docs.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No matching locks.'))),
        for (final doc in docs) Card(child: Padding(padding: const EdgeInsets.all(16), child: LayoutBuilder(builder: (context, c) {
          final data = doc.data();
          final details = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_title(data, kind), style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text('Teacher: ${_text(data['teacherName'], _text(data['teacherId']))} • Batch: ${_text(data['batchName'] ?? data['groupName'])}'),
            const Text('Locked • Read only'),
          ]);
          final action = OutlinedButton.icon(onPressed: _busy ? null : () => _reopen(doc, kind), icon: const Icon(Icons.lock_open), label: Text(kind == 'batch' ? 'Reopen batch' : kind == 'activity' ? 'Reopen activity' : 'Reopen legacy record'));
          return c.maxWidth < 600 ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [details, const SizedBox(height: 10), action]) : Row(children: [const Icon(Icons.lock_outline, color: LabColors.primary), const SizedBox(width: 14), Expanded(child: details), action]);
        }))),
      ]);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!AppSession.isAdmin) return const Scaffold(body: Center(child: Text('Administrator access required.')));
    return Scaffold(appBar: AppBar(title: const Text('Locked Marks')), body: ListView(padding: const EdgeInsets.all(24), children: [
      Text('Finalized marks', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 6),
      const Text('Reopen a whole batch or activity only after admin password verification.'),
      const SizedBox(height: 16),
      TextField(onChanged: (value) => setState(() => _search = value.trim().toLowerCase()), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search teacher, batch or activity')),
      _section('Locked batches', _batches, 'batch'),
      _section('Separately locked activities', _activities, 'activity'),
      _section('Legacy student locks (older version only)', _legacy, 'legacy'),
    ]));
  }
}

class _InvalidAdminPassword implements Exception {
  const _InvalidAdminPassword();
}
