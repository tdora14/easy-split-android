import 'package:uuid/uuid.dart';
import '../models/models.dart';

class SplitValidationException implements Exception {
  const SplitValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

class SplitCalculationResult {
  const SplitCalculationResult({
    required this.splits,
    required this.remainderMinor,
  });

  final List<ExpenseSplit> splits;
  /// Number of minor units distributed via the deterministic remainder rule.
  final int remainderMinor;
}

/// Authoritative minor-unit split engine (SRS FR-04, §7.2, §7.3, TC-03, TC-04).
class SplitCalculator {
  static const _uuid = Uuid();

  /// Computes and validates splits in integer minor units.
  /// Throws [SplitValidationException] when inputs are invalid.
  static SplitCalculationResult calculate({
    required String expenseId,
    required int totalAmountMinor,
    required SplitType splitType,
    required List<String> participantIds,
    Map<String, int>? exactMinorByUser,
    Map<String, double>? percentageByUser,
    Map<String, double>? sharesByUser,
  }) {
    if (totalAmountMinor <= 0) {
      throw const SplitValidationException(
        'Expense amount must be greater than zero.',
      );
    }
    final uniqueParticipants = participantIds.toSet().toList()..sort();
    if (uniqueParticipants.isEmpty) {
      throw const SplitValidationException(
        'Select at least one participant to split the expense.',
      );
    }

    switch (splitType) {
      case SplitType.equal:
        return _equalSplit(
          expenseId: expenseId,
          totalAmountMinor: totalAmountMinor,
          sortedParticipants: uniqueParticipants,
        );
      case SplitType.exact:
        return _exactSplit(
          expenseId: expenseId,
          totalAmountMinor: totalAmountMinor,
          sortedParticipants: uniqueParticipants,
          exactMinorByUser: exactMinorByUser ?? const {},
        );
      case SplitType.percentage:
        return _percentageSplit(
          expenseId: expenseId,
          totalAmountMinor: totalAmountMinor,
          sortedParticipants: uniqueParticipants,
          percentageByUser: percentageByUser ?? const {},
        );
      case SplitType.shares:
        return _sharesSplit(
          expenseId: expenseId,
          totalAmountMinor: totalAmountMinor,
          sortedParticipants: uniqueParticipants,
          sharesByUser: sharesByUser ?? const {},
        );
    }
  }

  /// SRS §7.2: Integer division with remainder distributed one minor unit at a
  /// time in deterministic sorted participant ID order.
  static SplitCalculationResult _equalSplit({
    required String expenseId,
    required int totalAmountMinor,
    required List<String> sortedParticipants,
  }) {
    final count = sortedParticipants.length;
    final baseShare = totalAmountMinor ~/ count;
    final remainder = totalAmountMinor % count;

    final splits = <ExpenseSplit>[];
    for (var i = 0; i < count; i++) {
      final share = baseShare + (i < remainder ? 1 : 0);
      splits.add(
        ExpenseSplit(
          splitId: _uuid.v4(),
          expenseId: expenseId,
          userId: sortedParticipants[i],
          shareAmountMinor: share,
        ),
      );
    }
    return SplitCalculationResult(splits: splits, remainderMinor: remainder);
  }

  /// SRS §7.3 & TC-04: Reject unless shares sum exactly to totalAmountMinor.
  static SplitCalculationResult _exactSplit({
    required String expenseId,
    required int totalAmountMinor,
    required List<String> sortedParticipants,
    required Map<String, int> exactMinorByUser,
  }) {
    var sum = 0;
    final splits = <ExpenseSplit>[];
    for (final uid in sortedParticipants) {
      final share = exactMinorByUser[uid] ?? 0;
      if (share < 0) {
        throw const SplitValidationException(
          'Exact split shares cannot be negative.',
        );
      }
      sum += share;
      splits.add(
        ExpenseSplit(
          splitId: _uuid.v4(),
          expenseId: expenseId,
          userId: uid,
          shareAmountMinor: share,
        ),
      );
    }
    if (sum != totalAmountMinor) {
      final diff = totalAmountMinor - sum;
      final dir = diff > 0 ? 'under-allocated' : 'over-allocated';
      throw SplitValidationException(
        'Exact split shares must sum to the expense total ($dir by ${diff.abs()} minor units).',
      );
    }
    return SplitCalculationResult(splits: splits, remainderMinor: 0);
  }

  /// SRS §7.3: Percentages must sum to 100.00% (10,000 basis points).
  /// Remainder minor units are distributed deterministically.
  static SplitCalculationResult _percentageSplit({
    required String expenseId,
    required int totalAmountMinor,
    required List<String> sortedParticipants,
    required Map<String, double> percentageByUser,
  }) {
    const totalBps = 10000;
    final bpsMap = <String, int>{};
    var sumBps = 0;

    for (final uid in sortedParticipants) {
      final pct = percentageByUser[uid] ?? 0.0;
      if (pct < 0 || pct > 100) {
        throw const SplitValidationException(
          'Each percentage must be between 0% and 100%.',
        );
      }
      final bps = (pct * 100).round();
      bpsMap[uid] = bps;
      sumBps += bps;
    }

    if (sumBps != totalBps) {
      final sumPct = (sumBps / 100.0).toStringAsFixed(2);
      throw SplitValidationException(
        'Percentages must add up to exactly 100.00% (currently $sumPct%).',
      );
    }

    return _proportionalDistribute(
      expenseId: expenseId,
      totalAmountMinor: totalAmountMinor,
      sortedParticipants: sortedParticipants,
      weightsScaled: bpsMap,
      totalWeightScaled: totalBps,
      percentageByUser: percentageByUser,
    );
  }

  /// SRS §7.3: Share-based proportional split with deterministic remainder rule.
  static SplitCalculationResult _sharesSplit({
    required String expenseId,
    required int totalAmountMinor,
    required List<String> sortedParticipants,
    required Map<String, double> sharesByUser,
  }) {
    final weightScaled = <String, int>{};
    var totalWeightScaled = 0;

    for (final uid in sortedParticipants) {
      final weight = sharesByUser[uid] ?? 0.0;
      if (weight < 0) {
        throw const SplitValidationException(
          'Share weights cannot be negative.',
        );
      }
      final scaled = (weight * 1000).round();
      weightScaled[uid] = scaled;
      totalWeightScaled += scaled;
    }

    if (totalWeightScaled <= 0) {
      throw const SplitValidationException(
        'Total share weight must be greater than zero.',
      );
    }

    return _proportionalDistribute(
      expenseId: expenseId,
      totalAmountMinor: totalAmountMinor,
      sortedParticipants: sortedParticipants,
      weightsScaled: weightScaled,
      totalWeightScaled: totalWeightScaled,
      sharesByUser: sharesByUser,
    );
  }

  static SplitCalculationResult _proportionalDistribute({
    required String expenseId,
    required int totalAmountMinor,
    required List<String> sortedParticipants,
    required Map<String, int> weightsScaled,
    required int totalWeightScaled,
    Map<String, double>? percentageByUser,
    Map<String, double>? sharesByUser,
  }) {
    final baseMap = <String, int>{};
    final remNumeratorMap = <String, int>{};
    var allocated = 0;

    for (final uid in sortedParticipants) {
      final w = weightsScaled[uid] ?? 0;
      final numerator = totalAmountMinor * w;
      final floorShare = numerator ~/ totalWeightScaled;
      final remNumerator = numerator % totalWeightScaled;
      baseMap[uid] = floorShare;
      remNumeratorMap[uid] = remNumerator;
      allocated += floorShare;
    }

    final remainder = totalAmountMinor - allocated;
    // Distribute remaining minor units to largest fractional remainder,
    // breaking ties deterministically by sorted participant ID.
    final ranked = List<String>.from(sortedParticipants)
      ..sort((a, b) {
        final cmp = remNumeratorMap[b]!.compareTo(remNumeratorMap[a]!);
        if (cmp != 0) return cmp;
        return a.compareTo(b);
      });

    for (var i = 0; i < remainder; i++) {
      final uid = ranked[i];
      baseMap[uid] = baseMap[uid]! + 1;
    }

    final splits = sortedParticipants
        .map(
          (uid) => ExpenseSplit(
            splitId: _uuid.v4(),
            expenseId: expenseId,
            userId: uid,
            shareAmountMinor: baseMap[uid]!,
            percentage: percentageByUser?[uid],
            shares: sharesByUser?[uid],
          ),
        )
        .toList();

    return SplitCalculationResult(splits: splits, remainderMinor: remainder);
  }

  /// Validates an existing list of splits matches [totalAmountMinor] exactly.
  static void validateSplitsTotal(
    int totalAmountMinor,
    List<ExpenseSplit> splits,
  ) {
    if (totalAmountMinor <= 0) {
      throw const SplitValidationException('Total amount must be positive.');
    }
    if (splits.isEmpty) {
      throw const SplitValidationException(
        'Expense must have at least one split.',
      );
    }
    var sum = 0;
    for (final s in splits) {
      if (s.shareAmountMinor < 0) {
        throw const SplitValidationException('Split amount cannot be negative.');
      }
      sum += s.shareAmountMinor;
    }
    if (sum != totalAmountMinor) {
      throw SplitValidationException(
        'Split total ($sum) does not match expense total ($totalAmountMinor).',
      );
    }
  }
}
