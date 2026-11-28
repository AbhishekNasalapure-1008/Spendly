import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqlite3/open.dart';
import 'package:spendly/core/schema.dart';
import 'package:spendly/features/groups/trip_book.dart';

void main() {
  test('trip ledger survives migration, corrections, role changes and reopen',
      () async {
    if (Platform.isWindows) {
      open.overrideFor(
          OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
    }
    final factory = createDatabaseFactoryFfi(noIsolate: true),
        dir = await Directory.systemTemp.createTemp('spendly-trip');
    final file = '${dir.path}/trip.db';
    var db = await factory.openDatabase(file,
        options: OpenDatabaseOptions(
            version: 4,
            onCreate: (db, _) async {
              await db.execute(
                  'CREATE TABLE profile(id INTEGER PRIMARY KEY,name TEXT,budget INTEGER)');
              await db
                  .insert('profile', {'id': 1, 'name': 'Guest', 'budget': 599});
            }));
    await db.close();
    db = await factory.openDatabase(file, options: financeSchema);
    addTearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
    final b = TripBook(db);
    final id = await b.create('Coorg', 'Weekend', 20261212, 20261215);
    final owner = (await b.read(id)).members.single['id'] as int;
    await b.member(id, 'Mira');
    final mira = (await b.read(id)).members.last['id'] as int;
    await b.contribute(id, mira, 5050, 20261212, 'Deposit');
    final c = (await b.read(id)).contributions.single;
    await b.contribute(id, mira, 5000, 20261212, 'Correction',
        id: c['id'] as int);
    await b.submit(id, mira, 'Cab', 'Travel', 'Pool', 1999, 20261212,
        'Cab receipt', Uint8List.fromList([1, 2]));
    await b.submit(
        id, mira, 'Tea', 'Food', 'Personal', 501, 20261212, '', null);
    await b.submit(
        id, owner, 'Duplicate', 'Food', 'Pool', 501, 20261212, '', null);
    var data = await b.read(id);
    expect(balance(data.trip), 5000);
    expect(data.trip['spent'], 0);
    await b.memberAction(id, mira, 'Set treasurer');
    await expectLater(b.review(id, 1, 'Approved'), throwsFormatException);
    await b.memberAction(id, mira, 'Act as');
    await b.review(id, 1, 'Approved');
    await b.review(id, 2, 'Approved');
    await b.review(id, 3, 'Rejected');
    await expectLater(b.review(id, 1, 'Approved'), throwsFormatException);
    await expectLater(
        b.memberAction(id, mira, 'Remove'), throwsFormatException);
    await b.memberAction(id, owner, 'Set treasurer');
    await b.memberAction(id, mira, 'Remove');
    await b.edit(id, 'Coorg trip', 'Updated', 20261212, 20261216, 'Completed');
    await b.edit(id, 'Coorg trip', 'Updated', 20261212, 20261216, 'Archived');
    await db.close();
    db = await factory.openDatabase(file, options: financeSchema);
    data = await TripBook(db).read(id);
    expect(data.trip['status'], 'Archived');
    expect(data.trip['spent'], 2500);
    expect(balance(data.trip), 3001);
    expect(data.members.last['total'], 5000);
    expect(data.events.first['action'], 'Trip updated');
    expect(
        data.events
            .where((r) => r['action'] == 'Contribution edited')
            .single['details'],
        contains('50.50'));
    expect(await TripBook(db).receipt(id, 1), [1, 2]);
    expect((await db.query('profile')).single['budget'], 599);
  });
}
