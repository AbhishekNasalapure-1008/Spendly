// FACULTY EXPLANATION:
// "I save each local trip action and its history together so the records agree."
import 'settlement_book.dart';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';
import '../../core/store.dart';

import '../personal/ledger.dart';

// Combine the trip and treasurer with totals for contributions, spending and refunds.
const tripSummary = """SELECT t.*,m.name AS keeper,
(SELECT COUNT(*) FROM members WHERE trip=t.id AND active=1) AS people,
COALESCE((SELECT SUM(amount) FROM contributions WHERE trip=t.id),0) AS collected,
COALESCE((SELECT SUM(amount) FROM settlements WHERE trip=t.id AND payer IS NULL),0) AS refunded,
COALESCE((SELECT SUM(amount) FROM trip_expenses WHERE trip=t.id AND status='Approved'),0) AS spent,
COALESCE((SELECT SUM(amount) FROM trip_expenses WHERE trip=t.id AND status='Approved' AND source='Pool'),0) AS pooled,
(SELECT COUNT(*) FROM trip_expenses WHERE trip=t.id AND status='Pending') AS pending
FROM trips t JOIN members m ON m.id=t.treasurer""";
// Calculate available cash by subtracting approved pool purchases and refunds from
// contributions.
int balance(RowData t) =>
    (t['collected'] as int) - (t['pooled'] as int) - (t['refunded'] as int);
typedef TripData = ({
  RowData trip,
  List<RowData> members,
  List<RowData> contributions,
  List<RowData> expenses,
  List<RowData> events
});
// Increment this revision after a write so watched trip queries reload.
final tripRevision = StateProvider<int>((ref) => 0);
// Fetch summaries for the Groups tab whenever the trip revision changes.
final tripList = FutureProvider((ref) async {
  ref.watch(tripRevision);
  return (await ref.watch(databaseProvider.future))
      .rawQuery('$tripSummary ORDER BY t.start DESC,t.id DESC');
});
// Load one local trip and its related records using the selected ID.
final tripData =
    FutureProvider.autoDispose.family<TripData, int>((ref, id) async {
  ref.watch(tripRevision);
  return TripBook(await ref.watch(databaseProvider.future)).read(id);
});

// TripBook coordinates local SQLite writes and checks the selected local actor.
class TripBook {
  TripBook(this.db);
  final Database db;
  // Read the trip row needed for a transaction by its ID.
  Future<RowData> _trip(Transaction tx, int id) async =>
      (await tx.rawQuery('$tripSummary WHERE t.id=?', [id])).single;
  // Check that the member belongs to this trip and meets the requested activity
  // requirement.
  Future<RowData> _member(Transaction tx, int trip, int id,
      {bool active = true}) async {
    final rows = await tx
        .query('members', where: 'trip=? AND id=?', whereArgs: [trip, id]);
    if (rows.isEmpty || active && rows.single['active'] != 1) {
      throw const FormatException('Choose an active trip member.');
    }
    return rows.single;
  }

  // Append the actor, action and details to the local trip history inside the same
  // transaction.
  Future<void> _event(Transaction tx, int trip, String kind, String action,
      String details) async {
    final actor = await tx.rawQuery(
        'SELECT m.name FROM trips t JOIN members m ON m.id=t.actor WHERE t.id=?',
        [trip]);
    await tx.insert('trip_events', {
      'trip': trip,
      'time': DateTime.now().millisecondsSinceEpoch,
      'actor': actor.single['name'],
      'kind': kind,
      'action': action,
      'details': details
    });
  }

  // Stop financial changes when a trip is no longer active.
  void _active(RowData trip) {
    if (trip['status'] != 'Active') {
      throw const FormatException('Reopen the trip to change its ledger.');
    }
  }

  // Reject an empty name or an end date before the start date.
  void _validateTrip(String name, int start, int end) {
    if (name.trim().isEmpty || end < start) {
      throw const FormatException('Enter a trip name and valid date range.');
    }
  }

  // Create the trip and make the local student its first member and treasurer. Return its
  // ID.
  Future<int> create(String name, String description, int start, int end) =>
      db.transaction((tx) async {
        _validateTrip(name, start, end);
        final guest = (await tx.query('profile', where: 'id=1')).single;
        final id = await tx.insert('trips', {
          'name': name.trim(),
          'description': description,
          'start': start,
          'end': end,
          'status': 'Active'
        });
        final me =
            await tx.insert('members', {'trip': id, 'name': guest['name']});
        await tx.update('trips', {'treasurer': me, 'actor': me},
            where: 'id=?', whereArgs: [id]);
        await _event(tx, id, 'Trip', 'Trip created', name);
        return id;
      });
  // Validate the edited details and check outstanding submissions before closing a trip.
  Future<void> edit(int id, String name, String description, int start, int end,
          String status) =>
      db.transaction((tx) async {
        _validateTrip(name, start, end);
        final old = await _trip(tx, id);
        if (status != 'Active' && old['pending'] != 0) {
          throw const FormatException(
              'Review pending expenses before closing the trip.');
        }
        await tx.update(
            'trips',
            {
              'name': name.trim(),
              'description': description,
              'start': start,
              'end': end,
              'status': status
            },
            where: 'id=?',
            whereArgs: [id]);
        await _event(tx, id, 'Trip', 'Trip updated',
            "${old['name']} → $name · $start–$end · $status\n$description");
      });
  // Add a named participant to the active local trip and log the change.
  Future<void> member(int id, String name) => db.transaction((tx) async {
        _active(await _trip(tx, id));
        if (name.trim().isEmpty) {
          throw const FormatException('Enter a member name.');
        }
        if ((await tx.query('members',
                where: 'trip=? AND active=1 AND name=? COLLATE NOCASE',
                whereArgs: [id, name.trim()]))
            .isNotEmpty) {
          throw const FormatException('Choose a distinct member name.');
        }
        await tx.insert('members', {'trip': id, 'name': name.trim()});
        await _event(tx, id, 'Members', 'Member added', name.trim());
      });
  // Apply a roster action such as changing the acting member or assigning a treasurer.
  Future<void> memberAction(int id, int member, String action) =>
      db.transaction((tx) async {
        final trip = await _trip(tx, id);
        _active(trip);
        final who = await _member(tx, id, member);
        if (action == 'Remove' && member == trip['treasurer']) {
          throw const FormatException('Assign another treasurer first.');
        }
        await _event(tx, id, 'Members', action, who['name'] as String);
        switch (action) {
          case 'Set treasurer':
            await tx.update('trips', {'treasurer': member},
                where: 'id=?', whereArgs: [id]);
          case 'Act as':
            await tx.update('trips', {'actor': member},
                where: 'id=?', whereArgs: [id]);
          case 'Remove':
            await tx.update('members', {'active': 0},
                where: 'id=?', whereArgs: [member]);
            if (member == trip['actor']) {
              await tx.update('trips', {'actor': trip['treasurer']},
                  where: 'id=?', whereArgs: [id]);
            }
          default:
            throw ArgumentError(action);
        }
      });
  // Record money received into the pool. When editing, retain the previous details in
  // history.
  Future<void> contribute(
          int trip, int member, int amount, int day, String notes,
          {int? id}) =>
      db.transaction((tx) async {
        final t = await _trip(tx, trip);
        _active(t);
        final who = await _member(tx, trip, member, active: id == null);
        if (amount <= 0) {
          throw const FormatException('Enter a positive contribution.');
        }
        final values = {
          'trip': trip,
          'member': member,
          'amount': amount,
          'day': day,
          'notes': notes
        };
        var before = '';
        if (id == null) {
          id = await tx.insert('contributions', values);
        } else {
          final old = (await tx.rawQuery(
                  'SELECT c.*,m.name FROM contributions c JOIN members m ON m.id=c.member WHERE c.id=? AND c.trip=?',
                  [id, trip]))
              .single;
          if (who['active'] == 0 && old['member'] != member) {
            throw const FormatException('Choose an active member.');
          }
          if (balance(t) + amount - (old['amount'] as int) < 0) {
            throw const FormatException(
                'This correction would overdraw the pool.');
          }
          before =
              "Previously ${old['name']} · ${rupees(old['amount'] as int)} · ${old['day']} · ${old['notes']}\n";
          await tx.update('contributions', values,
              where: 'id=? AND trip=?', whereArgs: [id, trip]);
        }
        await _event(
            tx,
            trip,
            'Contributions',
            before.isEmpty ? 'Contribution recorded' : 'Contribution edited',
            "${before}Contribution #$id · ${who['name']} · ${rupees(amount)} · $day\n$notes");
      });
  // Check the payer and participant shares, then store the expense for review.
  Future<void> submit(int id, int payer, String title, String category,
          String source, int amount, int day, String notes, Uint8List? receipt,
          {String splitType = 'Equal',
          String splitData = '',
          List<int>? participants}) =>
      db.transaction((tx) async {
        _active(await _trip(tx, id));
        final who = await _member(tx, id, payer);
        if (amount <= 0 || title.trim().isEmpty) {
          throw const FormatException('Enter a title and positive amount.');
        }
        final members = await tx.query('members',
            columns: ['id'],
            where: 'trip=? AND active=1',
            whereArgs: [id],
            orderBy: 'id');
        final active = members.map((m) => m['id'] as int).toSet();
        final selected = participants ?? active.toList();
        if (!selected.every(active.contains)) {
          throw const FormatException('Select active trip members.');
        }
        computeShares(amount, splitType, splitData, selected);
        final expense = await tx.insert('trip_expenses', {
          'trip': id,
          'payer': payer,
          'title': title.trim(),
          'category': category,
          'source': source,
          'amount': amount,
          'day': day,
          'notes': notes,
          'receipt': receipt,
          'participants': selected.join(','),
          'split_type': splitType,
          'split_data': splitData,
        });
        await _event(tx, id, 'Expenses', 'Expense submitted',
            "#$expense $title · ${who['name']} · $source · $category · ${rupees(amount)} · $day · $splitType\n$notes");
      });
  // Check the local treasurer and pool balance before recording an approval or rejection.
  Future<void> review(int trip, int id, String decision) =>
      db.transaction((tx) async {
        final t = await _trip(tx, trip);
        _active(t);
        if (t['actor'] != t['treasurer']) {
          throw const FormatException(
              'Switch to the designated local treasurer to review.');
        }
        if (!['Approved', 'Rejected'].contains(decision)) {
          throw ArgumentError(decision);
        }
        final e = (await tx.query('trip_expenses',
                where: 'id=? AND trip=?', whereArgs: [id, trip]))
            .single;
        if (e['status'] != 'Pending') {
          throw const FormatException(
              'This expense has already been reviewed.');
        }
        if (decision == 'Approved') {
          computeShares(
              e['amount'] as int,
              e['split_type'] as String,
              e['split_data'] as String,
              parseParticipants(e['participants'] as String));
        }
        if (decision == 'Approved' &&
            e['source'] == 'Pool' &&
            (e['amount'] as int) > balance(t)) {
          throw const FormatException(
              'Record sufficient contributions before approving.');
        }
        await tx.update('trip_expenses', {'status': decision},
            where: 'id=?', whereArgs: [id]);
        await _event(tx, trip, 'Reviews', decision,
            "Expense #$id · ${e['title']} · ${e['source']} · ${rupees(e['amount'] as int)}");
      });
  // Return the trip, roster, contributions, expenses and activity from one SQLite
  // transaction.
  Future<TripData> read(int id) => db.transaction((tx) async => (
        trip: await _trip(tx, id),
        members: await tx.rawQuery(
            'SELECT m.*,COALESCE(SUM(c.amount),0) total FROM members m LEFT JOIN contributions c ON c.member=m.id WHERE m.trip=? GROUP BY m.id ORDER BY m.id',
            [id]),
        contributions: await tx.rawQuery(
            'SELECT c.*,m.name FROM contributions c JOIN members m ON m.id=c.member WHERE c.trip=? ORDER BY c.day DESC,c.id DESC',
            [id]),
        expenses: await tx.rawQuery(
            'SELECT e.id,e.title,e.amount,e.category,e.day,e.notes,e.source,e.participants,e.split_type,e.split_data,e.status,e.receipt IS NOT NULL AS attached,m.name FROM trip_expenses e JOIN members m ON m.id=e.payer WHERE e.trip=? ORDER BY e.id DESC',
            [id]),
        events: await tx.query('trip_events',
            where: 'trip=?', whereArgs: [id], orderBy: 'id DESC')
      ));
  // Fetch receipt bytes only for the requested trip and expense.
  Future<Uint8List?> receipt(int trip, int id) async =>
      (await db.query('trip_expenses',
              columns: ['receipt'],
              where: 'trip=? AND id=?',
              whereArgs: [trip, id]))
          .single['receipt'] as Uint8List?;
}
