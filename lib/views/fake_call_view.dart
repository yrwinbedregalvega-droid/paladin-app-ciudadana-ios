import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:audioplayers/audioplayers.dart';
import '../providers/providers.dart';
import '../providers/api_providers.dart';

class FakeCallView extends ConsumerStatefulWidget {
  const FakeCallView({super.key});

  @override
  ConsumerState<FakeCallView> createState() => _FakeCallViewState();
}

class _FakeCallViewState extends ConsumerState<FakeCallView> {
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isCallActive = false;
  String _callerName = 'Contacto de Confianza';
  int _callDuration = 0;
  Timer? _durationTimer;
  bool _selectingContact = true;

  @override
  void dispose() {
    _durationTimer?.cancel();
    _audioPlayer.dispose();
    super.dispose();
  }

  void _startCallWith(String name) async {
    setState(() {
      _callerName = name;
      _selectingContact = false;
    });

    try {
      await _audioPlayer.setReleaseMode(ReleaseMode.loop);
      // Attempt audio source, fallback gracefully if asset unavailable
      await _audioPlayer.play(AssetSource('audio/iphone.mp3'));
    } catch (e) {
      debugPrint("Audio playback fallback: $e");
    }
  }

  void _acceptCall() {
    _audioPlayer.stop();
    setState(() {
      _isCallActive = true;
    });

    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {
          _callDuration++;
        });
      }
    });
  }

  void _declineCall() {
    _durationTimer?.cancel();
    _audioPlayer.stop();
    Navigator.of(context).pop();
  }

  String _formatDuration(int sec) {
    int m = sec ~/ 60;
    int s = sec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Widget _buildCallerOption(String displayLabel, String callerName, IconData icon, Color primaryColor) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: ElevatedButton.icon(
        onPressed: () => _startCallWith(callerName),
        icon: Icon(icon, color: primaryColor),
        label: Text(displayLabel, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: primaryColor,
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          elevation: 2,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(profileProvider).contacts;
    final brandConfig = ref.watch(brandConfigProvider);
    final primaryColor = brandConfig.effectivePrimaryColor;
    final secondaryColor = brandConfig.effectiveSecondaryColor;

    if (_selectingContact) {
      return Scaffold(
        appBar: AppBar(
          backgroundColor: primaryColor,
          title: const Text('Simular Llamada De:', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          iconTheme: const IconThemeData(color: Colors.white),
        ),
        body: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Selecciona quién simulará llamarte para salir de una situación incómoda o de riesgo:',
                style: TextStyle(color: Colors.blueGrey, fontSize: 15),
              ),
              const SizedBox(height: 20),
              if (contacts.isNotEmpty)
                ...contacts.map((c) => _buildCallerOption(c.name, c.name, Icons.person, primaryColor)),
              _buildCallerOption('Mamá', 'Mamá', Icons.family_restroom, primaryColor),
              _buildCallerOption('Papá', 'Papá', Icons.person, primaryColor),
              _buildCallerOption('Comisaría PNP', 'Comisaría del Sector', Icons.local_police, primaryColor),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF1E293B),
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 60),
            Text(
              _callerName,
              style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            Text(
              _isCallActive ? _formatDuration(_callDuration) : 'Llamada entrante...',
              style: const TextStyle(color: Colors.white70, fontSize: 18),
            ),
            const Spacer(),
            if (!_isCallActive)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _CallButton(
                    icon: Icons.call_end,
                    color: Colors.red,
                    label: 'Rechazar',
                    onTap: _declineCall,
                  ),
                  _CallButton(
                    icon: Icons.call,
                    color: secondaryColor,
                    label: 'Aceptar',
                    onTap: _acceptCall,
                  ),
                ],
              )
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _CallButton(
                    icon: Icons.call_end,
                    color: Colors.red,
                    label: 'Finalizar',
                    onTap: _declineCall,
                  ),
                ],
              ),
            const SizedBox(height: 60),
          ],
        ),
      ),
    );
  }
}

class _CallButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  const _CallButton({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(40),
          child: Container(
            width: 75,
            height: 75,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: color.withOpacity(0.4),
                  blurRadius: 10,
                  spreadRadius: 2,
                )
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 36),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          label,
          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}
