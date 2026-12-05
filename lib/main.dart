import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

// ---------------------------------------------------------------------------
// Kharcha Tracker — zaati aur karobar kharcha ka hisaab (Roman Urdu UI)
// Dark + gold premium theme. Sab data phone mein hi save hota hai (SQLite).
// ---------------------------------------------------------------------------

const Color kBlack = Color(0xFF0B0B0D);
const Color kSurface = Color(0xFF16161A);
const Color kSurface2 = Color(0xFF1F1F24);
const Color kGold = Color(0xFFC9A227);
const Color kGoldLight = Color(0xFFE8C766);
const Color kText = Color(0xFFF5F1E6);
const Color kMuted = Color(0xFF9A968C);
const Color kRed = Color(0xFFE5534B);
const Color kGreen = Color(0xFF57AB5A);

const List<String> kCategories = [
  'Khana',
  'Packing',
  'Ads',
  'Kiraya',
  'Bijli',
  'Committee',
  'Tankhwah',
  'Phone/Internet',
  'Safar',
  'Wapsi',
  'Dusra',
];

const List<String> kIncomeSources = [
  'Tankhwah',
  'Dukaan se',
  'Kisi ne diya',
  'Dusra',
];

final NumberFormat _rsFormat = NumberFormat('#,##0', 'en_US');
String rs(num v) => 'Rs ${_rsFormat.format(v)}';

String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String prettyDate(DateTime d) => DateFormat('d MMM yyyy').format(d);

// ---------------------------------------------------------------------------
// Models
// ---------------------------------------------------------------------------

class Expense {
  final int? id;
  final double amount;
  final String name;
  final String type; // 'Zaati' | 'Karobar'
  final String category;
  final DateTime date;
  final String note;

  Expense({
    this.id,
    required this.amount,
    required this.name,
    required this.type,
    required this.category,
    required this.date,
    this.note = '',
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'amount': amount,
        'name': name,
        'type': type,
        'category': category,
        'date': dateKey(date),
        'note': note,
      };

  factory Expense.fromMap(Map<String, dynamic> m) => Expense(
        id: m['id'] as int?,
        amount: (m['amount'] as num).toDouble(),
        name: m['name'] as String,
        type: m['type'] as String,
        category: m['category'] as String,
        date: DateTime.parse(m['date'] as String),
        note: (m['note'] as String?) ?? '',
      );
}

class Income {
  final int? id;
  final double amount;
  final String name;
  final String source; // 'Tankhwah' | 'Dukaan se' | 'Kisi ne diya' | 'Dusra'
  final DateTime date;
  final String note;

  Income({
    this.id,
    required this.amount,
    required this.name,
    required this.source,
    required this.date,
    this.note = '',
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'amount': amount,
        'name': name,
        'source': source,
        'date': dateKey(date),
        'note': note,
      };

  factory Income.fromMap(Map<String, dynamic> m) => Income(
        id: m['id'] as int?,
        amount: (m['amount'] as num).toDouble(),
        name: m['name'] as String,
        source: m['source'] as String,
        date: DateTime.parse(m['date'] as String),
        note: (m['note'] as String?) ?? '',
      );
}

class StockItem {
  final int? id;
  final String name;
  final double costPerPiece;
  final DateTime date;

  StockItem({
    this.id,
    required this.name,
    required this.costPerPiece,
    required this.date,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'costPerPiece': costPerPiece,
        'date': dateKey(date),
      };

  factory StockItem.fromMap(Map<String, dynamic> m) => StockItem(
        id: m['id'] as int?,
        name: m['name'] as String,
        costPerPiece: (m['costPerPiece'] as num).toDouble(),
        date: DateTime.parse(m['date'] as String),
      );
}

/// Stock ki harkat: qty + = stock jora, qty − = stock nikala/bika.
class StockMove {
  final int? id;
  final int itemId;
  final int qty;
  final DateTime date;
  final String note;

  StockMove({
    this.id,
    required this.itemId,
    required this.qty,
    required this.date,
    this.note = '',
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'itemId': itemId,
        'qty': qty,
        'date': dateKey(date),
        'note': note,
      };

  factory StockMove.fromMap(Map<String, dynamic> m) => StockMove(
        id: m['id'] as int?,
        itemId: m['itemId'] as int,
        qty: m['qty'] as int,
        date: DateTime.parse(m['date'] as String),
        note: (m['note'] as String?) ?? '',
      );
}

/// Stock item + baqi tadaad (list dikhane ke liye).
class StockEntry {
  final StockItem item;
  final int remaining;

  StockEntry(this.item, this.remaining);

  double get value => remaining * item.costPerPiece;
}

class ReminderItem {
  final int? id;
  final String name;
  final double amount;
  final DateTime dueDate;
  final bool monthly;

  ReminderItem({
    this.id,
    required this.name,
    required this.amount,
    required this.dueDate,
    required this.monthly,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'amount': amount,
        'dueDate': dateKey(dueDate),
        'monthly': monthly ? 1 : 0,
      };

  factory ReminderItem.fromMap(Map<String, dynamic> m) => ReminderItem(
        id: m['id'] as int?,
        name: m['name'] as String,
        amount: (m['amount'] as num).toDouble(),
        dueDate: DateTime.parse(m['dueDate'] as String),
        monthly: (m['monthly'] as int) == 1,
      );

  ReminderItem nextMonth() {
    var y = dueDate.year;
    var mo = dueDate.month + 1;
    if (mo > 12) {
      mo = 1;
      y++;
    }
    final lastDay = DateTime(y, mo + 1, 0).day;
    final day = dueDate.day > lastDay ? lastDay : dueDate.day;
    return ReminderItem(
      id: id,
      name: name,
      amount: amount,
      dueDate: DateTime(y, mo, day),
      monthly: monthly,
    );
  }
}

// ---------------------------------------------------------------------------
// Database
// ---------------------------------------------------------------------------

class AppDb {
  static Database? _db;

  static Future<Database> get db async {
    _db ??= await _open();
    return _db!;
  }

  static Future<Database> _open() async {
    final dir = await getDatabasesPath();
    return openDatabase(
      p.join(dir, 'kharcha_tracker.db'),
      version: 3,
      onCreate: (db, version) async {
        await db.execute(
          'CREATE TABLE expenses('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'amount REAL NOT NULL, '
          'name TEXT NOT NULL, '
          'type TEXT NOT NULL, '
          'category TEXT NOT NULL, '
          'date TEXT NOT NULL, '
          'note TEXT)',
        );
        await db.execute(
          'CREATE TABLE reminders('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'name TEXT NOT NULL, '
          'amount REAL NOT NULL, '
          'dueDate TEXT NOT NULL, '
          'monthly INTEGER NOT NULL)',
        );
        await _createIncomeTable(db);
        await _createStockTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        // Purana data waisa hi rahega; sirf naye tables jodein ge.
        if (oldVersion < 2) {
          await _createIncomeTable(db);
        }
        if (oldVersion < 3) {
          await _createStockTables(db);
        }
      },
    );
  }

  static Future<void> _createIncomeTable(Database db) async {
    await db.execute(
      'CREATE TABLE IF NOT EXISTS income('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'amount REAL NOT NULL, '
      'name TEXT NOT NULL, '
      'source TEXT NOT NULL, '
      'date TEXT NOT NULL, '
      'note TEXT)',
    );
  }

  static Future<void> _createStockTables(Database db) async {
    await db.execute(
      'CREATE TABLE IF NOT EXISTS stock_items('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL, '
      'costPerPiece REAL NOT NULL, '
      'date TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE IF NOT EXISTS stock_moves('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'itemId INTEGER NOT NULL, '
      'qty INTEGER NOT NULL, '
      'date TEXT NOT NULL, '
      'note TEXT)',
    );
  }

  static Future<int> addExpense(Expense e) async {
    final d = await db;
    return d.insert('expenses', e.toMap());
  }

  static Future<void> deleteExpense(int id) async {
    final d = await db;
    await d.delete('expenses', where: 'id = ?', whereArgs: [id]);
  }

  static Future<List<Expense>> expensesForMonth(int year, int month) async {
    final d = await db;
    final prefix =
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
    final rows = await d.query(
      'expenses',
      where: 'date LIKE ?',
      whereArgs: ['$prefix%'],
      orderBy: 'date DESC, id DESC',
    );
    return rows.map(Expense.fromMap).toList();
  }

  static Future<int> addIncome(Income i) async {
    final d = await db;
    return d.insert('income', i.toMap());
  }

  static Future<void> deleteIncome(int id) async {
    final d = await db;
    await d.delete('income', where: 'id = ?', whereArgs: [id]);
  }

  static Future<List<Income>> incomeForMonth(int year, int month) async {
    final d = await db;
    final prefix =
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
    final rows = await d.query(
      'income',
      where: 'date LIKE ?',
      whereArgs: ['$prefix%'],
      orderBy: 'date DESC, id DESC',
    );
    return rows.map(Income.fromMap).toList();
  }

  /// Kul aamdani (saray waqt ki) — balance ke liye.
  static Future<double> totalIncome() async {
    final d = await db;
    final rows = await d.rawQuery('SELECT COALESCE(SUM(amount), 0) AS s FROM income');
    return (rows.first['s'] as num).toDouble();
  }

  /// Kul kharcha (saray waqt ka) — balance ke liye.
  static Future<double> totalExpenses() async {
    final d = await db;
    final rows =
        await d.rawQuery('SELECT COALESCE(SUM(amount), 0) AS s FROM expenses');
    return (rows.first['s'] as num).toDouble();
  }

  /// Naya stock item + pehli tadaad aik sath save.
  static Future<int> addStockItem(StockItem item, int initialQty) async {
    final d = await db;
    final id = await d.insert('stock_items', item.toMap());
    await d.insert(
      'stock_moves',
      StockMove(itemId: id, qty: initialQty, date: item.date).toMap(),
    );
    return id;
  }

  static Future<void> addStockMove(StockMove m) async {
    final d = await db;
    await d.insert('stock_moves', m.toMap());
  }

  static Future<void> deleteStockItem(int id) async {
    final d = await db;
    await d.delete('stock_moves', where: 'itemId = ?', whereArgs: [id]);
    await d.delete('stock_items', where: 'id = ?', whereArgs: [id]);
  }

  /// Saray stock items baqi tadaad ke sath.
  static Future<List<StockEntry>> stockEntries() async {
    final d = await db;
    final itemRows = await d.query('stock_items', orderBy: 'name ASC');
    final moveRows = await d.query('stock_moves');
    final qtyByItem = <int, int>{};
    for (final r in moveRows) {
      final m = StockMove.fromMap(r);
      qtyByItem[m.itemId] = (qtyByItem[m.itemId] ?? 0) + m.qty;
    }
    return itemRows
        .map(StockItem.fromMap)
        .map((item) => StockEntry(item, qtyByItem[item.id] ?? 0))
        .toList();
  }

  static Future<int> addReminder(ReminderItem r) async {
    final d = await db;
    return d.insert('reminders', r.toMap());
  }

  static Future<void> updateReminder(ReminderItem r) async {
    final d = await db;
    await d.update('reminders', r.toMap(), where: 'id = ?', whereArgs: [r.id]);
  }

  static Future<void> deleteReminder(int id) async {
    final d = await db;
    await d.delete('reminders', where: 'id = ?', whereArgs: [id]);
  }

  static Future<List<ReminderItem>> allReminders() async {
    final d = await db;
    final rows = await d.query('reminders', orderBy: 'dueDate ASC');
    return rows.map(ReminderItem.fromMap).toList();
  }
}

// ---------------------------------------------------------------------------
// Notifications — roz raat 9 bajay yaad dehani
// ---------------------------------------------------------------------------

final FlutterLocalNotificationsPlugin _notif =
    FlutterLocalNotificationsPlugin();

Future<void> initNotifications() async {
  try {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Karachi'));
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _notif.initialize(
      const InitializationSettings(android: androidInit),
    );
    final android = _notif.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    await scheduleDailyReminder();
  } catch (_) {
    // Notification na bhi ho to app chalti rahe.
  }
}

Future<void> scheduleDailyReminder() async {
  const details = NotificationDetails(
    android: AndroidNotificationDetails(
      'kharcha_daily',
      'Rozana Yaad Dehani',
      channelDescription: 'Roz raat ko kharcha add karne ki yaad dehani',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );
  final now = tz.TZDateTime.now(tz.local);
  var next = tz.TZDateTime(tz.local, now.year, now.month, now.day, 21, 0);
  if (next.isBefore(now)) {
    next = next.add(const Duration(days: 1));
  }
  await _notif.zonedSchedule(
    1001,
    'Kharcha Tracker',
    'Aaj ka kharcha add kar dein — zaati aur karobar dono.',
    next,
    details,
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    uiLocalNotificationDateInterpretation:
        UILocalNotificationDateInterpretation.absoluteTime,
    matchDateTimeComponents: DateTimeComponents.time,
  );
}

// ---------------------------------------------------------------------------
// App
// ---------------------------------------------------------------------------

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initNotifications();
  runApp(const KharchaApp());
}

class KharchaApp extends StatelessWidget {
  const KharchaApp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = ThemeData.dark().copyWith(
      scaffoldBackgroundColor: kBlack,
      colorScheme: const ColorScheme.dark(
        primary: kGold,
        secondary: kGoldLight,
        surface: kSurface,
        error: kRed,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: kBlack,
        foregroundColor: kGoldLight,
        elevation: 0,
        centerTitle: true,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: kGold,
        foregroundColor: Colors.black,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: kSurface2,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: kGold),
        ),
        labelStyle: const TextStyle(color: kMuted),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: kSurface2,
        selectedColor: kGold,
        labelStyle: const TextStyle(color: kText),
        secondaryLabelStyle: const TextStyle(color: Colors.black),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
    return MaterialApp(
      title: 'Kharcha Tracker',
      debugShowCheckedModeBanner: false,
      theme: theme,
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'KHARCHA TRACKER',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            letterSpacing: 2,
            color: kGold,
          ),
        ),
      ),
      body: _tab == 0
          ? const ExpensesTab()
          : _tab == 1
              ? const StockTab()
              : const RemindersTab(),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _tab,
        onTap: (i) => setState(() => _tab = i),
        backgroundColor: kSurface,
        selectedItemColor: kGold,
        unselectedItemColor: kMuted,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.account_balance_wallet),
            label: 'Hisaab',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.inventory_2),
            label: 'Stock',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.notifications_active),
            label: 'Yaad Dahani',
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Expenses tab
// ---------------------------------------------------------------------------

class ExpensesTab extends StatefulWidget {
  const ExpensesTab({super.key});

  @override
  State<ExpensesTab> createState() => _ExpensesTabState();
}

class _ExpensesTabState extends State<ExpensesTab> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  List<Expense> _items = [];
  List<Income> _income = [];
  double _allIncome = 0;
  double _allExpenses = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final items = await AppDb.expensesForMonth(_month.year, _month.month);
    final income = await AppDb.incomeForMonth(_month.year, _month.month);
    final allIncome = await AppDb.totalIncome();
    final allExpenses = await AppDb.totalExpenses();
    if (!mounted) return;
    setState(() {
      _items = items;
      _income = income;
      _allIncome = allIncome;
      _allExpenses = allExpenses;
      _loading = false;
    });
  }

  void _shiftMonth(int delta) {
    setState(() => _month = DateTime(_month.year, _month.month + delta));
    _load();
  }

  /// Baqi paisa = kul aamdani − kul kharcha (saray waqt ka hisaab).
  double get _balance => _allIncome - _allExpenses;

  double get _monthIncome => _income.fold(0, (s, i) => s + i.amount);

  double get _monthBacha => _monthIncome - _total;

  double get _total => _items.fold(0, (s, e) => s + e.amount);
  double get _zaati =>
      _items.where((e) => e.type == 'Zaati').fold(0, (s, e) => s + e.amount);
  double get _karobar => _items
      .where((e) => e.type == 'Karobar')
      .fold(0, (s, e) => s + e.amount);

  Map<String, double> get _byCategory {
    final m = <String, double>{};
    for (final e in _items) {
      m[e.category] = (m[e.category] ?? 0) + e.amount;
    }
    final sorted = m.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(sorted);
  }

  Future<void> _addExpense() async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const AddExpenseSheet(),
    );
    if (added == true) _load();
  }

  Future<void> _addIncome() async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const AddIncomeSheet(),
    );
    if (added == true) _load();
  }

  Future<void> _deleteIncome(Income i) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kSurface,
        title: const Text('Aamdani delete karein?'),
        content: Text('${i.name} — ${rs(i.amount)}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Nahi'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: kRed)),
          ),
        ],
      ),
    );
    if (ok == true && i.id != null) {
      await AppDb.deleteIncome(i.id!);
      _load();
    }
  }

  Future<void> _delete(Expense e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kSurface,
        title: const Text('Kharcha delete karein?'),
        content: Text('${e.name} — ${rs(e.amount)}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Nahi'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: kRed)),
          ),
        ],
      ),
    );
    if (ok == true && e.id != null) {
      await AppDb.deleteExpense(e.id!);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final monthName = DateFormat('MMMM yyyy').format(_month);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FloatingActionButton.extended(
            heroTag: 'fabIncome',
            onPressed: _addIncome,
            backgroundColor: kGreen,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.add),
            label: const Text('Aamdani Add'),
          ),
          const SizedBox(width: 10),
          FloatingActionButton.extended(
            heroTag: 'fabExpense',
            onPressed: _addExpense,
            icon: const Icon(Icons.add),
            label: const Text('Kharcha Add'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: kGold))
          : RefreshIndicator(
              color: kGold,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
                children: [
                  // Balance card — baqi paisa (kul aamdani − kul kharcha)
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF3A2F0E), Color(0xFF16161A)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: kGold, width: 1.4),
                    ),
                    child: Column(
                      children: [
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.account_balance_wallet,
                                color: kGold, size: 18),
                            SizedBox(width: 6),
                            Text('Baqi Paisa',
                                style: TextStyle(color: kMuted, fontSize: 14)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          rs(_balance),
                          style: TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.bold,
                            color: _balance < 0 ? kRed : kGold,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _miniStat(
                                  'Kul Aamdani', _allIncome, Icons.trending_up,
                                  valueColor: kGreen),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _miniStat(
                                  'Kul Kharcha', _allExpenses, Icons.trending_down,
                                  valueColor: kRed),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Month selector
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        onPressed: () => _shiftMonth(-1),
                        icon: const Icon(Icons.chevron_left, color: kGold),
                      ),
                      Text(
                        monthName,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: kGoldLight,
                        ),
                      ),
                      IconButton(
                        onPressed: () => _shiftMonth(1),
                        icon: const Icon(Icons.chevron_right, color: kGold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Total card
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF2A2410), Color(0xFF16161A)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: kGold.withValues(alpha: 0.5)),
                    ),
                    child: Column(
                      children: [
                        const Text('Is Mahine Ka Hisaab',
                            style: TextStyle(color: kMuted, fontSize: 13)),
                        const SizedBox(height: 10),
                        _monthRow('Aamdani', _monthIncome, kGreen, '+'),
                        const SizedBox(height: 6),
                        _monthRow('Kharcha', _total, kRed, '−'),
                        const Divider(color: kSurface2, height: 18),
                        _monthRow('Bacha Hua', _monthBacha,
                            _monthBacha < 0 ? kRed : kGold, '',
                            bold: true),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _miniStat('Zaati', _zaati, Icons.person),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child:
                                  _miniStat('Karobar', _karobar, Icons.store),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_byCategory.isNotEmpty) ...[
                    const Text(
                      'Paisa Kahan Gaya',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: kGoldLight,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ..._byCategory.entries.map((entry) {
                      final frac = _total == 0 ? 0.0 : entry.value / _total;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(entry.key,
                                    style: const TextStyle(color: kText)),
                                Text(rs(entry.value),
                                    style: const TextStyle(
                                        color: kGoldLight,
                                        fontWeight: FontWeight.w600)),
                              ],
                            ),
                            const SizedBox(height: 4),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: frac,
                                minHeight: 7,
                                backgroundColor: kSurface2,
                                valueColor:
                                    const AlwaysStoppedAnimation(kGold),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 16),
                  ],
                  const Text(
                    'Aamdani Ki List',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: kGoldLight,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_income.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: Text(
                          'Is mahine koi aamdani nahi.\nNeeche "Aamdani Add" dabayein.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: kMuted),
                        ),
                      ),
                    ),
                  ..._income.map((i) => Card(
                        color: kSurface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: kSurface2,
                            child: const Icon(
                              Icons.trending_up,
                              color: kGreen,
                              size: 20,
                            ),
                          ),
                          title: Text(i.name,
                              style: const TextStyle(color: kText)),
                          subtitle: Text(
                            '${i.source} • ${prettyDate(i.date)}${i.note.isEmpty ? '' : '\n${i.note}'}',
                            style: const TextStyle(color: kMuted),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '+ ${rs(i.amount)}',
                                style: const TextStyle(
                                  color: kGreen,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline,
                                    color: kRed, size: 20),
                                onPressed: () => _deleteIncome(i),
                              ),
                            ],
                          ),
                        ),
                      )),
                  const SizedBox(height: 16),
                  const Text(
                    'Kharchon Ki List',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: kGoldLight,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          'Is mahine koi kharcha nahi.\nNeeche "Kharcha Add" dabayein.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: kMuted),
                        ),
                      ),
                    ),
                  ..._items.map((e) => Card(
                        color: kSurface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: kSurface2,
                            child: Icon(
                              e.type == 'Zaati' ? Icons.person : Icons.store,
                              color: kGold,
                              size: 20,
                            ),
                          ),
                          title: Text(e.name,
                              style: const TextStyle(color: kText)),
                          subtitle: Text(
                            '${e.category} • ${e.type} • ${prettyDate(e.date)}${e.note.isEmpty ? '' : '\n${e.note}'}',
                            style: const TextStyle(color: kMuted),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '− ${rs(e.amount)}',
                                style: const TextStyle(
                                  color: kRed,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline,
                                    color: kRed, size: 20),
                                onPressed: () => _delete(e),
                              ),
                            ],
                          ),
                        ),
                      )),
                ],
              ),
            ),
    );
  }

  Widget _monthRow(String label, double value, Color color, String sign,
      {bool bold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: TextStyle(
              color: bold ? kText : kMuted,
              fontSize: bold ? 16 : 14,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            )),
        Text(
          sign.isEmpty ? rs(value) : '$sign ${rs(value)}',
          style: TextStyle(
            color: color,
            fontSize: bold ? 20 : 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  Widget _miniStat(String label, double value, IconData icon,
      {Color? valueColor}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: kSurface2,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Icon(icon, color: kGold, size: 18),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(color: kMuted, fontSize: 12)),
          Text(
            rs(value),
            style: TextStyle(
              color: valueColor ?? kText,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Add expense sheet
// ---------------------------------------------------------------------------

class AddExpenseSheet extends StatefulWidget {
  const AddExpenseSheet({super.key});

  @override
  State<AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends State<AddExpenseSheet> {
  final _amountCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String _type = 'Zaati';
  String _category = 'Khana';
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _amountCtrl.dispose();
    _nameCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amountCtrl.text.trim());
    final name = _nameCtrl.text.trim();
    if (amount == null || amount <= 0 || name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Raqam aur naam lazmi likhein.')),
      );
      return;
    }
    await AppDb.addExpense(Expense(
      amount: amount,
      name: name,
      type: _type,
      category: _category,
      date: _date,
      note: _noteCtrl.text.trim(),
    ));
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Naya Kharcha',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: kGold,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Raqam (Rs)',
                prefixIcon: Icon(Icons.payments, color: kGold),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Naam (kis cheez par kharcha hua)',
                prefixIcon: Icon(Icons.edit_note, color: kGold),
              ),
            ),
            const SizedBox(height: 14),
            const Text('Qisam', style: TextStyle(color: kMuted)),
            const SizedBox(height: 6),
            Row(
              children: [
                ChoiceChip(
                  label: const Text('Zaati'),
                  selected: _type == 'Zaati',
                  onSelected: (_) => setState(() => _type = 'Zaati'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Karobar'),
                  selected: _type == 'Karobar',
                  onSelected: (_) => setState(() => _type = 'Karobar'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Text('Category', style: TextStyle(color: kMuted)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: kCategories
                  .map((c) => ChoiceChip(
                        label: Text(c),
                        selected: _category == c,
                        onSelected: (_) => setState(() => _category = c),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 14),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_month, color: kGold),
              title: Text('Tareekh: ${prettyDate(_date)}'),
              trailing: TextButton(
                onPressed: _pickDate,
                child: const Text('Badlein'),
              ),
            ),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Note (agar chahein)',
                prefixIcon: Icon(Icons.note, color: kGold),
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: kGold,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Save Karein',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Add income sheet
// ---------------------------------------------------------------------------

class AddIncomeSheet extends StatefulWidget {
  const AddIncomeSheet({super.key});

  @override
  State<AddIncomeSheet> createState() => _AddIncomeSheetState();
}

class _AddIncomeSheetState extends State<AddIncomeSheet> {
  final _amountCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String _source = 'Tankhwah';
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _amountCtrl.dispose();
    _nameCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amountCtrl.text.trim());
    final name = _nameCtrl.text.trim();
    if (amount == null || amount <= 0 || name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Raqam aur naam lazmi likhein.')),
      );
      return;
    }
    await AppDb.addIncome(Income(
      amount: amount,
      name: name,
      source: _source,
      date: _date,
      note: _noteCtrl.text.trim(),
    ));
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Nayi Aamdani',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: kGold,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Raqam (Rs)',
                prefixIcon: Icon(Icons.payments, color: kGold),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Naam (paisa kahan se aaya)',
                prefixIcon: Icon(Icons.edit_note, color: kGold),
              ),
            ),
            const SizedBox(height: 14),
            const Text('Zariya (Source)', style: TextStyle(color: kMuted)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: kIncomeSources
                  .map((s) => ChoiceChip(
                        label: Text(s),
                        selected: _source == s,
                        onSelected: (_) => setState(() => _source = s),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 14),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_month, color: kGold),
              title: Text('Tareekh: ${prettyDate(_date)}'),
              trailing: TextButton(
                onPressed: _pickDate,
                child: const Text('Badlein'),
              ),
            ),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Note (agar chahein)',
                prefixIcon: Icon(Icons.note, color: kGold),
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: kGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Save Karein',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Stock tab
// ---------------------------------------------------------------------------

class StockTab extends StatefulWidget {
  const StockTab({super.key});

  @override
  State<StockTab> createState() => _StockTabState();
}

class _StockTabState extends State<StockTab> {
  List<StockEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final entries = await AppDb.stockEntries();
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _loading = false;
    });
  }

  double get _totalValue => _entries.fold(0, (s, e) => s + e.value);

  Future<void> _addItem() async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const AddStockSheet(),
    );
    if (added == true) _load();
  }

  Future<void> _move(StockEntry entry, bool isIn) async {
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => StockMoveSheet(entry: entry, isIn: isIn),
    );
    if (done == true) _load();
  }

  Future<void> _delete(StockEntry entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kSurface,
        title: const Text('Stock delete karein?'),
        content: Text(
            '${entry.item.name} — baqi ${entry.remaining} adad. Ye item aur is ka hisaab delete ho jayega.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Nahi'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: kRed)),
          ),
        ],
      ),
    );
    if (ok == true && entry.item.id != null) {
      await AppDb.deleteStockItem(entry.item.id!);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addItem,
        icon: const Icon(Icons.add),
        label: const Text('Naya Stock'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: kGold))
          : RefreshIndicator(
              color: kGold,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
                children: [
                  // Kul stock ki qeemat card
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF2A2410), Color(0xFF16161A)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: kGold.withValues(alpha: 0.5)),
                    ),
                    child: Column(
                      children: [
                        const Text('Kul Stock Ki Qeemat',
                            style: TextStyle(color: kMuted, fontSize: 13)),
                        const SizedBox(height: 4),
                        Text(
                          rs(_totalValue),
                          style: const TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.bold,
                            color: kGold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Stock Ki List',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: kGoldLight,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_entries.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          'Abhi koi stock nahi.\nNeeche "Naya Stock" dabayein.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: kMuted),
                        ),
                      ),
                    ),
                  ..._entries.map((entry) {
                    final out = entry.remaining <= 0;
                    return Card(
                      color: kSurface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: out ? kRed : kSurface2,
                          width: 1.2,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    entry.item.name,
                                    style: const TextStyle(
                                      color: kText,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      color: kRed, size: 20),
                                  onPressed: () => _delete(entry),
                                ),
                              ],
                            ),
                            Text(
                              out
                                  ? 'Stock khatam ho gaya!'
                                  : 'Baqi Stock: ${entry.remaining} adad',
                              style: TextStyle(
                                color: out ? kRed : kGoldLight,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '1 adad ki laagat: ${rs(entry.item.costPerPiece)} • Kul qeemat: ${rs(entry.value)}',
                              style: const TextStyle(color: kMuted),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: () => _move(entry, true),
                                    icon: const Icon(Icons.add),
                                    label: const Text('Stock Jorein'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: kGreen,
                                      foregroundColor: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed:
                                        out ? null : () => _move(entry, false),
                                    icon: const Icon(Icons.remove),
                                    label: const Text('Stock Nikalein'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: kGold,
                                      foregroundColor: Colors.black,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Add stock sheet
// ---------------------------------------------------------------------------

class AddStockSheet extends StatefulWidget {
  const AddStockSheet({super.key});

  @override
  State<AddStockSheet> createState() => _AddStockSheetState();
}

class _AddStockSheetState extends State<AddStockSheet> {
  final _nameCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController();
  final _costCtrl = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _qtyCtrl.dispose();
    _costCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final qty = int.tryParse(_qtyCtrl.text.trim());
    final cost = double.tryParse(_costCtrl.text.trim());
    if (name.isEmpty || qty == null || qty <= 0 || cost == null || cost < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Naam, tadaad aur laagat lazmi likhein.')),
      );
      return;
    }
    await AppDb.addStockItem(
      StockItem(name: name, costPerPiece: cost, date: _date),
      qty,
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Naya Stock',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: kGold,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Product ka naam (masalan: Hair Oil 200ml)',
                prefixIcon: Icon(Icons.inventory_2, color: kGold),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _qtyCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Tadaad (kitne adad hain)',
                prefixIcon: Icon(Icons.numbers, color: kGold),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _costCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              decoration: const InputDecoration(
                labelText: '1 adad ki laagat (Rs)',
                prefixIcon: Icon(Icons.payments, color: kGold),
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_month, color: kGold),
              title: Text('Tareekh: ${prettyDate(_date)}'),
              trailing: TextButton(
                onPressed: _pickDate,
                child: const Text('Badlein'),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: kGold,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Save Karein',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Stock in/out sheet
// ---------------------------------------------------------------------------

class StockMoveSheet extends StatefulWidget {
  final StockEntry entry;
  final bool isIn;

  const StockMoveSheet({super.key, required this.entry, required this.isIn});

  @override
  State<StockMoveSheet> createState() => _StockMoveSheetState();
}

class _StockMoveSheetState extends State<StockMoveSheet> {
  final _qtyCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    final qty = int.tryParse(_qtyCtrl.text.trim());
    if (qty == null || qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tadaad lazmi likhein.')),
      );
      return;
    }
    if (!widget.isIn && qty > widget.entry.remaining) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                'Baqi stock sirf ${widget.entry.remaining} adad hai — itna nahi nikal sakta.')),
      );
      return;
    }
    await AppDb.addStockMove(StockMove(
      itemId: widget.entry.item.id!,
      qty: widget.isIn ? qty : -qty,
      date: _date,
      note: _noteCtrl.text.trim(),
    ));
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.isIn ? 'Stock Jorein' : 'Stock Nikalein';
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$title — ${widget.entry.item.name}',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: kGold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Baqi stock: ${widget.entry.remaining} adad',
              style: const TextStyle(color: kMuted),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _qtyCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: widget.isIn
                    ? 'Kitne adad jorne hain'
                    : 'Kitne adad nikalne / bikne hain',
                prefixIcon: const Icon(Icons.numbers, color: kGold),
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_month, color: kGold),
              title: Text('Tareekh: ${prettyDate(_date)}'),
              trailing: TextButton(
                onPressed: _pickDate,
                child: const Text('Badlein'),
              ),
            ),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Note (agar chahein)',
                prefixIcon: Icon(Icons.note, color: kGold),
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.isIn ? kGreen : kGold,
                  foregroundColor: widget.isIn ? Colors.white : Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  widget.isIn ? 'Stock Jor Dein' : 'Stock Nikal Dein',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Reminders tab
// ---------------------------------------------------------------------------

class RemindersTab extends StatefulWidget {
  const RemindersTab({super.key});

  @override
  State<RemindersTab> createState() => _RemindersTabState();
}

class _RemindersTabState extends State<RemindersTab> {
  List<ReminderItem> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final items = await AppDb.allReminders();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _add() async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const AddReminderSheet(),
    );
    if (added == true) _load();
  }

  Future<void> _paid(ReminderItem r) async {
    if (r.id == null) return;
    if (r.monthly) {
      await AppDb.updateReminder(r.nextMonth());
    } else {
      await AppDb.deleteReminder(r.id!);
    }
    _load();
  }

  Future<void> _delete(ReminderItem r) async {
    if (r.id == null) return;
    await AppDb.deleteReminder(r.id!);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final todayOnly = DateTime(today.year, today.month, today.day);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add_alert),
        label: const Text('Yaad Dahani Add'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: kGold))
          : RefreshIndicator(
              color: kGold,
              onRefresh: _load,
              child: _items.isEmpty
                  ? ListView(
                      children: const [
                        Padding(
                          padding: EdgeInsets.only(top: 80),
                          child: Center(
                            child: Text(
                              'Koi yaad dahani nahi.\nBill, kiraya, committee ki date add karein.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: kMuted),
                            ),
                          ),
                        ),
                      ],
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
                      children: _items.map((r) {
                        final dueOnly = DateTime(
                            r.dueDate.year, r.dueDate.month, r.dueDate.day);
                        final diff = dueOnly.difference(todayOnly).inDays;
                        final overdue = diff < 0;
                        final dueSoon = diff >= 0 && diff <= 3;
                        final borderColor = overdue
                            ? kRed
                            : dueSoon
                                ? kGold
                                : kSurface2;
                        final statusText = overdue
                            ? '${-diff} din guzar gaye!'
                            : diff == 0
                                ? 'Aaj hi dena hai!'
                                : '$diff din baqi';
                        return Card(
                          color: kSurface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(color: borderColor, width: 1.2),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        r.name,
                                        style: const TextStyle(
                                          color: kText,
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      rs(r.amount),
                                      style: const TextStyle(
                                        color: kGoldLight,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Date: ${prettyDate(r.dueDate)} • $statusText${r.monthly ? ' • Har mahine' : ''}',
                                  style: TextStyle(
                                    color: overdue ? kRed : kMuted,
                                    fontWeight: overdue
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: ElevatedButton.icon(
                                        onPressed: () => _paid(r),
                                        icon: const Icon(Icons.check),
                                        label: const Text('Ada Kar Diya'),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: kGold,
                                          foregroundColor: Colors.black,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline,
                                          color: kRed),
                                      onPressed: () => _delete(r),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Add reminder sheet
// ---------------------------------------------------------------------------

class AddReminderSheet extends StatefulWidget {
  const AddReminderSheet({super.key});

  @override
  State<AddReminderSheet> createState() => _AddReminderSheetState();
}

class _AddReminderSheetState extends State<AddReminderSheet> {
  final _nameCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  DateTime _date = DateTime.now().add(const Duration(days: 1));
  bool _monthly = true;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final amount = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Naam lazmi likhein.')),
      );
      return;
    }
    await AppDb.addReminder(ReminderItem(
      name: name,
      amount: amount,
      dueDate: _date,
      monthly: _monthly,
    ));
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Nayi Yaad Dahani',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: kGold,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Naam (masalan: Bijli ka bill)',
                prefixIcon: Icon(Icons.label, color: kGold),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Raqam (Rs)',
                prefixIcon: Icon(Icons.payments, color: kGold),
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_month, color: kGold),
              title: Text('Dene ki tareekh: ${prettyDate(_date)}'),
              trailing: TextButton(
                onPressed: _pickDate,
                child: const Text('Badlein'),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Har mahine dohrayein'),
              subtitle: const Text(
                'Ada karne par date agle mahine chali jayegi',
                style: TextStyle(color: kMuted),
              ),
              value: _monthly,
              activeThumbColor: kGold,
              onChanged: (v) => setState(() => _monthly = v),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: kGold,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Save Karein',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
