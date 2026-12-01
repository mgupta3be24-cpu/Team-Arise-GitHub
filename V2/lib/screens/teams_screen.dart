import '../labflow_ui.dart';
import 'package:flutter/material.dart';
import '../services/firestore_service.dart';
import 'students_screen.dart';

class TeamsScreen extends StatelessWidget {
  final String groupId;
  final String groupName;

  TeamsScreen({
    super.key,
    required this.groupId,
    required this.groupName,
  });

  final FirestoreService service = FirestoreService();
  late final _teamsStream = service.getTeams(groupId);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('$groupName - Teams'),
      ),

      body: StreamBuilder(
        stream: _teamsStream,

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
                  'Unable to load teams.\n\n${snapshot.error}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.red,
                    fontSize: 16,
                  ),
                ),
              ),
            );
          }

          final teams = snapshot.data?.docs ?? [];

          // ------------------------------------------------------
          // EMPTY
          // ------------------------------------------------------

          if (teams.isEmpty) {
            return const Center(
              child: Text(
                'No teams found',
                style: TextStyle(
                  fontSize: 16,
                ),
              ),
            );
          }

          // ------------------------------------------------------
          // TEAM LIST
          // ------------------------------------------------------

          return GridView.builder(
          padding: const EdgeInsets.all(20),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 350, mainAxisExtent: 220, crossAxisSpacing: 14, mainAxisSpacing: 14),
          itemCount: teams.length,

            itemBuilder: (context, index) {
              final team = teams[index];

              final data = team.data();

              // ------------------------------------------------
              // TEAM NAME
              // ------------------------------------------------

              final teamName =
                  data['teamName']?.toString().trim().isNotEmpty == true
                      ? data['teamName'].toString()
                      : data['name']?.toString().trim().isNotEmpty == true
                          ? data['name'].toString()
                          : 'Unnamed Team';

              // ------------------------------------------------
              // LEADER
              // ------------------------------------------------

              final storedLeaderName =
                  data['leaderName']?.toString().trim() ?? '';

              return LabModuleTile(title: teamName, subtitle: storedLeaderName.isNotEmpty ? 'Team leader: $storedLeaderName' : 'Team leader not assigned', icon: Icons.groups_outlined, eyebrow: 'TEAM ${index + 1}', onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => StudentsScreen(teamId: team.id, teamName: teamName))),);
            },
          );
        },
      ),
    );
  }
}