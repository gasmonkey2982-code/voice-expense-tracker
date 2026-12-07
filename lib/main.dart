import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:sqflite/sqflite.dart';

// ─────────────────────────────────────────────────────────────────────────────
// THEME TOKENS
// ─────────────────────────────────────────────────────────────────────────────

const Color kBg = Color(0xFF0A0A0F);
const Color kCard = Color(0xFF14141F);
const Color kCardAlt = Color(0xFF101018);
const Color kEmerald = Color(0xFF00E676);
const Color kViolet = Color(0xFF7C4DFF);
const Color kCoral = Color(0xFFFF5252);
const Color kBorder = Colors.white10;

class CategoryStyle {
  final Color color;
  final IconData icon;
  const CategoryStyle(this.color, this.icon);
}

const Map<String, CategoryStyle> kCategories = {
  'Food': CategoryStyle(Color(0xFFFFB74D), Icons.restaurant_rounded),
  'Transport': CategoryStyle(Color(0xFF4FC3F7), Icons.directions_car_filled_rounded),
  'Shopping': CategoryStyle(Color(0xFFBA68C8), Icons.shopping_bag_rounded),
  'Bills': CategoryStyle(Color(0xFF7986CB), Icons.receipt_long_rounded),
  'Health': CategoryStyle(Color(0xFF4DD0E1), Icons.favorite_rounded),
  'General': CategoryStyle(Color(0xFF90A4AE), Icons.category_rounded),
};

NumberFormat _makeInr(int digits) {
  try {
    return NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: digits);
  } catch (_) {
    return NumberFormat.currency(symbol: '₹', decimalDigits: digits);
  }
}

final NumberFormat _inr0 = _makeInr(0);
final NumberFormat _inr2 = _makeInr(2);

String money(double value) {
  final v = value.abs();
  final isWhole = (v - v.roundToDouble()).abs() < 0.005;
  final text = isWhole ? _inr0.format(v) : _inr2.format(v);
  return value < 0 ? '-$text' : text;
}

String _plainAmount(double value) {
  return (value - value.roundToDouble()).abs() < 0.005
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);
}

bool _isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

// ─────────────────────────────────────────────────────────────────────────────
// ENTRY POINT
// ─────────────────────────────────────────────────────────────────────────────

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: kBg,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
  ]);
  runApp(const VoiceExpenseApp());
}

class VoiceExpenseApp extends StatelessWidget {
  const VoiceExpenseApp({super.key});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: kBg,
      colorScheme: const ColorScheme.dark(
        primary: kEmerald,
        onPrimary: Colors.black,
        secondary: kViolet,
        surface: kCard,
        onSurface: Colors.white,
        error: kCoral,
      ),
    );

    return MaterialApp(
      title: 'Voice Wallet',
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(
          bodyColor: Colors.white,
          displayColor: Colors.white,
        ),
        splashColor: Colors.white10,
        highlightColor: Colors.transparent,
      ),
      home: const HomePage(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// MODEL
// ─────────────────────────────────────────────────────────────────────────────

class Expense {
  final int? id;
  final String title;
  final double amount;
  final String category;
  final DateTime date;

  const Expense({
    this.id,
    required this.title,
    required this.amount,
    required this.category,
    required this.date,
  });

  Expense copyWith({
    int? id,
    String? title,
    double? amount,
    String? category,
    DateTime? date,
  }) {
    return Expense(
      id: id ?? this.id,
      title: title ?? this.title,
      amount: amount ?? this.amount,
      category: category ?? this.category,
      date: date ?? this.date,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'id': id,
      'title': title,
      'amount': amount,
      'category': category,
      'date': date.millisecondsSinceEpoch,
    };
  }

  factory Expense.fromMap(Map<String, Object?> map) {
    return Expense(
      id: map['id'] as int?,
      title: (map['title'] as String?) ?? 'Expense',
      amount: (map['amount'] as num?)?.toDouble() ?? 0,
      category: (map['category'] as String?) ?? 'General',
      date: DateTime.fromMillisecondsSinceEpoch((map['date'] as int?) ?? 0),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// DATABASE
// ─────────────────────────────────────────────────────────────────────────────

class ExpenseDb {
  ExpenseDb._();

  static final ExpenseDb instance = ExpenseDb._();

  Database? _db;

  Future<Database> get _database async {
    if (_db != null) return _db!;
    final String dir = await getDatabasesPath();
    final String path = p.join(dir, 'voice_wallet.db');
    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (Database db, int version) async {
        await db.execute('''
          CREATE TABLE expenses (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            amount REAL NOT NULL,
            category TEXT NOT NULL,
            date INTEGER NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  Future<List<Expense>> fetchAll() async {
    final Database db = await _database;
    final List<Map<String, Object?>> rows =
        await db.query('expenses', orderBy: 'date DESC, id DESC');
    return rows.map(Expense.fromMap).toList();
  }

  Future<Expense> insert(Expense expense) async {
    final Database db = await _database;
    final Map<String, Object?> map = expense.toMap();
    final int id = await db.insert('expenses', map);
    return expense.copyWith(id: id);
  }

  Future<void> update(Expense expense) async {
    if (expense.id == null) return;
    final Database db = await _database;
    await db.update(
      'expenses',
      expense.toMap(),
      where: 'id = ?',
      whereArgs: <Object?>[expense.id],
    );
  }

  Future<void> delete(int id) async {
    final Database db = await _database;
    await db.delete('expenses', where: 'id = ?', whereArgs: <Object?>[id]);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// NLP PARSER
// ─────────────────────────────────────────────────────────────────────────────

class ParsedSpeech {
  final double? amount;
  final String category;
  final String title;

  const ParsedSpeech({
    required this.amount,
    required this.category,
    required this.title,
  });
}

class ExpenseNlp {
  ExpenseNlp._();

  static const Map<String, List<String>> _keywords = {
    'Food': [
      'coffee', 'tea', 'chai', 'lunch', 'dinner', 'breakfast', 'pizza',
      'burger', 'restaurant', 'food', 'snack', 'snacks', 'groceries',
      'grocery', 'meal', 'cafe', 'biryani', 'swiggy', 'zomato', 'juice',
      'drinks', 'sandwich', 'canteen', 'dosa', 'samosa', 'cake', 'milk',
      'bread', 'eggs',
    ],
    'Transport': [
      'petrol', 'diesel', 'fuel', 'cab', 'taxi', 'uber', 'ola', 'bus',
      'train', 'metro', 'auto', 'rickshaw', 'ride', 'parking', 'toll',
      'flight', 'ticket', 'transport', 'cng',
    ],
    'Shopping': [
      'clothes', 'clothing', 'shirt', 'shoes', 'amazon', 'flipkart',
      'shopping', 'dress', 'bag', 'mall', 'jeans', 'pants', 'gadget',
      'electronics', 'laptop', 'headphones', 'myntra',
    ],
    'Bills': [
      'electricity', 'bill', 'recharge', 'internet', 'wifi', 'water',
      'rent', 'phone', 'mobile', 'subscription', 'netflix', 'spotify',
      'emi', 'broadband', 'insurance', 'cylinder', 'gas', 'maintenance',
      'tax',
    ],
    'Health': [
      'medicine', 'medicines', 'doctor', 'pharmacy', 'hospital', 'gym',
      'health', 'tablet', 'medical', 'clinic', 'dentist', 'checkup',
      'lab',
    ],
  };

  static const Set<String> _stopWords = {
    'spent', 'spend', 'paid', 'pay', 'bought', 'buy', 'purchase',
    'purchased', 'for', 'on', 'at', 'in', 'to', 'of', 'the', 'a', 'an',
    'and', 'with', 'my', 'me', 'i', 'just', 'please', 'add', 'record',
    'note', 'today', 'yesterday', 'was', 'is', 'it', 'this', 'that',
    'rupees', 'rupee', 'rs', 'inr', 'about', 'around', 'only', 'from',
    'by', 'has', 'have', 'some', 'few', 'got', 'get', 'total',
  };

  static final RegExp _amountPattern = RegExp(
    r'(\d[\d,]*(?:\.\d{1,2})?)\s*(k|thousand|hundred)?',
    caseSensitive: false,
  );

  static ParsedSpeech parse(String input) {
    final String raw = input.trim();
    final String lower = raw.toLowerCase();

    double? amount;
    final Match? match = _amountPattern.firstMatch(lower);
    if (match != null) {
      final String numStr =
          (match.group(1) ?? '').replaceAll(',', '').trim();
      final String? suffix = match.group(2)?.toLowerCase();
      double? value = double.tryParse(numStr);
      if (value != null && value > 0) {
        if (suffix == 'k' || suffix == 'thousand') {
          value = value * 1000;
        } else if (suffix == 'hundred') {
          value = value * 100;
        }
        amount = value;
      }
    }

    final String category = _detectCategory(lower);
    final String title = _buildTitle(raw, category);

    return ParsedSpeech(amount: amount, category: category, title: title);
  }

  static String _detectCategory(String lower) {
    for (final MapEntry<String, List<String>> entry in _keywords.entries) {
      for (final String keyword in entry.value) {
        final RegExp re = RegExp(
          r'\b' + RegExp.escape(keyword) + r'\b',
          caseSensitive: false,
        );
        if (re.hasMatch(lower)) return entry.key;
      }
    }
    return 'General';
  }

  static String _buildTitle(String raw, String category) {
    String t = raw.toLowerCase();
    t = t.replaceAll(RegExp(r'[₹$]'), ' ');
    t = t.replaceAll(RegExp(r'\b(?:rs|inr|rupees?)\b'), ' ');
    t = t.replaceAll(RegExp(r'\d[\d,]*(?:\.\d{1,2})?'), ' ');
    t = t.replaceAll(RegExp(r'\b(?:k|thousand|hundred)\b'), ' ');
    t = t.replaceAll(RegExp(r'[^a-z\s]'), ' ');

    final List<String> words = t
        .split(RegExp(r'\s+'))
        .where((String w) => w.isNotEmpty && !_stopWords.contains(w))
        .take(4)
        .map<String>(
          (String w) => w[0].toUpperCase() + w.substring(1),
        )
        .toList();

    if (words.isEmpty) return category;
    return words.join(' ');
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// HOME PAGE
// ─────────────────────────────────────────────────────────────────────────────

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final ExpenseDb _db = ExpenseDb.instance;
  final SpeechToText _speech = SpeechToText();

  List<Expense> _expenses = <Expense>[];
  bool _loading = true;

  bool _isListening = false;
  bool _speechInitialized = false;
  bool _sessionHandled = true;
  String _liveText = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _speech.stop();
    super.dispose();
  }

  // ── DATA ───────────────────────────────────────────────────────────────────

  Future<void> _load() async {
    try {
      final List<Expense> data = await _db.fetchAll();
      if (!mounted) return;
      setState(() {
        _expenses = data;
        _sortExpenses();
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      _toast(
        'Could not load expenses',
        icon: Icons.error_outline_rounded,
        color: kCoral,
      );
    }
  }

  void _sortExpenses() {
    _expenses.sort((Expense a, Expense b) {
      final int byDate = b.date.compareTo(a.date);
      if (byDate != 0) return byDate;
      return (b.id ?? 0).compareTo(a.id ?? 0);
    });
  }

  Future<void> _saveExpense(Expense expense) async {
    final Expense saved = await _db.insert(expense);
    if (!mounted) return;
    setState(() {
      _expenses.add(saved);
      _sortExpenses();
    });
    HapticFeedback.lightImpact();
    _toast(
      '${saved.title} • ${money(saved.amount)} saved',
      icon: Icons.check_circle_rounded,
      color: kEmerald,
    );
  }

  Future<void> _deleteExpense(Expense expense) async {
    if (expense.id == null) return;
    setState(() {
      _expenses.removeWhere((Expense e) => e.id == expense.id);
    });
    HapticFeedback.mediumImpact();
    await _db.delete(expense.id!);
    if (!mounted) return;

    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: kCard,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 118),
        elevation: 0,
        duration: const Duration(seconds: 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: kBorder),
        ),
        content: Text(
          'Deleted "${expense.title}"',
          style: GoogleFonts.inter(
            fontSize: 13.5,
            color: Colors.white,
            fontWeight: FontWeight.w500,
          ),
        ),
        action: SnackBarAction(
          label: 'Undo',
          textColor: kEmerald,
          onPressed: () => _restoreExpense(expense),
        ),
      ),
    );
  }

  Future<void> _restoreExpense(Expense expense) async {
    final Expense restored = await _db.insert(expense);
    if (!mounted) return;
    setState(() {
      _expenses.add(restored);
      _sortExpenses();
    });
    _toast('Restored', icon: Icons.restore_rounded, color: kEmerald);
  }

  // ── SPEECH ─────────────────────────────────────────────────────────────────

  Future<void> _toggleListening() async {
    HapticFeedback.mediumImpact();

    if (_isListening) {
      await _commitTranscript(_liveText);
      return;
    }

    final PermissionStatus permission = await Permission.microphone.request();
    if (!permission.isGranted) {
      _toast(
        'Microphone permission is required',
        icon: Icons.mic_off_rounded,
        color: kCoral,
      );
      return;
    }

    if (!_speechInitialized) {
      try {
        _speechInitialized = await _speech.initialize(
          onStatus: (String status) {
            if (!mounted) return;
            if ((status == 'done' || status == 'notListening') &&
                _isListening) {
              _commitTranscript(_liveText);
            }
          },
          onError: (dynamic error) {
            if (!mounted) return;
            _sessionHandled = true;
            setState(() {
              _isListening = false;
              _liveText = '';
            });
            _toast(
              'Speech error. Please try again.',
              icon: Icons.error_outline_rounded,
              color: kCoral,
            );
          },
        );
      } catch (_) {
        _speechInitialized = false;
      }
    }

    if (!_speechInitialized) {
      _toast(
        'Speech recognition unavailable on this device',
        icon: Icons.mic_off_rounded,
        color: kCoral,
      );
      return;
    }

    _sessionHandled = false;
    setState(() {
      _isListening = true;
      _liveText = '';
    });

    await _speech.listen(
      onResult: (dynamic result) {
        if (!mounted) return;
        final String words = result.recognizedWords as String;
        setState(() => _liveText = words);
        if (result.finalResult == true && _isListening) {
          _commitTranscript(words);
        }
      },
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 5),
    );
  }

  Future<void> _commitTranscript(String raw) async {
    if (_sessionHandled) return;
    _sessionHandled = true;

    final String text = raw.trim();
    await _speech.stop();
    if (!mounted) return;

    setState(() {
      _isListening = false;
      _liveText = '';
    });

    if (text.isEmpty) {
      _toast(
        "Didn't catch that — try again",
        icon: Icons.hearing_disabled_rounded,
        color: kCoral,
      );
      return;
    }

    await _processTranscript(text);
  }

  Future<void> _processTranscript(String text) async {
    final ParsedSpeech parsed = ExpenseNlp.parse(text);

    if (parsed.amount != null && parsed.amount! > 0) {
      await _saveExpense(
        Expense(
          title: parsed.title,
          amount: parsed.amount!,
          category: parsed.category,
          date: DateTime.now(),
        ),
      );
      return;
    }

    await _openEditor(
      prefillTitle: parsed.title,
      prefillCategory: parsed.category,
      focusAmount: true,
    );
  }

  // ── EDITOR ─────────────────────────────────────────────────────────────────

  Future<void> _openEditor({
    Expense? existing,
    String? prefillTitle,
    String? prefillCategory,
    bool focusAmount = false,
  }) async {
    final _EditorResult? result = await showModalBottomSheet<_EditorResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (BuildContext _) => _ExpenseEditorSheet(
        existing: existing,
        initialTitle: prefillTitle,
        initialCategory: prefillCategory,
        focusAmount: focusAmount,
      ),
    );

    if (!mounted || result == null) return;

    if (result.deleted) {
      if (existing != null) await _deleteExpense(existing);
      return;
    }

    final Expense? expense = result.expense;
    if (expense == null) return;

    if (existing != null && existing.id != null) {
      final Expense updated = expense.copyWith(id: existing.id);
      await _db.update(updated);
      if (!mounted) return;
      setState(() {
        final int index =
            _expenses.indexWhere((Expense e) => e.id == updated.id);
        if (index >= 0) _expenses[index] = updated;
        _sortExpenses();
      });
      _toast('Expense updated', icon: Icons.edit_rounded, color: kViolet);
    } else {
      await _saveExpense(expense);
    }
  }

  // ── FEEDBACK ───────────────────────────────────────────────────────────────

  void _toast(
    String message, {
    IconData icon = Icons.check_circle_rounded,
    Color color = kEmerald,
  }) {
    if (!mounted) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: kCard,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 118),
        elevation: 0,
        duration: const Duration(seconds: 2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: kBorder),
        ),
        content: Row(
          children: <Widget>[
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  color: Colors.white,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── BUILD ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            _buildHeader(),
            Expanded(
              child: _loading
                  ? const Center(
                      child: SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: kViolet,
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      color: kEmerald,
                      backgroundColor: kCard,
                      child: _buildBody(),
                    ),
            ),
            _buildDock(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
      child: Row(
        children: <Widget>[
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              gradient: const LinearGradient(
                colors: <Color>[Color(0xFF9E7CFF), kViolet],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: kViolet.withValues(alpha: 0.35),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: const Icon(
              Icons.graphic_eq_rounded,
              color: Colors.white,
              size: 21,
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Voice Wallet',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                DateFormat('EEEE, d MMMM').format(DateTime.now()),
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  color: Colors.white38,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: kCard,
              borderRadius: BorderRadius.circular(100),
              border: Border.all(color: kBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.cloud_off_rounded,
                  size: 13,
                  color: Colors.white54,
                ),
                const SizedBox(width: 6),
                Text(
                  'ON-DEVICE',
                  style: GoogleFonts.inter(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: Colors.white54,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    final DateTime now = DateTime.now();
    final Map<String, List<Expense>> groups = <String, List<Expense>>{
      'Today': <Expense>[],
      'Yesterday': <Expense>[],
      'Earlier': <Expense>[],
    };

    for (final Expense e in _expenses) {
      if (_isSameDay(e.date, now)) {
        groups['Today']!.add(e);
      } else if (_isSameDay(e.date, now.subtract(const Duration(days: 1)))) {
        groups['Yesterday']!.add(e);
      } else {
        groups['Earlier']!.add(e);
      }
    }

    final List<Widget> children = <Widget>[
      const SizedBox(height: 4),
      _buildDashboard(),
      const SizedBox(height: 26),
    ];

    if (_expenses.isEmpty) {
      children.add(_buildEmptyState());
    } else {
      for (final String key in const <String>[
        'Today',
        'Yesterday',
        'Earlier',
      ]) {
        final List<Expense> items = groups[key]!;
        if (items.isEmpty) continue;
        final double total = items.fold<double>(
          0,
          (double sum, Expense e) => sum + e.amount,
        );
        children.add(_sectionHeader(key, total));
        children.addAll(items.map(_transactionTile));
        children.add(const SizedBox(height: 14));
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      children: children,
    );
  }

  Widget _buildDashboard() {
    final DateTime now = DateTime.now();
    final List<Expense> monthly = _expenses
        .where((Expense e) => e.date.year == now.year && e.date.month == now.month)
        .toList();

    final double total = monthly.fold<double>(
      0,
      (double sum, Expense e) => sum + e.amount,
    );

    final Map<String, double> byCategory = <String, double>{};
    for (final Expense e in monthly) {
      byCategory[e.category] = (byCategory[e.category] ?? 0) + e.amount;
    }

    final List<MapEntry<String, double>> entries = byCategory.entries
        .where((MapEntry<String, double> e) => e.value > 0)
        .toList()
      ..sort(
        (MapEntry<String, double> a, MapEntry<String, double> b) =>
            b.value.compareTo(a.value),
      );

    return Container(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: kBorder),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFF1D1A31),
            Color(0xFF15151F),
            Color(0xFF101016),
          ],
          stops: <double>[0.0, 0.52, 1.0],
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: 34,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const _StatusBadge(),
              const Spacer(),
              Text(
                DateFormat('MMM yyyy').format(now).toUpperCase(),
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: Colors.white38,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Text(
            'TOTAL SPENDING',
            style: GoogleFonts.inter(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.8,
              color: Colors.white38,
            ),
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              money(total),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 44,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                height: 1.0,
                letterSpacing: -1.6,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          ClipRRect(
            borderRadius: BorderRadius.circular(100),
            child: SizedBox(
              height: 9,
              child: entries.isEmpty
                  ? Container(
                      color: Colors.white.withValues(alpha: 0.06),
                    )
                  : Row(
                      children: List<Widget>.generate(entries.length, (int i) {
                        final MapEntry<String, double> entry = entries[i];
                        final Color color =
                            (kCategories[entry.key] ?? kCategories['General']!)
                                .color;
                        final int flex =
                            ((entry.value / total) * 1000).round().clamp(1, 1000);
                        return Expanded(
                          flex: flex,
                          child: Container(
                            margin: EdgeInsets.only(
                              right: i == entries.length - 1 ? 0 : 2,
                            ),
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(100),
                            ),
                          ),
                        );
                      }),
                    ),
            ),
          ),
          if (entries.isNotEmpty) ...<Widget>[
            const SizedBox(height: 16),
            Wrap(
              spacing: 14,
              runSpacing: 9,
              children: entries.map((MapEntry<String, double> entry) {
                final Color color =
                    (kCategories[entry.key] ?? kCategories['General']!).color;
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: color.withValues(alpha: 0.5),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      entry.key,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: Colors.white54,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionHeader(String label, double total) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, top: 2),
      child: Row(
        children: <Widget>[
          Text(
            label.toUpperCase(),
            style: GoogleFonts.inter(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
              color: Colors.white38,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              height: 1,
              color: Colors.white.withValues(alpha: 0.06),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            money(total),
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Colors.white38,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _transactionTile(Expense expense) {
    final CategoryStyle style =
        kCategories[expense.category] ?? kCategories['General']!;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Dismissible(
        key: ValueKey<String>('expense-${expense.id}'),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 22),
          decoration: BoxDecoration(
            color: kCoral.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Icon(
            Icons.delete_outline_rounded,
            color: Colors.white,
            size: 22,
          ),
        ),
        onDismissed: (DismissDirection _) => _deleteExpense(expense),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _openEditor(existing: expense),
            child: Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: kCard,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: kBorder),
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: style.color.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: style.color.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Icon(style.icon, color: style.color, size: 20),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          expense.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${expense.category} • ${DateFormat.jm().format(expense.date)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            color: Colors.white38,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    money(expense.amount),
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 44),
      child: Column(
        children: <Widget>[
          Container(
            width: 70,
            height: 70,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: kViolet.withValues(alpha: 0.08),
              border: Border.all(color: kViolet.withValues(alpha: 0.22)),
            ),
            child: const Icon(
              Icons.mic_none_rounded,
              color: kViolet,
              size: 28,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'No expenses yet',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Tap the orb and say\n"Spent 250 rupees on petrol"',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              color: Colors.white38,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDock() {
    final double bottomInset = MediaQuery.of(context).padding.bottom;

    return Container(
      padding: EdgeInsets.only(bottom: bottomInset + 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.bottomCenter,
            child: _isListening
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: _ListeningPill(text: _liveText),
                  )
                : const SizedBox(width: double.infinity, height: 0),
          ),
          SizedBox(
            height: 140,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: <Widget>[
                VoiceOrb(
                  listening: _isListening,
                  onTap: _toggleListening,
                ),
                Positioned(
                  right: 34,
                  child: _QuickAddButton(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _openEditor();
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// WIDGETS — STATUS BADGE
// ─────────────────────────────────────────────────────────────────────────────

class _StatusBadge extends StatefulWidget {
  const _StatusBadge();

  @override
  State<_StatusBadge> createState() => _StatusBadgeState();
}

class _StatusBadgeState extends State<_StatusBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: kEmerald.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: kEmerald.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AnimatedBuilder(
            animation: _controller,
            builder: (BuildContext context, Widget? _) {
              final double v = _controller.value;
              return Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: kEmerald,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: kEmerald.withValues(alpha: 0.35 + 0.45 * v),
                      blurRadius: 4 + 6 * v,
                      spreadRadius: 1 + 2 * v,
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(width: 7),
          Text(
            'Offline AI Ready',
            style: GoogleFonts.inter(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: kEmerald,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// WIDGETS — VOICE ORB
// ─────────────────────────────────────────────────────────────────────────────

class VoiceOrb extends StatefulWidget {
  final bool listening;
  final VoidCallback onTap;

  const VoiceOrb({
    super.key,
    required this.listening,
    required this.onTap,
  });

  @override
  State<VoiceOrb> createState() => _VoiceOrbState();
}

class _VoiceOrbState extends State<VoiceOrb> with TickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  late final AnimationController _ripple = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    _ripple.dispose();
    super.dispose();
  }

  Widget _ring(double t, Color color) {
    final double size = 90 + 42 * t;
    final double fade = 1 - t;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: 0.06 * fade),
        border: Border.all(
          color: color.withValues(alpha: 0.38 * fade),
          width: 1.4,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Color accent = widget.listening ? kCoral : kViolet;

    return SizedBox(
      width: 132,
      height: 132,
      child: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[_pulse, _ripple]),
        builder: (BuildContext context, Widget? _) {
          final double p = 0.5 - 0.5 * math.cos(_pulse.value * math.pi * 2);
          final double t = _ripple.value;

          return Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: <Widget>[
              _ring(t % 1.0, accent),
              _ring((t + 0.5) % 1.0, accent),
              Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: accent.withValues(alpha: 0.28 + 0.30 * p),
                      blurRadius: 24 + 18 * p,
                      spreadRadius: 2 + 4 * p,
                    ),
                  ],
                ),
              ),
              Transform.scale(
                scale: 1.0 + (widget.listening ? 0.06 : 0.03) * p,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onTap,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOut,
                    width: 90,
                    height: 90,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: widget.listening
                            ? const <Color>[
                                Color(0xFFFF7A7A),
                                kCoral,
                                Color(0xFFD32F2F),
                              ]
                            : const <Color>[
                                Color(0xFFA78BFF),
                                kViolet,
                                Color(0xFF4A2BD6),
                              ],
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.22),
                        width: 1.2,
                      ),
                    ),
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: Icon(
                          widget.listening
                              ? Icons.stop_rounded
                              : Icons.mic_rounded,
                          key: ValueKey<bool>(widget.listening),
                          color: Colors.white,
                          size: 34,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// WIDGETS — QUICK ADD + LISTENING PILL
// ─────────────────────────────────────────────────────────────────────────────

class _QuickAddButton extends StatelessWidget {
  final VoidCallback onTap;

  const _QuickAddButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(
          color: kCard,
          shape: BoxShape.circle,
          border: Border.all(color: kBorder),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: const Icon(
          Icons.add_rounded,
          color: Colors.white70,
          size: 25,
        ),
      ),
    );
  }
}

class _ListeningPill extends StatelessWidget {
  final String text;

  const _ListeningPill({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 330),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: kCard,
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: kViolet.withValues(alpha: 0.35)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: kViolet.withValues(alpha: 0.16),
            blurRadius: 22,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: kViolet,
              backgroundColor: Color(0x337C4DFF),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              text.trim().isEmpty ? 'Listening…' : text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: Colors.white,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// EDITOR SHEET
// ─────────────────────────────────────────────────────────────────────────────

class _EditorResult {
  final Expense? expense;
  final bool deleted;

  const _EditorResult.save(this.expense) : deleted = false;
  const _EditorResult.delete()
      : expense = null,
        deleted = true;
}

class _ExpenseEditorSheet extends StatefulWidget {
  final Expense? existing;
  final String? initialTitle;
  final String? initialCategory;
  final bool focusAmount;

  const _ExpenseEditorSheet({
    this.existing,
    this.initialTitle,
    this.initialCategory,
    this.focusAmount = false,
  });

  @override
  State<_ExpenseEditorSheet> createState() => _ExpenseEditorSheetState();
}

class _ExpenseEditorSheetState extends State<_ExpenseEditorSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _amountCtrl;
  late String _category;
  late DateTime _date;
  String? _error;

  @override
  void initState() {
    super.initState();
    final Expense? existing = widget.existing;

    _amountCtrl = TextEditingController(
      text: existing != null ? _plainAmount(existing.amount) : '',
    );
    _titleCtrl = TextEditingController(
      text: existing?.title ?? widget.initialTitle ?? '',
    );
    _category = existing?.category ?? widget.initialCategory ?? 'General';
    if (!kCategories.containsKey(_category)) _category = 'General';
    _date = existing?.date ?? DateTime.now();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      builder: (BuildContext context, Widget? child) {
        return Theme(
          data: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorScheme: const ColorScheme.dark(
              primary: kEmerald,
              onPrimary: Colors.black,
              surface: kCard,
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
  }

  void _submit() {
    final double? amount = double.tryParse(_amountCtrl.text.trim());
    if (amount == null || amount <= 0) {
      HapticFeedback.heavyImpact();
      setState(() => _error = 'Please enter a valid amount');
      return;
    }
    final String title = _titleCtrl.text.trim().isEmpty
        ? _category
        : _titleCtrl.text.trim();

    Navigator.of(context).pop(
      _EditorResult.save(
        Expense(
          id: widget.existing?.id,
          title: title,
          amount: amount,
          category: _category,
          date: _date,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isEdit = widget.existing != null;
    final double keyboard = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: Container(
        decoration: const BoxDecoration(
          color: kCardAlt,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: Color(0x1FFFFFFF))),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: <Widget>[
                    Text(
                      isEdit ? 'Edit Expense' : 'New Expense',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const Spacer(),
                    if (isEdit)
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.mediumImpact();
                          Navigator.of(context)
                              .pop(const _EditorResult.delete());
                        },
                        child: Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: kCoral.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: kCoral.withValues(alpha: 0.3),
                            ),
                          ),
                          child: const Icon(
                            Icons.delete_outline_rounded,
                            color: kCoral,
                            size: 18,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  decoration: BoxDecoration(
                    color: kCard,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _error == null
                          ? kBorder
                          : kCoral.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      Text(
                        '₹',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          color: Colors.white54,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _amountCtrl,
                          autofocus: widget.focusAmount,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: <TextInputFormatter>[
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[0-9.]'),
                            ),
                          ],
                          onChanged: (String _) {
                            if (_error != null) {
                              setState(() => _error = null);
                            }
                          },
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            hintText: '0',
                            hintStyle: GoogleFonts.plusJakartaSans(
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              color: Colors.white24,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, left: 4),
                    child: Text(
                      _error!,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: kCoral,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                TextField(
                  controller: _titleCtrl,
                  textCapitalization: TextCapitalization.words,
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Title',
                    labelStyle: GoogleFonts.inter(
                      fontSize: 13,
                      color: Colors.white38,
                    ),
                    filled: true,
                    fillColor: kCard,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: kBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: kBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: kEmerald.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'CATEGORY',
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.3,
                    color: Colors.white38,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: kCategories.keys.map((String name) {
                    final CategoryStyle style = kCategories[name]!;
                    final bool selected = _category == name;
                    return GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _category = name);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? style.color.withValues(alpha: 0.16)
                              : kCard,
                          borderRadius: BorderRadius.circular(100),
                          border: Border.all(
                            color: selected
                                ? style.color.withValues(alpha: 0.6)
                                : kBorder,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              style.icon,
                              size: 15,
                              color: selected ? style.color : Colors.white38,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              name,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: selected
                                    ? Colors.white
                                    : Colors.white54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),
                GestureDetector(
                  onTap: _pickDate,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: kCard,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: kBorder),
                    ),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.calendar_today_rounded,
                          size: 16,
                          color: Colors.white54,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          DateFormat('d MMM yyyy').format(_date),
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            color: Colors.white,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const Spacer(),
                        const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: Colors.white38,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton(
                    onPressed: _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kEmerald,
                      foregroundColor: Colors.black,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    child: Text(
                      isEdit ? 'Update Expense' : 'Save Expense',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.black,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
