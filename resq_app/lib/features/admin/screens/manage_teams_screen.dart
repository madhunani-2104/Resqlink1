import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';

class ManageTeamsScreen extends StatefulWidget {
  const ManageTeamsScreen({Key? key}) : super(key: key);

  @override
  State<ManageTeamsScreen> createState() => _ManageTeamsScreenState();
}

class _ManageTeamsScreenState extends State<ManageTeamsScreen> {
  final List<Map<String, dynamic>> _teams = [
    {
      'id': 'RT-ALPHA',
      'name': 'Alpha Squad (Medical)',
      'leader': 'Alex Rescuer',
      'members': 5,
      'status': 'On Duty',
      'activeIncidents': 2,
    },
    {
      'id': 'RT-BRAVO',
      'name': 'Bravo Squad (Flood Rescue)',
      'leader': 'Maria Garcia',
      'members': 8,
      'status': 'On Duty',
      'activeIncidents': 4,
    },
    {
      'id': 'RT-CHARLIE',
      'name': 'Charlie Squad (Evac)',
      'leader': 'David Miller',
      'members': 4,
      'status': 'Standby',
      'activeIncidents': 0,
    },
  ];

  void _showAddTeamDialog() {
    final nameCtrl = TextEditingController();
    final leaderCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Deploy New Rescue Team'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Team Name (e.g. Delta Squad)',
                    ),
                    validator: (value) {
                      return value == null || value.trim().isEmpty
                          ? 'Enter a team name'
                          : null;
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: leaderCtrl,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: 'Team Leader Name',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (formKey.currentState?.validate() == true) {
                setState(() {
                  _teams.add({
                    'id': 'RT-${_teams.length + 1}',
                    'name': nameCtrl.text.trim(),
                    'leader': leaderCtrl.text.trim().isEmpty
                        ? 'Unassigned'
                        : leaderCtrl.text.trim(),
                    'members': 3,
                    'status': 'On Duty',
                    'activeIncidents': 0,
                  });
                });
                Navigator.pop(ctx);
              }
            },
            child: const Text('Deploy Team'),
          ),
        ],
      ),
    ).whenComplete(() {
      nameCtrl.dispose();
      leaderCtrl.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Manage Rescue Teams'),
        backgroundColor: AppColors.headerBlue,
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.headerBlue,
        onPressed: _showAddTeamDialog,
        icon: const Icon(Icons.add),
        label: const Text('New Team'),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _teams.length,
        itemBuilder: (ctx, idx) {
          final t = _teams[idx];
          return Card(
            margin: const EdgeInsets.only(bottom: 14),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          t['name'],
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: t['status'] == 'On Duty'
                              ? AppColors.success.withOpacity(0.15)
                              : Colors.grey.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          t['status'],
                          style: TextStyle(
                            color: t['status'] == 'On Duty'
                                ? AppColors.success
                                : Colors.grey.shade700,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text('Team ID: ${t['id']} • Leader: ${t['leader']}'),
                  const SizedBox(height: 4),
                  Text(
                    'Roster: ${t['members']} Responders • Active Incidents: ${t['activeIncidents']}',
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
