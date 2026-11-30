import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/providers.dart';
import '../providers/api_providers.dart';
import '../utils/incident_visuals.dart';
import '../utils/incident_text_validator.dart';

const Map<String, List<String>> incidentCategories = {
  'Acto Delictivo': [
    'Robo (Asalto)',
    'Hurto (Sin violencia)',
    'Vandalismo',
    'Microcomercialización de Drogas',
    'Extorsión / Cobro de Cupos',
    'Otro Delito'
  ],
  'Violencia Familiar': [
    'Violencia Física / Psicológica',
    'Violencia contra la Mujer',
    'Acoso Callejero',
    'Abandono de Menor / Adulto Mayor',
    'Maltrato Infantil'
  ],
  'Actividad Sospechosa': [
    'Personas en Actitud Sospechosa',
    'Vehículo Sospechoso',
    'Seguimiento / Marcaje',
    'Ruidos Extraños en Propiedad Vecina'
  ],
  'Tránsito': [
    'Accidente de Tránsito',
    'Congestión Vehicular',
    'Vehículo Mal Estacionado',
    'Piques Ilegales',
    'Semáforo Malogrado'
  ],
  'Riesgos': [
    'Incendio',
    'Fuga de Gas',
    'Colapso de Estructura / Derrumbe',
    'Aniego / Inundación',
    'Cables Caídos / Cortocircuito',
    'Maltrato Animal'
  ],
  'Problema Cívico': [
    'Ruidos Molestos (Fiestas)',
    'Consumo de Alcohol en Vía Pública',
    'Acumulación de Basura / Desmonte',
    'Riña Callejera',
    'Comercio Ambulatorio Informal',
    'Parques / Jardines Descuidados'
  ]
};

class ReportView extends ConsumerWidget {
  const ReportView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brandConfig = ref.watch(brandConfigProvider);
    final categories = [
      {
        'title': 'Delito',
        'iconKey': 'incident_delito',
        'color': const Color(0xFFDC2626),
        'assetPath': 'assets/media/incident_delito.png',
        'fullTitle': 'Acto Delictivo',
      },
      {
        'title': 'Violencia',
        'iconKey': 'incident_violencia',
        'color': const Color(0xFF7E22CE),
        'assetPath': 'assets/media/incident_violencia.png',
        'fullTitle': 'Violencia Familiar',
      },
      {
        'title': 'Sospechoso',
        'iconKey': 'incident_sospechoso',
        'color': const Color(0xFFEAB308),
        'assetPath': 'assets/media/incident_sospechoso.png',
        'fullTitle': 'Actividad Sospechosa',
      },
      {
        'title': 'Tránsito',
        'iconKey': 'incident_transito',
        'color': const Color(0xFF0891B2),
        'assetPath': 'assets/media/incident_transito.png',
        'fullTitle': 'Tránsito',
      },
      {
        'title': 'Riesgos',
        'iconKey': 'incident_riesgos',
        'color': const Color(0xFFEA580C),
        'assetPath': 'assets/media/incident_riesgos.png',
        'fullTitle': 'Riesgos',
      },
      {
        'title': 'Cívico',
        'iconKey': 'incident_civico',
        'color': const Color(0xFF2563EB),
        'assetPath': 'assets/media/incident_civico.png',
        'fullTitle': 'Problema Cívico',
      },
    ];

    final primaryColor = brandConfig.effectivePrimaryColor;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: kIsWeb ? 8.0 : 16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Reportar Incidente',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: primaryColor,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Selecciona la categoría que mejor describa la situación.',
              style: TextStyle(
                fontSize: 16,
                color: Colors.blueGrey[600],
              ),
            ),
            const SizedBox(height: kIsWeb ? 12 : 24),
            Expanded(
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: kIsWeb ? 12 : 16,
                  mainAxisSpacing: kIsWeb ? 12 : 16,
                  childAspectRatio: kIsWeb ? 1.25 : 1.1,
                ),
                itemCount: categories.length,
                itemBuilder: (context, index) {
                  final cat = categories[index];
                  final iconKey = cat['iconKey'] as String;
                  return _CategoryButton(
                    title: cat['title'] as String,
                    fullTitle: cat['fullTitle'] as String,
                    color: cat['color'] as Color,
                    iconKey: iconKey,
                    assetPath: cat['assetPath'] as String,
                    customBytes: brandConfig.customIconBytes(iconKey),
                    onTap: () {
                      _showSubCategoryModal(context, cat['fullTitle'] as String);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showSubCategoryModal(
    BuildContext hostContext,
    String categoryTitle, {
    String initialDetails = '',
  }) {
    showModalBottomSheet(
      context: hostContext,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return _SubCategoryList(
          categoryTitle: categoryTitle,
          onSelectSubCategory: (subType) {
            Navigator.pop(sheetContext);
            _showFormModal(
              hostContext,
              categoryTitle,
              subType,
              initialDetails: initialDetails,
            );
          },
        );
      },
    );
  }

  void _showFormModal(
    BuildContext hostContext,
    String category,
    String subCategory, {
    String initialDetails = '',
  }) {
    showModalBottomSheet(
      context: hostContext,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return _ReportForm(
          categoryTitle: category,
          subCategory: subCategory,
          initialDetails: initialDetails,
          onSwitchCategory: (targetCategory, preservedDraft) {
            Navigator.pop(sheetContext);
            _showSubCategoryModal(
              hostContext,
              targetCategory,
              initialDetails: preservedDraft,
            );
          },
        );
      },
    );
  }
}

class _CategoryButton extends StatelessWidget {
  final String title;
  final String fullTitle;
  final Color color;
  final String iconKey;
  final String assetPath;
  final Uint8List? customBytes;
  final VoidCallback onTap;

  const _CategoryButton({
    required this.title,
    required this.fullTitle,
    required this.color,
    required this.iconKey,
    required this.assetPath,
    this.customBytes,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border(
            bottom: BorderSide(color: color, width: 4),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IncidentCategoryIcon(
              iconKey: iconKey,
              defaultAssetPath: assetPath,
              customBytes: customBytes,
              size: kIsWeb ? 56 : 62,
            ),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubCategoryList extends StatelessWidget {
  final String categoryTitle;
  final void Function(String subType) onSelectSubCategory;

  const _SubCategoryList({
    required this.categoryTitle,
    required this.onSelectSubCategory,
  });

  @override
  Widget build(BuildContext context) {
    final list = incidentCategories[categoryTitle] ?? ['Otro Detalle'];
    final primaryColor = Theme.of(context).colorScheme.primary;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom + 16,
        left: 20,
        right: 20,
        top: 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                categoryTitle,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: primaryColor,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.blueGrey),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.5),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: list.length,
              itemBuilder: (context, index) {
                final subType = list[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10.0),
                  child: InkWell(
                    onTap: () => onSelectSubCategory(subType),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              subType,
                              style: TextStyle(
                                color: primaryColor,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const Icon(Icons.chevron_right, color: Colors.blueGrey),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF1F5F9),
              foregroundColor: primaryColor,
              padding: const EdgeInsets.symmetric(vertical: 14),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Cancelar', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

class _ReportForm extends ConsumerStatefulWidget {
  final String categoryTitle;
  final String subCategory;
  final String initialDetails;
  final void Function(String category, String draft)? onSwitchCategory;

  const _ReportForm({
    required this.categoryTitle,
    required this.subCategory,
    this.initialDetails = '',
    this.onSwitchCategory,
  });

  @override
  ConsumerState<_ReportForm> createState() => _ReportFormState();
}

class _ReportFormState extends ConsumerState<_ReportForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _detailsController;
  String? _aiFeedbackMessage;
  String? _suggestedCategory;
  IncidentValidationResult? _pendingCorrection;
  bool _isValidating = false;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _detailsController = TextEditingController(text: widget.initialDetails);
  }

  @override
  void dispose() {
    _detailsController.dispose();
    super.dispose();
  }

  void _validateAndPrepareSubmit() async {
    if (!_formKey.currentState!.validate()) return;

    final rawText = _detailsController.text.trim();
    setState(() {
      _isValidating = true;
      _aiFeedbackMessage = null;
      _suggestedCategory = null;
      _pendingCorrection = null;
    });

    final validation = await ref.read(reportProvider.notifier).validateIncidentReport(
          widget.categoryTitle,
          widget.subCategory,
          rawText,
        );

    if (!mounted) return;

    setState(() {
      _isValidating = false;
    });

    if (!validation.valid) {
      setState(() {
        _aiFeedbackMessage = validation.reason.isNotEmpty
            ? validation.reason
            : 'Por favor corrige tu mensaje para que sea claro, respetuoso y acorde a la categoría.';
        _suggestedCategory = validation.suggestedCategory;
      });
      return;
    }

    if (validation.hasCorrection) {
      setState(() {
        _pendingCorrection = validation;
      });
      return;
    }

    final textToSend = validation.correctedText.isNotEmpty ? validation.correctedText : rawText;
    await _dispatchFinalReport(textToSend);
  }

  Future<void> _dispatchFinalReport(String finalText) async {
    setState(() {
      _isSubmitting = true;
      _aiFeedbackMessage = null;
      _pendingCorrection = null;
    });

    final result = await ref.read(reportProvider.notifier).submitReport(
          widget.categoryTitle,
          widget.subCategory,
          finalText.trim(),
        );

    if (!mounted) return;

    setState(() {
      _isSubmitting = false;
    });

    if (result['success'] == false) {
      setState(() {
        _aiFeedbackMessage = result['message']?.toString() ?? 'No se pudo enviar el reporte.';
      });
    } else {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: ref.read(brandConfigProvider).effectiveSecondaryColor,
          content: Text('✓ ${result['message'] ?? 'Reporte enviado con éxito'}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final brandConfig = ref.watch(brandConfigProvider);
    final buttonColor = brandConfig.buttonColor;
    final primaryColor = brandConfig.effectivePrimaryColor;
    final secondaryColor = brandConfig.effectiveSecondaryColor;
    final busy = _isValidating || _isSubmitting;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom + 16,
        left: 20,
        right: 20,
        top: 24,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${widget.categoryTitle}: ${widget.subCategory}',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: primaryColor,
                ),
              ),
              const SizedBox(height: 16),
              if (_aiFeedbackMessage != null)
                Container(
                  padding: const EdgeInsets.all(14),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    border: Border.all(color: Colors.red.shade400),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.warning_amber_rounded, color: Colors.red.shade700, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _aiFeedbackMessage!,
                              style: TextStyle(
                                color: Colors.red.shade900,
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_suggestedCategory != null &&
                          incidentCategories.containsKey(_suggestedCategory) &&
                          widget.onSwitchCategory != null) ...[
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () => widget.onSwitchCategory!(
                                    _suggestedCategory!,
                                    _detailsController.text.trim(),
                                  ),
                          icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                          label: Text('Cambiar a "$_suggestedCategory"'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: primaryColor,
                            side: BorderSide(color: primaryColor),
                            backgroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              if (_pendingCorrection != null)
                Container(
                  padding: const EdgeInsets.all(14),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0F9FF),
                    border: Border.all(color: secondaryColor, width: 1.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.auto_fix_high_rounded, color: primaryColor, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '¿Quisiste decir esto?',
                              style: TextStyle(
                                color: primaryColor,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Corregimos errores de escritura para que la Central atienda más rápido:',
                        style: TextStyle(color: Colors.blueGrey.shade700, fontSize: 12.5),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.blueGrey.shade200),
                        ),
                        child: Text(
                          _pendingCorrection!.correctedText,
                          style: const TextStyle(
                            color: Color(0xFF0F172A),
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Original: "${_pendingCorrection!.originalText}"',
                        style: TextStyle(
                          color: Colors.blueGrey.shade600,
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        onPressed: busy
                            ? null
                            : () {
                                final corrected = _pendingCorrection!.correctedText;
                                _detailsController.text = corrected;
                                _dispatchFinalReport(corrected);
                              },
                        icon: busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : const Icon(Icons.check_circle_outline_rounded, size: 18),
                        label: const Text(
                          'Sí, enviar texto corregido',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: buttonColor,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextButton.icon(
                              onPressed: busy
                                  ? null
                                  : () {
                                      final corrected = _pendingCorrection!.correctedText;
                                      setState(() {
                                        _detailsController.value = TextEditingValue(
                                          text: corrected,
                                          selection: TextSelection.collapsed(offset: corrected.length),
                                        );
                                        _pendingCorrection = null;
                                      });
                                    },
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text('Editar'),
                            ),
                          ),
                          Expanded(
                            child: TextButton(
                              onPressed: busy
                                  ? null
                                  : () => _dispatchFinalReport(_pendingCorrection!.originalText),
                              child: const Text('Enviar original'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              TextFormField(
                controller: _detailsController,
                enabled: !busy,
                onChanged: (_) {
                  if (_aiFeedbackMessage != null ||
                      _suggestedCategory != null ||
                      _pendingCorrection != null) {
                    setState(() {
                      _aiFeedbackMessage = null;
                      _suggestedCategory = null;
                      _pendingCorrection = null;
                    });
                  }
                },
                decoration: InputDecoration(
                  hintText: 'Describe brevemente el incidente...',
                  hintStyle: const TextStyle(color: Colors.grey),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: primaryColor, width: 1.5),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: secondaryColor, width: 2),
                  ),
                  contentPadding: const EdgeInsets.all(16),
                ),
                maxLines: 4,
                validator: (value) {
                  if (value == null || value.trim().length < 5) {
                    return 'Por favor ingrese al menos 5 caracteres con detalles del incidente';
                  }
                  return null;
                },
              ),
              if (_pendingCorrection == null) ...[
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: busy ? null : () => Navigator.pop(context),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFE2E8F0),
                          foregroundColor: primaryColor,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('Cancelar', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: busy ? null : _validateAndPrepareSubmit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: buttonColor,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: busy
                            ? Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    _isValidating ? 'Validando...' : 'Enviando...',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                  ),
                                ],
                              )
                            : const Text('Enviar Reporte', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
