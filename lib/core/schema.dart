// FACULTY EXPLANATION:
// "I keep the SQLite table definitions and upgrade steps together so older installations
// can retain their records."
import 'package:sqflite/sqflite.dart';

// Turn a date into a month key. March 2026 becomes 202603.
int monthKey(DateTime date) => date.year * 100 + date.month;
// Store the calendar day as YYYYMMDD so dates sort correctly as integers.
int dayKey(DateTime d) => d.year * 10000 + d.month * 100 + d.day;
// Recover the year, month and day from the stored integer for display or date arithmetic.
DateTime fromDay(int key) =>
    DateTime(key ~/ 10000, key ~/ 100 % 100, key % 100);

// Extend expenses and add local budget and receipt storage to the supplied database.
Future<void> addPersonalFinance(Database db) async {
  await db.execute(
      "ALTER TABLE expenses ADD COLUMN category TEXT NOT NULL DEFAULT 'Other'");
  await db.execute(
      "ALTER TABLE expenses ADD COLUMN payment TEXT NOT NULL DEFAULT 'Unspecified'");
  await db.execute(
      "ALTER TABLE expenses ADD COLUMN notes TEXT NOT NULL DEFAULT ''");
  await db.execute(
      'CREATE INDEX expenses_date ON expenses(occurred DESC, id DESC)');
  await db.execute(
      'CREATE TABLE budgets (month INTEGER NOT NULL, category TEXT NOT NULL, amount INTEGER NOT NULL CHECK(amount >= 0), PRIMARY KEY(month, category))');
  await db.execute(
      'CREATE TABLE receipts (expense INTEGER PRIMARY KEY REFERENCES expenses(id) ON DELETE CASCADE, image BLOB NOT NULL)');
  // Version 1 had one undated budget. Carry it into the month of upgrade.
  await db.rawInsert("INSERT INTO budgets SELECT ?, '', budget FROM profile",
      [monthKey(DateTime.now())]);
}

// Link repayments to their original loans so each balance can use its payment history.
Future<void> addLoans(Database db) async {
  await db.execute("""
    CREATE TABLE loans (id INTEGER PRIMARY KEY, person TEXT NOT NULL,
      direction TEXT NOT NULL CHECK(direction IN ('Lent','Borrowed')),
      amount INTEGER NOT NULL CHECK(amount > 0), started INTEGER NOT NULL,
      due INTEGER NOT NULL CHECK(due >= started), notes TEXT NOT NULL,
      closed INTEGER NOT NULL DEFAULT 0 CHECK(closed IN (0,1)))
  """);
  await db.execute("""
    CREATE TABLE repayments (id INTEGER PRIMARY KEY, loan INTEGER NOT NULL REFERENCES loans(id),
      amount INTEGER NOT NULL CHECK(amount > 0), day INTEGER NOT NULL, notes TEXT NOT NULL)
  """);
  await db.execute('CREATE INDEX repayments_loan ON repayments(loan, day)');
}

// Keep schedules separate from generated occurrences to identify dates already posted.
Future<void> addSchedules(Database db) async {
  await db.execute("""
    CREATE TABLE schedules(id INTEGER PRIMARY KEY, title TEXT NOT NULL, category TEXT NOT NULL,
      amount INTEGER NOT NULL CHECK(amount>0), start INTEGER NOT NULL,
      frequency TEXT NOT NULL CHECK(frequency IN ('Weekly','Monthly','Quarterly','Yearly')),
      status TEXT NOT NULL DEFAULT 'Active' CHECK(status IN ('Active','Paused','Cancelled')),
      next_day INTEGER NOT NULL)
  """);
  await db.execute("""
    CREATE TABLE occurrences(schedule INTEGER NOT NULL REFERENCES schedules(id), day INTEGER NOT NULL,
      PRIMARY KEY(schedule,day))
  """);
}

// Add local settlement records and the allocation information needed to split costs.
Future<void> addSettlements(Database db) async {
  // Split metadata on existing trip_expenses rows.
  // split_type: 'Equal' | 'Fixed' | 'Percent'
  // split_data: comma-separated paise (Fixed) or percent*100 integers (Percent)
  //             per participant in the same order as the participants column.
  //             Empty string means Equal split.
  await db.execute(
      "ALTER TABLE trip_expenses ADD COLUMN split_type TEXT NOT NULL DEFAULT 'Equal'");
  await db.execute(
      "ALTER TABLE trip_expenses ADD COLUMN split_data TEXT NOT NULL DEFAULT ''");

  // Peer-to-peer settlement transfers inside a trip.
  await db.execute("""
    CREATE TABLE settlements(
      id      INTEGER PRIMARY KEY,
      trip    INTEGER NOT NULL REFERENCES trips(id),
      payer   INTEGER NOT NULL REFERENCES members(id),
      payee   INTEGER NOT NULL REFERENCES members(id),
      amount  INTEGER NOT NULL CHECK(amount > 0),
      day     INTEGER NOT NULL,
      notes   TEXT    NOT NULL,
      CHECK(payer != payee))
  """);
  await db.execute('CREATE INDEX settlements_trip ON settlements(trip, id)');
}

// A NULL payer denotes cash actually refunded from the shared pool.
// Migrate existing transfers so a missing payer can represent a refund from pooled cash.
Future<void> addPoolRefunds(Database db) async {
  await db
      .execute('CREATE UNIQUE INDEX members_trip_member ON members(trip,id)');
  await db.execute("""CREATE TABLE settlement_transfers(
    id INTEGER PRIMARY KEY, trip INTEGER NOT NULL REFERENCES trips(id),
    payer INTEGER, payee INTEGER NOT NULL, amount INTEGER NOT NULL CHECK(amount>0),
    day INTEGER NOT NULL, notes TEXT NOT NULL, request_key TEXT UNIQUE,
    FOREIGN KEY(trip,payer) REFERENCES members(trip,id),
    FOREIGN KEY(trip,payee) REFERENCES members(trip,id), CHECK(payer IS NULL OR payer<>payee))""");
  await db.execute(
      'INSERT INTO settlement_transfers(id,trip,payer,payee,amount,day,notes) SELECT id,trip,payer,payee,amount,day,notes FROM settlements');
  await db.execute('DROP TABLE settlements');
  await db.execute('ALTER TABLE settlement_transfers RENAME TO settlements');
  await db.execute('CREATE INDEX settlements_trip ON settlements(trip,id)');
}

// Create the local trip roster, contributions, submitted expenses and activity history.
Future<void> addTrips(Database db) async {
  await db.execute(
      """CREATE TABLE trips(id INTEGER PRIMARY KEY,name TEXT NOT NULL,description TEXT NOT NULL,
    start INTEGER NOT NULL,end INTEGER NOT NULL CHECK(end>=start),status TEXT NOT NULL CHECK(status IN ('Active','Completed','Archived')),
    treasurer INTEGER REFERENCES members(id),actor INTEGER REFERENCES members(id))""");
  await db.execute(
      """CREATE TABLE members(id INTEGER PRIMARY KEY,trip INTEGER NOT NULL REFERENCES trips(id),
    name TEXT NOT NULL,active INTEGER NOT NULL DEFAULT 1)""");
  await db.execute(
      """CREATE TABLE contributions(id INTEGER PRIMARY KEY,trip INTEGER NOT NULL REFERENCES trips(id),
    member INTEGER NOT NULL REFERENCES members(id),amount INTEGER NOT NULL CHECK(amount>0),day INTEGER NOT NULL,notes TEXT NOT NULL)""");
  await db.execute(
      """CREATE TABLE trip_expenses(id INTEGER PRIMARY KEY,trip INTEGER NOT NULL REFERENCES trips(id),
    payer INTEGER NOT NULL REFERENCES members(id),title TEXT NOT NULL,amount INTEGER NOT NULL CHECK(amount>0),day INTEGER NOT NULL,
    category TEXT NOT NULL,source TEXT NOT NULL CHECK(source IN ('Pool','Personal')),notes TEXT NOT NULL,receipt BLOB,
    participants TEXT NOT NULL,status TEXT NOT NULL DEFAULT 'Pending' CHECK(status IN ('Pending','Approved','Rejected')))""");
  await db.execute(
      """CREATE TABLE trip_events(id INTEGER PRIMARY KEY,trip INTEGER NOT NULL REFERENCES trips(id),
    time INTEGER NOT NULL,actor TEXT NOT NULL,kind TEXT NOT NULL,action TEXT NOT NULL,details TEXT NOT NULL)""");
  for (final table in [
    'members',
    'contributions',
    'trip_expenses',
    'trip_events'
  ]) {
    await db.execute('CREATE INDEX ${table}_trip ON $table(trip,id)');
  }
}

// SQLite calls these callbacks when opening, creating or upgrading spendly.db.
final financeSchema = OpenDatabaseOptions(
    version: 7,
    onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    // A new installation needs the base tables and every later feature.
    onCreate: (db, _) async {
      await db.execute(
          'CREATE TABLE profile (id INTEGER PRIMARY KEY CHECK(id=1), name TEXT NOT NULL, budget INTEGER NOT NULL CHECK(budget>=0))');
      await db.execute(
          'CREATE TABLE expenses (id INTEGER PRIMARY KEY, title TEXT NOT NULL, amount INTEGER NOT NULL CHECK(amount>0), occurred INTEGER NOT NULL)');
      await addPersonalFinance(db);
      await addLoans(db);
      await addSchedules(db);
      await addTrips(db);
      await addSettlements(db);
      await addPoolRefunds(db);
    },
    // Run only the steps missing from the installed database version.
    onUpgrade: (db, from, to) async {
      if (from < 2) await addPersonalFinance(db);
      if (from < 3) await addLoans(db);
      if (from < 4) await addSchedules(db);
      if (from < 5) await addTrips(db);
      if (from < 6) await addSettlements(db);
      if (from < 7) await addPoolRefunds(db);
    });
