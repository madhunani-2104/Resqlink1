import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/file_access_service.dart';
import '../services/incident_report_formatter.dart';
import '../../sos/models/sos_model.dart';
import '../../sos/providers/sos_provider.dart';
import '../../rescue_activity/providers/rescue_activity_provider.dart';
import '../providers/admin_provider.dart';

class ReportsExportScreen extends StatelessWidget {
  const ReportsExportScreen({Key? key}) : super(key: key);

  Future<void> _exportIncidentDraft(BuildContext context) async {
    final sosProvider = context.read<SosProvider>();
    await sosProvider.fetchDispatchQueue();

    if (!context.mounted) return;
    if (sosProvider.activeSosList.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No active SOS incident is available for a draft.'),
        ),
      );
      return;
    }

    final alert = await showDialog<SosModel>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Select SOS incident'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: sosProvider.activeSosList.length,
            itemBuilder: (_, index) {
              final item = sosProvider.activeSosList[index];
              return ListTile(
                title: Text(item.sosId),
                subtitle: Text(
                  '${item.userName} - ${item.severity} - ${item.status}',
                ),
                onTap: () => Navigator.pop(dialogContext, item),
              );
            },
          ),
        ),
      ),
    );

    if (alert == null || !context.mounted) return;
    final draft = await sosProvider.fetchIncidentDraft(alert.sosId);
    if (!context.mounted) return;
    if (draft == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to prepare the incident draft.')),
      );
      return;
    }

    final saved = await FileAccessService.saveTextFile(
      fileName: 'fir_emergency_incident_draft_${alert.sosId}.json',
      content: const JsonEncoder.withIndent('  ').convert(draft),
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved
              ? '${FileAccessService.exportSuccessMessage('FIR / Emergency Incident Draft')} It has not been legally filed.'
              : 'Unable to save the incident draft.',
        ),
        backgroundColor: saved ? AppColors.success : Colors.red,
      ),
    );
  }

  Future<void> _exportFormat(BuildContext context, String format) async {
    if (format == 'PDF' || format == 'MESH_AUDIT') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This export is deferred. Use the available CSV or JSON exports.',
          ),
        ),
      );
      return;
    }

    final adminProvider = context.read<AdminProvider>();
    final sosProvider = context.read<SosProvider>();
    final activityProvider = RescueActivityProvider();

    await Future.wait([
      adminProvider.fetchAdminStats(),
      sosProvider.fetchDispatchQueue(),
      activityProvider.loadActivities(),
    ]);

    final stats = adminProvider.stats;
    final alerts = sosProvider.activeSosList;
    final reportData = {
      'generatedAt': DateTime.now().toIso8601String(),
      'summary': {
        'totalUsers': stats.totalUsers,
        'totalResponders': stats.totalResponders,
        'activeSosCount': stats.activeSosCount,
        'acknowledgedSosCount': stats.acknowledgedSosCount,
        'rescuedSosCount': stats.rescuedSosCount,
        'totalMeshPackets': stats.totalMeshPackets,
      },
      'activeSos': alerts.map((alert) => alert.toJson()).toList(),
      'completedRescueActivities': activityProvider.activities
          .map(IncidentReportFormatter.activityToJson)
          .toList(),
    };

    final isJson = format == 'JSON';
    final content = isJson
        ? IncidentReportFormatter.toJson(reportData)
        : IncidentReportFormatter.toCsv(
            reportData,
            alerts,
            activityProvider.activities,
          );
    final fileName = isJson
        ? 'resq_incident_report.json'
        : 'resq_incident_report.csv';
    final saved = await FileAccessService.saveTextFile(
      fileName: fileName,
      content: content,
    );

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved
              ? FileAccessService.exportSuccessMessage('Incident report')
              : 'Unable to save incident report.',
        ),
        backgroundColor: saved ? AppColors.success : Colors.red,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reports & Export Data'),
        backgroundColor: AppColors.headerBlue,
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Automated Capstone & Incident Reports',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),
              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.description_outlined,
                    color: AppColors.primary,
                    size: 32,
                  ),
                  title: const Text('FIR / Emergency Incident Draft'),
                  subtitle: const Text(
                    'Prepare a draft from an active SOS using available incident data. Not a legal filing.',
                  ),
                  trailing: IconButton(
                    tooltip: 'Export FIR incident draft',
                    icon: const Icon(Icons.download),
                    onPressed: () => _exportIncidentDraft(context),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.history_edu_outlined,
                    color: AppColors.success,
                    size: 32,
                  ),
                  title: const Text('Completed Rescue Activity Report'),
                  subtitle: const Text(
                    'Incident, victim, responder, risk, resolution and feedback data',
                  ),
                  trailing: IconButton(
                    tooltip: 'Export completed rescue report',
                    icon: const Icon(Icons.download),
                    onPressed: () => _exportFormat(context, 'JSON'),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.picture_as_pdf,
                    color: AppColors.primary,
                    size: 32,
                  ),
                  title: const Text('Daily Incident Summary PDF (deferred)'),
                  subtitle: const Text(
                    'PDF generation is not implemented. Export CSV or JSON instead.',
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.download),
                    onPressed: null,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.hub_outlined,
                    color: AppColors.headerBlue,
                    size: 32,
                  ),
                  title: const Text('Mesh Network Packet Audit Log (deferred)'),
                  subtitle: const Text(
                    'Packet-level audit data is not available for export yet.',
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.download),
                    onPressed: null,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Export Raw System Data',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.headerBlue,
                      ),
                      onPressed: () => _exportFormat(context, 'CSV'),
                      icon: const Icon(Icons.table_chart_outlined),
                      label: const Text('Export CSV'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.purple,
                      ),
                      onPressed: () => _exportFormat(context, 'JSON'),
                      icon: const Icon(Icons.code_rounded),
                      label: const Text('Export JSON'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
