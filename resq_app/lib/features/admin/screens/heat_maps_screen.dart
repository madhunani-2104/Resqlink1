import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../map/providers/map_provider.dart';
import '../../sos/models/sos_model.dart';

class HeatMapsScreen extends StatefulWidget {
  const HeatMapsScreen({Key? key}) : super(key: key);

  @override
  State<HeatMapsScreen> createState() => _HeatMapsScreenState();
}

class _HeatMapsScreenState extends State<HeatMapsScreen> {
  String _activeLayer = 'Distress Heat';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshMapData());
  }

  Future<void> _refreshMapData() async {
    final provider = context.read<MapProvider>();
    await provider.fetchMapLayers();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final mapProvider = context.watch<MapProvider>();
    final victims = mapProvider.victims;
    final mapCenter = victims.isNotEmpty
        ? LatLng(victims.first.latitude!, victims.first.longitude!)
        : mapProvider.currentLocation ?? MapProvider.mapViewportCenter;

    return Scaffold(
      appBar: AppBar(
        title: const Text('GIS Hazard & Heat Maps'),
        backgroundColor: AppColors.headerBlue,
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: Colors.white,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: ['Distress Heat'].map((layer) {
                  final isSelected = _activeLayer == layer;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: ChoiceChip(
                      label: Text(layer),
                      selected: isSelected,
                      selectedColor: AppColors.headerBlue,
                      labelStyle: TextStyle(
                        color: isSelected ? Colors.white : Colors.black87,
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                      onSelected: (selected) {
                        if (selected) setState(() => _activeLayer = layer);
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Text(
              'Evacuation routes and water-level risk overlays are unavailable because no real GIS data source exists.',
              style: TextStyle(fontSize: 11, color: Colors.black54),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refreshMapData,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  SizedBox(
                    height: MediaQuery.of(context).size.height * 0.68,
                    child: Stack(
                      children: [
                        FlutterMap(
                          options: MapOptions(
                            initialCenter: mapCenter,
                            initialZoom: 13,
                          ),
                          children: [
                            TileLayer(
                              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                              userAgentPackageName: 'com.resq.app',
                            ),
                            CircleLayer(
                              circles: mapProvider.safeZones.map((zone) {
                                return CircleMarker(
                                  point: LatLng(zone.latitude, zone.longitude),
                                  radius: zone.radiusMeters,
                                  useRadiusInMeter: true,
                                  color: AppColors.success.withOpacity(0.2),
                                  borderColor: AppColors.success,
                                  borderStrokeWidth: 2,
                                );
                              }).toList(),
                            ),
                            MarkerLayer(
                              markers: [
                                ...mapProvider.safeZones.map((zone) {
                                  return Marker(
                                    point: LatLng(
                                      zone.latitude,
                                      zone.longitude,
                                    ),
                                    width: 48,
                                    height: 48,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: AppColors.success,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 2,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.shield,
                                        color: Colors.white,
                                        size: 30,
                                      ),
                                    ),
                                  );
                                }),
                                ...mapProvider.shelters.map((shelter) {
                                  return Marker(
                                    point: LatLng(
                                      shelter.latitude,
                                      shelter.longitude,
                                    ),
                                    width: 48,
                                    height: 48,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: AppColors.accentAlert,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.white,
                                          width: 2,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.night_shelter_rounded,
                                        color: Colors.white,
                                        size: 30,
                                      ),
                                    ),
                                  );
                                }),
                              ],
                            ),
                            if (_activeLayer == 'Distress Heat') ...[
                              CircleLayer(
                                circles: victims
                                    .where(
                                      (victim) =>
                                          _hasRiskData(victim) &&
                                          victim.accuracy > 0,
                                    )
                                    .map((victim) {
                                      final color = _riskColor(victim);
                                      return CircleMarker(
                                        point: LatLng(
                                          victim.latitude!,
                                          victim.longitude!,
                                        ),
                                        radius: victim.accuracy,
                                        useRadiusInMeter: true,
                                        color: color.withOpacity(0.22),
                                        borderColor: color,
                                        borderStrokeWidth: 2,
                                      );
                                    })
                                    .toList(),
                              ),
                              MarkerLayer(
                                markers: victims.map((victim) {
                                  return Marker(
                                    point: LatLng(
                                      victim.latitude!,
                                      victim.longitude!,
                                    ),
                                    width: 42,
                                    height: 42,
                                    child: const Icon(
                                      Icons.warning_rounded,
                                      color: AppColors.primary,
                                      size: 36,
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ],
                        ),
                        if (_activeLayer == 'Distress Heat' && victims.isEmpty)
                          const Center(
                            child: Card(
                              child: Padding(
                                padding: EdgeInsets.all(16),
                                child: Text(
                                  'No active SOS locations available.',
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          bottom: 20,
                          left: 20,
                          right: 20,
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(14.0),
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: const [
                                    _LegendItem(
                                      color: AppColors.severityCritical,
                                      label: 'High Risk',
                                    ),
                                    SizedBox(width: 18),
                                    _LegendItem(
                                      color: AppColors.severityMedium,
                                      label: 'Moderate Risk',
                                    ),
                                    SizedBox(width: 18),
                                    _LegendItem(
                                      color: AppColors.success,
                                      label: 'Low Risk',
                                    ),
                                    SizedBox(width: 18),
                                    _LegendItem(
                                      color: AppColors.success,
                                      label: 'Safe Zone',
                                    ),
                                  ],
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
            ),
          ),
        ],
      ),
    );
  }

  Color _riskColor(SosModel victim) {
    final risk = victim.riskLevel?.toUpperCase();
    final severity = victim.severity.toUpperCase();
    if (risk == 'HIGH' ||
        risk == 'CRITICAL' ||
        severity == 'HIGH' ||
        severity == 'CRITICAL' ||
        (victim.riskScore ?? 0) >= 70) {
      return AppColors.severityCritical;
    }
    if (risk == 'MEDIUM' ||
        risk == 'MODERATE' ||
        severity == 'MEDIUM' ||
        (victim.riskScore ?? 0) >= 40) {
      return AppColors.severityMedium;
    }
    return AppColors.success;
  }

  bool _hasRiskData(SosModel victim) {
    return victim.riskLevel != null ||
        victim.riskScore != null ||
        victim.severity.trim().isNotEmpty;
  }
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendItem({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}
