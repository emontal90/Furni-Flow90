import 'dart:convert';
import 'dart:math' as math;

class SecondaryCategoryStockUpdate {
  final int categoryId;
  final String categoryName;
  final int oldStockSets;
  final int newStockSets;
  final List<Map<String, dynamic>> updatedComps;
  final List<Map<String, dynamic>> deductedPieces;

  const SecondaryCategoryStockUpdate({
    required this.categoryId,
    required this.categoryName,
    required this.oldStockSets,
    required this.newStockSets,
    required this.updatedComps,
    required this.deductedPieces,
  });
}

enum OrderCompletenessStatus { complete, excess, incomplete, empty }

class OrderSetSummary {
  final int sets;
  final int individualPieces;
  final int totalPieces;

  const OrderSetSummary({
    required this.sets,
    required this.individualPieces,
    required this.totalPieces,
  });

  OrderCompletenessStatus get status {
    if (sets > 0 && individualPieces == 0) return OrderCompletenessStatus.complete;
    if (sets > 0 && individualPieces > 0) return OrderCompletenessStatus.excess;
    if (individualPieces > 0) return OrderCompletenessStatus.incomplete;
    return OrderCompletenessStatus.empty;
  }

  String? toOrangeBadgeLabel() {
    if (sets > 0 && individualPieces > 0) {
      return '$sets طقم + $individualPieces فردي';
    }
    if (sets > 0) {
      return '$sets طقم';
    }
    if (individualPieces > 0) {
      return '$individualPieces فردي';
    }
    return null;
  }

  String? toStatusBadgeLabel({bool isTableOnly = false}) {
    if (isTableOnly) {
      if (sets > 0 && individualPieces == 0) return '$sets طقم ترابيزة (كامل)';
      if (sets > 0 && individualPieces > 0) return '$sets طقم ترابيزة + $individualPieces فردي (زائد)';
      if (individualPieces > 0) return '$individualPieces قطعة ترابيزة (ناقص)';
      return null;
    }
    switch (status) {
      case OrderCompletenessStatus.complete:
        return '$sets طقم (كامل)';
      case OrderCompletenessStatus.excess:
        return '$sets طقم + $individualPieces فردي (زائد)';
      case OrderCompletenessStatus.incomplete:
        return '0 طقم + $individualPieces فردي (ناقص)';
      case OrderCompletenessStatus.empty:
        return null;
    }
  }
}

class DeliveryCalculationResult {
  final List<Map<String, dynamic>> deliveredComps;
  final List<Map<String, dynamic>> remainingComps;
  final List<Map<String, dynamic>> updatedCategoryComps;
  final int newCategorySets;
  final int deliveredSets;
  final int deliveredIndividualPieces;
  final int remainingOrderSets;
  final int remainingIndividualPieces;
  final int totalDeliveredPieces;
  final int totalRemainingPieces;

  bool get isFullDelivery => totalRemainingPieces == 0;

  const DeliveryCalculationResult({
    required this.deliveredComps,
    required this.remainingComps,
    required this.updatedCategoryComps,
    required this.newCategorySets,
    required this.deliveredSets,
    required this.deliveredIndividualPieces,
    required this.remainingOrderSets,
    required this.remainingIndividualPieces,
    required this.totalDeliveredPieces,
    required this.totalRemainingPieces,
  });
}

class StockShortageItem {
  final String pieceName;
  final String? categoryName;
  final int requiredQty;
  final int availableQty;

  const StockShortageItem({
    required this.pieceName,
    this.categoryName,
    required this.requiredQty,
    required this.availableQty,
  });

  int get missingQty => math.max(0, requiredQty - availableQty);
}

class StockAvailabilityResult {
  final bool isSufficient;
  final List<StockShortageItem> shortages;

  const StockAvailabilityResult({
    required this.isSufficient,
    required this.shortages,
  });
}

class OrderDeliveryHelper {
  static int _parseInt(dynamic value, {int fallback = 0}) {
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  static Map<String, int> _baseQtyLookup(List<dynamic> rawCategoryComps) {
    final map = <String, int>{};
    for (final item in rawCategoryComps) {
      if (item is! Map) continue;
      // استثناء قطع الترابيزات من حساب النسبة الأساسية لطقم الصالون/الكنب الرئيسي
      if (item['is_table'] == true || item['is_table'] == 1) continue;
      final name = (item['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      final base = _parseInt(item['base_qty'], fallback: 1);
      map[name] = base > 0 ? base : 1;
    }
    return map;
  }

  static Map<String, int> _tableBaseQtyLookup(List<dynamic> rawCategoryComps) {
    final map = <String, int>{};
    for (final item in rawCategoryComps) {
      if (item is! Map) continue;
      if (item['is_table'] != true && item['is_table'] != 1) continue;
      final name = (item['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      final base = _parseInt(item['base_qty'], fallback: 1);
      map[name] = base > 0 ? base : 1;
    }
    return map;
  }

  /// التحقق مما إذا كان الطلب يتضمن طقم ترابيزات فقط بدون قطع الطقم الأساسي
  static bool isTableSetOnlyOrder(dynamic rawComps) {
    List comps = const [];
    if (rawComps is List) {
      comps = rawComps;
    } else if (rawComps is String && rawComps.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawComps);
        if (decoded is List) comps = decoded;
      } catch (_) {}
    }
    if (comps.isEmpty) return false;

    bool hasTablePieces = false;
    bool hasMainSetPieces = false;

    for (final c in comps) {
      if (c is! Map) continue;
      final qty = _parseInt(c['qty']);
      if (qty <= 0) continue;

      final isTable = c['is_table'] == true || c['is_table'] == 1;
      final isFromOtherCat = c['source_category_id'] != null;

      if (isTable) {
        hasTablePieces = true;
      } else if (!isFromOtherCat) {
        hasMainSetPieces = true;
      }
    }

    return hasTablePieces && !hasMainSetPieces;
  }

  /// استخراج قائمة القطع القابلة للتسليم مع الحفاظ على `base_qty` لكل قطعة
  static List<Map<String, dynamic>> extractOrderPieces(
    List<dynamic> rawOrderComps,
    List<dynamic> rawCategoryComps, {
    int setsCount = 1,
  }) {
    final categoryBase = _baseQtyLookup(rawCategoryComps);

    if (rawOrderComps.isNotEmpty) {
      final result = <Map<String, dynamic>>[];
      for (final item in rawOrderComps) {
        if (item is! Map) continue;
        final name = (item['name'] ?? '').toString().trim();
        final qty = _parseInt(item['qty']);
        if (name.isEmpty || qty <= 0) continue;

        final int? sourceCatId = item['source_category_id'] is int
            ? item['source_category_id'] as int
            : int.tryParse(item['source_category_id']?.toString() ?? '');
        final String sourceCatName = (item['source_category_name'] ?? '').toString().trim();
        final String sourcePieceName = (item['source_piece_name'] ?? '').toString().trim();

        final bool isFromOtherCategory = sourceCatId != null && sourceCatId > 0;
        final bool isCustom = item['is_custom'] == true || isFromOtherCategory;
        final bool isTable = item['is_table'] == true || item['is_table'] == 1;
        final int rawBase = item.containsKey('base_qty')
            ? _parseInt(item['base_qty'])
            : (isCustom ? 0 : (categoryBase[name] ?? 1));
        final int safeBase = isCustom ? 0 : (rawBase > 0 ? rawBase : (categoryBase[name] ?? 1));

        result.add({
          'name': name,
          'qty': qty,
          'base_qty': safeBase,
          if (isTable) 'is_table': true,
          if (isCustom) 'is_custom': true,
          if (isFromOtherCategory) 'source_category_id': sourceCatId,
          if (isFromOtherCategory && sourceCatName.isNotEmpty) 'source_category_name': sourceCatName,
          if (isFromOtherCategory && sourcePieceName.isNotEmpty) 'source_piece_name': sourcePieceName,
        });
      }
      if (result.isNotEmpty) return result;
    }

    final safeSets = setsCount > 0 ? setsCount : 1;
    final result = <Map<String, dynamic>>[];
    for (final item in rawCategoryComps) {
      if (item is! Map) continue;
      final name = (item['name'] ?? '').toString().trim();
      final baseQty = _parseInt(item['base_qty'], fallback: 1);
      final safeBase = baseQty > 0 ? baseQty : 1;
      final qty = safeBase * safeSets;
      if (name.isNotEmpty && qty > 0) {
        result.add({
          'name': name,
          'qty': qty,
          'base_qty': safeBase,
        });
      }
    }
    return result;
  }

  /// حساب عدد الأطقم الكاملة والقطع الفردية الزائدة في قائمة قطع الطلب
  static OrderSetSummary summarizeOrder({
    required List<dynamic> orderComps,
    List<dynamic> rawCategoryComps = const [],
    int fallbackSetsCount = 0,
  }) {
    final bool isTablesOnly = isTableSetOnlyOrder(orderComps);
    final categoryBase = isTablesOnly
        ? _tableBaseQtyLookup(rawCategoryComps)
        : _baseQtyLookup(rawCategoryComps);
    final qtyByName = <String, int>{};
    final baseByName = <String, int>{};
    final customNames = <String>{};
    int totalPieces = 0;

    for (final item in orderComps) {
      if (item is! Map) continue;
      final name = (item['name'] ?? '').toString().trim();
      final qty = math.max(0, _parseInt(item['qty']));
      if (name.isEmpty || qty <= 0) continue;

      qtyByName[name] = (qtyByName[name] ?? 0) + qty;
      totalPieces += qty;

      final bool isCustom = item['is_custom'] == true;
      if (isCustom) {
        customNames.add(name);
        baseByName[name] = 0;
      } else {
        final int rawBase = item.containsKey('base_qty')
            ? _parseInt(item['base_qty'])
            : (categoryBase[name] ?? 1);
        baseByName[name] = rawBase > 0 ? rawBase : (categoryBase[name] ?? 1);
      }
    }

    if (totalPieces == 0) {
      return OrderSetSummary(
        sets: math.max(0, fallbackSetsCount),
        individualPieces: 0,
        totalPieces: 0,
      );
    }

    int completeSets = 0;
    if (categoryBase.isNotEmpty) {
      completeSets = categoryBase.entries.map((entry) {
        final q = qtyByName[entry.key] ?? 0;
        return q ~/ entry.value;
      }).reduce(math.min);
    } else {
      final standardEntries = baseByName.entries.where((e) => e.value > 0 && !customNames.contains(e.key)).toList();
      if (standardEntries.isNotEmpty) {
        completeSets = standardEntries.map((entry) {
          final q = qtyByName[entry.key] ?? 0;
          return q ~/ entry.value;
        }).reduce(math.min);
      }
    }

    int individualPieces = 0;
    for (final entry in qtyByName.entries) {
      final name = entry.key;
      final q = entry.value;
      final int b = categoryBase[name] ?? baseByName[name] ?? 0;
      if (b > 0 && !customNames.contains(name)) {
        individualPieces += math.max(0, q - completeSets * b);
      } else {
        individualPieces += q;
      }
    }

    return OrderSetSummary(
      sets: completeSets,
      individualPieces: individualPieces,
      totalPieces: totalPieces,
    );
  }

  /// تحويل اختيار (عدد أطقم + قطع فردية إضافية) إلى كمية مسلّمة لكل قطعة
  static Map<String, int> buildDeliverQuantities({
    required List<Map<String, dynamic>> orderPieces,
    required int deliverSets,
    required Map<String, int> extraPieceQuantities,
  }) {
    final safeSets = math.max(0, deliverSets);
    final result = <String, int>{};
    for (final piece in orderPieces) {
      final name = (piece['name'] ?? '').toString().trim();
      final maxQ = math.max(0, _parseInt(piece['qty']));
      final baseQ = math.max(0, _parseInt(piece['base_qty'], fallback: piece['is_custom'] == true ? 0 : 1));
      final fromSets = safeSets * baseQ;
      final extra = math.max(0, extraPieceQuantities[name] ?? 0);
      result[name] = math.min(maxQ, fromSets + extra);
    }
    return result;
  }

  /// حساب التسليم الكلي أو الجزئي وخصم القطع المسلّمة فقط من مكونات المخزن
  static DeliveryCalculationResult computeDelivery({
    required List<Map<String, dynamic>> orderPieces,
    required Map<String, int> deliverQuantities,
    required List<dynamic> rawCategoryComps,
    int fallbackCategoryStock = 0,
    int? primaryCategoryId,
  }) {
    final deliveredComps = <Map<String, dynamic>>[];
    final remainingComps = <Map<String, dynamic>>[];
    final Map<String, int> deductByName = {};

    int totalDelivered = 0;
    int totalRemaining = 0;

    for (final piece in orderPieces) {
      final name = (piece['name'] ?? '').toString().trim();
      final originalQty = _parseInt(piece['qty']);
      if (originalQty <= 0) continue;

      final int? sourceCatId = piece['source_category_id'] is int
          ? piece['source_category_id'] as int
          : int.tryParse(piece['source_category_id']?.toString() ?? '');
      final String sourceCatName = (piece['source_category_name'] ?? '').toString().trim();
      final String sourcePieceName = (piece['source_piece_name'] ?? '').toString().trim();
      final bool isFromOtherCategory = sourceCatId != null && sourceCatId > 0;
      final bool isCustom = piece['is_custom'] == true || isFromOtherCategory;
      final bool isTable = piece['is_table'] == true || piece['is_table'] == 1;
      final int baseQty = piece.containsKey('base_qty')
          ? _parseInt(piece['base_qty'])
          : (isCustom ? 0 : 1);

      final requested = deliverQuantities[name] ?? 0;
      final toDeliver = requested.clamp(0, originalQty);
      final left = originalQty - toDeliver;

      if (toDeliver > 0) {
        deliveredComps.add({
          'name': name,
          'qty': toDeliver,
          'base_qty': baseQty,
          if (isTable) 'is_table': true,
          if (isCustom) 'is_custom': true,
          if (isFromOtherCategory) 'source_category_id': sourceCatId,
          if (isFromOtherCategory && sourceCatName.isNotEmpty) 'source_category_name': sourceCatName,
          if (isFromOtherCategory && sourcePieceName.isNotEmpty) 'source_piece_name': sourcePieceName,
        });

        // يخصم من رصيد الصنف الأساسي فقط إذا كانت القطعة تابعة له (أو لم يُحدد صنف آخر مختلف)
        if (!isFromOtherCategory || (primaryCategoryId != null && sourceCatId == primaryCategoryId)) {
          final targetPieceName = (isFromOtherCategory && sourcePieceName.isNotEmpty) ? sourcePieceName : name;
          deductByName[targetPieceName] = (deductByName[targetPieceName] ?? 0) + toDeliver;
        }
        totalDelivered += toDeliver;
      }
      if (left > 0) {
        remainingComps.add({
          'name': name,
          'qty': left,
          'base_qty': baseQty,
          if (isTable) 'is_table': true,
          if (isCustom) 'is_custom': true,
          if (isFromOtherCategory) 'source_category_id': sourceCatId,
          if (isFromOtherCategory && sourceCatName.isNotEmpty) 'source_category_name': sourceCatName,
          if (isFromOtherCategory && sourcePieceName.isNotEmpty) 'source_piece_name': sourcePieceName,
        });
        totalRemaining += left;
      }
    }

    final updatedCategoryComps = <Map<String, dynamic>>[];
    for (final item in rawCategoryComps) {
      if (item is! Map) continue;
      final copy = Map<String, dynamic>.from(item);
      final name = (copy['name'] ?? '').toString().trim();
      final currentQty = _parseInt(copy['qty']);
      final deduct = deductByName[name] ?? 0;
      copy['qty'] = (currentQty - deduct) >= 0 ? (currentQty - deduct) : 0;
      updatedCategoryComps.add(copy);
    }

    int newCategorySets = fallbackCategoryStock;
    final mainCategoryComps = updatedCategoryComps
        .where((c) => c['is_table'] != true && c['is_table'] != 1)
        .toList();
    if (mainCategoryComps.isNotEmpty) {
      newCategorySets = mainCategoryComps.map<int>((c) {
        final q = _parseInt(c['qty']);
        final b = _parseInt(c['base_qty'], fallback: 1);
        return q ~/ (b > 0 ? b : 1);
      }).reduce(math.min);
    } else if (updatedCategoryComps.isNotEmpty) {
      newCategorySets = updatedCategoryComps.map<int>((c) {
        final q = _parseInt(c['qty']);
        final b = _parseInt(c['base_qty'], fallback: 1);
        return q ~/ (b > 0 ? b : 1);
      }).reduce(math.min);
    } else if (totalDelivered > 0) {
      newCategorySets = math.max(0, fallbackCategoryStock - 1);
    }

    final deliveredSummary = summarizeOrder(
      orderComps: deliveredComps,
      rawCategoryComps: rawCategoryComps,
    );
    final remainingSummary = summarizeOrder(
      orderComps: remainingComps,
      rawCategoryComps: rawCategoryComps,
    );

    return DeliveryCalculationResult(
      deliveredComps: deliveredComps,
      remainingComps: remainingComps,
      updatedCategoryComps: updatedCategoryComps,
      newCategorySets: newCategorySets,
      deliveredSets: deliveredSummary.sets,
      deliveredIndividualPieces: deliveredSummary.individualPieces,
      remainingOrderSets: remainingSummary.sets,
      remainingIndividualPieces: remainingSummary.individualPieces,
      totalDeliveredPieces: totalDelivered,
      totalRemainingPieces: totalRemaining,
    );
  }

  /// حساب خصم المخزن للأطقم الأخرى عند وجود قطع فردية مضافة من أطقم مختلفة
  static List<SecondaryCategoryStockUpdate> computeSecondaryCategoryStockUpdates({
    required List<Map<String, dynamic>> deliveredComps,
    required Map<int, Map<String, dynamic>> categoriesById,
    int? primaryCategoryId,
  }) {
    final Map<int, Map<String, int>> deductByCatId = {};

    for (final comp in deliveredComps) {
      final int? srcCatId = comp['source_category_id'] is int
          ? comp['source_category_id'] as int
          : int.tryParse(comp['source_category_id']?.toString() ?? '');
      if (srcCatId == null || srcCatId <= 0) continue;
      if (primaryCategoryId != null && srcCatId == primaryCategoryId) continue;

      final int qty = math.max(0, _parseInt(comp['qty']));
      if (qty <= 0) continue;

      final String rawPieceName = (comp['source_piece_name'] ?? comp['name'] ?? '').toString().trim();
      if (rawPieceName.isEmpty) continue;

      final catDeductMap = deductByCatId.putIfAbsent(srcCatId, () => {});
      catDeductMap[rawPieceName] = (catDeductMap[rawPieceName] ?? 0) + qty;
    }

    final updates = <SecondaryCategoryStockUpdate>[];
    for (final entry in deductByCatId.entries) {
      final catRow = categoriesById[entry.key];
      if (catRow == null) continue;

      final int oldStockSets = _parseInt(catRow['stock_qty']);
      List rawComps = [];
      try {
        final decoded = jsonDecode((catRow['components_json'] ?? '[]').toString());
        if (decoded is List) rawComps = decoded;
      } catch (_) {}

      final updatedComps = <Map<String, dynamic>>[];
      for (final item in rawComps) {
        if (item is! Map) continue;
        final copy = Map<String, dynamic>.from(item);
        final pieceName = (copy['name'] ?? '').toString().trim();
        final curQty = _parseInt(copy['qty']);
        final deduct = entry.value[pieceName] ?? 0;
        copy['qty'] = (curQty - deduct) >= 0 ? (curQty - deduct) : 0;
        updatedComps.add(copy);
      }

      int newStockSets = oldStockSets;
      final mainUpdatedComps = updatedComps
          .where((c) => c['is_table'] != true && c['is_table'] != 1)
          .toList();
      if (mainUpdatedComps.isNotEmpty) {
        newStockSets = mainUpdatedComps.map<int>((c) {
          final q = _parseInt(c['qty']);
          final b = _parseInt(c['base_qty'], fallback: 1);
          return q ~/ (b > 0 ? b : 1);
        }).reduce(math.min);
      } else if (updatedComps.isNotEmpty) {
        newStockSets = updatedComps.map<int>((c) {
          final q = _parseInt(c['qty']);
          final b = _parseInt(c['base_qty'], fallback: 1);
          return q ~/ (b > 0 ? b : 1);
        }).reduce(math.min);
      }

      final deductedPieces = entry.value.entries
          .map((e) => {'name': e.key, 'qty': e.value})
          .toList();

      updates.add(SecondaryCategoryStockUpdate(
        categoryId: entry.key,
        categoryName: (catRow['name'] ?? '').toString(),
        oldStockSets: oldStockSets,
        newStockSets: newStockSets,
        updatedComps: updatedComps,
        deductedPieces: deductedPieces,
      ));
    }

    return updates;
  }

  /// التحقق مما إذا كان رصيد المخزن يسمح بتسليم الكميات المطلوبة (للطلب كامل أو لتسليم جزئي)
  static StockAvailabilityResult checkStockAvailability({
    required List<Map<String, dynamic>> orderPieces,
    required Map<String, int> deliverQuantities,
    required List<dynamic> rawCategoryComps,
    required Map<int, Map<String, dynamic>> categoriesById,
    int fallbackCategoryStock = 0,
    int? primaryCategoryId,
    String? primaryCategoryName,
    int fallbackOrderSets = 1,
  }) {
    final shortages = <StockShortageItem>[];

    if (orderPieces.isEmpty) {
      if (rawCategoryComps.isEmpty) {
        final reqSets = fallbackOrderSets > 0 ? fallbackOrderSets : 1;
        final availSets = math.max(0, fallbackCategoryStock);
        if (availSets < reqSets) {
          shortages.add(StockShortageItem(
            pieceName: 'طقم كامل',
            categoryName: primaryCategoryName,
            requiredQty: reqSets,
            availableQty: availSets,
          ));
        }
      }
      return StockAvailabilityResult(
        isSufficient: shortages.isEmpty,
        shortages: shortages,
      );
    }

    final primaryAvailableByName = <String, int>{};
    for (final item in rawCategoryComps) {
      if (item is! Map) continue;
      final name = (item['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      primaryAvailableByName[name] = math.max(0, _parseInt(item['qty']));
    }

    final primaryRequiredByName = <String, int>{};
    final secondaryRequiredByCatId = <int, Map<String, int>>{};

    for (final piece in orderPieces) {
      final name = (piece['name'] ?? '').toString().trim();
      final originalQty = _parseInt(piece['qty']);
      if (name.isEmpty || originalQty <= 0) continue;

      final requested = deliverQuantities[name] ?? 0;
      final toDeliver = requested.clamp(0, originalQty);
      if (toDeliver <= 0) continue;

      final int? sourceCatId = piece['source_category_id'] is int
          ? piece['source_category_id'] as int
          : int.tryParse(piece['source_category_id']?.toString() ?? '');
      final String sourcePieceName = (piece['source_piece_name'] ?? '').toString().trim();
      final bool isFromOtherCategory = sourceCatId != null && sourceCatId > 0;
      final bool isCustom = piece['is_custom'] == true || isFromOtherCategory;

      if (!isFromOtherCategory || (primaryCategoryId != null && sourceCatId == primaryCategoryId)) {
        final targetPieceName =
            (isFromOtherCategory && sourcePieceName.isNotEmpty) ? sourcePieceName : name;
        // القطعة المخصصة الحرة غير المسجلة في مكونات المخزن لا تمنع التسليم
        if (isCustom && !isFromOtherCategory && !primaryAvailableByName.containsKey(targetPieceName)) {
          continue;
        }
        primaryRequiredByName[targetPieceName] =
            (primaryRequiredByName[targetPieceName] ?? 0) + toDeliver;
      } else {
        final targetPieceName = sourcePieceName.isNotEmpty ? sourcePieceName : name;
        final secMap = secondaryRequiredByCatId.putIfAbsent(sourceCatId, () => {});
        secMap[targetPieceName] = (secMap[targetPieceName] ?? 0) + toDeliver;
      }
    }

    if (rawCategoryComps.isNotEmpty) {
      for (final entry in primaryRequiredByName.entries) {
        final avail = primaryAvailableByName[entry.key] ?? 0;
        if (entry.value > avail) {
          shortages.add(StockShortageItem(
            pieceName: entry.key,
            categoryName: primaryCategoryName,
            requiredQty: entry.value,
            availableQty: avail,
          ));
        }
      }
    } else if (primaryRequiredByName.isNotEmpty) {
      final reqSets = fallbackOrderSets > 0 ? fallbackOrderSets : 1;
      final availSets = math.max(0, fallbackCategoryStock);
      if (availSets < reqSets) {
        shortages.add(StockShortageItem(
          pieceName: 'طقم كامل',
          categoryName: primaryCategoryName,
          requiredQty: reqSets,
          availableQty: availSets,
        ));
      }
    }

    for (final catEntry in secondaryRequiredByCatId.entries) {
      final secCat = categoriesById[catEntry.key];
      final secCatName = (secCat?['name'] ?? '').toString().trim();
      final secAvailableByName = <String, int>{};
      if (secCat != null) {
        try {
          final decoded = jsonDecode((secCat['components_json'] ?? '[]').toString());
          if (decoded is List) {
            for (final item in decoded) {
              if (item is! Map) continue;
              final pName = (item['name'] ?? '').toString().trim();
              if (pName.isEmpty) continue;
              secAvailableByName[pName] = math.max(0, _parseInt(item['qty']));
            }
          }
        } catch (_) {}
      }
      for (final pieceEntry in catEntry.value.entries) {
        final avail = secAvailableByName[pieceEntry.key] ?? 0;
        if (pieceEntry.value > avail) {
          shortages.add(StockShortageItem(
            pieceName: pieceEntry.key,
            categoryName: secCatName.isNotEmpty ? secCatName : null,
            requiredQty: pieceEntry.value,
            availableQty: avail,
          ));
        }
      }
    }

    return StockAvailabilityResult(
      isSufficient: shortages.isEmpty,
      shortages: shortages,
    );
  }

  /// فحص سريع لمدى توفر رصيد المخزن لتسليم الطلب بالكامل (يُستخدم لعلامة التحذير على الكارت)
  static StockAvailabilityResult checkOrderStockAvailability({
    required Map<String, dynamic> order,
    required Map<int, Map<String, dynamic>> categoriesById,
  }) {
    final int? primaryCatId = order['category_id'] is int
        ? order['category_id'] as int
        : int.tryParse(order['category_id']?.toString() ?? '');
    final primaryCat = primaryCatId != null ? categoriesById[primaryCatId] : null;
    final int oldCatStock = _parseInt(primaryCat?['stock_qty']);

    List<dynamic> rawCatComps = const [];
    if (primaryCat != null) {
      try {
        final decoded = jsonDecode((primaryCat['components_json'] ?? '[]').toString());
        if (decoded is List) rawCatComps = decoded;
      } catch (_) {}
    }

    List<dynamic> rawOrderComps = const [];
    try {
      final decoded = jsonDecode((order['selected_components_json'] ?? '[]').toString());
      if (decoded is List) rawOrderComps = decoded;
    } catch (_) {}

    final int orderSets = _parseInt(order['sets_count'], fallback: 1);
    final orderPieces = extractOrderPieces(
      rawOrderComps,
      rawCatComps,
      setsCount: orderSets,
    );
    final deliverAll = <String, int>{
      for (final p in orderPieces) (p['name'] as String): (p['qty'] as int),
    };

    return checkStockAvailability(
      orderPieces: orderPieces,
      deliverQuantities: deliverAll,
      rawCategoryComps: rawCatComps,
      categoriesById: categoriesById,
      fallbackCategoryStock: oldCatStock,
      primaryCategoryId: primaryCatId,
      primaryCategoryName:
          (order['category_name'] ?? primaryCat?['name'] ?? '').toString().trim(),
      fallbackOrderSets: orderSets,
    );
  }

  /// التحقق مما إذا كان هناك قطعة واحدة على الأقل من الطلب متوفرة بالمخزن (لإتاحة التسليم الجزئي)
  static bool hasAnyAvailablePiece({
    required List<Map<String, dynamic>> orderPieces,
    required List<dynamic> rawCategoryComps,
    required Map<int, Map<String, dynamic>> categoriesById,
    int fallbackCategoryStock = 0,
    int? primaryCategoryId,
  }) {
    if (orderPieces.isEmpty) return fallbackCategoryStock > 0;

    final primaryAvailableByName = <String, int>{};
    for (final item in rawCategoryComps) {
      if (item is! Map) continue;
      final name = (item['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      primaryAvailableByName[name] = math.max(0, _parseInt(item['qty']));
    }

    for (final piece in orderPieces) {
      final name = (piece['name'] ?? '').toString().trim();
      final originalQty = _parseInt(piece['qty']);
      if (name.isEmpty || originalQty <= 0) continue;

      final int? sourceCatId = piece['source_category_id'] is int
          ? piece['source_category_id'] as int
          : int.tryParse(piece['source_category_id']?.toString() ?? '');
      final String sourcePieceName = (piece['source_piece_name'] ?? '').toString().trim();
      final bool isFromOtherCategory = sourceCatId != null && sourceCatId > 0;
      final bool isCustom = piece['is_custom'] == true || isFromOtherCategory;

      if (!isFromOtherCategory || (primaryCategoryId != null && sourceCatId == primaryCategoryId)) {
        final targetPieceName =
            (isFromOtherCategory && sourcePieceName.isNotEmpty) ? sourcePieceName : name;
        if (isCustom && !isFromOtherCategory && !primaryAvailableByName.containsKey(targetPieceName)) {
          return true;
        }
        if (rawCategoryComps.isNotEmpty) {
          if ((primaryAvailableByName[targetPieceName] ?? 0) > 0) return true;
        } else if (fallbackCategoryStock > 0) {
          return true;
        }
      } else {
        final secCat = categoriesById[sourceCatId];
        if (secCat == null) continue;
        final targetPieceName = sourcePieceName.isNotEmpty ? sourcePieceName : name;
        try {
          final decoded = jsonDecode((secCat['components_json'] ?? '[]').toString());
          if (decoded is List) {
            for (final item in decoded) {
              if (item is! Map) continue;
              if ((item['name'] ?? '').toString().trim() == targetPieceName &&
                  _parseInt(item['qty']) > 0) {
                return true;
              }
            }
          }
        } catch (_) {}
      }
    }

    return false;
  }
}
