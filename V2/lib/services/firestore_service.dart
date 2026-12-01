import 'package:cloud_firestore/cloud_firestore.dart';
import 'app_session.dart';

class FirestoreService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  // ============================================================
  // TEACHERS
  // ============================================================

  Stream<QuerySnapshot<Map<String, dynamic>>> getTeachers() {
    return _db.collection('teachers').snapshots();
  }

  Future<QueryDocumentSnapshot<Map<String, dynamic>>?>
      findTeacherByName(String teacherName) async {
    final cleanName = teacherName.trim();

    if (cleanName.isEmpty) return null;

    final result = await _db
        .collection('teachers')
        .where('name', isEqualTo: cleanName)
        .limit(1)
        .get();

    if (result.docs.isEmpty) {
      return null;
    }

    return result.docs.first;
  }

  Future<DocumentReference<Map<String, dynamic>>>
      findOrCreateTeacher(String teacherName) async {
    final cleanName = teacherName.trim();

    if (cleanName.isEmpty) {
      throw Exception('Teacher name cannot be empty.');
    }

    final existing = await findTeacherByName(cleanName);

    // Existing teacher = REUSE SAME TEACHER ID
    if (existing != null) {
      await existing.reference.update({
        'name': cleanName,
        'active': true,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      return existing.reference;
    }

    final ref = _db.collection('teachers').doc();

    await ref.set({
      'name': cleanName,
      'active': true,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return ref;
  }

  // ============================================================
  // GROUPS
  // ============================================================

  Stream<QuerySnapshot<Map<String, dynamic>>> getAllGroups() {
    final query = _db.collection('groups');

    if (AppSession.isTeacher) {
      return query
          .where('teacherId', isEqualTo: AppSession.userId)
          .snapshots();
    }

    return query.snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> getGroups(
    String teacherId,
  ) {
    return _db
        .collection('groups')
        .where('teacherId', isEqualTo: teacherId)
        .snapshots();
  }

  Future<QueryDocumentSnapshot<Map<String, dynamic>>?>
      findGroup({
    required String groupName,
    required String teacherId,
  }) async {
    final cleanName = groupName.trim();

    if (cleanName.isEmpty) return null;

    final result = await _db
        .collection('groups')
        .where('name', isEqualTo: cleanName)
        .where('teacherId', isEqualTo: teacherId)
        .limit(1)
        .get();

    if (result.docs.isEmpty) {
      return null;
    }

    return result.docs.first;
  }

  Future<DocumentReference<Map<String, dynamic>>>
      findOrCreateGroup({
    required String groupName,
    required String teacherId,
  }) async {
    final cleanName = groupName.trim();

    if (cleanName.isEmpty) {
      throw Exception('Group name cannot be empty.');
    }

    final existing = await findGroup(
      groupName: cleanName,
      teacherId: teacherId,
    );

    if (existing != null) {
      await existing.reference.update({
        'name': cleanName,
        'groupName': cleanName,
        'teacherId': teacherId,
        'active': true,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      return existing.reference;
    }

    final ref = _db.collection('groups').doc();

    await ref.set({
      'name': cleanName,
      'groupName': cleanName,
      'teacherId': teacherId,
      'active': true,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return ref;
  }

  // ============================================================
  // STUDENTS
  // ============================================================

  // College roll number = Student ID.
  //
  // students/{rollNumber}

  Future<QueryDocumentSnapshot<Map<String, dynamic>>?>
      findStudentInGroup({
    required String rollNumber,
    required String groupId,
    required String teacherId,
  }) async {
    final cleanRoll = rollNumber.trim();

    if (cleanRoll.isEmpty) return null;

    final result = await _db
        .collection('students')
        .where('rollNumber', isEqualTo: cleanRoll)
        .where('groupId', isEqualTo: groupId)
        .where('teacherId', isEqualTo: teacherId)
        .limit(1)
        .get();

    if (result.docs.isEmpty) {
      return null;
    }

    return result.docs.first;
  }

  // ------------------------------------------------------------
  // FIND STUDENT ANYWHERE
  // ------------------------------------------------------------

  Future<DocumentSnapshot<Map<String, dynamic>>?>
      findStudentAnywhere(String rollNumber) async {
    final cleanRoll = rollNumber.trim();

    if (cleanRoll.isEmpty) {
      return null;
    }

    final doc = await _db
        .collection('students')
        .doc(cleanRoll)
        .get();

    if (!doc.exists) {
      return null;
    }

    return doc;
  }

  // ------------------------------------------------------------
  // ADD STUDENT
  // ------------------------------------------------------------

  Future<void> addStudent({
    required String rollNumber,
    required String name,
    required String teacherId,
    required String groupId,
    String? email,
    String? teamId,
    String? teamName,
    String? groupName,
    String? teacherName,
    bool isTeamLeader = false,
  }) async {
    final cleanRoll = rollNumber.trim();
    final cleanName = name.trim();

    if (cleanRoll.isEmpty) {
      throw Exception('Roll number cannot be empty.');
    }

    if (cleanName.isEmpty) {
      throw Exception('Student name cannot be empty.');
    }

    final studentRef =
        _db.collection('students').doc(cleanRoll);

    await _db.runTransaction((transaction) async {
      final existing = await transaction.get(studentRef);
      if (existing.exists) {
        throw StateError(existing.data()?['active'] == false
            ? 'Student was removed. Ask the admin to restore the record.'
            : 'A student with this roll number already exists.');
      }
      transaction.set(studentRef, {
      'studentId': cleanRoll,
      'rollNumber': cleanRoll,
      'name': cleanName,

      if (email != null && email.trim().isNotEmpty)
        'email': email.trim(),

      'teacherId': teacherId,
      if (teacherName != null && teacherName.trim().isNotEmpty)
        'teacherName': teacherName.trim(),
      'groupId': groupId,
      if (groupName != null && groupName.trim().isNotEmpty)
        'groupName': groupName.trim(),

      'teamId': teamId,
      'teamName': teamName,

      'isTeamLeader': isTeamLeader,

      'active': true,

      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    });
  }

  // ------------------------------------------------------------
  // UPDATE STUDENT
  // ------------------------------------------------------------

  Future<void> updateStudent({
    required String studentId,
    required String name,
    String? email,
    String? teamId,
    String? teamName,
    bool? isTeamLeader,
  }) async {
    final data = <String, dynamic>{
      'name': name.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (email != null) {
      data['email'] = email.trim();
    }

    if (teamId != null) {
      data['teamId'] = teamId;
    }

    if (teamName != null) {
      data['teamName'] = teamName;
    }

    if (isTeamLeader != null) {
      data['isTeamLeader'] = isTeamLeader;
    }

    await _db
        .collection('students')
        .doc(studentId)
        .update(data);
  }

  // ------------------------------------------------------------
  // REMOVE STUDENT
  // ------------------------------------------------------------

  Future<void> removeStudent(
    String studentDocumentId,
  ) async {
    await _db
        .collection('students')
        .doc(studentDocumentId)
        .update({
          'active': false,
          'deletedAt': FieldValue.serverTimestamp(),
          'deletedBy': AppSession.userId,
          'deletedByName': AppSession.userName,
        });
  }

  // ------------------------------------------------------------
  // ALL STUDENTS
  // ------------------------------------------------------------

  Stream<QuerySnapshot<Map<String, dynamic>>> getAllStudents() {
    final query = _db.collection('students');

    if (AppSession.isTeacher) {
      return query
          .where('teacherId', isEqualTo: AppSession.userId)
          .snapshots();
    }

    return query.snapshots();
  }

  // ------------------------------------------------------------
  // STUDENTS OF TEAM
  // ------------------------------------------------------------

  Stream<QuerySnapshot<Map<String, dynamic>>> getStudents(
    String teamId,
  ) {
    return _db
        .collection('students')
        .where('teamId', isEqualTo: teamId)
        .snapshots();
  }

  // ------------------------------------------------------------
  // STUDENTS OF GROUP
  // ------------------------------------------------------------

  Stream<QuerySnapshot<Map<String, dynamic>>>
      getGroupStudents(
    String groupId,
  ) {
    return _db
        .collection('students')
        .where('groupId', isEqualTo: groupId)
        .snapshots();
  }

  // ============================================================
  // TEAMS
  // ============================================================

  Stream<QuerySnapshot<Map<String, dynamic>>> getAllTeams() {
    final query = _db.collection('teams');

    if (AppSession.isTeacher) {
      return query
          .where('teacherId', isEqualTo: AppSession.userId)
          .snapshots();
    }

    return query.snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> getTeams(
    String groupId,
  ) {
    return _db
        .collection('teams')
        .where('groupId', isEqualTo: groupId)
        .snapshots();
  }

  // ------------------------------------------------------------
  // FIND TEAM
  // ------------------------------------------------------------

  Future<QueryDocumentSnapshot<Map<String, dynamic>>?>
      findTeam({
    required String teamName,
    required String groupId,
  }) async {
    final cleanTeamName = teamName.trim();

    if (cleanTeamName.isEmpty) {
      return null;
    }

    // First check the new standard field.
    final byTeamName = await _db
        .collection('teams')
        .where('teamName', isEqualTo: cleanTeamName)
        .where('groupId', isEqualTo: groupId)
        .limit(1)
        .get();

    if (byTeamName.docs.isNotEmpty) {
      return byTeamName.docs.first;
    }

    // Compatibility with old records using "name".
    final byName = await _db
        .collection('teams')
        .where('name', isEqualTo: cleanTeamName)
        .where('groupId', isEqualTo: groupId)
        .limit(1)
        .get();

    if (byName.docs.isNotEmpty) {
      return byName.docs.first;
    }

    return null;
  }

  // ------------------------------------------------------------
  // FIND OR CREATE TEAM
  // ------------------------------------------------------------

  Future<DocumentReference<Map<String, dynamic>>>
      findOrCreateTeam({
    required String teamName,
    required String groupId,
    String? teamLeaderId,
    String? teamLeaderName,
  }) async {
    final cleanTeamName = teamName.trim();

    if (cleanTeamName.isEmpty) {
      throw Exception('Team name cannot be empty.');
    }

    // Carry the owning teacher from the parent group onto the team.
    // This lets teacher accounts query only their own teams.
    String? owningTeacherId;
    final parentGroup = await _db.collection('groups').doc(groupId).get();
    if (parentGroup.exists) {
      final groupData = parentGroup.data();
      final value = groupData?['teacherId']?.toString().trim();
      if (value != null && value.isNotEmpty) {
        owningTeacherId = value;
      }
    }

    final existing = await findTeam(
      teamName: cleanTeamName,
      groupId: groupId,
    );

    // ----------------------------------------------------------
    // EXISTING TEAM
    // ----------------------------------------------------------

    if (existing != null) {
      final updateData = <String, dynamic>{
        'name': cleanTeamName,
        'teamName': cleanTeamName,
        'groupId': groupId,
        if (owningTeacherId != null) 'teacherId': owningTeacherId,
        'active': true,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (teamLeaderId != null &&
          teamLeaderId.trim().isNotEmpty) {
        updateData['teamLeaderId'] =
            teamLeaderId.trim();
      }

      if (teamLeaderName != null &&
          teamLeaderName.trim().isNotEmpty) {
        updateData['teamLeaderName'] =
            teamLeaderName.trim();
      }

      await existing.reference.update(updateData);

      return existing.reference;
    }

    // ----------------------------------------------------------
    // NEW TEAM
    // ----------------------------------------------------------

    final ref = _db.collection('teams').doc();

    await ref.set({
      'name': cleanTeamName,
      'teamName': cleanTeamName,

      'groupId': groupId,

      if (owningTeacherId != null) 'teacherId': owningTeacherId,

      'teamLeaderId':
          teamLeaderId?.trim().isNotEmpty == true
              ? teamLeaderId!.trim()
              : null,

      'teamLeaderName':
          teamLeaderName?.trim().isNotEmpty == true
              ? teamLeaderName!.trim()
              : null,

      'active': true,

      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return ref;
  }

  // ------------------------------------------------------------
  // ASSIGN STUDENT TO TEAM
  // ------------------------------------------------------------

  Future<void> assignStudentToTeam({
    required String studentId,
    required String teamId,
    required String teamName,
    bool isTeamLeader = false,
  }) async {
    await _db
        .collection('students')
        .doc(studentId)
        .update({
      'teamId': teamId,
      'teamName': teamName,
      'isTeamLeader': isTeamLeader,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  // ------------------------------------------------------------
  // SET TEAM LEADER
  // ------------------------------------------------------------

  Future<void> setTeamLeader({
    required String teamId,
    required String studentId,
    required String studentName,
  }) async {
    // Get team
    final teamRef = _db
        .collection('teams')
        .doc(teamId);

    // Remove leader status from all current members.
    final currentLeaders = await _db
        .collection('students')
        .where('teamId', isEqualTo: teamId)
        .where('isTeamLeader', isEqualTo: true)
        .get();

    final batch = _db.batch();

    for (final student in currentLeaders.docs) {
      batch.update(
        student.reference,
        {
          'isTeamLeader': false,
          'updatedAt': FieldValue.serverTimestamp(),
        },
      );
    }

    // Mark selected student as leader.
    batch.update(
      _db.collection('students').doc(studentId),
      {
        'isTeamLeader': true,
        'updatedAt': FieldValue.serverTimestamp(),
      },
    );

    // Store leader in team.
    batch.update(
      teamRef,
      {
        'teamLeaderId': studentId,
        'teamLeaderName': studentName.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      },
    );

    await batch.commit();
  }

  // ============================================================
  // LAB ACTIVITIES
  // ============================================================

  Stream<QuerySnapshot<Map<String, dynamic>>>
      getAllLabActivities() {
    final query = _db.collection('labActivities');

    if (AppSession.isTeacher) {
      return query
          .where('teacherId', isEqualTo: AppSession.userId)
          .snapshots();
    }

    return query.snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>>
      getLabActivities(
    String teamId,
  ) {
    return _db
        .collection('labActivities')
        .where('teamId', isEqualTo: teamId)
        .snapshots();
  }

  // ============================================================
  // ATTENDANCE
  // ============================================================

  Stream<DocumentSnapshot<Map<String, dynamic>>>
      getAttendance(
    String activityId,
    String studentId,
  ) {
    final id = '${activityId}_$studentId';

    return _db
        .collection('attendance')
        .doc(id)
        .snapshots();
  }

  // ============================================================
  // EVALUATION
  // ============================================================

  Stream<DocumentSnapshot<Map<String, dynamic>>>
      getEvaluation(
    String activityId,
    String studentId,
  ) {
    final id = '${activityId}_$studentId';

    return _db
        .collection('evaluations')
        .doc(id)
        .snapshots();
  }

  // ============================================================
  // TEAM COMMENT
  // ============================================================

  Stream<DocumentSnapshot<Map<String, dynamic>>>
      getTeamComment(
    String activityId,
  ) {
    return _db
        .collection('teamComments')
        .doc(activityId)
        .snapshots();
  }
}