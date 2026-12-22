// FACULTY EXPLANATION:
// "I compare what each member funded with their share of approved costs to find who owes
// whom."
import 'package:sqflite/sqflite.dart';
import 'dart:math';
import '../personal/ledger.dart';

// ─── Split helpers ────────────────────────────────────────────────────────────

// Recover the participant order used when the expense was saved.
/// Parse participant ids from the stored comma-separated string.
List<int> parseParticipants(String s) =>
    s.isEmpty ? [] : s.split(',').map(int.parse).toList();

// Recover numeric allocations in the same order as the participant IDs.
/// Parse split_data: list of raw integers (paise for Fixed, percent*100 for Percent).
List<int> parseSplitData(String s) =>
    s.isEmpty ? [] : s.split(',').map(int.parse).toList();

// Return each member’s share in paise. For an equal split of 101 paise, two students owe
// 51 and 50.
/// Compute per-participant paise shares for a single expense.
/// Returns a map from member id → paise owed.
Map<int, int> computeShares(
    int amount, String splitType, String splitData, List<int> participants) {
  if (amount <= 0 ||
      participants.isEmpty ||
      participants.toSet().length != participants.length) {
    throw const FormatException(
        'Choose distinct participants and a positive amount.');
  }
  final n = participants.length;
  switch (splitType) {
    case 'Equal':
      final base = amount ~/ n;
      final remainder = amount % n;
      return {
        for (var i = 0; i < n; i++)
          participants[i]: base + (i < remainder ? 1 : 0)
      };
    case 'Fixed':
      final parts = parseSplitData(splitData);
      if (parts.length != n) {
        throw const FormatException('Enter one share per participant.');
      }
      final error = validateFixed(amount, parts);
      if (error != null) throw FormatException(error);
      return {for (var i = 0; i < n; i++) participants[i]: parts[i]};
    case 'Percent':
      final pcts = parseSplitData(splitData);
      if (pcts.length != n) {
        throw const FormatException('Enter one share per participant.');
      }
      final error = validatePercent(pcts);
      if (error != null) throw FormatException(error);
      final shares = pcts
          .map((p) => (amount ~/ 10000) * p + (amount % 10000) * p ~/ 10000)
          .toList();
      final used = shares.fold(0, (a, b) => a + b);
      var rem = amount - used;
      // Distribute remainder to indices with largest fractional parts.
      final fracs = List.generate(n, (i) => (amount % 10000) * pcts[i] % 10000);
      final order = List.generate(n, (i) => i)
        ..sort((a, b) => fracs[a] == fracs[b]
            ? a.compareTo(b)
            : fracs[b].compareTo(fracs[a]));
      for (var i = 0; i < rem; i++) {
        shares[order[i]]++;
      }
      return {for (var i = 0; i < n; i++) participants[i]: shares[i]};
    default:
      throw const FormatException('Unknown split type.');
  }
}

// Check a saved allocation and return an explanation if it cannot be used.
String? allocationError(RowData expense) {
  try {
    computeShares(
        expense['amount'] as int,
        expense['split_type'] as String,
        expense['split_data'] as String,
        parseParticipants(expense['participants'] as String));
    return null;
  } on FormatException catch (error) {
    return error.message;
  }
}

// Check that the entered fixed amounts account for the full bill.
/// Validate a Fixed split: values must sum to amount.
String? validateFixed(int amount, List<int> values) {
  if (values.isEmpty) return 'Enter split amounts.';
  if (values.any((v) => v <= 0)) return 'Each share must be positive.';
  final total = values.fold(0, (a, b) => a + b);
  if (total != amount) {
    return 'Shares sum to ${_fmt(total)}, expected ${_fmt(amount)}.';
  }
  return null;
}

// Check shares in hundredths of a percent. A complete split totals 10,000 units.
/// Validate a Percent split: values (percent*100) must sum to 10000.
String? validatePercent(List<int> values) {
  if (values.isEmpty) return 'Enter percentages.';
  if (values.any((v) => v <= 0)) return 'Each percentage must be positive.';
  final total = values.fold(0, (a, b) => a + b);
  if (total != 10000) {
    return 'Percentages sum to ${total / 100}%, must equal 100%.';
  }
  return null;
}

// Format the transfer amount for settlement messages.
String _fmt(int paise) =>
    '₹${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';

// ─── Balance calculation ───────────────────────────────────────────────────────

// Group one member’s contributions, out-of-pocket payments, shares and transfers.
class MemberBalance {
  const MemberBalance({
    required this.id,
    required this.name,
    required this.active,
    required this.contributed,
    required this.paidPersonal,
    required this.fairShare,
    required this.settled,
  });

  final int id;
  final String name;
  final bool active;

  /// Total contributions to pool.
  final int contributed;

  /// Total amount paid personally (approved Personal expenses).
  final int paidPersonal;

  /// Member's total fair share of ALL approved expenses.
  final int fairShare;

  /// Settlements already recorded (net: paid - received).
  final int settled;

  // Before transfers, a positive amount means the member funded more than their share.
  /// Net balance before settlements:
  ///   contributed + paidPersonal - fairShare
  int get rawBalance => contributed + paidPersonal - fairShare;

  // Outgoing payments reduce debt and incoming payments reduce the amount still owed to
  // us.
  /// Net balance after recorded settlements.
  int get netBalance => rawBalance + settled;
}

// Collect balances, available pool cash, proposed transfers and history for one trip.
/// Full settlement state for a trip.
class SettlementState {
  const SettlementState({
    required this.balances,
    required this.suggestions,
    required this.records,
    required this.poolBalance,
  });

  final List<MemberBalance> balances;

  /// Suggested transfers to settle remaining debts.
  final List<SettlementSuggestion> suggestions;

  /// Already-recorded settlements.
  final List<RowData> records;

  /// Remaining pool funds (contributions − approved pool expenses).
  /// After recorded pool refunds.
  final int poolBalance;
}

// Describe a possible transfer without changing the ledger.
class SettlementSuggestion {
  const SettlementSuggestion(
      {required this.fromId,
      required this.fromName,
      required this.toId,
      required this.toName,
      required this.amount});
  final int fromId;
  final String fromName;
  final int toId;
  final String toName;
  final int amount;
}

// ─── Database layer ────────────────────────────────────────────────────────────

// This service calculates and records local settlements in SQLite.
class SettlementBook {
  SettlementBook(this.db);
  final Database db;

  // ── Read ──────────────────────────────────────────────────────────────────

  // Open a consistent read for the requested trip.
  Future<SettlementState> read(int tripId) =>
      db.transaction((tx) => readInTransaction(tx, tripId));

  // Use the caller’s transaction so balances and reports see the same approved expenses
  // and payments.
  Future<SettlementState> readInTransaction(Transaction tx, int tripId) async {
    // All members (including removed — preserved for history).
    final members = await tx.rawQuery(
        'SELECT id, name, active FROM members WHERE trip=? ORDER BY id',
        [tripId]);

    // Contributions per member.
    final contribs = await tx.rawQuery(
        'SELECT member, SUM(amount) AS total FROM contributions WHERE trip=? GROUP BY member',
        [tripId]);
    final Map<int, int> contributed = {
      for (final r in contribs) r['member'] as int: r['total'] as int
    };

    // Approved expenses with split info.
    final expenses = await tx.rawQuery(
        "SELECT id, payer, amount, source, participants, split_type, split_data "
        "FROM trip_expenses WHERE trip=? AND status='Approved'",
        [tripId]);

    // Build per-member: paidPersonal, fairShare.
    final Map<int, int> paidPersonal = {};
    final Map<int, int> fairShare = {};

    for (final e in expenses) {
      final payer = e['payer'] as int;
      final amount = e['amount'] as int;
      final source = e['source'] as String;
      final Map<int, int> shares;
      try {
        shares = computeShares(
            amount,
            e['split_type'] as String,
            e['split_data'] as String,
            parseParticipants(e['participants'] as String));
      } on FormatException catch (error) {
        throw FormatException(
            "Expense #${e['id']}: ${error.message} Open Trip details and use Correct split.");
      }

      // Track personal payments (pool expenses are funded collectively).
      if (source == 'Personal') {
        paidPersonal[payer] = (paidPersonal[payer] ?? 0) + amount;
      }

      // Fair share accumulation for each participant.
      for (final entry in shares.entries) {
        fairShare[entry.key] = (fairShare[entry.key] ?? 0) + entry.value;
      }
    }

    // Pool balance (informational).
    final totalContrib = contributed.values.fold(0, (a, b) => a + b);
    final totalPoolSpent = expenses
        .where((e) => e['source'] == 'Pool')
        .fold(0, (a, e) => a + (e['amount'] as int));
    var poolBalance = totalContrib - totalPoolSpent;

    // Outgoing transfers reduce debt. Incoming transfers reduce claims.
    final settleRows = await tx.rawQuery(
        'SELECT s.*, COALESCE(p.name, \'Shared pool\') AS payer_name, e.name AS payee_name '
        'FROM settlements s '
        'LEFT JOIN members p ON p.id=s.payer '
        'JOIN members e ON e.id=s.payee '
        'WHERE s.trip=? ORDER BY s.id DESC',
        [tripId]);

    final Map<int, int> netSettled = {};
    for (final r in settleRows) {
      final payer = r['payer'] as int?;
      final payee = r['payee'] as int;
      final amount = r['amount'] as int;
      if (payer == null) {
        poolBalance -= amount;
      } else {
        netSettled[payer] = (netSettled[payer] ?? 0) + amount;
      }
      netSettled[payee] = (netSettled[payee] ?? 0) - amount;
    }

    // Assemble balances.
    final balances = members.map((m) {
      final id = m['id'] as int;
      return MemberBalance(
        id: id,
        name: m['name'] as String,
        active: m['active'] == 1,
        contributed: contributed[id] ?? 0,
        paidPersonal: paidPersonal[id] ?? 0,
        fairShare: fairShare[id] ?? 0,
        settled: netSettled[id] ?? 0,
      );
    }).toList();

    // Suggest transfers on remaining net balances.
    if (poolBalance < 0 ||
        balances.fold<int>(0, (sum, b) => sum + b.netBalance) != poolBalance) {
      throw const FormatException(
          'Trip records do not reconcile. Review expense allocations.');
    }
    final suggestions = _suggest(balances, poolBalance);

    return SettlementState(
      balances: balances,
      suggestions: suggestions,
      records: settleRows,
      poolBalance: poolBalance,
    );
  }

  // ── Write ─────────────────────────────────────────────────────────────────

  // Check the request key and current balances before writing a payment and its activity
  // entry.
  /// Record a settlement payment from [payer] to [payee] for [amount] paise.
  Future<void> settle(
          int tripId, int payer, int payee, int amount, int day, String notes,
          {String? requestKey}) =>
      db.transaction((tx) async {
        // Validate members belong to this trip.
        if (requestKey != null) {
          final prior = await tx.query('settlements',
              where: 'request_key=?', whereArgs: [requestKey]);
          if (prior.isNotEmpty) {
            final r = prior.single;
            if (r['trip'] == tripId &&
                (r['payer'] ?? 0) == payer &&
                r['payee'] == payee &&
                r['amount'] == amount &&
                r['day'] == day &&
                r['notes'] == notes) {
              return;
            }
            throw const FormatException(
                'This payment reference has already been used.');
          }
        }
        if (payer != 0) await _member(tx, tripId, payer);
        await _member(tx, tripId, payee);

        if (payer == payee) {
          throw const FormatException('Payer and payee must be different.');
        }
        if (amount <= 0) {
          throw const FormatException('Enter a positive settlement amount.');
        }

        // Overpayment guard: payer must owe at least [amount] in net.
        final snapshot = await readInTransaction(tx, tripId);
        final state = {
          0: -snapshot.poolBalance,
          for (final b in snapshot.balances) b.id: b.netBalance
        };
        final payerBal = state[payer] ?? 0;
        final payeeBal = state[payee] ?? 0;

        if (payerBal >= 0) {
          throw const FormatException('This member does not owe anything net.');
        }
        if (payeeBal <= 0) {
          throw const FormatException('This member is not owed anything net.');
        }
        final maxAmount =
            [(-payerBal), payeeBal].reduce((a, b) => a < b ? a : b);
        if (amount > maxAmount) {
          throw FormatException(
              'Maximum settlement amount is ${_fmt(maxAmount)} to prevent overpayment.');
        }

        await tx.insert('settlements', {
          'trip': tripId,
          'payer': payer == 0 ? null : payer,
          'request_key': requestKey ?? newPaymentKey(),
          'payee': payee,
          'amount': amount,
          'day': day,
          'notes': notes,
        });

        // Log to trip activity.
        final actor = await tx.rawQuery(
            'SELECT m.name FROM trips t JOIN members m ON m.id=t.actor WHERE t.id=?',
            [tripId]);
        final payerName = payer == 0
            ? 'Shared pool'
            : (await tx.query('members', where: 'id=?', whereArgs: [payer]))
                .single['name'] as String;
        final payeeName =
            (await tx.query('members', where: 'id=?', whereArgs: [payee]))
                .single['name'] as String;
        await tx.insert('trip_events', {
          'trip': tripId,
          'time': DateTime.now().millisecondsSinceEpoch,
          'actor': actor.isNotEmpty ? actor.single['name'] : 'System',
          'kind': 'Settlement',
          'action': 'Settlement recorded',
          'details': '$payerName → $payeeName · ${_fmt(amount)}\n$notes',
        });
      });

  // Allow the treasurer to correct eligible allocations and preserve the change in
  // history.
  /// Correct pending allocations or repair an invalid legacy allocation.
  Future<void> updateSplit(
          int tripId, int expenseId, String splitType, String splitData) =>
      db.transaction((tx) async {
        final rows = await tx.query('trip_expenses',
            where: 'id=? AND trip=?', whereArgs: [expenseId, tripId]);
        if (rows.isEmpty) throw const FormatException('Expense not found.');
        final e = rows.single;
        final trip =
            (await tx.query('trips', where: 'id=?', whereArgs: [tripId]))
                .single;
        if (trip['actor'] != trip['treasurer'] ||
            e['status'] == 'Rejected' ||
            (e['status'] == 'Approved' && allocationError(e) == null)) {
          throw const FormatException(
              'Only the local treasurer can correct a pending or invalid allocation.');
        }
        computeShares(e['amount'] as int, splitType, splitData,
            parseParticipants(e['participants'] as String));
        final actor = await tx.rawQuery(
            'SELECT m.name FROM trips t JOIN members m ON m.id=t.actor WHERE t.id=?',
            [tripId]);
        await tx.insert('trip_events', {
          'trip': tripId,
          'time': DateTime.now().millisecondsSinceEpoch,
          'actor': actor.single['name'],
          'kind': 'Expenses',
          'action': 'Split corrected',
          'details':
              "Expense #$expenseId: ${e['split_type']} ${e['split_data']} → $splitType $splitData"
        });
        await tx.update(
            'trip_expenses', {'split_type': splitType, 'split_data': splitData},
            where: 'id=?', whereArgs: [expenseId]);
      });

  // ── Private helpers ────────────────────────────────────────────────────────

  // Look up the member within this trip before recording a transfer.
  Future<RowData> _member(Transaction tx, int trip, int id) async {
    final rows = await tx
        .query('members', where: 'trip=? AND id=?', whereArgs: [trip, id]);
    if (rows.isEmpty) throw const FormatException('Member not found in trip.');
    return rows.single;
  }

  // Match debtors with creditors, including unused pool cash. Each transfer covers the
  // smaller remaining amount.
  static List<SettlementSuggestion> _suggest(
      List<MemberBalance> balances, int poolBalance) {
    // Work on remaining net balances.
    final debtors = <_Bal>[
      if (poolBalance > 0) _Bal(0, 'Shared pool', poolBalance)
    ];
    final creditors = <_Bal>[];

    for (final b in balances) {
      final net = b.netBalance;
      if (net < 0) {
        debtors.add(_Bal(b.id, b.name, -net));
      } else if (net > 0) {
        creditors.add(_Bal(b.id, b.name, net));
      }
    }

    // Sort descending by amount (greedy).
    debtors.sort((a, b) => a.amount == b.amount
        ? a.id.compareTo(b.id)
        : b.amount.compareTo(a.amount));
    creditors.sort((a, b) => a.amount == b.amount
        ? a.id.compareTo(b.id)
        : b.amount.compareTo(a.amount));

    final suggestions = <SettlementSuggestion>[];
    var di = 0, ci = 0;

    while (di < debtors.length && ci < creditors.length) {
      final d = debtors[di];
      final c = creditors[ci];
      final transfer = d.amount < c.amount ? d.amount : c.amount;

      suggestions.add(SettlementSuggestion(
        fromId: d.id,
        fromName: d.name,
        toId: c.id,
        toName: c.name,
        amount: transfer,
      ));

      d.amount -= transfer;
      c.amount -= transfer;

      if (d.amount == 0) di++;
      if (c.amount == 0) ci++;
    }

    return suggestions;
  }
}

// Track a temporary remaining amount while building suggestions.
class _Bal {
  _Bal(this.id, this.name, this.amount);
  final int id;
  final String name;
  int amount;
}

// Generate a request key so retrying one payment can be recognized.
String newPaymentKey() {
  final random = Random.secure();
  return List.generate(
      16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}
