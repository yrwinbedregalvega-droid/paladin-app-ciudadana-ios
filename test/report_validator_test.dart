import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app_ciudadana/providers/api_providers.dart';
import 'package:app_ciudadana/providers/providers.dart';
import 'package:app_ciudadana/utils/incident_text_validator.dart';
import 'package:app_ciudadana/views/report_view.dart';

class _MockBrandConfigNotifier extends BrandConfigNotifier {
  _MockBrandConfigNotifier() : super(skipNetworkInit: true);
}

class _MockReportNotifier extends ReportNotifier {
  final Future<IncidentValidationResult> Function(String, String, String)? onValidate;
  final Future<Map<String, dynamic>> Function(String, String, String)? onSubmit;

  _MockReportNotifier({this.onValidate, this.onSubmit});

  @override
  Future<IncidentValidationResult> validateIncidentReport(
    String type,
    String subType,
    String details,
  ) async {
    final local = IncidentTextValidator.localPreflightBlock(details);
    if (local != null) return local;
    if (onValidate != null) return onValidate!(type, subType, details);
    return IncidentValidationResult(
      valid: true,
      hasProfanity: false,
      isRelevant: true,
      suggestedCategory: null,
      reason: '',
      originalText: details,
      correctedText: details,
      hasCorrection: false,
      source: 'test',
    );
  }

  @override
  Future<Map<String, dynamic>> submitReport(
    String type,
    String subType,
    String details,
  ) async {
    if (onSubmit != null) return onSubmit!(type, subType, details);
    return {'success': true, 'message': 'Reporte enviado con éxito.'};
  }
}

void main() {
  test('IncidentTextValidator blocks profanity and keyboard mash locally without false positives', () {
    expect(IncidentTextValidator.containsProfanity('son unos conchesumadres mierda'), isTrue);
    expect(IncidentTextValidator.containsProfanity('p.u.t.a nadie viene csmr'), isTrue);
    expect(IncidentTextValidator.containsProfanity('mi esposo me golpeó en la casa'), isFalse);
    expect(IncidentTextValidator.containsProfanity('hay basura en la esquina del parque'), isFalse);

    expect(IncidentTextValidator.localPreflightBlock('hola probando 123')?.valid, isFalse);
    expect(IncidentTextValidator.localPreflightBlock('asdfghjkl qwert')?.valid, isFalse);
    expect(IncidentTextValidator.localPreflightBlock('Están robando en la avenida Libertad'), isNull);
  });

  testWidgets('ReportView blocks profanity/mismatch and shows "¿Quisiste decir esto?" before sending', (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    String? submittedType;
    String? submittedSubType;
    String? submittedDetails;

    final mockNotifier = _MockReportNotifier(
      onValidate: (type, sub, txt) async {
        if (type == 'Riesgos' && txt.contains('musica')) {
          return IncidentValidationResult(
            valid: false,
            hasProfanity: false,
            isRelevant: false,
            suggestedCategory: 'Problema Cívico',
            reason: 'El texto describe ruidos molestos, no un incendio.',
            originalText: txt,
            correctedText: 'Mi vecino puso música a todo volumen.',
            hasCorrection: true,
            source: 'llm',
          );
        }
        return IncidentValidationResult(
          valid: true,
          hasProfanity: false,
          isRelevant: true,
          suggestedCategory: null,
          reason: '',
          originalText: txt,
          correctedText: 'Mi vecino puso música a todo volumen y no deja dormir.',
          hasCorrection: true,
          source: 'llm',
        );
      },
      onSubmit: (type, sub, details) async {
        submittedType = type;
        submittedSubType = sub;
        submittedDetails = details;
        return {'success': true, 'message': 'Reporte enviado con éxito.'};
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          brandConfigProvider.overrideWith((ref) => _MockBrandConfigNotifier()),
          reportProvider.overrideWith((ref) => mockNotifier),
        ],
        child: const MaterialApp(home: ReportView()),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Abrir Riesgos -> Incendio
    await tester.ensureVisible(find.text('Riesgos'));
    await tester.tap(find.text('Riesgos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Incendio'));
    await tester.pumpAndSettle();

    // 2. Probar grosería local -> bloquea inmediatamente sin enviar
    await tester.enterText(find.byType(TextFormField), 'esos conchesumadres en la esquina');
    await tester.ensureVisible(find.text('Enviar Reporte'));
    await tester.tap(find.text('Enviar Reporte'));
    await tester.pumpAndSettle();
    expect(find.textContaining('groserías o insultos'), findsOneWidget);
    expect(submittedDetails, isNull);

    // 3. Probar incoherencia de categoría (música en Incendio) -> muestra advertencia + botón de cambio
    await tester.enterText(find.byType(TextFormField), 'mi vesino puso musica a todo bolumen');
    await tester.ensureVisible(find.text('Enviar Reporte'));
    await tester.tap(find.text('Enviar Reporte'));
    await tester.pumpAndSettle();
    expect(find.textContaining('no un incendio'), findsOneWidget);
    expect(find.text('Cambiar a "Problema Cívico"'), findsOneWidget);
    expect(submittedDetails, isNull);

    // 4. Cambiar a categoría sugerida conservando el texto, elegir subtipo y validar corrección gramatical
    await tester.ensureVisible(find.text('Cambiar a "Problema Cívico"'));
    await tester.tap(find.text('Cambiar a "Problema Cívico"'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ruidos Molestos (Fiestas)'));
    await tester.pumpAndSettle();

    // El texto preservado ya aparece en el formulario
    expect(find.text('mi vesino puso musica a todo bolumen'), findsOneWidget);
    await tester.ensureVisible(find.text('Enviar Reporte'));
    await tester.tap(find.text('Enviar Reporte'));
    await tester.pumpAndSettle();

    // Debe mostrar "¿Quisiste decir esto?" con corrección ortográfica
    expect(find.text('¿Quisiste decir esto?'), findsOneWidget);
    expect(find.text('Mi vecino puso música a todo volumen y no deja dormir.'), findsOneWidget);
    expect(submittedDetails, isNull);

    // 5. Confirmar envío del texto corregido a la Central
    await tester.ensureVisible(find.text('Sí, enviar texto corregido'));
    await tester.tap(find.text('Sí, enviar texto corregido'));
    await tester.pumpAndSettle();

    expect(submittedType, 'Problema Cívico');
    expect(submittedSubType, 'Ruidos Molestos (Fiestas)');
    expect(submittedDetails, 'Mi vecino puso música a todo volumen y no deja dormir.');
    expect(find.textContaining('Reporte enviado con éxito'), findsOneWidget);
  });
}
