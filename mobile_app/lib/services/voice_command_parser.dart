/// Offline multilingual natural-language command parser for Marathi, Hindi, and English.
///
/// Interprets business commands (collection, purchase, sale, expense, income,
/// inventory balance queries, customer lookup, and daily summaries) safely with
/// explicit ambiguity checks and zero remote dependency.
enum VoiceCommandIntent {
  collection,
  purchase,
  sale,
  expense,
  income,
  queryInventory,
  querySummary,
  queryCustomer,
  recyclingQa,
}

class ParsedVoiceCommand {
  final String rawText;
  final String language; // 'mr' | 'hi' | 'en'
  final VoiceCommandIntent intent;
  final String? materialCategory;
  final String? quantity;
  final String unit;
  final String? amount;
  final String? ratePerUnit;
  final String? expenseCategory;
  final String paymentMode;
  final String? contactName;
  final String? entryDateIso; // YYYY-MM-DD
  final List<String> missingFields;
  final String? explanation;

  const ParsedVoiceCommand({
    required this.rawText,
    required this.language,
    required this.intent,
    this.materialCategory,
    this.quantity,
    this.unit = 'kg',
    this.amount,
    this.ratePerUnit,
    this.expenseCategory,
    this.paymentMode = 'cash',
    this.contactName,
    this.entryDateIso,
    this.missingFields = const [],
    this.explanation,
  });

  bool get isWriteOperation =>
      intent == VoiceCommandIntent.collection ||
      intent == VoiceCommandIntent.purchase ||
      intent == VoiceCommandIntent.sale ||
      intent == VoiceCommandIntent.expense ||
      intent == VoiceCommandIntent.income;

  bool get isReadyToCommit => isWriteOperation && missingFields.isEmpty;

  ParsedVoiceCommand copyWith({
    VoiceCommandIntent? intent,
    String? materialCategory,
    String? quantity,
    String? unit,
    String? amount,
    String? ratePerUnit,
    String? expenseCategory,
    String? paymentMode,
    String? contactName,
    String? entryDateIso,
    List<String>? missingFields,
  }) {
    return ParsedVoiceCommand(
      rawText: rawText,
      language: language,
      intent: intent ?? this.intent,
      materialCategory: materialCategory ?? this.materialCategory,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      amount: amount ?? this.amount,
      ratePerUnit: ratePerUnit ?? this.ratePerUnit,
      expenseCategory: expenseCategory ?? this.expenseCategory,
      paymentMode: paymentMode ?? this.paymentMode,
      contactName: contactName ?? this.contactName,
      entryDateIso: entryDateIso ?? this.entryDateIso,
      missingFields: missingFields ?? this.missingFields,
      explanation: explanation,
    );
  }
}

class VoiceCommandParser {
  VoiceCommandParser._();

  static String normalizeNumerals(String input) {
    const devDigits = ['०', '१', '२', '३', '४', '५', '६', '७', '८', '९'];
    var out = input;
    for (var i = 0; i < devDigits.length; i++) {
      out = out.replaceAll(devDigits[i], '$i');
    }
    const wordMap = <String, String>{
      'एक': '1',
      'दोन': '2',
      'दो': '2',
      'तीन': '3',
      'चार': '4',
      'पाच': '5',
      'पांच': '5',
      'सहा': '6',
      'छह': '6',
      'सात': '7',
      'आठ': '8',
      'नऊ': '9',
      'नौ': '9',
      'दहा': '10',
      'दस': '10',
      'वीस': '20',
      'बीस': '20',
      'तीस': '30',
      'चाळीस': '40',
      'चालीस': '40',
      'पन्नास': '50',
      'पचास': '50',
      'शंभर': '100',
      'सौ': '100',
    };
    wordMap.forEach((word, digit) {
      out = out.replaceAll(RegExp('(?<![\\p{L}0-9])$word(?![\\p{L}0-9])', unicode: true), digit);
    });
    return out;
  }

  static String detectLanguage(String text, {String selectedLanguage = 'auto'}) {
    final hasDevanagari = RegExp(r'[\u0900-\u097F]').hasMatch(text);
    if (!hasDevanagari) {
      return selectedLanguage == 'auto' ? 'en' : selectedLanguage;
    }
    if (selectedLanguage == 'hi' || selectedLanguage == 'mr') {
      return selectedLanguage;
    }

    const marathiTokens = [
      'आहे',
      'नाही',
      'केले',
      'विकला',
      'विकले',
      'नोंदवा',
      'माझ्याकडे',
      'किती',
      'शिल्लक',
      'आजचा',
      'पुठ्ठा',
      'वाहतूक',
      'खरेदी',
      'बाटल्या',
      'कागद',
      'काच',
      'उत्पन्न',
    ];
    for (final token in marathiTokens) {
      if (text.contains(token)) return 'mr';
    }
    return 'hi';
  }

  static String? extractMaterial(String normalizedLower) {
    const aliases = <String, List<String>>{
      'plastic': ['plastic', 'प्लास्टिक', 'पॉलिथीन', 'बातली', 'बोतल', 'pet', 'hdpe'],
      'paper': ['paper', 'cardboard', 'कागद', 'कागज', 'रद्दी', 'पुठ्ठा', 'गत्ता', 'अखबार', 'वर्तमानपत्र'],
      'metal': ['metal', 'iron', 'copper', 'aluminium', 'aluminum', 'steel', 'लोखंड', 'लोहा', 'तांबे', 'तांबा', 'धातू', 'धातु'],
      'glass': ['glass', 'काच', 'कांच', 'शीशा'],
      'e_waste': ['e-waste', 'e_waste', 'ewaste', 'ई-कचरा', 'ई-कचऱ्या', 'मोबाइल', 'मोबाईल', 'बॅटरी', 'बैटरी', 'चार्जर'],
      'organic': ['organic', 'compost', 'ओला कचरा', 'जैविक', 'गीला कचरा'],
    };

    for (final entry in aliases.entries) {
      for (final kw in entry.value) {
        if (normalizedLower.contains(kw)) {
          return entry.key;
        }
      }
    }
    return null;
  }

  static String _extractPaymentMode(String normalizedLower) {
    if (normalizedLower.contains('upi') ||
        normalizedLower.contains('यूपीआय') ||
        normalizedLower.contains('यूपीआई') ||
        normalizedLower.contains('gpay') ||
        normalizedLower.contains('phonepe')) {
      return 'upi';
    }
    if (normalizedLower.contains('bank') ||
        normalizedLower.contains('neft') ||
        normalizedLower.contains('बँक') ||
        normalizedLower.contains('बैंक')) {
      return 'bank_transfer';
    }
    if (normalizedLower.contains('credit') ||
        normalizedLower.contains('उधार') ||
        normalizedLower.contains('बाकी')) {
      return 'credit';
    }
    return 'cash';
  }

  static String _extractExpenseCategory(String normalizedLower) {
    if (normalizedLower.contains('transport') ||
        normalizedLower.contains('परिवहन') ||
        normalizedLower.contains('वाहतूक') ||
        normalizedLower.contains('भाडे') ||
        normalizedLower.contains('किराया') ||
        normalizedLower.contains('auto') ||
        normalizedLower.contains('tempo')) {
      return 'transport';
    }
    if (normalizedLower.contains('petrol') ||
        normalizedLower.contains('diesel') ||
        normalizedLower.contains('fuel') ||
        normalizedLower.contains('इंधन') ||
        normalizedLower.contains('ईंधन')) {
      return 'fuel';
    }
    if (normalizedLower.contains('labor') ||
        normalizedLower.contains('labour') ||
        normalizedLower.contains('मजुरी') ||
        normalizedLower.contains('मजदूरी')) {
      return 'labor';
    }
    if (normalizedLower.contains('pack') ||
        normalizedLower.contains('sack') ||
        normalizedLower.contains('बोरी')) {
      return 'packaging';
    }
    return 'other';
  }

  static String _extractDateIso(String normalizedLower, DateTime now) {
    final isoMatch = RegExp(r'\b(20\d{2}-\d{2}-\d{2})\b').firstMatch(normalizedLower);
    if (isoMatch != null) return isoMatch.group(1)!;
    final date = (normalizedLower.contains('yesterday') ||
            normalizedLower.contains('काल') ||
            normalizedLower.contains('कल'))
        ? now.subtract(const Duration(days: 1))
        : now;
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  static ParsedVoiceCommand parse(
    String rawText, {
    String selectedLanguage = 'auto',
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final lang = detectLanguage(rawText, selectedLanguage: selectedLanguage);
    final normalized = normalizeNumerals(rawText.trim());
    final lower = normalized.toLowerCase();

    final material = extractMaterial(lower);
    final paymentMode = _extractPaymentMode(lower);
    final dateIso = _extractDateIso(lower, current);

    // 1. Check query intents first (questions should never silently write data)
    final isInventoryQuestion = (lower.contains('किती') && lower.contains('शिल्लक')) ||
        lower.contains('शिल्लक आहे') ||
        lower.contains('स्टॉक कितना') ||
        lower.contains('available') ||
        (lower.contains('stock') && !lower.contains('add stock')) ||
        (lower.contains('inventory') && (lower.contains('show') || lower.contains('check') || lower.contains('कितना')));
    if (isInventoryQuestion) {
      return ParsedVoiceCommand(
        rawText: rawText,
        language: lang,
        intent: VoiceCommandIntent.queryInventory,
        materialCategory: material,
        entryDateIso: dateIso,
      );
    }

    final isSummaryQuestion = lower.contains('हिशोब') ||
        lower.contains('हिसाब') ||
        lower.contains('summary') ||
        lower.contains('dashboard') ||
        lower.contains('today profit') ||
        lower.contains('नफा') ||
        lower.contains('मुनाफा');
    if (isSummaryQuestion) {
      return ParsedVoiceCommand(
        rawText: rawText,
        language: lang,
        intent: VoiceCommandIntent.querySummary,
        entryDateIso: dateIso,
      );
    }

    final isCustomerQuery = lower.contains('ग्राहक') ||
        lower.contains('कस्टमर') ||
        lower.contains('खरेदीदार') ||
        lower.contains('customer') ||
        lower.contains('buyer') ||
        (lower.contains('उधारी') && lower.contains('?'));
    if (isCustomerQuery &&
        !lower.contains('विक') &&
        !lower.contains('बेच') &&
        !lower.contains('sell') &&
        !lower.contains('sold')) {
      return ParsedVoiceCommand(
        rawText: rawText,
        language: lang,
        intent: VoiceCommandIntent.queryCustomer,
        entryDateIso: dateIso,
      );
    }

    // Extract quantity + unit cleanly
    String? quantity;
    var unit = 'kg';
    final qtyMatch = RegExp(
      r'(\d+(?:\.\d+)?)\s*(kg|kgs|kilogram|kilograms|किलो|किग्रा|ton|tons|टन)(?=$|\s|[,.;?!।])',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(normalized);
    if (qtyMatch != null) {
      final parsedQty = double.tryParse(qtyMatch.group(1)!);
      if (parsedQty != null && parsedQty > 0) {
        quantity = parsedQty.toStringAsFixed(3);
      }
      final u = qtyMatch.group(2)!.toLowerCase();
      if (u.startsWith('ton') || u == 'टन') unit = 'ton';
    }

    // Extract rupee amount explicitly tagged with currency words/symbols
    String? amount;
    String? ratePerUnit;
    final rateMatch = RegExp(
      r'(\d+(?:\.\d+)?)\s*(?:₹|rs\.?|inr|रुपये|रुपए|रु\.?)\s*(?:/|per|प्रति)\s*(?:kg|किलो)',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(normalized);
    if (rateMatch != null) {
      final parsedRate = double.tryParse(rateMatch.group(1)!);
      if (parsedRate != null && parsedRate >= 0) {
        ratePerUnit = parsedRate.toStringAsFixed(2);
      }
    }

    final amtAfterMatch = RegExp(
      r'(\d+(?:\.\d+)?)\s*(?:₹|rs\.?|inr|रुपये|रुपए|रु\.?)',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(normalized);
    final amtBeforeMatch = RegExp(
      r'(?:₹|rs\.?|inr)\s*(\d+(?:\.\d+)?)',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(normalized);
    if (rateMatch == null) {
      final rawAmt = amtAfterMatch?.group(1) ?? amtBeforeMatch?.group(1);
      if (rawAmt != null) {
        final parsedAmt = double.tryParse(rawAmt);
        if (parsedAmt != null && parsedAmt > 0) {
          amount = parsedAmt.toStringAsFixed(2);
        }
      }
    }

    // Fallback bare number when expense/income mentions amount without explicit 'rupees' word
    String? bareNumber() {
      final m = RegExp(r'\b(\d+(?:\.\d+)?)\b').firstMatch(normalized);
      return m?.group(1);
    }

    // 2. Match write intents
    final isExpense = lower.contains('खर्च') ||
        lower.contains('व्यय') ||
        lower.contains('expense') ||
        lower.contains('spent') ||
        lower.contains('transport') ||
        lower.contains('परिवहन') ||
        lower.contains('वाहतूक');
    if (isExpense) {
      final resolvedAmt = amount ??
          (bareNumber() != null
              ? double.tryParse(bareNumber()!)?.toStringAsFixed(2)
              : null);
      final missing = <String>[
        if (resolvedAmt == null) 'amount',
      ];
      return ParsedVoiceCommand(
        rawText: rawText,
        language: lang,
        intent: VoiceCommandIntent.expense,
        amount: resolvedAmt,
        expenseCategory: _extractExpenseCategory(lower),
        paymentMode: paymentMode,
        entryDateIso: dateIso,
        missingFields: missing,
      );
    }

    final isIncome = lower.contains('उत्पन्न') ||
        lower.contains('आय') ||
        lower.contains('आमदनी') ||
        lower.contains('income');
    if (isIncome) {
      final resolvedAmt = amount ??
          (bareNumber() != null
              ? double.tryParse(bareNumber()!)?.toStringAsFixed(2)
              : null);
      return ParsedVoiceCommand(
        rawText: rawText,
        language: lang,
        intent: VoiceCommandIntent.income,
        amount: resolvedAmt,
        expenseCategory: 'other_income',
        paymentMode: paymentMode,
        entryDateIso: dateIso,
        missingFields: resolvedAmt == null ? const ['amount'] : const [],
      );
    }

    final isSale = lower.contains('विकला') ||
        lower.contains('विकले') ||
        lower.contains('बेचा') ||
        lower.contains('बेची') ||
        lower.contains('sell') ||
        lower.contains('sold') ||
        lower.contains('sale');
    if (isSale) {
      final missing = <String>[
        if (material == null) 'material_category',
        if (quantity == null) 'quantity',
        if (amount == null && ratePerUnit == null) 'total_amount_or_rate',
      ];
      return ParsedVoiceCommand(
        rawText: rawText,
        language: lang,
        intent: VoiceCommandIntent.sale,
        materialCategory: material,
        quantity: quantity,
        unit: unit,
        amount: amount,
        ratePerUnit: ratePerUnit,
        paymentMode: paymentMode,
        entryDateIso: dateIso,
        missingFields: missing,
      );
    }

    final isPurchase = lower.contains('खरेदी') ||
        lower.contains('खरीदा') ||
        lower.contains('bought') ||
        lower.contains('purchase');
    if (isPurchase) {
      final missing = <String>[
        if (material == null) 'material_category',
        if (quantity == null) 'quantity',
        if (amount == null && ratePerUnit == null) 'total_amount_or_rate',
      ];
      return ParsedVoiceCommand(
        rawText: rawText,
        language: lang,
        intent: VoiceCommandIntent.purchase,
        materialCategory: material,
        quantity: quantity,
        unit: unit,
        amount: amount,
        ratePerUnit: ratePerUnit,
        paymentMode: paymentMode,
        entryDateIso: dateIso,
        missingFields: missing,
      );
    }

    final isCollection = lower.contains('जमा') ||
        lower.contains('collect') ||
        lower.contains('collection') ||
        lower.contains('add stock') ||
        lower.contains('नोंदवा');
    if (isCollection) {
      // If someone writes "खर्च ... नोंदवा" it was caught above by isExpense.
      final missing = <String>[
        if (material == null) 'material_category',
        if (quantity == null) 'quantity',
      ];
      return ParsedVoiceCommand(
        rawText: rawText,
        language: lang,
        intent: VoiceCommandIntent.collection,
        materialCategory: material,
        quantity: quantity,
        unit: unit,
        amount: amount,
        paymentMode: paymentMode,
        entryDateIso: dateIso,
        missingFields: missing,
      );
    }

    // 3. Fallback: general Kabadi AI recycling / RAG question
    return ParsedVoiceCommand(
      rawText: rawText,
      language: lang,
      intent: VoiceCommandIntent.recyclingQa,
      materialCategory: material,
      entryDateIso: dateIso,
    );
  }
}

class VoiceFeedbackFormatter {
  VoiceFeedbackFormatter._();

  static String materialLabel(String material, String lang) {
    if (lang == 'mr') {
      return switch (material) {
        'plastic' => 'प्लास्टिक',
        'paper' => 'कागद',
        'metal' => 'धातू',
        'glass' => 'काच',
        'e_waste' => 'ई-कचरा',
        'organic' => 'ओला कचरा',
        _ => material,
      };
    }
    if (lang == 'hi') {
      return switch (material) {
        'plastic' => 'प्लास्टिक',
        'paper' => 'कागज',
        'metal' => 'धातु',
        'glass' => 'कांच',
        'e_waste' => 'ई-कचरा',
        'organic' => 'जैविक कचरा',
        _ => material,
      };
    }
    return material.replaceAll('_', '-');
  }

  static String formatWriteOutcome({
    required ParsedVoiceCommand cmd,
    required bool syncedToServer,
  }) {
    final lang = cmd.language;
    final mat = cmd.materialCategory != null
        ? materialLabel(cmd.materialCategory!, lang)
        : '';
    final qty = cmd.quantity != null
        ? double.tryParse(cmd.quantity!)?.toStringAsFixed(1).replaceAll('.0', '') ?? cmd.quantity!
        : '';
    final amt = cmd.amount ?? '';

    if (lang == 'mr') {
      if (cmd.intent == VoiceCommandIntent.expense) {
        return syncedToServer
            ? 'तुमची ₹$amt खर्चाची नोंद सर्व्हरवर जतन केली आहे.'
            : 'इंटरनेट नाही: ₹$amt खर्चाची नोंद फोनवर स्थानिकरीत्या सुरक्षित केली आहे (सिंक बाकी).';
      }
      if (cmd.intent == VoiceCommandIntent.income) {
        return syncedToServer
            ? 'तुमची ₹$amt उत्पन्नाची नोंद सर्व्हरवर जतन केली आहे.'
            : 'इंटरनेट नाही: ₹$amt उत्पन्नाची नोंद फोनवर स्थानिकरीत्या सुरक्षित केली आहे (सिंक बाकी).';
      }
      if (cmd.intent == VoiceCommandIntent.sale) {
        return syncedToServer
            ? 'तुमची $qty किलो $mat विक्रीची नोंद सर्व्हरवर जतन केली आहे.'
            : 'इंटरनेट नाही: $qty किलो $mat विक्रीची नोंद फोनवर स्थानिकरीत्या सुरक्षित केली आहे (सिंक बाकी).';
      }
      return syncedToServer
          ? 'तुमची $qty किलो $mat जमा नोंद सर्व्हरवर जतन केली आहे.'
          : 'इंटरनेट नाही: $qty किलो $mat जमा नोंद फोनवर स्थानिकरीत्या सुरक्षित केली आहे (सिंक बाकी).';
    }

    if (lang == 'hi') {
      if (cmd.intent == VoiceCommandIntent.expense) {
        return syncedToServer
            ? 'आपका ₹$amt खर्च सर्वर पर सुरक्षित किया गया है।'
            : 'इंटरनेट नहीं है: आपका ₹$amt खर्च फ़ोन में स्थानीय रूप से सहेजा गया है (सिंक बाकी)।';
      }
      if (cmd.intent == VoiceCommandIntent.income) {
        return syncedToServer
            ? 'आपकी ₹$amt आय सर्वर पर सुरक्षित की गई है।'
            : 'इंटरनेट नहीं है: आपकी ₹$amt आय फ़ोन में स्थानीय रूप से सहेजी गई है (सिंक बाकी)।';
      }
      if (cmd.intent == VoiceCommandIntent.sale) {
        return syncedToServer
            ? 'आपका $qty किलो $mat बिक्री रिकॉर्ड सर्वर पर सुरक्षित किया गया है।'
            : 'इंटरनेट नहीं है: आपका $qty किलो $mat बिक्री रिकॉर्ड फ़ोन में सहेजा गया है (सिंक बाकी)।';
      }
      return syncedToServer
          ? 'आपका $qty किलो $mat संग्रह रिकॉर्ड सर्वर पर सुरक्षित किया गया है।'
          : 'इंटरनेट नहीं है: आपका $qty किलो $mat संग्रह रिकॉर्ड फ़ोन में स्थानीय रूप से सहेजा गया है (सिंक बाकी)।';
    }

    if (cmd.intent == VoiceCommandIntent.expense) {
      return syncedToServer
          ? 'Your ₹$amt expense has been saved to the server.'
          : 'Offline mode: Your ₹$amt expense is stored locally on this device (pending sync).';
    }
    if (cmd.intent == VoiceCommandIntent.income) {
      return syncedToServer
          ? 'Your ₹$amt income has been saved to the server.'
          : 'Offline mode: Your ₹$amt income is stored locally on this device (pending sync).';
    }
    if (cmd.intent == VoiceCommandIntent.sale) {
      return syncedToServer
          ? 'Your $qty kg $mat sale has been saved to the server.'
          : 'Offline mode: Your $qty kg $mat sale is stored locally on this device (pending sync).';
    }
    return syncedToServer
        ? 'Your $qty kg $mat collection has been saved to the server.'
        : 'Offline mode: Your $qty kg $mat collection is stored locally on this device (pending sync).';
  }
}
