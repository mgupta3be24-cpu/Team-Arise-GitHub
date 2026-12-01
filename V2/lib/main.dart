import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'screens/reports_screen.dart'; 
import 'firebase_options.dart';
import 'labflow_ui.dart';
import 'labflow_charts.dart';
import 'models/report_evaluation.dart';

import 'screens/groups_screen.dart';
import 'screens/students_screen.dart';
import 'screens/excel_import_screen.dart';
import 'screens/lab_activities_screen.dart';
import 'screens/attendance_screen.dart';
import 'screens/evaluation_screen.dart';
import 'screens/admin_dashboard_screen.dart';
import 'services/app_session.dart';
import 'services/batch_session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  runApp(const LabManagementApp());
}

class LabManagementApp extends StatelessWidget {
  const LabManagementApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'LabFlow | Lab Management System',
      theme: labFlowTheme(),
      home: const LoginScreen(),
    );
  }
}


// ============================================================
// LOGIN
// ============================================================

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _idController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _loading = false;
  bool _obscurePassword = true;
  String? _error;

  @override
  void dispose() {
    _idController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_loading) return;
    final id = _idController.text.trim();
    final password = _passwordController.text;

    if (id.isEmpty || password.isEmpty) {
      setState(() => _error = 'Enter ID and password.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final db = FirebaseFirestore.instance;

      // 1) ADMIN LOGIN
      final adminDoc = await db.collection('admins').doc(id).get();

      if (adminDoc.exists) {
        final data = adminDoc.data() ?? <String, dynamic>{};
        final storedPassword = data['password']?.toString() ?? '';

        if (storedPassword == password) {
          BatchSession.clear();
          AppSession.loginAdmin(
            userId: id,
            userName: data['name']?.toString().trim().isNotEmpty == true
                ? data['name'].toString()
                : id,
          );

          if (!mounted) return;
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => const DashboardScreen(),
            ),
          );
          return;
        }
        if (mounted) setState(() => _error = 'Invalid ID or password.');
        return;
      }

      // 2) TEACHER LOGIN
      // Preferred structure:
      // teachers/{teacherId}
      //   name
      //   password
      //   active
      //
      // Compatibility: if an existing teacher document uses an
      // auto-generated Firestore ID, also allow teacherId field.
      DocumentSnapshot<Map<String, dynamic>>? teacherDoc =
          await db.collection('teachers').doc(id).get();

      if (!teacherDoc.exists) {
        final aliases = await db.collection('teachers').where('loginId', isEqualTo: id).limit(2).get();
        if (aliases.docs.length == 1) {
          teacherDoc = aliases.docs.single;
        } else if (aliases.docs.length > 1) {
          if (mounted) setState(() => _error = 'Duplicate teacher login ID. Contact admin.');
          return;
        }
      }
      if (!teacherDoc.exists) {
        final result = await db
            .collection('teachers')
            .where('teacherId', isEqualTo: id)
            .limit(1)
            .get();

        if (result.docs.isNotEmpty) {
          teacherDoc = result.docs.first;
        }
      }

      if (teacherDoc != null && teacherDoc.exists) {
        final data = teacherDoc.data() ?? <String, dynamic>{};
        final storedPassword = data['password']?.toString() ?? '';
        final active = data['active'] != false;

        final alias = data['loginId']?.toString().trim() ?? '';
        if (active && (alias.isEmpty || alias == id) && storedPassword.trim().isNotEmpty && storedPassword == password) {
          BatchSession.clear();
          final actualTeacherId =
              data['teacherId']?.toString().trim().isNotEmpty == true
                  ? data['teacherId'].toString().trim()
                  : teacherDoc.id;

          AppSession.loginTeacher(
            userId: actualTeacherId,
            userName: data['name']?.toString().trim().isNotEmpty == true
                ? data['name'].toString()
                : actualTeacherId,
          );

          if (!mounted) return;
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => const DashboardScreen(),
            ),
          );
          return;
        }
      }

      if (!mounted) return;
      setState(() {
        _error = 'Invalid ID or password.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Login failed.\\n$e';
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 850 && c.maxHeight >= 550;
      final form = Center(child: SingleChildScrollView(padding: const EdgeInsets.all(30), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 390), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!wide) ...[const LabBrand(), const SizedBox(height: 32)],
        const Text('Welcome back', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -1)),
        const SizedBox(height: 8), const Text('Sign in to your academic workspace.', style: TextStyle(color: LabColors.muted, fontSize: 14)),
        const SizedBox(height: 30),
        const Text('Account ID', style: TextStyle(fontWeight: FontWeight.w600)), const SizedBox(height: 8),
        TextField(controller: _idController, enabled: !_loading, textInputAction: TextInputAction.next, decoration: const InputDecoration(hintText: 'Admin ID or Teacher ID', prefixIcon: Icon(Icons.person_outline))),
        const SizedBox(height: 19), const Text('Password', style: TextStyle(fontWeight: FontWeight.w600)), const SizedBox(height: 8),
        TextField(controller: _passwordController, enabled: !_loading, obscureText: _obscurePassword, onSubmitted: (_) => _login(), decoration: InputDecoration(hintText: 'Enter your password', prefixIcon: const Icon(Icons.lock_outline), suffixIcon: IconButton(tooltip: _obscurePassword ? 'Show password' : 'Hide password', onPressed: () => setState(() => _obscurePassword = !_obscurePassword), icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined)))),
        if (_error != null) ...[const SizedBox(height: 14), Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(8)), child: Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C))))],
        const SizedBox(height: 24), SizedBox(height: 48, child: FilledButton(onPressed: _loading ? null : _login, child: _loading ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Sign in  →'))),
        const SizedBox(height: 28), const Text('Smart Lab Management & Continuous Evaluation System', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: LabColors.muted)),
      ]))));
      return Row(children: [
        if (wide) Expanded(child: Container(color: LabColors.navy, padding: const EdgeInsets.all(44), child: SafeArea(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const LabBrand(dark: true), const Spacer(),
          Container(width: 70, height: 70, decoration: BoxDecoration(color: const Color(0xFF303B68), borderRadius: BorderRadius.circular(20)), child: const Icon(Icons.insights_rounded, size: 39, color: Color(0xFFBFC5FF))),
          const SizedBox(height: 26), const Text('Better labs.\nClearer progress.', style: TextStyle(color: Colors.white, fontSize: 42, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -1.4)),
          const SizedBox(height: 18), const Text('Manage academic batches, record attendance and evaluate student performance in one workspace.', style: TextStyle(color: Color(0xFFB9C5DF), fontSize: 17, height: 1.65)),
          const Spacer(), const Text('TEAM ARISE  /  ACADEMIC WORKSPACE', style: TextStyle(color: Color(0xFF91A1C7), letterSpacing: 1.5, fontSize: 11, fontWeight: FontWeight.w600)),
        ])))),
        Expanded(child: ColoredBox(color: Colors.white, child: form)),
      ]);
    }));
  }
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _db = FirebaseFirestore.instance;
  int _section = 0, _generation = 0;
  bool _loading = true, _loaded = false;
  String? _error, _analyticsError;
  List<String> _batches = [];
  String _batch = '';
  List<Map<String, dynamic>> _students = [];
  int _teams = 0, _groups = 0, _activities = 0, _present = 0, _absent = 0, _completed = 0, _expected = 0;
  double? _average;
  Map<String, double> _teamAverages = {};
  Map<String, double> _attendanceTrend = {};
  Map<String, double> _activityTrend = {};
  static const _labels = ['Overview', 'Students', 'Groups & Teams', 'Lab Activities', 'Attendance', 'Evaluation', 'Reports', 'Import Excel'];
  static const _icons = [Icons.space_dashboard_outlined, Icons.people_outline, Icons.groups_outlined, Icons.science_outlined, Icons.calendar_today_outlined, Icons.fact_check_outlined, Icons.bar_chart_rounded, Icons.upload_file_outlined];

  @override
  void initState() {
    super.initState();
    if (AppSession.isTeacher) _load();
  }

  // Each request has a generation guard, so stale batch responses cannot overwrite newer selections.
  Future<void> _load() async {
    if (!mounted || !AppSession.isTeacher) return;
    final generation = ++_generation;
    final userId = AppSession.userId.trim();
    final userName = AppSession.userName.trim();
    final requestedBatch = BatchSession.selectedBatch.trim();
    bool current() => mounted && generation == _generation && AppSession.isTeacher && AppSession.userId.trim() == userId;
    setState(() { _loading = true; _error = null; _analyticsError = null; });
    try {
      final ids = <String>{userId};
      var teacher = await _db.collection('teachers').doc(userId).get();
      if (!teacher.exists) {
        final result = await _db.collection('teachers').where('teacherId', isEqualTo: userId).limit(1).get();
        if (result.docs.isNotEmpty) teacher = result.docs.first;
      }
      if (teacher.exists) {
        ids.add(teacher.id);
        final stored = reportText(teacher.data()?['teacherId']);
        if (stored.isNotEmpty) ids.add(stored);
      }
      final owned = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
      final scoped = await Future.wait(ids.where((id) => id.isNotEmpty).map((id) => _db.collection('students').where('teacherId', isEqualTo: id).get()));
      for (final snapshot in scoped) {
        for (final doc in snapshot.docs) { owned[doc.id] = doc; }
      }
      if (owned.isEmpty && userName.isNotEmpty) {
        final fallback = await _db.collection('students').where('teacherName', isEqualTo: userName).get();
        for (final doc in fallback.docs) { owned[doc.id] = doc; }
      }
      final available = owned.values.where((doc) => doc.data()['active'] != false).toList();
      final batches = available.map((doc) => reportText(doc.data()['groupName'])).where((name) => name.isNotEmpty).toSet().toList()..sort();
      final batch = batches.contains(requestedBatch) ? requestedBatch : (batches.isEmpty ? '' : batches.first);
      // Reuse already loaded teacher records instead of reading every student in the batch.
      final batchDocs = batch.isEmpty ? available : available.where((doc) => reportText(doc.data()['groupName']) == batch).toList();
      final students = batchDocs.map((doc) => <String, dynamic>{...doc.data(), '_documentId': doc.id}).toList();
      students.sort((a, b) => reportText(a['rollNumber']).compareTo(reportText(b['rollNumber'])));
      if (!current()) return;
      final studentIds = students.map((s) => reportText(s['_documentId'])).toSet();
      final teams = students.map((s) => reportText(s['teamId'])).where((s) => s.isNotEmpty).toSet().length;
      final groups = students.map((s) => reportText(s['groupId'])).where((s) => s.isNotEmpty).toSet().length;
      int present = 0, absent = 0, completed = 0, activities = 0;
      double? average;
      final teamAverages = <String, double>{};
      final attendanceTrend = <String, double>{};
      final activityTrend = <String, double>{};
      String? analyticsError;
      if (studentIds.isNotEmpty && batch.isNotEmpty) {
        try {
          // Only query records for the selected students, and run independent reads together.
          final data = await Future.wait<List<QueryDocumentSnapshot<Map<String, dynamic>>>>([
            _recordsForStudents('attendance', studentIds),
            _recordsForStudents('evaluations', studentIds),
            _db.collection('labActivities').where('teacherId', whereIn: ids.where((id) => id.isNotEmpty).toList()).get().then((r) => r.docs),
          ]);
          final attendance = data[0].where((d) => reportText(d.data()['groupName']) == batch).toList();
          final byDate = <String, Map<String, bool>>{};
          for (final doc in attendance) {
            final d = doc.data();
            final date = reportText(d['dateKey']);
            final student = reportText(d['studentId']);
            if (date.isNotEmpty && studentIds.contains(student)) {
              byDate.putIfAbsent(date, () => <String, bool>{})[student] = d['present'] == true;
            }
          }
          final dates = byDate.keys.toList()..sort();
          for (final date in dates.skip(dates.length > 7 ? dates.length - 7 : 0)) {
            final entries = byDate[date]!.values;
            attendanceTrend[date] = entries.where((v) => v).length / entries.length * 100;
          }
          String latest = '';
          for (final doc in attendance) {
            final date = reportText(doc.data()['dateKey']);
            if (date.compareTo(latest) > 0) latest = date;
          }
          final seen = <String>{};
          for (final doc in attendance) {
            final d = doc.data();
            if (latest.isEmpty || reportText(d['dateKey']) != latest || !seen.add(reportText(d['studentId']))) continue;
            if (d['present'] == true) { present++; } else { absent++; }
          }
          final activityIds = data[2].where((d) => reportText(d.data()['batchName']) == batch).map((d) => d.id).toSet();
          activities = activityIds.length;
          final evaluations = <String>{};
          final scores = <double>[];
          final teamScores = <String, List<double>>{};
          final activityScores = <String, List<double>>{};
          for (final doc in data[1]) {
            final d = doc.data();
            final student = reportText(d['studentId']);
            final activity = reportText(d['activityId']);
            if (reportText(d['groupName']) != batch || !studentIds.contains(student) || !activityIds.contains(activity) || !evaluations.add('$student|$activity')) continue;
            final record = ReportEvaluation.fromMap(d);
            final total = record.total, max = record.maximum;
            if (total == null || max == null || max <= 0) continue;
            final score = total / max * 100;
            scores.add(score);
            activityScores.putIfAbsent(activity, () => <double>[]).add(score);
            final team = reportText(d['teamName']);
            if (team.isNotEmpty) teamScores.putIfAbsent(team, () => <double>[]).add(score);
          }
          final sortedActivities = data[2].where((d) => activityIds.contains(d.id)).toList()
            ..sort((a,b) => (int.tryParse(reportText(a.data()['labNumber'])) ?? 0).compareTo(int.tryParse(reportText(b.data()['labNumber'])) ?? 0));
          for (final doc in sortedActivities) {
            final values = activityScores[doc.id];
            if (values == null || values.isEmpty) continue;
            final number = reportText(doc.data()['labNumber']);
            final label = number.isEmpty ? reportText(doc.data()['title'], doc.id) : 'Lab $number';
            activityTrend[activityTrend.containsKey(label) ? '$label (${doc.id.substring(0, doc.id.length < 4 ? doc.id.length : 4)})' : label] = values.reduce((a,b) => a+b) / values.length;
          }
          completed = evaluations.length;
          if (scores.isNotEmpty) average = scores.reduce((a, b) => a + b) / scores.length;
          for (final entry in teamScores.entries) { teamAverages[entry.key] = entry.value.reduce((a,b) => a+b) / entry.value.length; }
        } catch (e) { analyticsError = 'Some dashboard statistics could not be loaded. Refresh to retry.'; }
      }
      if (!current()) return;
      BatchSession.setBatch(batch);
      setState(() {
        _batches = batches; _batch = batch; _students = students; _teams = teams; _groups = groups;
        _activities = activities; _present = present; _absent = absent; _completed = completed; _expected = activities * students.length;
        _average = average; _teamAverages = teamAverages; _attendanceTrend = attendanceTrend; _activityTrend = activityTrend; _analyticsError = analyticsError; _loading = false; _loaded = true;
      });
    } catch (e) {
      if (!current()) return;
      if (_loaded) BatchSession.setBatch(_batch);
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _recordsForStudents(String collection, Set<String> ids) async {
    final list = ids.toList();
    final requests = <Future<QuerySnapshot<Map<String, dynamic>>>>[];
    for (var i = 0; i < list.length; i += 10) {
      final end = i + 10 < list.length ? i + 10 : list.length;
      requests.add(_db.collection(collection).where('studentId', whereIn: list.sublist(i, end)).get());
    }
    final snapshots = await Future.wait(requests);
    return [for (final snapshot in snapshots) ...snapshot.docs];
  }

  void _logout() {
    ++_generation;
    BatchSession.clear(); AppSession.logout();
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
  }

  void _select(int index) {
    if (_section == index || (_loading && index != 0)) return;
    setState(() => _section = index);
    if (index == 0) _load();
  }

  Widget _module(int index) {
    switch(index) {
      case 1: return StudentsScreen(teacherId: AppSession.userId, isAdmin: false);
      case 2: return GroupsScreen(teacherId: AppSession.userId, isAdmin: false);
      case 3: return const LabActivitiesScreen();
      case 4: return const AttendanceScreen();
      case 5: return const EvaluationScreen();
      case 6: return const ReportsScreen();
      case 7: return ExcelImportScreen(teacherId: AppSession.userId, teacherName: AppSession.userName);
      default: return const SizedBox.shrink();
    }
  }

  Widget _sidebar({VoidCallback? close}) => LabSidebar(name: AppSession.userName, role: 'Teacher account', onLogout: _logout, items: [
    for (var i = 0; i < _labels.length; i++) LabNavItem(_labels[i], _icons[i], () { close?.call(); _select(i); }, selected: _section == i),
  ]);

  @override
  Widget build(BuildContext context) {
    if (AppSession.isAdmin) return AdminDashboardScreen(onLogout: _logout);
    if (!AppSession.isTeacher) return const LoginScreen();
    return LayoutBuilder(builder: (context, c) {
      final desktop = c.maxWidth >= 850;
      return Scaffold(
        drawer: desktop ? null : Drawer(width: 232, child: Builder(builder: (ctx) => _sidebar(close: () => Navigator.of(ctx).pop()))),
        body: Row(children: [
          if (desktop) _sidebar(),
          Expanded(child: Column(children: [
            Container(color: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), child: SafeArea(bottom: false, child: Row(children: [
              if (!desktop) Builder(builder: (ctx) => IconButton(tooltip: 'Open navigation', onPressed: () => Scaffold.of(ctx).openDrawer(), icon: const Icon(Icons.menu))),
              const Expanded(child: Text('Teacher workspace', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16), overflow: TextOverflow.ellipsis)),
              if (_batch.isNotEmpty && _section != 0) Text('Batch: $_batch', style: const TextStyle(color: LabColors.muted, fontSize: 12)),
              if (desktop) ...[const SizedBox(width: 16), const CircleAvatar(radius: 16, backgroundColor: Color(0xFFEEF0FF), child: Icon(Icons.person_outline, size: 18, color: LabColors.primary)), const SizedBox(width: 8), ConstrainedBox(constraints: const BoxConstraints(maxWidth: 180), child: Text(AppSession.userName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)))],
            ]))),
            const Divider(),
            Expanded(child: _workspaceContent()),
          ])),
        ]),
      );
    });
  }

  Widget _workspaceContent() {
    final section = _section;
    final batch = _batch;
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: child),
      // Keep only the current navigator. Outgoing pages must not accept input
      // or continue interacting with a newly selected batch.
      layoutBuilder: (current, previous) => current ?? const SizedBox.expand(),
      child: section == 0
          ? KeyedSubtree(key: const ValueKey('overview'), child: _overview())
          : Navigator(key: ValueKey('module-$section-$batch'), onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => _module(section))),
    );
  }

  Map<String, int> _teamSizes() {
    final result = <String, int>{};
    for (final student in _students) {
      final name = reportText(student['teamName'], 'Unassigned');
      result[name] = (result[name] ?? 0) + 1;
    }
    return result;
  }

  Widget _overview() {
    final marked = _present + _absent;
    final progress = _expected == 0 ? 0.0 : (_completed / _expected).clamp(0.0, 1.0).toDouble();
    return Column(children: [
      if (_loading) const LinearProgressIndicator(minHeight: 3),
      Expanded(child: RefreshIndicator(onRefresh: _load, child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(22), children: [
        Wrap(spacing: 16, runSpacing: 12, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Overview', style: Theme.of(context).textTheme.headlineSmall), const SizedBox(height: 5), Text('Welcome, ${AppSession.userName}', style: const TextStyle(color: LabColors.muted))]),
          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (_batches.isNotEmpty) SizedBox(width: 180, child: DropdownButtonFormField<String>(key: ValueKey('$_batch-$_generation'), initialValue: _batches.contains(_batch) ? _batch : null, isExpanded: true, decoration: const InputDecoration(labelText: 'Academic batch'), items: [for (final b in _batches) DropdownMenuItem(value: b, child: Text(b, overflow: TextOverflow.ellipsis))], onChanged: _loading ? null : (b) { if (b != null) { BatchSession.setBatch(b); _load(); } })),
            OutlinedButton.icon(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh, size: 18), label: const Text('Refresh')),
          ]),
        ]),
        const SizedBox(height: 22),
        if (_error != null) Card(child: Padding(padding: const EdgeInsets.all(16), child: Text('Unable to load dashboard. ${_loaded ? 'Showing previous data. ' : ''}$_error', style: const TextStyle(color: Colors.red)))),
        if (!_loaded && _loading) const Padding(padding: EdgeInsets.symmetric(vertical: 60), child: Center(child: Text('Loading your workspace…'))),
        if (_loaded) ...[
          LabStatGrid(children: [
            LabStat(label: 'Students', value: '${_students.length}', icon: Icons.people_outline),
            LabStat(label: 'Teams', value: '$_teams', icon: Icons.groups_outlined, color: const Color(0xFF7C3AED)),
            LabStat(label: 'Lab activities', value: _analyticsError == null ? '$_activities' : '—', icon: Icons.science_outlined, color: const Color(0xFF0284C7)),
            LabStat(label: 'Academic groups', value: '$_groups', icon: Icons.school_outlined, color: LabColors.green),
          ]),
          const SizedBox(height: 18),
          if (_analyticsError != null) ...[Text(_analyticsError!, style: const TextStyle(color: Colors.deepOrange)), const SizedBox(height: 12)],
          LayoutBuilder(builder: (context, c) {
            final cards = [
              _metric('Latest attendance', marked == 0 ? '—' : '${(_present / marked * 100).toStringAsFixed(0)}%', marked == 0 ? 'No attendance recorded' : '$_present present · $_absent absent', marked == 0 ? null : _present / marked, LabColors.green),
              _metric('Evaluation progress', _expected == 0 ? '—' : '$_completed / $_expected', 'Student–activity evaluations', _expected == 0 ? null : progress, LabColors.primary),
              _metric('Average performance', _average == null ? '—' : '${_average!.toStringAsFixed(1)}%', 'Saved evaluation totals', null, const Color(0xFF0284C7)),
            ];
            return c.maxWidth >= 720 ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [for (var i = 0; i < cards.length; i++) ...[if (i != 0) const SizedBox(width: 12), Expanded(child: cards[i])]]) : Column(children: [for (final card in cards) Padding(padding: const EdgeInsets.only(bottom: 10), child: card)]);
          }),
          const SizedBox(height: 18),
          if (_analyticsError == null) ...[
            LabChartGrid(children: [
              LabTrendCard(title: 'Attendance trend', subtitle: 'Present among recorded students • last 7 sessions', values: _attendanceTrend, color: LabColors.green, empty: 'Mark attendance to see your trend.'),
              LabTrendCard(title: 'Lab performance', subtitle: 'Average saved score • latest 7 activities', values: _activityTrend, color: LabColors.primary, empty: 'Save evaluations to see performance.'),
              LabProgressCard(completed: _completed, expected: _expected),
              LabTeamCard(values: _teamAverages, sizes: _teamSizes()),
            ]),
            const SizedBox(height: 18),
          ],
          Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Quick actions', style: Theme.of(context).textTheme.titleLarge), const SizedBox(height: 14), Wrap(spacing: 9, runSpacing: 9, children: [OutlinedButton.icon(onPressed: () => _select(1), icon: const Icon(Icons.people_outline), label: const Text('Manage students')), OutlinedButton.icon(onPressed: () => _select(4), icon: const Icon(Icons.calendar_today_outlined), label: const Text('Mark attendance')), FilledButton.icon(onPressed: () => _select(5), icon: const Icon(Icons.fact_check_outlined), label: const Text('Evaluate students')), OutlinedButton.icon(onPressed: () => _select(6), icon: const Icon(Icons.bar_chart), label: const Text('View reports'))])]))),
          const SizedBox(height: 18),
          Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Expanded(child: Text('Your batch students', style: Theme.of(context).textTheme.titleLarge)), TextButton(onPressed: () => _select(1), child: const Text('View all →'))]), const SizedBox(height: 8), if (_students.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No active students. Import Excel to get started.')) else LayoutBuilder(builder: (context, c) => SingleChildScrollView(scrollDirection: Axis.horizontal, child: ConstrainedBox(constraints: BoxConstraints(minWidth: c.maxWidth), child: DataTable(columns: const [DataColumn(label: Text('ROLL NO.')), DataColumn(label: Text('STUDENT NAME')), DataColumn(label: Text('TEAM'))], rows: [for (final s in _students.take(6)) DataRow(cells: [DataCell(Text(reportText(s['rollNumber'], '—'))), DataCell(Text(reportText(s['name'], '—'))), DataCell(Text(reportText(s['teamName'], 'Unassigned')))])]))))]))),

        ],
      ]))),
    ]);
  }

  Widget _metric(String label, String value, String detail, double? progress, Color color) => Card(child: Padding(padding: const EdgeInsets.all(17), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: LabColors.muted)), const SizedBox(height: 8), Text(value, style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, color: color)), const SizedBox(height: 8), Text(detail, style: const TextStyle(fontSize: 12, color: LabColors.muted)), if (progress != null) ...[const SizedBox(height: 13), ClipRRect(borderRadius: BorderRadius.circular(5), child: LinearProgressIndicator(value: progress, minHeight: 7, color: color, backgroundColor: const Color(0xFFE8EAF5)))]])));
}
