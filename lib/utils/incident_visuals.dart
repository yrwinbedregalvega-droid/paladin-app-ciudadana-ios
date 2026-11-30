import 'dart:typed_data';
import 'package:flutter/material.dart';

class IncidentCategoryIcon extends StatelessWidget {
  final String iconKey;
  final String defaultAssetPath;
  final Uint8List? customBytes;
  final double size;

  const IncidentCategoryIcon({
    super.key,
    required this.iconKey,
    required this.defaultAssetPath,
    this.customBytes,
    this.size = 48,
  });

  @override
  Widget build(BuildContext context) {
    if (customBytes != null && customBytes!.isNotEmpty) {
      return Image.memory(
        customBytes!,
        width: size,
        height: size,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => Image.asset(
          defaultAssetPath,
          width: size,
          height: size,
          fit: BoxFit.contain,
        ),
      );
    }
    return Image.asset(
      defaultAssetPath,
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
  }
}

class IncidentVisuals {
  final String iconKey;
  final String assetPath;
  final String mapIconKey;
  final String mapFileName;
  final Color color;
  final String label;

  const IncidentVisuals({
    required this.iconKey,
    required this.assetPath,
    required this.mapIconKey,
    required this.mapFileName,
    required this.color,
    required this.label,
  });
}

const List<IncidentVisuals> kAllIncidentVisuals = [
  IncidentVisuals(
    iconKey: 'incident_delito',
    assetPath: 'assets/media/incident_delito.png',
    mapIconKey: 'map_icon_delito',
    mapFileName: 'mapa_delito.png',
    color: Color(0xFFDC2626),
    label: 'Delito',
  ),
  IncidentVisuals(
    iconKey: 'incident_violencia',
    assetPath: 'assets/media/incident_violencia.png',
    mapIconKey: 'map_icon_violencia',
    mapFileName: 'mapa_violencia.png',
    color: Color(0xFF7E22CE),
    label: 'Violencia',
  ),
  IncidentVisuals(
    iconKey: 'incident_sospechoso',
    assetPath: 'assets/media/incident_sospechoso.png',
    mapIconKey: 'map_icon_sospechoso',
    mapFileName: 'mapa_sospechoso.png',
    color: Color(0xFFEAB308),
    label: 'Sospechoso',
  ),
  IncidentVisuals(
    iconKey: 'incident_transito',
    assetPath: 'assets/media/incident_transito.png',
    mapIconKey: 'map_icon_transito',
    mapFileName: 'mapa_transito.png',
    color: Color(0xFF0891B2),
    label: 'Tránsito',
  ),
  IncidentVisuals(
    iconKey: 'incident_riesgos',
    assetPath: 'assets/media/incident_riesgos.png',
    mapIconKey: 'map_icon_riesgos',
    mapFileName: 'mapa_riesgos.png',
    color: Color(0xFFEA580C),
    label: 'Riesgos',
  ),
  IncidentVisuals(
    iconKey: 'incident_civico',
    assetPath: 'assets/media/incident_civico.png',
    mapIconKey: 'map_icon_civico',
    mapFileName: 'mapa_civico.png',
    color: Color(0xFF2563EB),
    label: 'Cívico',
  ),
  IncidentVisuals(
    iconKey: 'incident_sos',
    assetPath: 'assets/media/incident_sos.png',
    mapIconKey: 'map_icon_sos',
    mapFileName: 'mapa_sos.png',
    color: Color(0xFFE11D48),
    label: 'SOS',
  ),
  IncidentVisuals(
    iconKey: 'incident_patron',
    assetPath: 'assets/media/incident_patro.png',
    mapIconKey: 'map_icon_patron',
    mapFileName: 'mapa_patro.png',
    color: Color(0xFF9333EA),
    label: 'Patrón',
  ),
];

IncidentVisuals getIncidentVisuals(String type) {
  final t = type
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u');

  if (t.contains('patron')) {
    return kAllIncidentVisuals[7];
  }
  if (RegExp(r'\bsos\b').hasMatch(t) || t.contains('panico') || t.contains('bienestar')) {
    return kAllIncidentVisuals[6];
  }
  if (t.contains('violencia') || t.contains('familiar') || t.contains('agres')) {
    return kAllIncidentVisuals[1];
  }
  if (t.contains('delictivo') || t.contains('delito') || t.contains('robo') || t.contains('hurto') || t.contains('asalto')) {
    return kAllIncidentVisuals[0];
  }
  if (t.contains('sospech')) {
    return kAllIncidentVisuals[2];
  }
  if (t.contains('transito') || t.contains('accidente') || t.contains('vehicular')) {
    return kAllIncidentVisuals[3];
  }
  if (t.contains('riesgo') || t.contains('fuego') || t.contains('incendio') || t.contains('desastre')) {
    return kAllIncidentVisuals[4];
  }
  return kAllIncidentVisuals[5];
}
