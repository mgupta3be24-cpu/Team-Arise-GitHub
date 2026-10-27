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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('$groupName - Teams'),
      ),

      body: StreamBuilder(
        stream: service.getTeams(groupId),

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
                  fontSize: 18,
                ),
              ),
            );
          }

          // ------------------------------------------------------
          // TEAM LIST
          // ------------------------------------------------------

          return ListView.builder(
            padding: const EdgeInsets.all(20),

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

              return Card(
                margin: const EdgeInsets.only(
                  bottom: 15,
                ),

                elevation: 2,

                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),

                  // ------------------------------------------------
                  // SERIAL NUMBER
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
                  // TEAM NAME
                  // ------------------------------------------------

                  title: Text(
                    teamName,

                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),

                  // ------------------------------------------------
                  // TEAM LEADER
                  // ------------------------------------------------

                  subtitle: Padding(
                    padding: const EdgeInsets.only(
                      top: 6,
                    ),

                    child: Text(
                      storedLeaderName.isNotEmpty
                          ? 'Team Leader: $storedLeaderName'
                          : 'Team Leader: Not assigned',
                      style: const TextStyle(
                        fontSize: 14,
                      ),
                    ),
                  ),

                  trailing: const Icon(
                    Icons.arrow_forward_ios,
                    size: 18,
                  ),

                  // ------------------------------------------------
                  // OPEN TEAM
                  // ------------------------------------------------

                  onTap: () {
                    Navigator.push(
                      context,

                      MaterialPageRoute(
                        builder: (_) => StudentsScreen(
                          teamId: team.id,
                          teamName: teamName,
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}