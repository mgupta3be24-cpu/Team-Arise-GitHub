import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'screens/reports_screen.dart'; 
import 'firebase_options.dart';

import 'screens/groups_screen.dart';
import 'screens/students_screen.dart';
import 'screens/excel_import_screen.dart';
import 'screens/lab_activities_screen.dart';
import 'screens/attendance_screen.dart';
import 'screens/evaluation_screen.dart';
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
      title: 'Lab Management System',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.indigo,
        scaffoldBackgroundColor: const Color(0xFFF5F7FB),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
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

        if (active && storedPassword == password) {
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

      setState(() {
        _error = 'Invalid ID or password.';
      });
    } catch (e) {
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
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FB),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(30),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 70,
                      height: 70,
                      decoration: BoxDecoration(
                        color: Colors.indigo,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Icon(
                        Icons.science_rounded,
                        color: Colors.white,
                        size: 38,
                      ),
                    ),
                    const SizedBox(height: 22),
                    const Text(
                      'Lab Management System',
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Sign in to continue',
                      style: TextStyle(
                        color: Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 28),
                    TextField(
                      controller: _idController,
                      enabled: !_loading,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'ID',
                        hintText: 'Admin ID or Teacher ID',
                        prefixIcon: Icon(Icons.person_outline),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _passwordController,
                      enabled: !_loading,
                      obscureText: _obscurePassword,
                      onSubmitted: (_) => _login(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          onPressed: () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: Colors.red,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    SizedBox(
                      height: 52,
                      child: FilledButton(
                        onPressed: _loading ? null : _login,
                        child: _loading
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                'LOGIN',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// DASHBOARD
// ============================================================

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final FirebaseFirestore db = FirebaseFirestore.instance;

  bool loading = true;
  String? error;

  List<Map<String, dynamic>> students = [];

  Map<String, dynamic>? selectedStudent;

  String teacherId = '';
  String teacherName = '';

  String groupId = '';
  String groupName = '';

  String teamId = '';
  String teamName = '';

  // Dashboard batch context. The selected batch is stored for the
  // whole login session and is consumed by the other modules.
  List<String> availableBatches = [];
  String selectedBatch = '';

  int studentCount = 0;
  int teamCount = 0;
  int groupCount = 0;
  int teacherCount = 0;

  // Live analytics for the currently selected dashboard batch.
  int attendancePresent = 0;
  int attendanceAbsent = 0;
  int attendanceMarked = 0;
  double attendancePercent = 0;
  int evaluationCompleted = 0;
  int evaluationExpected = 0;
  double evaluationAverage = 0;
  int labActivityCount = 0;
  Map<String, double> teamEvaluationAverages = {};

  @override
  void initState() {
    super.initState();
    loadData();
  }

  // ==========================================================
  // LOAD REAL FIRESTORE DATA
  // ==========================================================

  Future<void> loadData() async {
    if (!mounted) return;

    setState(() {
      loading = true;
      error = null;
    });

    try {
      // Teacher data can reference either the login teacherId (for example T001)
      // or the teacher document ID. Resolve both so the teacher sees their data.
      List<QueryDocumentSnapshot<Map<String, dynamic>>> studentDocs = [];

      if (AppSession.isTeacher) {
        final ids = <String>{AppSession.userId.trim()};
        DocumentSnapshot<Map<String, dynamic>> teacherDoc =
            await db.collection('teachers').doc(AppSession.userId.trim()).get();

        if (!teacherDoc.exists) {
          final r = await db
              .collection('teachers')
              .where('teacherId', isEqualTo: AppSession.userId.trim())
              .limit(1)
              .get();
          if (r.docs.isNotEmpty) teacherDoc = r.docs.first;
        }

        if (teacherDoc.exists) {
          ids.add(teacherDoc.id);
          final storedId = teacherDoc.data()?['teacherId']?.toString().trim() ?? '';
          if (storedId.isNotEmpty) ids.add(storedId);
        }

        final byId = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
        for (final id in ids.where((e) => e.isNotEmpty)) {
          final r = await db.collection('students').where('teacherId', isEqualTo: id).get();
          for (final doc in r.docs) {
            byId[doc.id] = doc;
          }
        }

        // Compatibility with older imports that stored only teacherName.
        if (byId.isEmpty && AppSession.userName.trim().isNotEmpty) {
          final r = await db
              .collection('students')
              .where('teacherName', isEqualTo: AppSession.userName.trim())
              .get();
          for (final doc in r.docs) byId[doc.id] = doc;
        }

        studentDocs = byId.values.toList();
      } else {
        studentDocs = (await db.collection('students').get()).docs;
      }

      final loadedStudents = studentDocs.map((doc) {
        final data = doc.data();

        return {
          ...data,
          '_documentId': doc.id,
        };
      }).toList();

      if (loadedStudents.isEmpty) {
        if (!mounted) return;

        setState(() {
          students = [];
          selectedStudent = null;

          teacherId = '';
          teacherName = '';

          groupId = '';
          groupName = '';

          teamId = '';
          teamName = '';

          availableBatches = [];
          selectedBatch = '';

          BatchSession.clear();

          studentCount = 0;
          teamCount = 0;
          groupCount = 0;
          teacherCount = 0;

          loading = false;
        });

        return;
      }

      // --------------------------------------------------------
      // UNIQUE TEACHERS
      // --------------------------------------------------------

      final teacherIds = <String>{};

      for (final student in loadedStudents) {
        final id = student['teacherId'];

        if (id != null && id.toString().trim().isNotEmpty) {
          teacherIds.add(id.toString());
        }
      }

      // --------------------------------------------------------
      // AVAILABLE BATCHES
      // --------------------------------------------------------

      final batchNames = <String>{};

      for (final student in loadedStudents) {
        final batch =
            student['groupName']?.toString().trim() ?? '';

        if (batch.isNotEmpty) {
          batchNames.add(batch);
        }
      }

      final sortedBatches = batchNames.toList()..sort();

      // Restore the batch selected earlier in this login session.
      // If it no longer exists, choose a safe default.
      String effectiveBatch = BatchSession.selectedBatch.trim();

      if (AppSession.isTeacher) {
        if (effectiveBatch.isEmpty ||
            !sortedBatches.contains(effectiveBatch)) {
          effectiveBatch =
              sortedBatches.isNotEmpty ? sortedBatches.first : '';
        }
      } else {
        // Admin starts with all batches unless a batch was already
        // selected during this session.
        if (effectiveBatch.isNotEmpty &&
            !sortedBatches.contains(effectiveBatch)) {
          effectiveBatch = '';
        }
      }

      BatchSession.setBatch(effectiveBatch);

      // Resolve the complete selected batch directly from Firestore.
      // This is intentionally independent of teacherId so the dashboard
      // represents the whole selected batch, not only students attached to
      // the teacher login record.
      List<Map<String, dynamic>> batchStudents = loadedStudents;

      if (effectiveBatch.isNotEmpty) {
        final batchSnapshot = await db
            .collection('students')
            .where('groupName', isEqualTo: effectiveBatch)
            .get();

        batchStudents = batchSnapshot.docs.map((doc) {
          return {
            ...doc.data(),
            '_documentId': doc.id,
          };
        }).toList();
      }

      // --------------------------------------------------------
      // DASHBOARD ANALYTICS FOR CURRENT BATCH
      // --------------------------------------------------------
      final studentIds = batchStudents
          .map((student) => student['_documentId']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet();

      int present = 0;
      int absent = 0;
      final evaluationScores = <double>[];
      final teamScores = <String, List<double>>{};
      int activityCount = 0;

      try {
        // Attendance card represents ONE attendance session: the latest
        // date recorded for the selected batch. Therefore present + absent
        // can never exceed the number of students in that batch.
        final attendanceSnapshot = await db.collection('attendance').get();

        String latestDateKey = '';
        for (final doc in attendanceSnapshot.docs) {
          final data = doc.data();
          final studentId = data['studentId']?.toString() ?? '';
          if (!studentIds.contains(studentId)) continue;

          final batch = data['groupName']?.toString().trim() ?? '';
          if (effectiveBatch.isNotEmpty && batch != effectiveBatch) {
            continue;
          }

          final dateKey = data['dateKey']?.toString().trim() ?? '';
          if (dateKey.isNotEmpty && dateKey.compareTo(latestDateKey) > 0) {
            latestDateKey = dateKey;
          }
        }

        if (latestDateKey.isNotEmpty) {
          final seenAttendance = <String>{};

          for (final doc in attendanceSnapshot.docs) {
            final data = doc.data();
            final studentId = data['studentId']?.toString() ?? '';
            if (!studentIds.contains(studentId)) continue;

            final batch = data['groupName']?.toString().trim() ?? '';
            if (effectiveBatch.isNotEmpty && batch != effectiveBatch) {
              continue;
            }

            final dateKey = data['dateKey']?.toString().trim() ?? '';
            if (dateKey != latestDateKey) continue;

            // Protect against duplicate attendance documents for the
            // same student/date.
            if (!seenAttendance.add(studentId)) continue;

            if (data['present'] == true) {
              present++;
            } else {
              absent++;
            }
          }
        }

        // Evaluations are counted uniquely by student + activity.
        // This prevents duplicate evaluation documents from inflating
        // the completion number.
        final evaluationSnapshot = await db.collection('evaluations').get();
        final completedEvaluationKeys = <String>{};

        for (final doc in evaluationSnapshot.docs) {
          final data = doc.data();
          final studentId = data['studentId']?.toString() ?? '';
          if (!studentIds.contains(studentId)) continue;

          final groupName = data['groupName']?.toString().trim() ?? '';
          if (effectiveBatch.isNotEmpty && groupName != effectiveBatch) {
            continue;
          }

          final activityId = data['activityId']?.toString().trim() ?? '';
          final evaluationKey = '$studentId|$activityId';

          if (activityId.isNotEmpty &&
              !completedEvaluationKeys.add(evaluationKey)) {
            continue;
          }

          final technical = _dashboardNumber(data['technicalSkills']);
          final teamwork = _dashboardNumber(data['teamwork']);
          final documentation = _dashboardNumber(data['documentation']);
          final overall = _dashboardNumber(data['overallPerformance']);
          final score = overall > 0
              ? overall
              : (technical + teamwork + documentation) / 3;

          evaluationScores.add(score);

          final team = data['teamName']?.toString().trim() ?? '';
          if (team.isNotEmpty && score > 0) {
            teamScores.putIfAbsent(team, () => <double>[]).add(score);
          }
        }

        final activitySnapshot = await db.collection('labActivities').get();
        for (final doc in activitySnapshot.docs) {
          final data = doc.data();
          final batch = data['batchName']?.toString().trim() ?? '';
          final activityTeacher = data['teacherId']?.toString().trim() ?? '';
          if (effectiveBatch.isNotEmpty && batch != effectiveBatch) continue;
          if (AppSession.isTeacher &&
              activityTeacher != AppSession.userId.trim()) continue;
          activityCount++;
        }
      } catch (_) {
        // Analytics are supplemental; the main dashboard still loads.
      }

      final marked = present + absent;
      final avg = evaluationScores.isEmpty
          ? 0.0
          : evaluationScores.reduce((a, b) => a + b) /
              evaluationScores.length;
      final teamAverages = <String, double>{};
      for (final entry in teamScores.entries) {
        if (entry.value.isEmpty) continue;
        teamAverages[entry.key] =
            entry.value.reduce((a, b) => a + b) / entry.value.length;
      }

      // --------------------------------------------------------
      // UNIQUE GROUPS / TEAMS FOR CURRENT BATCH
      // --------------------------------------------------------

      final groupIds = <String>{};

      for (final student in batchStudents) {
        final id = student['groupId'];

        if (id != null && id.toString().trim().isNotEmpty) {
          groupIds.add(id.toString());
        }
      }

      final teamIds = <String>{};

      for (final student in batchStudents) {
        final id = student['teamId'];

        if (id != null && id.toString().trim().isNotEmpty) {
          teamIds.add(id.toString());
        }
      }

      // --------------------------------------------------------
      // FIRST STUDENT = CURRENT DASHBOARD CONTEXT
      // --------------------------------------------------------

      final firstStudent = batchStudents.isNotEmpty
          ? batchStudents.first
          : loadedStudents.isNotEmpty
              ? loadedStudents.first
              : <String, dynamic>{};

      final currentTeacherId = AppSession.isTeacher
          ? AppSession.userId
          : firstStudent['teacherId']?.toString() ?? '';

      final currentTeacherName = AppSession.isTeacher
          ? AppSession.userName
          : firstStudent['teacherName']?.toString() ?? '';

      final currentGroupId =
          firstStudent['groupId']?.toString() ?? '';

      final currentGroupName =
          firstStudent['groupName']?.toString() ?? '';

      final currentTeamId =
          firstStudent['teamId']?.toString() ?? '';

      final currentTeamName =
          firstStudent['teamName']?.toString() ?? '';

      if (!mounted) return;

      setState(() {
        students = batchStudents;
        selectedStudent =
            batchStudents.isNotEmpty ? batchStudents.first : null;

        availableBatches = sortedBatches;
        selectedBatch = effectiveBatch;

        teacherId = currentTeacherId;
        teacherName = currentTeacherName;

        groupId = currentGroupId;
        groupName = currentGroupName;

        teamId = currentTeamId;
        teamName = currentTeamName;

        studentCount = batchStudents.length;

        teacherCount = AppSession.isAdmin
            ? teacherIds.length
            : (AppSession.isTeacher ? 1 : teacherIds.length);
        groupCount = groupIds.length;
        teamCount = teamIds.length;

        attendancePresent = present;
        attendanceAbsent = absent;
        attendanceMarked = marked;
        attendancePercent = marked == 0 ? 0 : (present / marked) * 100;
        evaluationCompleted = evaluationScores.length;
        evaluationExpected = activityCount * batchStudents.length;
        evaluationAverage = avg;
        labActivityCount = activityCount;
        teamEvaluationAverages = teamAverages;

        loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
        error = e.toString();
      });
    }
  }

  // ==========================================================
  // DASHBOARD BATCH SELECTION
  // ==========================================================

  Future<void> _changeDashboardBatch(String? value) async {
    if (value == null) return;

    final clean = value.trim();

    BatchSession.setBatch(clean);

    if (!mounted) return;

    await loadData();
  }

  // ==========================================================
  // HELPER
  // ==========================================================

  String textValue(
    Map<String, dynamic>? data,
    String key, {
    String fallback = 'Not available',
  }) {
    if (data == null) return fallback;

    final value = data[key];

    if (value == null) return fallback;

    final text = value.toString().trim();

    if (text.isEmpty) return fallback;

    return text;
  }

  // ==========================================================
  // BUILD
  // ==========================================================

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (error != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(30),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  size: 70,
                  color: Colors.redAccent,
                ),
                const SizedBox(height: 20),
                const Text(
                  'Unable to load Firestore data',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  error!,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: loadData,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return _buildDashboard();
  }

  // ==========================================================
  // DASHBOARD
  // ==========================================================

  Widget _buildDashboard() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = MediaQuery.sizeOf(context).shortestSide < 700;

        return Scaffold(
          // On phones the desktop sidebar is replaced by a Drawer.
          // Desktop layout remains unchanged.
          drawer: isMobile ? _buildMobileDrawer() : null,
          body: Row(
            children: [
              // Desktop / Windows sidebar
              if (!isMobile) _buildSideBar(),

              Expanded(
                child: Column(
                  children: [
                    _buildTopBar(isMobile),

                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: loadData,
                        child: SingleChildScrollView(
                          physics:
                              const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.all(
                            isMobile ? 16 : 30,
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                maxWidth: 1400,
                              ),
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  // Dashboard shows information and analytics only.
                                  // Navigation remains in the sidebar/drawer.
                                  _buildWelcomeSection(),
                                  const SizedBox(height: 25),

                                  _buildStatistics(),
                                  const SizedBox(height: 30),

                                  _buildAnalyticsOverview(),
                                  const SizedBox(height: 30),

                                  _buildTeamPerformance(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }


  Future<void> _logout() async {
    BatchSession.clear();
    AppSession.logout();

    if (!mounted) return;

    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (_) => const LoginScreen(),
      ),
      (route) => false,
    );
  }

  // ==========================================================
  // MOBILE DRAWER
  // ==========================================================

  Widget _buildMobileDrawer() {
    return Drawer(
      child: Container(
        color: const Color(0xFF111827),
        child: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 24),
              Container(
                width: 55,
                height: 55,
                decoration: BoxDecoration(
                  color: Colors.indigo,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.science,
                  color: Colors.white,
                  size: 30,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'LAB MANAGER',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.5,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 28),

              _sideItem(
                Icons.dashboard_rounded,
                'Dashboard',
                true,
                () => Navigator.pop(context),
              ),
              _sideItem(
                Icons.groups_rounded,
                'Groups',
                false,
                () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => GroupsScreen(
                        teacherId: AppSession.isAdmin
                            ? null
                            : AppSession.userId,
                        isAdmin: AppSession.isAdmin,
                      ),
                    ),
                  );
                },
              ),
              _sideItem(
                Icons.people_alt_rounded,
                'Students',
                false,
                () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => StudentsScreen(
                        teacherId: AppSession.isTeacher
                            ? AppSession.userId
                            : null,
                        isAdmin: AppSession.isAdmin,
                      ),
                    ),
                  );
                },
              ),
              _sideItem(
                Icons.upload_file_rounded,
                'Import Excel',
                false,
                () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ExcelImportScreen(
                        teacherId: teacherId,
                        teacherName: teacherName,
                      ),
                    ),
                  ).then((_) => loadData());
                },
              ),
              _sideItem(
                Icons.science_rounded,
                'Lab Activities',
                false,
                () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const LabActivitiesScreen(),
                    ),
                  );
                },
              ),
              _sideItem(
                Icons.fact_check_rounded,
                'Attendance',
                false,
                () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const AttendanceScreen(),
                    ),
                  );
                },
              ),
              _sideItem(
                Icons.assessment_rounded,
                'Reports',
                false,
                () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const ReportsScreen(),
                    ),
                  );
                },
              ),
              _sideItem(
                Icons.fact_check_outlined,
                'Evaluation',
                false,
                () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const EvaluationScreen(),
                    ),
                  );
                },
              ),

              const Spacer(),
              Container(
                margin: const EdgeInsets.all(18),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(.07),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 20,
                      child: Icon(Icons.person),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            teacherName.isEmpty
                                ? AppSession.userName
                                : teacherName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            AppSession.isAdmin ? 'Administrator' : 'Teacher',
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Logout',
                      onPressed: _logout,
                      icon: const Icon(
                        Icons.logout_rounded,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================================
  // SIDEBAR
  // ==========================================================

  Widget _buildSideBar() {
    return Container(
      width: 250,
      decoration: const BoxDecoration(
        color: Color(0xFF111827),
      ),
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 25),

            Container(
              width: 55,
              height: 55,
              decoration: BoxDecoration(
                color: Colors.indigo,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(
                Icons.science,
                color: Colors.white,
                size: 30,
              ),
            ),

            const SizedBox(height: 15),

            const Text(
              'LAB MANAGER',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.5,
                fontSize: 16,
              ),
            ),

            const SizedBox(height: 40),

            _sideItem(
              Icons.dashboard_rounded,
              'Dashboard',
              true,
              () {},
            ),

            _sideItem(
              Icons.groups_rounded,
              'Groups',
              false,
              () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GroupsScreen(
                      teacherId: AppSession.isAdmin
                          ? null
                          : AppSession.userId,
                      isAdmin: AppSession.isAdmin,
                    ),
                  ),
                );
              },
            ),

            _sideItem(
              Icons.people_alt_rounded,
              'Students',
              false,
              () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => StudentsScreen(
                      teacherId: AppSession.isTeacher
                          ? AppSession.userId
                          : null,
                      isAdmin: AppSession.isAdmin,
                    ),
                  ),
                );
              },
            ),

            _sideItem(
              Icons.upload_file_rounded,
              'Import Excel',
              false,
              () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ExcelImportScreen(
                      teacherId: teacherId,
                      teacherName: teacherName,
                    ),
                  ),
                ).then((_) {
                  loadData();
                });
              },
            ),

            _sideItem(
              Icons.science_rounded,
              'Lab Activities',
              false,
              () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        const LabActivitiesScreen(),
                  ),
                );
              },
            ),

            _sideItem(
              Icons.fact_check_rounded,
              'Attendance',
              false,
              () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>const AttendanceScreen(),
                  ),
                );
              },
            ),
            _sideItem(
              Icons.assessment_rounded,
              'Reports',
              false,
              () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ReportsScreen(),
                  ),
                );
              },
            ),

            _sideItem(
              Icons.fact_check_outlined,
              'Evaluation',
              false,
              () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const EvaluationScreen(),
                  ),
                );
              },
            ),

            const Spacer(),

            Container(
              margin: const EdgeInsets.all(18),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(.07),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    radius: 20,
                    child: Icon(Icons.person),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          teacherName.isEmpty
                              ? AppSession.userName
                              : teacherName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          AppSession.isAdmin ? 'Administrator' : 'Teacher',
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Logout',
                    onPressed: _logout,
                    icon: const Icon(
                      Icons.logout_rounded,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sideItem(
    IconData icon,
    String title,
    bool selected,
    VoidCallback onTap,
  ) {
    return Container(
      margin: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: selected
            ? Colors.indigo.withOpacity(.8)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          leading: Icon(
            icon,
            color:
                selected ? Colors.white : Colors.white70,
          ),
          title: Text(
            title,
            style: TextStyle(
              color:
                  selected ? Colors.white : Colors.white70,
              fontWeight: selected
                  ? FontWeight.bold
                  : FontWeight.normal,
            ),
          ),
          onTap: onTap,
        ),
      ),
    );
  }

  // ==========================================================
  // TOP BAR
  // ==========================================================

  Widget _buildTopBar(bool isMobile) {
    final batchSelector = availableBatches.isEmpty
        ? const SizedBox.shrink()
        : DropdownButtonFormField<String>(
            value: selectedBatch.isEmpty
                ? (AppSession.isAdmin ? null : availableBatches.first)
                : selectedBatch,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Batch',
              prefixIcon: Icon(Icons.groups_rounded),
              border: OutlineInputBorder(),
              isDense: true,
            ),
            hint: Text(
              AppSession.isAdmin ? 'All Batches' : 'Select Batch',
            ),
            items: [
              if (AppSession.isAdmin)
                const DropdownMenuItem<String>(
                  value: '',
                  child: Text('All Batches'),
                ),
              ...availableBatches.map(
                (batch) => DropdownMenuItem<String>(
                  value: batch,
                  child: Text(
                    batch,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
            onChanged: _changeDashboardBatch,
          );

    if (isMobile) {
      return Container(
        padding: const EdgeInsets.fromLTRB(8, 8, 12, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(
            bottom: BorderSide(color: Colors.grey.shade200),
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Builder(
                      builder: (drawerContext) => IconButton(
                        tooltip: 'Open menu',
                        icon: const Icon(Icons.menu_rounded),
                        onPressed: () =>
                            Scaffold.of(drawerContext).openDrawer(),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        AppSession.isAdmin
                            ? 'Master Dashboard'
                            : 'Teacher Dashboard',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: loadData,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    const SizedBox(width: 4),
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: Colors.indigo.shade50,
                      child: const Icon(
                        Icons.person,
                        color: Colors.indigo,
                      ),
                    ),
                  ],
                ),
              ),
              if (availableBatches.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: batchSelector,
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Container(
      height: 75,
      padding: const EdgeInsets.symmetric(horizontal: 30),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Colors.grey.shade200),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              AppSession.isAdmin ? 'Master Dashboard' : 'Teacher Dashboard',
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          if (availableBatches.isNotEmpty)
            SizedBox(width: 210, child: batchSelector),
          const SizedBox(width: 10),
          IconButton(
            tooltip: 'Refresh',
            onPressed: loadData,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 8),
          CircleAvatar(
            backgroundColor: Colors.indigo.shade50,
            child: const Icon(
              Icons.person,
              color: Colors.indigo,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // WELCOME
  // ==========================================================

  Widget _buildWelcomeSection() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFF3730A3),
            Color(0xFF4F46E5),
          ],
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                const Text(
                  'Welcome back 👋',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 16,
                  ),
                ),

                const SizedBox(height: 7),

                Text(
                  teacherName.isEmpty
                      ? 'No Teacher Selected'
                      : teacherName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 30,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  selectedBatch.isEmpty
                      ? 'All Batches'
                      : 'Batch: $selectedBatch',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),

          if (MediaQuery.of(context).size.width > 650)
            const Icon(
              Icons.science_outlined,
              color: Colors.white24,
              size: 100,
            ),
        ],
      ),
    );
  }

  // ==========================================================
  // STATISTICS
  // ==========================================================

  Widget _buildStatistics() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;

        return Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            _statCard(
              width,
              Icons.groups_rounded,
              'Groups',
              groupCount.toString(),
              Colors.indigo,
            ),

            _statCard(
              width,
              Icons.group_work_rounded,
              'Teams',
              teamCount.toString(),
              Colors.deepPurple,
            ),

            _statCard(
              width,
              Icons.people_alt_rounded,
              'Students',
              studentCount.toString(),
              Colors.teal,
            ),

            _statCard(
              width,
              Icons.person_rounded,
              'Teachers',
              teacherCount.toString(),
              Colors.orange,
            ),
          ],
        );
      },
    );
  }

  Widget _statCard(
    double availableWidth,
    IconData icon,
    String title,
    String valueText,
    Color color,
  ) {
    final cardWidth = availableWidth > 900
        ? (availableWidth - 48) / 4
        : availableWidth > 600
            ? (availableWidth - 16) / 2
            : availableWidth;

    return SizedBox(
      width: cardWidth,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: color.withOpacity(.1),
                  borderRadius:
                      BorderRadius.circular(15),
                ),
                child: Icon(
                  icon,
                  color: color,
                  size: 27,
                ),
              ),

              const SizedBox(width: 15),

              Expanded(
                child: Column(
                  crossAxisAlignment:
                      CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 13,
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      valueText,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================================
  // DASHBOARD ANALYTICS
  // ==========================================================

  double _dashboardNumber(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  Widget _buildAnalyticsOverview() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 720;
        final attendanceColor = attendancePercent >= 75
            ? Colors.green
            : Colors.orange;
        final evaluationProgress = evaluationExpected == 0
            ? 0.0
            : (evaluationCompleted / evaluationExpected).clamp(0.0, 1.0);

        final cards = [
          _analyticsCard(
            icon: Icons.event_available_rounded,
            title: 'Attendance',
            value: attendanceMarked == 0
                ? 'No records'
                : '${attendancePercent.toStringAsFixed(0)}%',
            subtitle: attendanceMarked == 0
                ? 'No attendance marked yet'
                : '$attendancePresent present • $attendanceAbsent absent',
            color: attendanceColor,
            progress: attendanceMarked == 0 ? null : attendancePercent / 100,
          ),
          _analyticsCard(
            icon: Icons.assignment_turned_in_rounded,
            title: 'Evaluation Progress',
            value: evaluationExpected == 0
                ? 'No evaluations'
                : '$evaluationCompleted / $evaluationExpected',
            subtitle: evaluationExpected == 0
                ? 'No lab activity to evaluate yet'
                : '${(evaluationProgress * 100).toStringAsFixed(0)}% completed',
            color: Colors.deepPurple,
            progress: evaluationExpected == 0 ? null : evaluationProgress,
          ),
          _analyticsCard(
            icon: Icons.auto_graph_rounded,
            title: 'Average Performance',
            value: evaluationCompleted == 0
                ? '—'
                : '${evaluationAverage.toStringAsFixed(1)} / 10',
            subtitle: evaluationCompleted == 0
                ? 'No completed evaluations'
                : 'Across completed evaluations',
            color: Colors.teal,
          ),
          _analyticsCard(
            icon: Icons.science_rounded,
            title: 'Lab Activities',
            value: '$labActivityCount',
            subtitle: labActivityCount == 1
                ? 'Activity for this batch'
                : 'Activities for this batch',
            color: Colors.orange,
          ),
        ];

        return _sectionContainer(
          title: 'Batch Performance',
          subtitle:
              'Live indicators for ${selectedBatch.isEmpty ? 'the current data' : selectedBatch}.',
          icon: Icons.insights_rounded,
          child: GridView.count(
            crossAxisCount: compact ? 1 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
            childAspectRatio: compact ? 3.2 : 2.6,
            children: cards,
          ),
        );
      },
    );
  }

  Widget _analyticsCard({
    required IconData icon,
    required String title,
    required String value,
    required String subtitle,
    required Color color,
    double? progress,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: color.withOpacity(.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
          ),
          if (progress != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(
                value: progress.clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: color.withOpacity(.10),
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTeamPerformance() {
    final sortedTeams = teamEvaluationAverages.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return _sectionContainer(
      title: 'Team Performance',
      subtitle: sortedTeams.isEmpty
          ? 'Team averages will appear after evaluations are recorded.'
          : 'Average evaluation score by team in the selected batch.',
      icon: Icons.groups_rounded,
      child: sortedTeams.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Row(
                children: [
                  Icon(Icons.info_outline_rounded, color: Colors.grey.shade500),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'No completed team evaluations yet.',
                      style: TextStyle(color: Colors.grey.shade600),
                    ),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                for (int i = 0; i < sortedTeams.length && i < 8; i++)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: i == sortedTeams.length - 1 || i == 7 ? 0 : 10,
                    ),
                    child: _teamPerformanceRow(
                      i + 1,
                      sortedTeams[i].key,
                      sortedTeams[i].value,
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _teamPerformanceRow(int rank, String team, double score) {
    final progress = (score / 10).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.indigo.withOpacity(.09),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$rank',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(team, style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 5,
                    backgroundColor: Colors.grey.shade200,
                    valueColor: const AlwaysStoppedAnimation<Color>(Colors.indigo),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Text(
            '${score.toStringAsFixed(1)}/10',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // HIERARCHY
  // ==========================================================

  Widget _buildHierarchySection() {
    final batchLabel =
        selectedBatch.isEmpty ? 'All Batches' : selectedBatch;

    return _sectionContainer(
      title: 'Batch Structure',
      subtitle: 'Understand the selected batch at a glance.',
      icon: Icons.account_tree_rounded,
      child: Column(
        children: [
          _hierarchyItem(
            number: '01',
            icon: Icons.person_rounded,
            title: 'Teacher',
            valueText: teacherName.isEmpty ? 'No teacher' : teacherName,
            color: Colors.indigo,
          ),
          _verticalLine(),
          _hierarchyItem(
            number: '02',
            icon: Icons.layers_rounded,
            title: 'Batch',
            valueText: batchLabel,
            color: Colors.deepPurple,
          ),
          _verticalLine(),
          _hierarchyItem(
            number: '03',
            icon: Icons.groups_rounded,
            title: 'Groups',
            valueText: '$groupCount group${groupCount == 1 ? '' : 's'}',
            color: Colors.teal,
          ),
          _verticalLine(),
          _hierarchyItem(
            number: '04',
            icon: Icons.group_work_rounded,
            title: 'Teams',
            valueText: '$teamCount team${teamCount == 1 ? '' : 's'}',
            color: Colors.orange,
          ),
          _verticalLine(),
          _hierarchyItem(
            number: '05',
            icon: Icons.people_alt_rounded,
            title: 'Students',
            valueText: '$studentCount student${studentCount == 1 ? '' : 's'}',
            color: Colors.blue,
          ),
        ],
      ),
    );
  }

  Widget _hierarchyItem({
    required String number,
    required IconData icon,
    required String title,
    required String valueText,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withOpacity(.05),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: color.withOpacity(.15),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color,
              borderRadius:
                  BorderRadius.circular(12),
            ),
            child: Center(
              child: Text(
                number,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),

          const SizedBox(width: 15),

          Icon(
            icon,
            color: color,
          ),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: 12,
                  ),
                ),
                Text(
                  valueText,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _verticalLine() {
    return Container(
      height: 22,
      width: 2,
      color: Colors.grey.shade300,
    );
  }

  // ==========================================================
  // STUDENTS SUMMARY
  // ==========================================================

  Widget _buildBatchOverview() {
    final batchLabel =
        selectedBatch.isEmpty ? 'All Batches' : selectedBatch;

    return _sectionContainer(
      title: 'Current Batch Overview',
      subtitle:
          'A live snapshot of the batch selected above.',
      icon: Icons.dashboard_customize_rounded,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.indigo.withOpacity(.055),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Colors.indigo.withOpacity(.10),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: Colors.indigo.withOpacity(.10),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.layers_rounded,
                    color: Colors.indigo,
                    size: 27,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Selected batch',
                        style: TextStyle(
                          color: Colors.grey.shade600,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        batchLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                if (MediaQuery.sizeOf(context).width >= 720)
                  Text(
                    'Live data',
                    style: TextStyle(
                      color: Colors.green.shade700,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 650;
              final metrics = [
                _overviewMetric(
                  Icons.people_alt_rounded,
                  'Students',
                  '$studentCount',
                  Colors.teal,
                ),
                _overviewMetric(
                  Icons.groups_rounded,
                  'Groups',
                  '$groupCount',
                  Colors.indigo,
                ),
                _overviewMetric(
                  Icons.group_work_rounded,
                  'Teams',
                  '$teamCount',
                  Colors.deepPurple,
                ),
                _overviewMetric(
                  Icons.person_rounded,
                  'Teacher',
                  teacherName.isEmpty ? 'Not available' : teacherName,
                  Colors.orange,
                ),
              ];

              if (compact) {
                return Column(
                  children: [
                    for (int i = 0; i < metrics.length; i++) ...[
                      metrics[i],
                      if (i != metrics.length - 1)
                        const SizedBox(height: 10),
                    ],
                  ],
                );
              }

              return Row(
                children: [
                  for (int i = 0; i < metrics.length; i++) ...[
                    Expanded(child: metrics[i]),
                    if (i != metrics.length - 1)
                      const SizedBox(width: 12),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _overviewMetric(
    IconData icon,
    String label,
    String value,
    Color color,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withOpacity(.09),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActions() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 720;

        final actions = <Widget>[
          _dashboardAction(
            Icons.fact_check_rounded,
            'Attendance',
            'Mark and review attendance',
            Colors.blue,
            () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const AttendanceScreen(),
              ),
            ),
          ),
          _dashboardAction(
            Icons.assessment_rounded,
            'Reports',
            'View student performance',
            Colors.teal,
            () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const ReportsScreen(),
              ),
            ),
          ),
          _dashboardAction(
            Icons.fact_check_outlined,
            'Evaluation',
            'Evaluate the selected batch',
            Colors.deepPurple,
            () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const EvaluationScreen(),
              ),
            ),
          ),
          _dashboardAction(
            Icons.science_rounded,
            'Lab Activities',
            'Manage batch activities',
            Colors.orange,
            () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const LabActivitiesScreen(),
              ),
            ),
          ),
          _dashboardAction(
            Icons.people_alt_rounded,
            'Students',
            'Open students of this batch',
            Colors.green,
            () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => StudentsScreen(
                  teacherId:
                      AppSession.isTeacher ? AppSession.userId : null,
                  isAdmin: AppSession.isAdmin,
                ),
              ),
            ),
          ),
          _dashboardAction(
            Icons.groups_rounded,
            'Groups & Teams',
            'Manage group structure',
            Colors.indigo,
            () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => GroupsScreen(
                  teacherId:
                      AppSession.isAdmin ? null : AppSession.userId,
                  isAdmin: AppSession.isAdmin,
                ),
              ),
            ),
          ),
        ];

        return _sectionContainer(
          title: 'Quick Actions',
          subtitle:
              'Open a module directly while keeping the selected batch as the session context.',
          icon: Icons.flash_on_rounded,
          child: GridView.count(
            crossAxisCount: compact ? 1 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: compact ? 4.1 : 3.5,
            children: actions,
          ),
        );
      },
    );
  }

  Widget _dashboardAction(
    IconData icon,
    String title,
    String subtitle,
    Color color,
    VoidCallback onTap,
  ) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 13,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: color.withOpacity(.09),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: color, size: 24),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: Colors.grey.shade400,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _diagramBox(
    IconData icon,
    String label,
    String text,
    Color color,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: color.withOpacity(.05),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: color.withOpacity(.25),
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: color,
            child: Icon(
              icon,
              color: Colors.white,
            ),
          ),

          const SizedBox(width: 15),

          Expanded(
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    letterSpacing: 1,
                  ),
                ),

                const SizedBox(height: 3),

                Text(
                  text,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _diagramArrow(String relationship) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: 7,
      ),
      child: Column(
        children: [
          const Icon(
            Icons.arrow_downward_rounded,
            color: Colors.grey,
            size: 20,
          ),
          Text(
            relationship,
            style: TextStyle(
              fontSize: 10,
              color: Colors.grey.shade600,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // COMMON SECTION
  // ==========================================================

  Widget _sectionContainer({
    required String title,
    required String subtitle,
    required IconData icon,
    required Widget child,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment:
              CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color:
                        Colors.indigo.withOpacity(.08),
                    borderRadius:
                        BorderRadius.circular(12),
                  ),
                  child: Icon(
                    icon,
                    color: Colors.indigo,
                  ),
                ),

                const SizedBox(width: 13),

                Expanded(
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 3),

                      Text(
                        subtitle,
                        style: TextStyle(
                          color: Colors.grey.shade600,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 22),

            child,
          ],
        ),
      ),
    );
  }
}