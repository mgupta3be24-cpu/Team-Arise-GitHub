import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'app_session.dart';

// One batch-wide lock per actual teacher ID and academic batch.
DocumentReference<Map<String, dynamic>> batchMarksLockRef(
  FirebaseFirestore db, String teacherId, String batch,
) => db.collection('marksLocks').doc(base64Url.encode(utf8.encode(jsonEncode([teacherId, batch]))));

class MarksLockedException implements Exception {
  const MarksLockedException();
  @override
  String toString() => 'Marks are locked. Ask the administrator to reopen them.';
}

// All reads must occur before any transaction writes. A concurrent lock
// changes a document read by this transaction, forcing a retry.
Future<void> checkMarksWritable(Transaction transaction, FirebaseFirestore db,
    String teacherId, String batch, {DocumentReference<Map<String, dynamic>>? activity}) async {
  if (!AppSession.isTeacher || AppSession.userId.trim() != teacherId || batch.isEmpty) {
    throw StateError('Teacher and batch required.');
  }
  final batchLock = await transaction.get(batchMarksLockRef(db, teacherId, batch));
  if (batchLock.data()?['locked'] == true) throw const MarksLockedException();
  if (activity != null) {
    final current = await transaction.get(activity);
    final data = current.data();
    if (!current.exists || data?['teacherId'] != teacherId || data?['batchName'] != batch) {
      throw StateError('Activity is missing or belongs to another teacher/batch.');
    }
    if (data?['marksLocked'] == true) throw const MarksLockedException();
  }
}
