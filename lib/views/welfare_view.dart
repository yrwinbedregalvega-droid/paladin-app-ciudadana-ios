import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/providers.dart';
import '../providers/api_providers.dart';

class WelfareView extends ConsumerStatefulWidget {
  const WelfareView({super.key});

  @override
  ConsumerState<WelfareView> createState() => _WelfareViewState();
}

class _WelfareViewState extends ConsumerState<WelfareView> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  int _selectedMinutes = 15;
  bool _showSetupForm = false;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(profileProvider).profile;
    _nameController.text = profile.name;
    _phoneController.text = profile.phone;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(welfareProvider.notifier).syncWithServer();
      }
    });
  }

  void _onTimeSelected(int minutes) {
    setState(() {
      _selectedMinutes = minutes;
      _showSetupForm = true;
    });
  }

  bool _isStarting = false;
  bool _isReportingSafe = false;

  void _reportSafeToCentral() async {
    if (_isReportingSafe) return;
    setState(() => _isReportingSafe = true);
    final ok = await ref.read(welfareProvider.notifier).reportSafeToCentral();
    if (mounted) {
      setState(() => _isReportingSafe = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? '✓ Confirmación enviada. La alerta se cerrará cuando la Central confirme tu bienestar.'
                : 'No se pudo enviar tu confirmación. Verifica tu conexión e inténtalo nuevamente.',
          ),
        ),
      );
    }
  }

  void _startWelfare() async {
    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();

    if (name.isEmpty || phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Por favor completa tu nombre y teléfono de contacto.')),
      );
      return;
    }

    setState(() {
      _isStarting = true;
    });

    // Guardar en el provider de perfil para que la UI recuerde los nombres 
    // sin necesidad de recargar la app.
    await ref.read(profileProvider.notifier).updateProfile(name, phone);

    final success = await ref.read(welfareProvider.notifier).startWelfareCheck(
      _selectedMinutes,
      name,
      phone,
    );

    if (mounted) {
      setState(() {
        _isStarting = false;
      });
      if (success) {
        setState(() {
          _showSetupForm = false;
        });
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo iniciar el monitoreo. Verifica tu conexión.')),
        );
      }
    }
  }

  void _stopWelfare() async {
    await ref.read(welfareProvider.notifier).cancelWelfareCheck();
    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('✓ Monitoreo de bienestar cancelado con éxito.')),
      );
    }
  }

  String _formatTime(int seconds) {
    int m = seconds ~/ 60;
    int s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final welfareState = ref.watch(welfareProvider);
    final brandConfig = ref.watch(brandConfigProvider);
    final buttonColor = brandConfig.buttonColor;
    final primaryColor = brandConfig.effectivePrimaryColor;

    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom + 24,
        left: 24,
        right: 24,
        top: 24,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  welfareState.isActive
                      ? 'Monitoreo Activo'
                      : welfareState.isAlertPendingConfirmation
                          ? 'Alerta de Bienestar Activa'
                          : 'Verificación de Bienestar',
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                    color: welfareState.isAlertPendingConfirmation ? const Color(0xFFB91C1C) : primaryColor,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.blueGrey),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (welfareState.isActive) ...[
            const Text(
              'La central está monitoreando tu recorrido. Si el tiempo llega a cero y no confirmas que estás a salvo, se despachará auxilio automáticamente.',
              style: TextStyle(fontSize: 14, color: Colors.blueGrey),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.45)),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.shield_outlined, size: 16, color: Color(0xFF047857)),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'GPS y alerta protegidos incluso con pantalla apagada',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF065F46),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Text(
              _formatTime(welfareState.remainingSeconds),
              style: TextStyle(
                fontSize: 64,
                fontWeight: FontWeight.bold,
                color: primaryColor,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: _stopWelfare,
              style: ElevatedButton.styleFrom(
                backgroundColor: buttonColor,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                'Estoy a Salvo',
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ] else if (welfareState.isAlertPendingConfirmation) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: welfareState.selfConfirmedSafe
                    ? const Color(0xFFECFDF5)
                    : welfareState.verificationStatus == 'DISPATCH_APPROVED'
                        ? const Color(0xFFFFF7ED)
                        : const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: welfareState.selfConfirmedSafe
                      ? const Color(0xFF10B981)
                      : welfareState.verificationStatus == 'DISPATCH_APPROVED'
                          ? const Color(0xFFF97316)
                          : const Color(0xFFEF4444),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        welfareState.selfConfirmedSafe
                            ? Icons.verified_user_outlined
                            : Icons.notifications_active,
                        color: welfareState.selfConfirmedSafe
                            ? const Color(0xFF047857)
                            : const Color(0xFFDC2626),
                        size: 24,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          welfareState.pendingAlertId != null
                              ? 'Alerta de Bienestar #${welfareState.pendingAlertId}'
                              : 'Alerta de Bienestar Enviada',
                          style: TextStyle(
                            color: welfareState.selfConfirmedSafe
                                ? const Color(0xFF065F46)
                                : const Color(0xFF991B1B),
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    welfareState.lastExpiredMessage ??
                        'Tu alerta permanece abierta. No se cerrará hasta que la Central confirme tu bienestar por aplicativo o por llamada telefónica.',
                    style: TextStyle(
                      fontSize: 13,
                      color: welfareState.selfConfirmedSafe
                          ? const Color(0xFF047857)
                          : const Color(0xFF7F1D1D),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (!welfareState.selfConfirmedSafe)
              ElevatedButton.icon(
                onPressed: _isReportingSafe ? null : _reportSafeToCentral,
                icon: _isReportingSafe
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.check_circle_outline, color: Colors.white),
                label: Text(
                  _isReportingSafe ? 'Enviando...' : 'Estoy a Salvo (Notificar a Central)',
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF047857),
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF047857)),
                    ),
                    SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'Esperando confirmación de cierre de la Central...',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF334155),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => ref.read(welfareProvider.notifier).syncWithServer(),
              icon: const Icon(Icons.sync, size: 16),
              label: const Text('Verificar si la Central ya cerró la alerta'),
            ),
          ] else if (welfareState.confirmedMessage != null && !_showSetupForm) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.6)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.verified, color: Color(0xFF047857), size: 22),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Bienestar Confirmado por Central',
                          style: TextStyle(
                            color: Color(0xFF065F46),
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    welfareState.confirmedMessage!,
                    style: const TextStyle(fontSize: 13, color: Color(0xFF047857)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => ref.read(welfareProvider.notifier).dismissExpiredNotice(),
              style: ElevatedButton.styleFrom(
                backgroundColor: buttonColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Entendido / Cerrar Aviso', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ] else if (welfareState.lastExpiredMessage != null && !_showSetupForm) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.notifications_active, color: Color(0xFFDC2626), size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          welfareState.lastExpiredAlertId != null
                              ? 'Alerta Automática #${welfareState.lastExpiredAlertId} Enviada'
                              : 'Alerta Automática Enviada',
                          style: const TextStyle(
                            color: Color(0xFF991B1B),
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    welfareState.lastExpiredMessage!,
                    style: const TextStyle(fontSize: 13, color: Color(0xFF7F1D1D)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => ref.read(welfareProvider.notifier).dismissExpiredNotice(),
              style: ElevatedButton.styleFrom(
                backgroundColor: buttonColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Entendido / Nuevo Monitoreo', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ] else if (_showSetupForm) ...[
            Text(
              'Monitoreo por $_selectedMinutes minutos',
              style: TextStyle(fontWeight: FontWeight.bold, color: primaryColor),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              decoration: InputDecoration(
                labelText: 'Tu Nombre Completo',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: 'Tu Teléfono de Contacto',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: _isStarting ? null : () => setState(() => _showSetupForm = false),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFE2E8F0),
                      foregroundColor: primaryColor,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Atrás', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _isStarting ? null : _startWelfare,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: buttonColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _isStarting 
                        ? const SizedBox(
                            height: 20, 
                            width: 20, 
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)
                          )
                        : const Text('Iniciar', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            )
          ] else ...[
            const Text(
              'Selecciona el tiempo estimado de tu desplazamiento. Si no confirmas tu bienestar antes de que termine, emitiremos una alerta automática con tu última posición.',
              style: TextStyle(fontSize: 15, color: Colors.blueGrey),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _TimeButton(label: '15m', onTap: () => _onTimeSelected(15)),
                _TimeButton(label: '30m', onTap: () => _onTimeSelected(30)),
                _TimeButton(label: '1h', onTap: () => _onTimeSelected(60)),
                _TimeButton(label: '2h', onTap: () => _onTimeSelected(120)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TimeButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _TimeButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 65,
        height: 65,
        decoration: BoxDecoration(
          color: primaryColor.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: primaryColor, width: 1.5),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: primaryColor,
            ),
          ),
        ),
      ),
    );
  }
}
