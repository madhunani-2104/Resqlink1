import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../providers/map_provider.dart';
import '../../sos/models/sos_model.dart';
import '../../../core/constants/app_colors.dart';

LatLng _victimPoint(SosModel victim) =>
    LatLng(victim.latitude!, victim.longitude!);

class LiveMapScreen extends StatefulWidget {
  const LiveMapScreen({Key? key}) : super(key: key);

  @override
  State<LiveMapScreen> createState() => _LiveMapScreenState();
}

class _LiveMapScreenState extends State<LiveMapScreen> {
  final MapController _mapController = MapController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshMapLayers());
  }

  Future<void> _refreshMapLayers() async {
    await context.read<MapProvider>().fetchMapLayers();
    if (mounted) {
      setState(() {});
      _fitAllMapLayers();
    }
  }

  void _fitAllMapLayers() {
    final provider = context.read<MapProvider>();
    final points = <LatLng>[
      if (provider.currentLocation != null) provider.currentLocation!,
      ...provider.safeZones.map(
        (zone) => LatLng(zone.latitude, zone.longitude),
      ),
      ...provider.shelters.map(
        (shelter) => LatLng(shelter.latitude, shelter.longitude),
      ),
      ...provider.victims.map(_victimPoint),
    ];

    if (points.length < 2) return;

    try {
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(points),
          padding: const EdgeInsets.all(56),
        ),
      );
    } catch (_) {
      // The map controller is not ready until the map has mounted.
    }
  }

  @override
  Widget build(BuildContext context) {
    final mapProvider = Provider.of<MapProvider>(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live Disaster Map & GIS'),
        actions: [
          IconButton(
            tooltip: 'Refresh map layers',
            icon: const Icon(Icons.refresh),
            onPressed: _refreshMapLayers,
          ),
          IconButton(
            icon: const Icon(Icons.my_location),
            onPressed: mapProvider.currentLocation == null
                ? null
                : () => _mapController.move(mapProvider.currentLocation!, 14.0),
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter:
                  mapProvider.currentLocation ?? MapProvider.mapViewportCenter,
              initialZoom: 14.0,
              onMapReady: _fitAllMapLayers,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.resq.app',
              ),

              // Safe Zone Radius Circles
              CircleLayer(
                circles: mapProvider.safeZones.map((sz) {
                  return CircleMarker(
                    point: LatLng(sz.latitude, sz.longitude),
                    color: AppColors.success.withOpacity(0.2),
                    borderColor: AppColors.success,
                    borderStrokeWidth: 2,
                    useRadiusInMeter: true,
                    radius: sz.radiusMeters,
                  );
                }).toList(),
              ),

              // Risk areas use the SOS location accuracy as the geographic radius.
              CircleLayer(
                circles: mapProvider.victims
                    .where(
                      (victim) => _hasRiskData(victim) && victim.accuracy > 0,
                    )
                    .map((victim) {
                      final color = _riskColor(victim);
                      return CircleMarker(
                        point: _victimPoint(victim),
                        color: color.withOpacity(0.16),
                        borderColor: color,
                        borderStrokeWidth: 2,
                        useRadiusInMeter: true,
                        radius: victim.accuracy,
                      );
                    })
                    .toList(),
              ),

              // Markers for User, Safe Zones, Shelters, and SOS Victims
              MarkerLayer(
                markers: [
                  // User Current Location
                  if (mapProvider.currentLocation != null)
                    Marker(
                      point: mapProvider.currentLocation!,
                      width: 40,
                      height: 40,
                      child: const Icon(
                        Icons.person_pin_circle_rounded,
                        color: AppColors.secondary,
                        size: 40,
                      ),
                    ),

                  // Safe Zones
                  ...mapProvider.safeZones.map((sz) {
                    return Marker(
                      point: LatLng(sz.latitude, sz.longitude),
                      width: 48,
                      height: 48,
                      child: GestureDetector(
                        onTap: () => _showMarkerDetails(
                          context,
                          sz.name,
                          sz.description,
                          'Safe Zone',
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppColors.success,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: const Icon(
                            Icons.shield,
                            color: Colors.white,
                            size: 30,
                          ),
                        ),
                      ),
                    );
                  }).toList(),

                  // Shelters
                  ...mapProvider.shelters.map((sh) {
                    return Marker(
                      point: LatLng(sh.latitude, sh.longitude),
                      width: 48,
                      height: 48,
                      child: GestureDetector(
                        onTap: () => _showMarkerDetails(
                          context,
                          sh.name,
                          'Address: ${sh.address}\nCapacity: ${sh.currentOccupants}/${sh.capacity}\nAmenities: ${sh.amenities.join(", ")}',
                          'Shelter',
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppColors.accentAlert,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: const Icon(
                            Icons.night_shelter_rounded,
                            color: Colors.white,
                            size: 30,
                          ),
                        ),
                      ),
                    );
                  }).toList(),

                  // SOS Victims
                  ...mapProvider.victims
                      .where((v) {
                        return _hasRiskData(v);
                      })
                      .map((v) {
                        return Marker(
                          point: _victimPoint(v),
                          width: 52,
                          height: 52,
                          child: Icon(
                            Icons.circle,
                            color: _riskColor(v).withOpacity(0.35),
                            size: 52,
                          ),
                        );
                      })
                      .toList(),
                  ...mapProvider.victims.map((v) {
                    return Marker(
                      point: _victimPoint(v),
                      width: 40,
                      height: 40,
                      child: GestureDetector(
                        onTap: () => _showMarkerDetails(
                          context,
                          'SOS VICTIM: ${v.userName}',
                          'Severity: ${v.severity}\nPhone: ${v.userPhone}\nNotes: ${v.notes}',
                          'Active SOS Distress',
                        ),
                        child: const Icon(
                          Icons.warning_rounded,
                          color: AppColors.primary,
                          size: 40,
                        ),
                      ),
                    );
                  }).toList(),
                ],
              ),
            ],
          ),

          // Map Filter Control Overlay Card
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Card(
              color: AppColors.darkSurface.withOpacity(0.9),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildFilterChip(
                        label: 'Safe Zones',
                        color: AppColors.success,
                        value: mapProvider.showSafeZones,
                        onChanged: mapProvider.toggleSafeZones,
                      ),
                      _buildFilterChip(
                        label: 'Shelters',
                        color: AppColors.accentAlert,
                        value: mapProvider.showShelters,
                        onChanged: mapProvider.toggleShelters,
                      ),
                      _buildFilterChip(
                        label: 'SOS Victims',
                        color: AppColors.primary,
                        value: mapProvider.showVictims,
                        onChanged: mapProvider.toggleVictims,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Card(
              color: AppColors.darkSurface.withOpacity(0.9),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildRiskLegendItem('High', AppColors.severityCritical),
                      const SizedBox(width: 14),
                      _buildRiskLegendItem(
                        'Moderate',
                        AppColors.severityMedium,
                      ),
                      const SizedBox(width: 14),
                      _buildRiskLegendItem('Low', AppColors.success),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required Color color,
    required bool value,
    required Function(bool) onChanged,
  }) {
    return FilterChip(
      label: Text(
        label,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
      ),
      selected: value,
      selectedColor: color.withOpacity(0.3),
      checkmarkColor: color,
      onSelected: onChanged,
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

  Widget _buildRiskLegendItem(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          '$label risk area',
          style: const TextStyle(fontSize: 11, color: Colors.white),
        ),
      ],
    );
  }

  void _showMarkerDetails(
    BuildContext context,
    String title,
    String details,
    String category,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.darkSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                category.toUpperCase(),
                style: const TextStyle(
                  color: AppColors.primaryLight,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                details,
                style: const TextStyle(fontSize: 14, color: Colors.white70),
              ),
              const SizedBox(height: 20),
            ],
          ),
        );
      },
    );
  }
}
