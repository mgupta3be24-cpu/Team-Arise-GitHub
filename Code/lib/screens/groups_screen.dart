import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../services/batch_session.dart';
import 'teams_screen.dart';

class GroupsScreen extends StatelessWidget {
  GroupsScreen({
    super.key,
    this.teacherId,
    this.isAdmin = false,
  });

  final String? teacherId;
  final bool isAdmin;

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Groups'),
      ),
      body: _buildBody(context),
    );
  }

  // ==========================================================
  // LOAD GROUPS
  // ==========================================================

  Widget _buildBody(BuildContext context) {
    // ----------------------------------------------------------
    // ADMIN
    // ----------------------------------------------------------

    if (isAdmin) {
      return _groupsStream(
        context,
        _db.collection('groups').snapshots(),
      );
    }

    // ----------------------------------------------------------
    // TEACHER
    // ----------------------------------------------------------

    final loginTeacherId = teacherId?.trim() ?? '';

    if (loginTeacherId.isEmpty) {
      return const Center(
        child: Text(
          'Teacher information not available.',
          style: TextStyle(
            fontSize: 17,
          ),
        ),
      );
    }

    /*
     * IMPORTANT
     *
     * Our database currently has two possible teacher references:
     *
     * 1. teacherId = T001
     *
     * 2. teacherId = Firestore teacher document ID
     *
     * We resolve both and show groups belonging to either reference.
     */

    return FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
      future: _db
          .collection('teachers')
          .where(
            'teacherId',
            isEqualTo: loginTeacherId,
          )
          .limit(1)
          .get(),
      builder: (context, teacherSnapshot) {
        if (teacherSnapshot.connectionState ==
            ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        // ------------------------------------------------------
        // RESOLVE BOTH POSSIBLE IDS
        // ------------------------------------------------------

        final Set<String> teacherIds = {
          loginTeacherId,
        };

        if (teacherSnapshot.hasData &&
            teacherSnapshot.data!.docs.isNotEmpty) {
          final teacherDoc =
              teacherSnapshot.data!.docs.first;

          // Auto-generated Firestore document ID.
          teacherIds.add(teacherDoc.id);

          // Explicit teacherId field.
          final storedTeacherId =
              teacherDoc.data()['teacherId']?.toString().trim();

          if (storedTeacherId != null &&
              storedTeacherId.isNotEmpty) {
            teacherIds.add(storedTeacherId);
          }
        }

        // ------------------------------------------------------
        // GET GROUPS
        // ------------------------------------------------------

        return _groupsStream(
          context,
          _db
              .collection('groups')
              .where(
                'teacherId',
                whereIn: teacherIds.toList(),
              )
              .snapshots(),
        );
      },
    );
  }

  // ==========================================================
  // GROUP STREAM
  // ==========================================================

  Widget _groupsStream(
    BuildContext context,
    Stream<QuerySnapshot<Map<String, dynamic>>> stream,
  ) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snapshot) {
        // ------------------------------------------------------
        // LOADING
        // ------------------------------------------------------

        if (snapshot.connectionState ==
            ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        // ------------------------------------------------------
        // ERROR
        // ------------------------------------------------------

        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'Unable to load groups.\n\n${snapshot.error}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.red,
                  fontSize: 16,
                ),
              ),
            ),
          );
        }

        // ------------------------------------------------------
        // GROUPS
        // ------------------------------------------------------

        final sessionBatch = BatchSession.selectedBatch.trim();

        // Dashboard is the single source of truth for the current
        // batch. Empty means Admin selected "All Batches".
        final groups = (snapshot.data?.docs ?? [])
            .where((doc) {
              if (sessionBatch.isEmpty) return true;
              return _getGroupName(doc.data()) == sessionBatch;
            })
            .toList();

        // ------------------------------------------------------
        // SORT BY GROUP NAME
        // ------------------------------------------------------

        groups.sort((a, b) {
          final aName = _getGroupName(a.data());
          final bName = _getGroupName(b.data());

          return aName
              .toLowerCase()
              .compareTo(bName.toLowerCase());
        });

        // ------------------------------------------------------
        // EMPTY
        // ------------------------------------------------------

        if (groups.isEmpty) {
          return const Center(
            child: Text(
              'No groups found',
              style: TextStyle(
                fontSize: 18,
              ),
            ),
          );
        }

        // ------------------------------------------------------
        // DISPLAY
        // ------------------------------------------------------

        return ListView.builder(
          padding: const EdgeInsets.all(20),
          itemCount: groups.length,
          itemBuilder: (context, index) {
            final group = groups[index];
            final data = group.data();

            final groupName = _getGroupName(data);

            final teacherName =
                _getTeacherName(data);

            return Card(
              margin: const EdgeInsets.only(
                bottom: 15,
              ),
              elevation: 2,
              child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),

                // ------------------------------------------------
                // GROUP NUMBER
                // ------------------------------------------------

                leading: CircleAvatar(
                  radius: 25,
                  child: Text(
                    '${index + 1}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),

                // ------------------------------------------------
                // GROUP NAME
                // ------------------------------------------------

                title: Text(
                  groupName,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),

                // ------------------------------------------------
                // TEACHER
                // ------------------------------------------------

                subtitle: Padding(
                  padding: const EdgeInsets.only(
                    top: 6,
                  ),
                  child: Text(
                    teacherName == null
                        ? 'Teacher not assigned'
                        : 'Teacher: $teacherName',
                    style: const TextStyle(
                      fontSize: 14,
                    ),
                  ),
                ),

                // ------------------------------------------------
                // OPEN GROUP
                // ------------------------------------------------

                trailing: const Icon(
                  Icons.arrow_forward_ios,
                  size: 18,
                ),

                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TeamsScreen(
                        groupId: group.id,
                        groupName: groupName,
                      ),
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  // ==========================================================
  // GROUP NAME
  // ==========================================================

  String _getGroupName(
    Map<String, dynamic> data,
  ) {
    final groupName =
        data['groupName']?.toString().trim();

    if (groupName != null &&
        groupName.isNotEmpty) {
      return groupName;
    }

    final name =
        data['name']?.toString().trim();

    if (name != null &&
        name.isNotEmpty) {
      return name;
    }

    return 'Unnamed Group';
  }

  // ==========================================================
  // TEACHER NAME
  // ==========================================================

  String? _getTeacherName(
    Map<String, dynamic> data,
  ) {
    final teacherName =
        data['teacherName']?.toString().trim();

    if (teacherName != null &&
        teacherName.isNotEmpty) {
      return teacherName;
    }

    return null;
  }
}