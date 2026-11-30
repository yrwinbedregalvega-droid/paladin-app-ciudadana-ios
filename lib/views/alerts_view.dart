import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/models.dart';
import '../providers/api_providers.dart';
import '../services/push_service.dart';
import '../services/web_capabilities.dart';

class AlertsView extends ConsumerStatefulWidget {
  const AlertsView({super.key});

  @override
  ConsumerState<AlertsView> createState() => _AlertsViewState();
}

class _AlertsViewState extends ConsumerState<AlertsView> {
  WebBrowserCapabilities? _webCaps;
  bool _activatingPush = false;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _refreshWebCaps();
    }
  }

  Future<void> _refreshWebCaps() async {
    final caps = await WebCapabilities.getCapabilities();
    if (mounted) {
      setState(() => _webCaps = caps);
    }
  }

  Future<void> _activateWebPush() async {
    if (_activatingPush) return;
    setState(() => _activatingPush = true);
    WebCapabilities.unlockWebAudio();
    final res = await PushService.initializeAndSubscribe(baseUrl);
    await _refreshWebCaps();
    if (!mounted) return;
    setState(() => _activatingPush = false);
    final msg = res == 'OK'
        ? '✓ Notificaciones activadas correctamente.'
        : (res == 'DENIED'
            ? 'Permiso de notificaciones bloqueado en el navegador.'
            : 'No se pudo activar notificaciones ($res).');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _formatRelativeTime(DateTime ts) {
    final diff = DateTime.now().difference(ts);
    if (diff.inMinutes < 1) return 'Hace un momento';
    if (diff.inMinutes < 60) return 'Hace ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'Hace ${diff.inHours} h';
    return 'Hace ${diff.inDays} d';
  }

  Widget? _buildWebPushBanner(Color primaryColor) {
    if (!kIsWeb || _webCaps == null) return null;
    final caps = _webCaps!;
    if (caps.isIosBrowserWithoutPush) {
      return Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFF0F9FF),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFBAE6FD)),
        ),
        child: const Row(
          children: [
            Icon(Icons.ios_share, color: Color(0xFF0284C7), size: 20),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Para alertas Push en iPhone incluso con pantalla apagada, toca Compartir → Añadir a pantalla de inicio.',
                style: TextStyle(fontSize: 12, color: Color(0xFF0C4A6E), height: 1.3),
              ),
            ),
          ],
        ),
      );
    }
    if (caps.canPromptPushNow) {
      return Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: primaryColor.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Icon(Icons.notifications_active_outlined, color: primaryColor, size: 20),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Activa las notificaciones Push para recibir avisos críticos en segundo plano.',
                style: TextStyle(fontSize: 12, color: Colors.blueGrey),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: _activatingPush ? null : _activateWebPush,
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: _activatingPush
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Text('Activar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final alertsAsync = ref.watch(officialAlertsListProvider);
    final primaryColor = ref.watch(brandConfigProvider).effectivePrimaryColor;
    final webBanner = _buildWebPushBanner(primaryColor);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Alertas Oficiales',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: primaryColor,
                    letterSpacing: -0.5,
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.refresh, color: primaryColor),
                  onPressed: () => ref.refresh(officialAlertsListProvider),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Comunicados emitidos por la Central de Seguridad Ciudadana.',
              style: TextStyle(color: Colors.blueGrey, fontSize: 14),
            ),
            const SizedBox(height: 16),
            if (webBanner != null) webBanner,
            Expanded(
              child: alertsAsync.when(
                data: (alerts) {
                  if (alerts.isEmpty) {
                    return const Center(
                      child: Text(
                        'No hay alertas oficiales recientes.',
                        style: TextStyle(color: Colors.blueGrey, fontSize: 15),
                      ),
                    );
                  }

                  return RefreshIndicator(
                    onRefresh: () async => ref.refresh(officialAlertsListProvider),
                    child: ListView.builder(
                      itemCount: alerts.length,
                      itemBuilder: (context, index) {
                        final alert = alerts[index];
                        return _OfficialAlertCard(
                          alert: alert,
                          timeText: _formatRelativeTime(alert.timestamp),
                          primaryColor: primaryColor,
                        );
                      },
                    ),
                  );
                },
                loading: () => Center(child: CircularProgressIndicator(color: primaryColor)),
                error: (err, _) => Center(
                  child: Text('Error al cargar alertas: $err', style: const TextStyle(color: Colors.red)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OfficialAlertCard extends StatelessWidget {
  final OfficialAlert alert;
  final String timeText;
  final Color primaryColor;

  const _OfficialAlertCard({
    required this.alert,
    required this.timeText,
    required this.primaryColor,
  });

  @override
  Widget build(BuildContext context) {
    Color borderColor = Colors.blue;
    Color headerColor = primaryColor;
    String headerTitle = 'Informativo Oficial';
    IconData icon = Icons.info_outline;

    if (alert.severity == 'critical') {
      borderColor = Colors.red;
      headerColor = Colors.red.shade800;
      headerTitle = '¡CRÍTICO!';
      icon = Icons.warning_amber_rounded;
    } else if (alert.severity == 'warning') {
      borderColor = Colors.amber.shade700;
      headerColor = Colors.amber.shade900;
      headerTitle = 'Advertencia Oficial';
      icon = Icons.report_problem_outlined;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border(
          left: BorderSide(color: borderColor, width: 5),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: borderColor, size: 20),
              const SizedBox(width: 8),
              Text(
                headerTitle,
                style: TextStyle(
                  color: headerColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            alert.message,
            style: const TextStyle(color: Color(0xFF334155), fontSize: 15, height: 1.3),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.bottomRight,
            child: Text(
              timeText,
              style: const TextStyle(color: Colors.blueGrey, fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}
