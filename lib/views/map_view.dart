import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:maplibre_gl/maplibre_gl.dart';
import '../providers/api_providers.dart';
import '../utils/incident_visuals.dart';

class MapView extends ConsumerStatefulWidget {
  const MapView({super.key});

  @override
  ConsumerState<MapView> createState() => _MapViewState();
}

class _MapViewState extends ConsumerState<MapView> {
  static final Map<String, Uint8List> _centralMapPinCache = {};
  MapLibreMapController? mapController;

  final bool _showHeatmap = true;

  static const List<dynamic> _protomapsZoomFilter = [
    "<=",
    [
      "coalesce",
      ["get", "min_zoom"],
      0,
    ],
    ["zoom"],
  ];

  String get _satelliteStyle {
    return jsonEncode({
      "version": 8,
      "name": "Paladin Satélite Táctico (Arequipa)",
      "glyphs": "$baseUrl/libs/fonts/{fontstack}/{range}.pbf",
      "sources": {
        "satellite-base": {
          "type": "raster",
          "tiles": ["$baseUrl/mapa-offline/arequipa_satelital/{z}/{x}/{y}"],
          "bounds": [-72.2, -17.3, -71.3, -16.2],
          "tileSize": 256,
          "minzoom": 0,
          "maxzoom": 19,
        },
        "radar-base": {
          "type": "vector",
          "tiles": ["$baseUrl/mapa-offline/arequipa_region/{z}/{x}/{y}"],
          "bounds": [-72.2, -17.3, -71.3, -16.2],
          "minzoom": 0,
          "maxzoom": 15,
        },
      },
      "layers": [
        {
          "id": "background",
          "type": "background",
          "paint": {"background-color": "#0f172a"},
        },
        {
          "id": "satellite-imagery",
          "type": "raster",
          "source": "satellite-base",
          "paint": {
            "raster-contrast": 0.15,
            "raster-saturation": -0.1,
            "raster-brightness-min": 0.05,
          },
        },
        {
          "id": "calles-tacticas-lineas-proto",
          "type": "line",
          "source": "radar-base",
          "source-layer": "roads",
          "minzoom": 11,
          "filter": _protomapsZoomFilter,
          "paint": {
            "line-color": "#38bdf8",
            "line-width": 1.5,
            "line-opacity": 0.45,
          },
        },
        {
          "id": "lugares-tacticos-nombres-proto",
          "type": "symbol",
          "source": "radar-base",
          "source-layer": "places",
          "filter": _protomapsZoomFilter,
          "layout": {
            "text-field": ["get", "name"],
            "text-font": ["Open Sans Bold"],
            "text-size": 13,
          },
          "paint": {
            "text-color": "#f8fafc",
            "text-halo-color": "rgba(0, 0, 0, 0.85)",
            "text-halo-width": 2,
          },
        },
        {
          "id": "calles-tacticas-nombres-proto",
          "type": "symbol",
          "source": "radar-base",
          "source-layer": "roads",
          "minzoom": 13,
          "layout": {
            "symbol-placement": "line",
            "text-field": ["get", "name"],
            "text-font": ["Open Sans Bold"],
            "text-size": 12,
          },
          "paint": {
            "text-color": "#ffffff",
            "text-halo-color": "rgba(0, 0, 0, 0.8)",
            "text-halo-width": 2,
          },
        },
      ],
    });
  }

  void _onMapCreated(MapLibreMapController controller) {
    mapController = controller;
  }

  void _onStyleLoaded() {
    _loadMarkers();
  }

  Future<Uint8List?> _fetchCentralMapMarker(String mapFileName) async {
    final cached = _centralMapPinCache[mapFileName];
    if (cached != null && cached.isNotEmpty) return cached;
    for (final path in ['$baseUrl/marker/$mapFileName', '$baseUrl/central/marker/$mapFileName']) {
      try {
        final res = await http.get(Uri.parse(path)).timeout(const Duration(seconds: 4));
        final contentType = (res.headers['content-type'] ?? '').toLowerCase();
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty && !contentType.contains('text/html')) {
          _centralMapPinCache[mapFileName] = res.bodyBytes;
          return res.bodyBytes;
        }
      } catch (_) {}
    }
    return null;
  }

  Future<void> _registerIncidentIcons() async {
    if (mapController == null) return;
    final brandConfig = ref.read(brandConfigProvider);
    for (final item in kAllIncidentVisuals) {
      try {
        final customMapBytes = brandConfig.customMapIconBytes(item.mapIconKey);
        final Uint8List bytes;
        if (customMapBytes != null && customMapBytes.isNotEmpty) {
          bytes = customMapBytes;
        } else {
          final downloaded = await _fetchCentralMapMarker(item.mapFileName);
          if (downloaded != null && downloaded.isNotEmpty) {
            bytes = downloaded;
          } else {
            final customCatBytes = brandConfig.customIconBytes(item.iconKey);
            if (customCatBytes != null && customCatBytes.isNotEmpty) {
              bytes = customCatBytes;
            } else {
              final data = await rootBundle.load(item.assetPath);
              bytes = data.buffer.asUint8List();
            }
          }
        }
        await mapController!.addImage(item.iconKey, bytes);
      } catch (e) {
        debugPrint("Error loading icon ${item.iconKey}: $e");
      }
    }
  }

  Future<void> _loadMarkers() async {
    if (mapController == null) return;
    try {
      final alerts = await ref.read(publicAlertsProvider.future);
      final visibleAlerts = alerts.where(isPublicSafeAlert).toList();

      await _registerIncidentIcons();

      // Limpiar capas previas
      await mapController!.clearCircles();
      try {
        await mapController!.removeLayer("public_alerts_icons_layer");
      } catch (_) {}
      try {
        await mapController!.removeLayer("heatmap_layer");
      } catch (_) {}
      try {
        await mapController!.removeSource("alerts_source");
      } catch (_) {}

      // Construir GeoJSON unificado para heatmap + marcadores estandarizados
      final List<Map<String, dynamic>> features = [];
      for (final alert in visibleAlerts) {
        final lat = (alert['lat'] as num?)?.toDouble();
        final lon = (alert['lon'] as num?)?.toDouble() ?? (alert['lng'] as num?)?.toDouble();

        if (lat != null && lon != null) {
          final visuals = getIncidentVisuals((alert['type'] ?? '').toString());
          features.add({
            "type": "Feature",
            "geometry": {
              "type": "Point",
              "coordinates": [lon, lat] // GeoJSON usa [lon, lat]
            },
            "properties": {
              "mag": 1,
              "icon": visuals.iconKey,
            }
          });
        }
      }

      final geoJson = {
        "type": "FeatureCollection",
        "features": features
      };

      await mapController!.addSource("alerts_source", GeojsonSourceProperties(data: geoJson));

      if (_showHeatmap) {
        await mapController!.addLayer(
          "alerts_source",
          "heatmap_layer",
          const HeatmapLayerProperties(
            heatmapRadius: 25,
            heatmapOpacity: 0.72,
            heatmapIntensity: 1.0,
            heatmapColor: [
              Expressions.interpolate,
              ['linear'],
              ['heatmap-density'],
              0, 'rgba(0, 0, 255, 0)',
              0.2, 'rgb(0, 255, 0)',
              0.6, 'rgb(255, 255, 0)',
              1, 'rgb(255, 0, 0)'
            ]
          )
        );
      }

      await mapController!.addLayer(
        "alerts_source",
        "public_alerts_icons_layer",
        const SymbolLayerProperties(
          iconImage: [Expressions.get, 'icon'],
          iconSize: kIsWeb ? 0.19 : 0.22,
          iconAnchor: 'bottom',
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
        ),
      );
    } catch (e) {
      debugPrint("Error rendering markers: $e");
    }
  }

  void _goToLocation(double lat, double lon) {
    if (mapController != null) {
      mapController!.animateCamera(CameraUpdate.newCameraPosition(
        CameraPosition(target: LatLng(lat, lon), zoom: 17)
      ));
    }
  }

  String _formatEventDateTime(dynamic createdAt) {
    if (createdAt == null) return 'Fecha no disponible';
    final parsed = DateTime.tryParse(createdAt.toString());
    if (parsed == null) return 'Fecha no disponible';
    final dt = parsed.toLocal();
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final yyyy = dt.year.toString();
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$dd/$mm/$yyyy · $hh:$min';
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<BrandConfig>(brandConfigProvider, (prev, next) {
      if (prev?.customIconDataUrls.toString() != next.customIconDataUrls.toString() ||
          prev?.customMapIconDataUrls.toString() != next.customMapIconDataUrls.toString()) {
        _loadMarkers();
      }
    });
    ref.listen<AsyncValue<List<Map<String, dynamic>>>>(publicAlertsProvider, (prev, next) {
      if (next.hasValue) {
        _loadMarkers();
      }
    });
    final publicAlertsAsync = ref.watch(publicAlertsProvider);
    final brandConfig = ref.watch(brandConfigProvider);
    final primaryColor = brandConfig.effectivePrimaryColor;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Positioned.fill(
            child: MapLibreMap(
              onMapCreated: _onMapCreated,
              onStyleLoadedCallback: _onStyleLoaded,
              gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                Factory<OneSequenceGestureRecognizer>(
                  () => EagerGestureRecognizer(),
                ),
              },
              zoomGesturesEnabled: true,
              scrollGesturesEnabled: true,
              tiltGesturesEnabled: true,
              rotateGesturesEnabled: true,
              doubleClickZoomEnabled: true,
              compassEnabled: true,
              compassViewPosition: CompassViewPosition.topLeft,
              compassViewMargins: const math.Point(16, 16),
              myLocationEnabled: true,
              myLocationTrackingMode: MyLocationTrackingMode.tracking,
              myLocationRenderMode: MyLocationRenderMode.compass,
              initialCameraPosition: CameraPosition(
                target: LatLng(brandConfig.mapCenterLat, brandConfig.mapCenterLon),
                zoom: 14.5,
              ),
              styleString: _satelliteStyle,
            ),
          ),

          DraggableScrollableSheet(
            initialChildSize: 0.35,
            minChildSize: 0.15,
            maxChildSize: 0.8,
            builder: (BuildContext context, ScrollController scrollController) {
              return Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 10,
                      offset: Offset(0, -4),
                    )
                  ],
                ),
                child: SingleChildScrollView(
                  controller: scrollController,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                    // Unified Tactical Header
                    Container(
                      decoration: BoxDecoration(
                        color: primaryColor,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                      ),
                      child: Column(
                        children: [
                          const SizedBox(height: 12),
                          // Sharp tactical handle
                          Center(
                            child: Container(
                              height: 4,
                              width: 48,
                              decoration: BoxDecoration(
                                color: Colors.white54,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Actividad Reciente en tu Zona',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.5,
                                    color: Colors.white,
                                  ),
                                ),
                                IconButton(
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  icon: const Icon(Icons.sync, size: 22, color: Colors.white),
                                  onPressed: () {
                                    ref.invalidate(publicAlertsProvider);
                                    _loadMarkers();
                                    if (mapController != null) {
                                      mapController!.updateMyLocationTrackingMode(MyLocationTrackingMode.tracking);
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Content
                    publicAlertsAsync.when(
                        data: (alerts) {
                          final visibleAlerts = alerts.where(isPublicSafeAlert).toList();
                          if (visibleAlerts.isEmpty) {
                            return const Center(
                              child: Padding(
                                padding: EdgeInsets.all(20.0),
                                child: Text('No hay incidentes reportados en la zona.', style: TextStyle(color: Colors.blueGrey)),
                              ),
                            );
                          }

                          return ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            itemCount: visibleAlerts.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final alert = visibleAlerts[index];
                              final rawType = (alert['type'] ?? '').toString().trim();
                              final categoryTitle = rawType.isEmpty ? 'Incidente' : rawType;
                              final dateTimeText = _formatEventDateTime(alert['created_at']);

                              final visuals = getIncidentVisuals(categoryTitle);
                              return ListTile(
                                onTap: () {
                                  final lat = (alert['lat'] as num?)?.toDouble();
                                  final lon = (alert['lon'] as num?)?.toDouble() ?? (alert['lng'] as num?)?.toDouble();
                                  if (lat != null && lon != null) {
                                    _goToLocation(lat, lon);
                                  }
                                },
                                contentPadding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                                leading: IncidentCategoryIcon(
                                  iconKey: visuals.iconKey,
                                  defaultAssetPath: visuals.assetPath,
                                  customBytes: brandConfig.customIconBytes(visuals.iconKey),
                                  size: 38,
                                ),
                                title: Text(
                                  categoryTitle,
                                  softWrap: true,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                ),
                                subtitle: Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.schedule, size: 13, color: Colors.blueGrey),
                                      const SizedBox(width: 4),
                                      Text(
                                        dateTimeText,
                                        style: const TextStyle(
                                          color: Colors.blueGrey,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          );
                        },
                        loading: () => Padding(
                          padding: const EdgeInsets.all(32.0),
                          child: Center(child: CircularProgressIndicator(color: primaryColor)),
                        ),
                        error: (err, _) => Padding(
                          padding: const EdgeInsets.all(32.0),
                          child: Center(child: Text('Error: $err', style: const TextStyle(color: Colors.red))),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
