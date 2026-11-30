class IncidentValidationResult {
  final bool valid;
  final bool hasProfanity;
  final bool isRelevant;
  final String? suggestedCategory;
  final String reason;
  final String originalText;
  final String correctedText;
  final bool hasCorrection;
  final String source;
  final int latencyMs;

  const IncidentValidationResult({
    required this.valid,
    required this.hasProfanity,
    required this.isRelevant,
    required this.suggestedCategory,
    required this.reason,
    required this.originalText,
    required this.correctedText,
    required this.hasCorrection,
    required this.source,
    this.latencyMs = 0,
  });

  factory IncidentValidationResult.fromJson(
    Map<String, dynamic> json,
    String fallbackText,
  ) {
    final trimmedFallback = fallbackText.trim();
    final corr = (json['correctedText'] ?? trimmedFallback).toString().trim();
    final suggRaw = json['suggestedCategory']?.toString().trim();
    final sugg = (suggRaw == null || suggRaw.isEmpty || suggRaw == 'null')
        ? null
        : suggRaw;

    return IncidentValidationResult(
      valid: json['valid'] != false,
      hasProfanity: json['hasProfanity'] == true,
      isRelevant: json['isRelevant'] != false,
      suggestedCategory: sugg,
      reason: (json['reason'] ?? '').toString().trim(),
      originalText: (json['originalText'] ?? trimmedFallback).toString().trim(),
      correctedText: corr.isNotEmpty ? corr : trimmedFallback,
      hasCorrection: json['hasCorrection'] == true && corr.isNotEmpty && corr != trimmedFallback,
      source: (json['source'] ?? 'llm').toString(),
      latencyMs: (json['latencyMs'] is num) ? (json['latencyMs'] as num).toInt() : 0,
    );
  }
}

class IncidentTextValidator {
  static final List<RegExp> _profanityRegexes = [
    RegExp(r'\bmierd[ao]s?\b', caseSensitive: false),
    RegExp(r'\bput[ao]s?\b', caseSensitive: false),
    RegExp(r'\bputamadre\b', caseSensitive: false),
    RegExp(r'\bcaraj[oa]s?\b', caseSensitive: false),
    RegExp(r'\bconch(?:a|e)?(?:su|tu)?madre?s?\b', caseSensitive: false),
    RegExp(r'\bconchatumare?s?\b', caseSensitive: false),
    RegExp(r'\brechuchatumadre?s?\b', caseSensitive: false),
    RegExp(r'\bchuchasumadre?s?\b', caseSensitive: false),
    RegExp(r'\bchuch[ao]\b', caseSensitive: false),
    RegExp(r'\b(?:ctm|csm|csmr|ptm|hdp|rctm)\b', caseSensitive: false),
    RegExp(r'\bhij[oa]s?\s+de\s+puta\b', caseSensitive: false),
    RegExp(r'\b(?:webon|huevon|wevon|guevon|huevona|webones|huevones|huevadas?|webadas?)\b', caseSensitive: false),
    RegExp(r'\bcojud[ao]s?\b', caseSensitive: false),
    RegExp(r'\bpendej[ao]s?\b', caseSensitive: false),
    RegExp(r'\bimbecil(?:es)?\b', caseSensitive: false),
    RegExp(r'\bidiot[ao]s?\b', caseSensitive: false),
    RegExp(r'\bestupid[ao]s?\b', caseSensitive: false),
    RegExp(r'\btarad[ao]s?\b', caseSensitive: false),
    RegExp(r'\bbabos[ao]s?\b', caseSensitive: false),
    RegExp(r'\bmalparid[ao]s?\b', caseSensitive: false),
    RegExp(r'\bmaric(?:on|ones|ona|onas)\b', caseSensitive: false),
    RegExp(r'\bcabron(?:es|a|as)?\b', caseSensitive: false),
    RegExp(r'\bpelotud[ao]s?\b', caseSensitive: false),
    RegExp(r'\bbolud[ao]s?\b', caseSensitive: false),
    RegExp(r'\bvergas?\b', caseSensitive: false),
    RegExp(r'\bpingas?\b', caseSensitive: false),
    RegExp(r'\bpincho\b', caseSensitive: false),
    RegExp(r'\bpichul[ao]s?\b', caseSensitive: false),
    RegExp(r'\bmamaguev[oa]s?\b', caseSensitive: false),
    RegExp(r'\bjod(?:er|ete|anse|ido|ida)\b', caseSensitive: false),
    RegExp(r'\bcag(?:on|ones|ona|ada|adas|ar|arse)\b', caseSensitive: false),
    RegExp(r'\bmaldit[ao]s?\b', caseSensitive: false),
    RegExp(r'\bgonorreas?\b', caseSensitive: false),
    RegExp(
      r'\b(?:son|es|unos|unas|todos|serenos|policias|agentes|alcalde)\s+(?:unos\s+)?(?:inutiles|basuras?|lacras?|ratas?|porquerias?)\b',
      caseSensitive: false,
    ),
  ];

  static final RegExp _greetingOrTestRegex = RegExp(
    r'^(?:hola+|buenos\s+dias|buenas\s+tardes|buenas\s+noches|hey+|oli+|saludos|probando+|prueba+|test(?:ing)?|asdf+|qwer+|zxcv+|jajaja+|jejeje+|xd+|123+|ok|si|no|nada|ninguno|\.+|\?+|!+)[.!?\s\d]*$',
    caseSensitive: false,
  );

  static final RegExp _greetingTestTokenRegex = RegExp(
    r'^(?:hola+|buen[oa]s?|dias?|tardes?|noches?|hey+|oli+|saludos?|proband[oa]|pruebas?|test(?:ing)?|jaja+|jeje+|xd+|ok|si|no|nada|ninguno)$',
    caseSensitive: false,
  );

  static String stripAccents(String input) {
    const src = 'áéíóúüñÁÉÍÓÚÜÑàèìòùÀÈÌÒÙ';
    const dst = 'aeiouunAEIOUUNaeiouAEIOU';
    var out = input;
    for (var i = 0; i < src.length; i++) {
      out = out.replaceAll(src[i], dst[i]);
    }
    return out;
  }

  static List<String> _buildModerationVariants(String input) {
    final lower = stripAccents(input).toLowerCase();
    final collapsed = lower.replaceAllMapped(RegExp(r'(.)\1{2,}'), (m) => m.group(1)!);
    final deLeet = collapsed
        .replaceAll('0', 'o')
        .replaceAll('1', 'i')
        .replaceAll('3', 'e')
        .replaceAll('4', 'a')
        .replaceAll('5', 's')
        .replaceAll('7', 't')
        .replaceAll('@', 'a')
        .replaceAll('\$', 's');
    final strippedDots = deLeet.replaceAll(RegExp(r'(?<=[a-z])[.*_-]+(?=[a-z])'), '');
    return [lower, collapsed, deLeet, strippedDots];
  }

  static bool containsProfanity(String text) {
    if (text.trim().isEmpty) return false;
    final variants = _buildModerationVariants(text);
    for (final rx in _profanityRegexes) {
      for (final v in variants) {
        if (rx.hasMatch(v)) return true;
      }
    }
    return false;
  }

  /// Validación instantánea local (<1ms): corta groserías o texto sin sentido
  /// antes de invocar red/IA y sirve también como resguardo en modo offline DIL.
  static IncidentValidationResult? localPreflightBlock(String text) {
    final trimmed = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.length < 5) {
      return IncidentValidationResult(
        valid: false,
        hasProfanity: false,
        isRelevant: false,
        suggestedCategory: null,
        reason: 'Describe brevemente el incidente con al menos una frase clara.',
        originalText: trimmed,
        correctedText: '',
        hasCorrection: false,
        source: 'local_rules',
      );
    }

    if (containsProfanity(trimmed)) {
      return IncidentValidationResult(
        valid: false,
        hasProfanity: true,
        isRelevant: false,
        suggestedCategory: null,
        reason: 'Tu mensaje contiene groserías o insultos. Por favor corrígelo con respeto para poder enviarlo a la Central.',
        originalText: trimmed,
        correctedText: '',
        hasCorrection: false,
        source: 'local_rules',
      );
    }

    final noAccentsLower = stripAccents(trimmed).toLowerCase();
    if (_greetingOrTestRegex.hasMatch(noAccentsLower)) {
      return IncidentValidationResult(
        valid: false,
        hasProfanity: false,
        isRelevant: false,
        suggestedCategory: null,
        reason: 'El mensaje parece un saludo o prueba. Describe qué está ocurriendo para alertar a la Central.',
        originalText: trimmed,
        correctedText: '',
        hasCorrection: false,
        source: 'local_rules',
      );
    }

    final alphaCount = RegExp(r'[a-zA-Z]').allMatches(noAccentsLower).length;
    if (alphaCount < 4) {
      return IncidentValidationResult(
        valid: false,
        hasProfanity: false,
        isRelevant: false,
        suggestedCategory: null,
        reason: 'Escribe palabras claras describiendo el incidente.',
        originalText: trimmed,
        correctedText: '',
        hasCorrection: false,
        source: 'local_rules',
      );
    }

    final tokens = noAccentsLower.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final alphaTokens = tokens
        .map((t) => t.replaceAll(RegExp(r'[^a-z]'), ''))
        .where((t) => t.isNotEmpty)
        .toList();
    if (alphaTokens.isNotEmpty && alphaTokens.every((t) => _greetingTestTokenRegex.hasMatch(t))) {
      return IncidentValidationResult(
        valid: false,
        hasProfanity: false,
        isRelevant: false,
        suggestedCategory: null,
        reason: 'El mensaje parece un saludo o prueba. Describe qué está ocurriendo para alertar a la Central.',
        originalText: trimmed,
        correctedText: '',
        hasCorrection: false,
        source: 'local_rules',
      );
    }

    final mashed = tokens.where((t) {
      final letters = t.replaceAll(RegExp(r'[^a-z]'), '');
      if (letters.length < 4) return false;
      if (RegExp(r'(?:asdfg|sdfgh|dfghj|fghjk|ghjkl|qwert|werty|ertyu|zxcvb|xcvbn|qazwsx)', caseSensitive: false)
          .hasMatch(letters)) {
        return true;
      }
      if (RegExp(r'[bcdfghjklmnpqrstvwxyz]{5,}', caseSensitive: false).hasMatch(letters)) {
        return true;
      }
      return letters.length >= 6 && !RegExp(r'[aeiou]').hasMatch(letters);
    }).length;
    if (mashed > 0 && mashed >= (tokens.length / 2).ceil()) {
      return IncidentValidationResult(
        valid: false,
        hasProfanity: false,
        isRelevant: false,
        suggestedCategory: null,
        reason: 'El texto parece aleatorio o sin sentido. Por favor redacta el incidente claramente.',
        originalText: trimmed,
        correctedText: '',
        hasCorrection: false,
        source: 'local_rules',
      );
    }

    return null;
  }
}
