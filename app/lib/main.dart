import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models/void_models.dart';
import 'services/void_client.dart';
import 'widgets/void_background.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF03050A),
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  runApp(const VoidSystemApp());
}

class VoidSystemApp extends StatelessWidget {
  const VoidSystemApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VOID SYSTEM PRO',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF03050A),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF38BDF8),
          secondary: Color(0xFFDC2626),
          surface: Color(0xFF0C1220),
          error: Color(0xFFF87171),
        ),
        useMaterial3: true,
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: VoidHomePage(),
      ),
    );
  }
}

class VoidHomePage extends StatefulWidget {
  const VoidHomePage({super.key});

  @override
  State<VoidHomePage> createState() => _VoidHomePageState();
}

class _VoidHomePageState extends State<VoidHomePage> with WidgetsBindingObserver {
  final VoidClient _client = VoidClient();
  final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  int _tabIndex = 0;
  bool _splitMode = false;

  String _logLevel = 'ALL';
  String _logSearch = '';
  bool _fixArabicMode = true;
  bool _invertBotMode = true;
  bool _autoScroll = true;
  bool _showJumpBottom = false;
  int _unreadErrors = 0;
  int _lastSeenLogId = 0;
  final ScrollController _consoleScroll = ScrollController();
  final TextEditingController _logSearchCtrl = TextEditingController();

  String _fileSearch = '';
  String _typeFilter = 'ALL';
  bool _treeMode = false;
  final Set<String> _collapsedFolders = {};
  final TextEditingController _fileSearchCtrl = TextEditingController();

  final List<EditorTab> _openTabs = [];
  String _activeTabPath = '';
  bool _showFindBar = false;
  bool _showRenameRow = false;
  String? _selectedBackupId;
  String _editorFeedback = '';
  bool _editorFeedbackError = false;
  List<({int start, int end})> _findMatches = [];
  int _findIndex = -1;

  final TextEditingController _codeCtrl = TextEditingController();
  final TextEditingController _findCtrl = TextEditingController();
  final TextEditingController _replaceCtrl = TextEditingController();
  final TextEditingController _renameCtrl = TextEditingController();
  final ScrollController _editorScroll = ScrollController();
  final ScrollController _lineNumScroll = ScrollController();
  bool _syncingProgrammatic = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _client.addListener(_onClientUpdate);

    _consoleScroll.addListener(() {
      if (!_consoleScroll.hasClients) return;
      final dist = _consoleScroll.position.maxScrollExtent - _consoleScroll.offset;
      final shouldShow = dist >= 60;
      if (shouldShow != _showJumpBottom) {
        setState(() => _showJumpBottom = shouldShow);
      }
    });

    _editorScroll.addListener(() {
      if (_lineNumScroll.hasClients && _editorScroll.hasClients) {
        final target = _editorScroll.offset.clamp(
          0.0,
          _lineNumScroll.position.maxScrollExtent,
        );
        _lineNumScroll.jumpTo(target);
      }
    });

    _codeCtrl.addListener(() {
      if (_syncingProgrammatic) return;
      final tab = _activeTab;
      if (tab != null && tab.content != _codeCtrl.text) {
        tab.content = _codeCtrl.text;
        setState(() {});
      }
    });

    _initSavedSettings();
  }

  Future<void> _initSavedSettings() async {
    final savedUrl = await _prefs.getString('void_url') ?? 'http://127.0.0.1:3030';
    final savedToken = await _prefs.getString('void_token') ?? '';
    final savedSaver = await _prefs.getBool('void_data_saver') ?? false;

    _client.updateConfig(
      url: savedUrl,
      authToken: savedToken,
      dataSaver: savedSaver,
    );
    await _client.connect();
    try {
      await _client.fetchFiles(force: true);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_client.wsConnected) {
      _client.reconnectNow();
    }
  }

  void _onClientUpdate() {
    if (!mounted) return;
    if (_client.logs.isNotEmpty) {
      final latestId = _client.logs.last.id;
      if (latestId > _lastSeenLogId) {
        if (_tabIndex != 0 && !_splitMode) {
          final addedErrs = _client.logs
              .where((l) => l.id > _lastSeenLogId && l.level == 'error')
              .length;
          _unreadErrors += addedErrs;
        }
        _lastSeenLogId = latestId;
        if (_autoScroll && (_tabIndex == 0 || _splitMode)) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _scrollConsoleBottom());
        }
      }
    }
    if (_tabIndex == 1 && _client.filesDirty && !_client.loadingFiles && _client.wsConnected) {
      _client.fetchFiles().catchError((_) {});
    }
    setState(() {});
  }

  void _scrollConsoleBottom() {
    if (_consoleScroll.hasClients) {
      _consoleScroll.jumpTo(_consoleScroll.position.maxScrollExtent);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _client.removeListener(_onClientUpdate);
    _client.dispose();
    _consoleScroll.dispose();
    _logSearchCtrl.dispose();
    _fileSearchCtrl.dispose();
    _codeCtrl.dispose();
    _findCtrl.dispose();
    _replaceCtrl.dispose();
    _renameCtrl.dispose();
    _editorScroll.dispose();
    _lineNumScroll.dispose();
    super.dispose();
  }

  EditorTab? get _activeTab {
    for (final t in _openTabs) {
      if (t.path == _activeTabPath) return t;
    }
    return null;
  }

  void _toast(String msg, {Color color = const Color(0xFF38BDF8)}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          backgroundColor: const Color(0xFF0E1629),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: color.withAlpha(150)),
          ),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 2200),
        ),
      );
  }

  String _formatUptime(int sec) {
    if (sec <= 0) return '0ث';
    final h = sec ~/ 3600;
    final m = (sec % 3600) ~/ 60;
    final s = sec % 60;
    if (h > 0) return '$hس $mد';
    if (m > 0) return '$mد $sث';
    return '$sث';
  }

  String _displayLogText(LogEntry l) {
    final base = _fixArabicMode ? l.text : l.rawText;
    if (l.isFromBot && !_invertBotMode) {
      return VoidClient.invertBotDisplayText(base);
    }
    return base;
  }

  Future<void> _confirmAndDelete(String targetPath, {bool isDir = false}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF0E1628),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: const Color(0xFFF87171).withAlpha(130)),
          ),
          title: Text(isDir ? '🗑️ حذف المجلد نهائياً' : '🗑️ حذف الملف نهائياً'),
          content: Text(
            isDir
                ? 'هل أنت متأكد من حذف المجلد "$targetPath" وكل الملفات اللي جواه نهائياً؟'
                : 'هل أنت متأكد من حذف "$targetPath" نهائياً؟',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حذف نهائي'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;

    try {
      await _client.deletePath(targetPath);
      _openTabs.removeWhere((t) => t.path == targetPath || t.path.startsWith('$targetPath/'));
      if (!_openTabs.any((t) => t.path == _activeTabPath)) {
        if (_openTabs.isEmpty) {
          _activeTabPath = '';
          _syncingProgrammatic = true;
          _codeCtrl.clear();
          _syncingProgrammatic = false;
        } else {
          _switchToTab(_openTabs.first.path);
        }
      }
      await _client.fetchFiles(force: true);
      _toast('🗑️ تم حذف $targetPath بنجاح', color: const Color(0xFFFBBF24));
    } catch (e) {
      _toast('❌ فشل الحذف: $e', color: const Color(0xFFF87171));
    }
  }

  Future<void> _showBinaryInfoDialog(String filePath, String sizeKB, {bool isDir = false}) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: const Color(0xFF0E1628),
          title: Text(isDir ? '📁 مجلد' : '📦 ملف وسائط / ثنائي'),
          content: Text(
            isDir
                ? 'المسار: $filePath\nده مجلد نظام ومش بيتفتح في محرر الأكواد، تقدر تحذفه لو حابب.'
                : 'المسار: $filePath\nالحجم: $sizeKB KB\nده ملف صورة أو كاش أو بيانات ثنائية ومش نص برمجي.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
              onPressed: () {
                Navigator.pop(ctx);
                _confirmAndDelete(filePath, isDir: isDir);
              },
              child: const Text('🗑️ حذف'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openFileTab(ProjectFile item) async {
    if (item.isDir) {
      await _showBinaryInfoDialog(item.path, item.sizeKB, isDir: true);
      return;
    }

    final existing = _openTabs.where((t) => t.path == item.path).toList();
    if (existing.isNotEmpty) {
      setState(() => _tabIndex = 2);
      _switchToTab(item.path);
      return;
    }

    try {
      final data = await _client.fetchFileContent(item.path);
      if (data['isBinary'] == true) {
        await _showBinaryInfoDialog(
          (data['path'] ?? item.path).toString(),
          (data['sizeKB'] ?? item.sizeKB).toString(),
          isDir: data['isDir'] == true,
        );
        return;
      }

      setState(() => _tabIndex = 2);
      final content = (data['content'] ?? '').toString();
      final backups = (data['backups'] as List<dynamic>? ?? [])
          .map((e) => BackupItem.fromJson(e as Map<String, dynamic>))
          .toList();
      final tab = EditorTab(
        path: (data['path'] ?? item.path).toString(),
        content: content,
        savedContent: content,
        backups: backups,
      );
      _openTabs.add(tab);
      _switchToTab(tab.path);
    } catch (err) {
      _toast('❌ تعذر فتح الملف: $err', color: const Color(0xFFF87171));
    }
  }

  void _switchToTab(String path) {
    _activeTabPath = path;
    final tab = _activeTab;
    if (tab == null) {
      setState(() {});
      return;
    }
    _syncingProgrammatic = true;
    _codeCtrl.text = tab.content;
    _renameCtrl.text = tab.path;
    _syncingProgrammatic = false;
    _selectedBackupId = tab.backups.isNotEmpty ? tab.backups.first.id : null;
    _editorFeedback = '';
    _recomputeMatches();
    setState(() {});
  }

  Future<void> _closeTab(String path) async {
    final idx = _openTabs.indexWhere((t) => t.path == path);
    if (idx == -1) return;
    final tab = _openTabs[idx];
    if (tab.isDirty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF0E1628),
            title: const Text('تعديلات غير محفوظة'),
            content: Text('الملف ${tab.fileName} به تعديلات لم تُحفظ. هل تريد الإغلاق؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('إغلاق بدون حفظ', style: TextStyle(color: Color(0xFFF87171))),
              ),
            ],
          ),
        ),
      );
      if (ok != true) return;
    }
    _openTabs.removeAt(idx);
    if (_activeTabPath == path) {
      if (_openTabs.isEmpty) {
        _activeTabPath = '';
        _syncingProgrammatic = true;
        _codeCtrl.clear();
        _syncingProgrammatic = false;
      } else {
        final nextIdx = idx < _openTabs.length ? idx : _openTabs.length - 1;
        _switchToTab(_openTabs[nextIdx].path);
        return;
      }
    }
    setState(() {});
  }

  Future<void> _saveCurrentFile() async {
    final tab = _activeTab;
    if (tab == null) return;
    setState(() => _editorFeedback = '');
    try {
      final backups = await _client.saveFile(tab.path, tab.content);
      tab.savedContent = tab.content;
      tab.backups = backups;
      _selectedBackupId = backups.isNotEmpty ? backups.first.id : null;
      setState(() {
        _editorFeedback = '✅ تم فحص الصياغة وحفظ الملف بنجاح (مع نسخة احتياطية).';
        _editorFeedbackError = false;
      });
      _toast('💾 تم حفظ ${tab.fileName}', color: const Color(0xFF34D399));
      _client.fetchFiles(force: true).catchError((_) {});
    } catch (err) {
      setState(() {
        _editorFeedback = '❌ لم يتم الحفظ:\n$err';
        _editorFeedbackError = true;
      });
      _toast('❌ خطأ أثناء الحفظ أو الصياغة', color: const Color(0xFFF87171));
    }
  }

  Future<void> _renameCurrentFile() async {
    final tab = _activeTab;
    if (tab == null) return;
    final newPath = _renameCtrl.text.trim();
    if (newPath.isEmpty || newPath == tab.path) return;
    try {
      final res = await _client.renameFile(tab.path, newPath);
      final updatedPath = (res['newPath'] ?? newPath).toString();
      final backups = (res['backups'] as List<dynamic>? ?? [])
          .map((e) => BackupItem.fromJson(e as Map<String, dynamic>))
          .toList();
      tab.path = updatedPath;
      tab.backups = backups;
      _activeTabPath = updatedPath;
      _selectedBackupId = backups.isNotEmpty ? backups.first.id : null;
      setState(() {
        _showRenameRow = false;
        _editorFeedback = '✅ تم تغيير المسار إلى: $updatedPath';
        _editorFeedbackError = false;
      });
      _toast('✏️ تم تغيير اسم الملف', color: const Color(0xFF34D399));
      _client.fetchFiles(force: true).catchError((_) {});
    } catch (err) {
      setState(() {
        _editorFeedback = '❌ فشل تغيير الاسم: $err';
        _editorFeedbackError = true;
      });
    }
  }

  Future<void> _restoreSelectedBackup() async {
    final tab = _activeTab;
    if (tab == null) return;
    try {
      final restored = await _client.restoreBackup(tab.path, _selectedBackupId ?? '');
      tab.content = restored;
      tab.savedContent = restored;
      _syncingProgrammatic = true;
      _codeCtrl.text = restored;
      _syncingProgrammatic = false;
      setState(() {
        _editorFeedback = '✅ تم استرجاع النسخة الاحتياطية المختارة.';
        _editorFeedbackError = false;
      });
      _toast('↩️ تم استرجاع النسخة الاحتياطية', color: const Color(0xFFFBBF24));
    } catch (err) {
      setState(() {
        _editorFeedback = '❌ $err';
        _editorFeedbackError = true;
      });
    }
  }

  void _recomputeMatches() {
    final q = _findCtrl.text;
    _findMatches = [];
    _findIndex = -1;
    if (q.isEmpty) {
      setState(() {});
      return;
    }
    final textLower = _codeCtrl.text.toLowerCase();
    final qLower = q.toLowerCase();
    var pos = 0;
    while (true) {
      final found = textLower.indexOf(qLower, pos);
      if (found == -1) break;
      _findMatches.add((start: found, end: found + q.length));
      pos = found + q.length;
    }
    if (_findMatches.isNotEmpty) {
      _jumpToMatch(0);
    } else {
      setState(() {});
    }
  }

  void _jumpToMatch(int idx) {
    if (_findMatches.isEmpty) return;
    _findIndex = ((idx % _findMatches.length) + _findMatches.length) % _findMatches.length;
    final m = _findMatches[_findIndex];
    _codeCtrl.selection = TextSelection(baseOffset: m.start, extentOffset: m.end);
    final lineIdx = '\n'.allMatches(_codeCtrl.text.substring(0, m.start)).length;
    final tab = _activeTab;
    final lineHeight = (tab?.fontSize ?? 13.0) * 1.55;
    if (_editorScroll.hasClients) {
      final target = ((lineIdx - 4) * lineHeight).clamp(0.0, _editorScroll.position.maxScrollExtent);
      _editorScroll.jumpTo(target);
    }
    setState(() {});
  }

  void _replaceOne() {
    if (_findMatches.isEmpty || _findIndex < 0 || _findIndex >= _findMatches.length) return;
    final m = _findMatches[_findIndex];
    final rep = _replaceCtrl.text;
    final text = _codeCtrl.text;
    final nextText = text.replaceRange(m.start, m.end, rep);
    _codeCtrl.text = nextText;
    _recomputeMatches();
    _toast('تم استبدال النتيجة');
  }

  void _replaceAll() {
    final q = _findCtrl.text;
    if (q.isEmpty) return;
    final rep = _replaceCtrl.text;
    final nextText = _codeCtrl.text.replaceAll(
      RegExp(RegExp.escape(q), caseSensitive: false),
      rep,
    );
    _codeCtrl.text = nextText;
    _recomputeMatches();
    _toast('تم استبدال كل النتائج', color: const Color(0xFF34D399));
  }

  Future<void> _showNewCommandDialog() async {
    final nameCtrl = TextEditingController();
    final pathCtrl = TextEditingController(text: 'plugins/');
    String errMsg = '';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF0C1222),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: const Color(0xFF38BDF8).withAlpha(90)),
            ),
            title: const Text('✨ إضافة ملف أو أمر جديد', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('اسم الأمر (أو الملف)', style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nameCtrl,
                    textDirection: TextDirection.ltr,
                    decoration: _inputDec('ping2'),
                    onChanged: (v) {
                      final slug = v.trim().replaceAll(RegExp(r'[^\w\u0600-\u06FF._-]'), '');
                      pathCtrl.text = slug.isEmpty ? 'plugins/' : (slug.contains('.') ? slug : 'plugins/$slug.js');
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text('مسار الملف الجديد', style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
                  const SizedBox(height: 6),
                  TextField(
                    controller: pathCtrl,
                    textDirection: TextDirection.ltr,
                    decoration: _inputDec('plugins/ping2.js'),
                  ),
                  if (errMsg.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(errMsg, style: const TextStyle(color: Color(0xFFF87171), fontSize: 12)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  final cmd = nameCtrl.text.trim();
                  final p = pathCtrl.text.trim();
                  if (cmd.isEmpty || p.isEmpty) {
                    setDlg(() => errMsg = 'اكتب اسم الأمر ومسار الملف أولاً.');
                    return;
                  }
                  try {
                    final created = await _client.createCommand(cmd, p);
                    if (ctx.mounted) Navigator.pop(ctx);
                    _toast('✨ تم إنشاء $created', color: const Color(0xFF34D399));
                    await _client.fetchFiles(force: true);
                    final match = _client.files.where((f) => f.path == created).toList();
                    if (match.isNotEmpty) {
                      await _openFileTab(match.first);
                    }
                  } catch (e) {
                    setDlg(() => errMsg = '$e');
                  }
                },
                child: const Text('إنشاء وفتح في المحرر'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showConnectionDialog() async {
    final urlCtrl = TextEditingController(text: _client.serverUrl);
    final tokenCtrl = TextEditingController(text: _client.token);
    bool dataSaver = _client.dataSaverMode;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: const Color(0xFF0C1222),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: const Color(0xFFDC2626).withAlpha(110)),
            ),
            title: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset('assets/images/app_icon.png', width: 28, height: 28, errorBuilder: (_, __, ___) => const Icon(Icons.bolt)),
                ),
                const SizedBox(width: 8),
                const Text('إعدادات الاتصال والباقة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('رابط أو IP سيرفر void-panel.js', style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
                  const SizedBox(height: 6),
                  TextField(
                    controller: urlCtrl,
                    textDirection: TextDirection.ltr,
                    decoration: _inputDec('http://127.0.0.1:3030'),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    '• نفس الموبايل (Termux): http://127.0.0.1:3030\n• جهاز آخر بالواي فاي: http://192.168.1.X:3030\n• خارجياً (نفق/VPS): https://your-domain',
                    style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 12),
                  const Text('رمز الحماية VOID_TOKEN (اختياري)', style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
                  const SizedBox(height: 6),
                  TextField(
                    controller: tokenCtrl,
                    textDirection: TextDirection.ltr,
                    decoration: _inputDec('اتركه فارغاً إذا لم تحدده بالسيرفر'),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('وضع توفير الباقة', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    subtitle: const Text('يقلل نبضات فحص الـ Ping لـ 20 ثانية مع بقاء البث اللحظي شغالاً', style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
                    value: dataSaver,
                    onChanged: (v) => setDlg(() => dataSaver = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7),
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  final u = urlCtrl.text.trim();
                  final t = tokenCtrl.text.trim();
                  await _prefs.setString('void_url', u.isEmpty ? 'http://127.0.0.1:3030' : u);
                  await _prefs.setString('void_token', t);
                  await _prefs.setBool('void_data_saver', dataSaver);
                  _client.updateConfig(url: u, authToken: t, dataSaver: dataSaver);
                  if (ctx.mounted) Navigator.pop(ctx);
                  _toast('🔄 جاري الاتصال بالسيرفر...');
                },
                child: const Text('حفظ واتصال'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDec(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
        isDense: true,
        filled: true,
        fillColor: const Color(0x8810182C),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: Colors.white.withAlpha(38)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: Colors.white.withAlpha(38)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF38BDF8)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 960;
    final totalCmds = _client.files.fold<int>(0, (sum, f) => sum + f.commands.length);

    return Scaffold(
      body: VoidBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
                _buildTopBar(totalCmds),
                const SizedBox(height: 8),
                _buildNavBar(isWide),
                const SizedBox(height: 8),
                Expanded(
                  child: (_splitMode && isWide)
                      ? Row(
                          children: [
                            Expanded(flex: 42, child: _buildConsoleView()),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 58,
                              child: _tabIndex == 2 ? _buildEditorView() : _buildExplorerView(),
                            ),
                          ],
                        )
                      : IndexedStack(
                          index: _tabIndex,
                          children: [
                            _buildConsoleView(),
                            _buildExplorerView(),
                            _buildEditorView(),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(int totalCmds) {
    final isRunning = _client.botStatus == 'running';
    final isCrashed = _client.botStatus == 'crashed';
    final statusColor = isRunning
        ? const Color(0xFF34D399)
        : (isCrashed ? const Color(0xFFF87171) : const Color(0xFFFBBF24));
    final statusText = !_client.wsConnected
        ? (_client.isConnecting ? 'جاري الاتصال...' : 'غير متصل بالسيرفر')
        : (isRunning ? 'شغال' : (isCrashed ? 'متعطل (Crashed)' : 'متوقف'));

    final ping = _client.pingMs;
    final pingColor = ping == null
        ? const Color(0xFF94A3B8)
        : (ping < 100
            ? const Color(0xFF34D399)
            : (ping < 280 ? const Color(0xFFFBBF24) : const Color(0xFFF87171)));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x8C0A0F1E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withAlpha(35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset(
                  'assets/images/app_icon.png',
                  width: 30,
                  height: 30,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const Icon(Icons.bolt, color: Color(0xFF38BDF8)),
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                'VOID SYSTEM',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, letterSpacing: 0.6),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626).withAlpha(65),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFDC2626).withAlpha(140)),
                ),
                child: const Text('WS PRO', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFFFCA5A5))),
              ),
              const Spacer(),
              InkWell(
                onTap: _showConnectionDialog,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0x99131C31),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: pingColor.withAlpha(130)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(_client.wsConnected ? Icons.wifi : Icons.wifi_off, size: 13, color: pingColor),
                      const SizedBox(width: 4),
                      Text(
                        ping != null ? '${ping}ms' : 'إعدادات',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pingColor),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _statPill(statusText, statusColor, dot: true),
                const SizedBox(width: 6),
                _statChip('⏱', isRunning ? _formatUptime(_client.uptimeSec) : 'متوقف'),
                const SizedBox(width: 6),
                _statChip('🧠', '${_client.memMB > 0 ? _client.memMB : "--"} MB'),
                const SizedBox(width: 6),
                _statChip('📁', '${_client.files.length}'),
                const SizedBox(width: 6),
                _statChip('⚡', '$totalCmds'),
                const SizedBox(width: 8),
                _actionBtn('▶ تشغيل', const Color(0xFF38BDF8), isRunning ? null : () => _client.sendBotAction('start')),
                const SizedBox(width: 5),
                _actionBtn('⏹ إيقاف', const Color(0xFFF87171), !isRunning ? null : () => _client.sendBotAction('stop')),
                const SizedBox(width: 5),
                _actionBtn('🔄 ريستارت', const Color(0xFFFBBF24), () => _client.sendBotAction('restart')),
                const SizedBox(width: 5),
                _actionBtn('+ جديد', const Color(0xFF34D399), _showNewCommandDialog),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statPill(String text, Color c, {bool dot = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: c.withAlpha(42),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withAlpha(115)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(width: 7, height: 7, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
            const SizedBox(width: 5),
          ],
          Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: c)),
        ],
      ),
    );
  }

  Widget _statChip(String icon, String val) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0x99131C31),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withAlpha(28)),
      ),
      child: Text('$icon $val', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFF1F5F9))),
    );
  }

  Widget _actionBtn(String label, Color c, VoidCallback? onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Opacity(
        opacity: onTap == null ? 0.38 : 1.0,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: c.withAlpha(42),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: c.withAlpha(135)),
          ),
          child: Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: c)),
        ),
      ),
    );
  }

  Widget _buildNavBar(bool isWide) {
    return Row(
      children: [
        Expanded(child: _navItem(0, '🖥️ الكونسول', badge: _unreadErrors, badgeColor: const Color(0xFFF87171))),
        const SizedBox(width: 6),
        Expanded(child: _navItem(1, '📂 الملفات')),
        const SizedBox(width: 6),
        Expanded(child: _navItem(2, '📝 المحرر', badge: _openTabs.length, badgeColor: const Color(0xFF38BDF8))),
        if (isWide) ...[
          const SizedBox(width: 6),
          InkWell(
            onTap: () {
              setState(() {
                _splitMode = !_splitMode;
                if (_splitMode && _tabIndex == 0) _tabIndex = 1;
              });
            },
            borderRadius: BorderRadius.circular(11),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: _splitMode ? const Color(0x66818CF8) : const Color(0x880A0F1E),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: _splitMode ? const Color(0xFF818CF8) : Colors.white.withAlpha(32)),
              ),
              child: const Text('◫ تقسيم', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _navItem(int idx, String title, {int badge = 0, Color badgeColor = const Color(0xFF38BDF8)}) {
    final active = _tabIndex == idx || (_splitMode && idx == 0);
    return InkWell(
      onTap: () {
        setState(() {
          _tabIndex = idx;
          if (idx == 0) _unreadErrors = 0;
          if (idx == 1 && (_client.files.isEmpty || _client.filesDirty)) {
            _client.fetchFiles().catchError((_) {});
          }
        });
      },
      borderRadius: BorderRadius.circular(11),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0x5538BDF8) : const Color(0x880A0F1E),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: active ? const Color(0xFF38BDF8).withAlpha(170) : Colors.white.withAlpha(32),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                title,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: active ? const Color(0xFF7DD3FC) : const Color(0xFFCBD5E1),
                ),
              ),
            ),
            if (badge > 0) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: badgeColor.withAlpha(65),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$badge',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: badgeColor),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildConsoleView() {
    final all = _client.logs;
    int errCount = 0, warnCount = 0, okCount = 0;
    for (final l in all) {
      if (l.level == 'error') errCount++;
      else if (l.level == 'warn') warnCount++;
      else if (l.level == 'success') okCount++;
    }

    final q = _logSearch.toLowerCase();
    final filtered = all.where((l) {
      if (_logLevel != 'ALL' && l.level != _logLevel) return false;
      if (q.isNotEmpty && !_displayLogText(l).toLowerCase().contains(q)) return false;
      return true;
    }).toList();

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0x66060A14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withAlpha(32)),
      ),
      child: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _lvlChip('ALL', 'الكل', all.length),
                const SizedBox(width: 6),
                _lvlChip('error', 'أخطاء', errCount),
                const SizedBox(width: 6),
                _lvlChip('warn', 'تحذيرات', warnCount),
                const SizedBox(width: 6),
                _lvlChip('success', 'نجاح', okCount),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _logSearchCtrl,
                  decoration: _inputDec('ابحث في الكونسول...'),
                  onChanged: (v) => setState(() => _logSearch = v.trim()),
                ),
              ),
              const SizedBox(width: 6),
              _miniChip(
                'عربي',
                _fixArabicMode,
                () => setState(() => _fixArabicMode = !_fixArabicMode),
              ),
              const SizedBox(width: 5),
              _miniChip(
                'عكس البوت',
                _invertBotMode,
                () => setState(() => _invertBotMode = !_invertBotMode),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _miniChip(
                _autoScroll ? '⬇ تلقائي' : '⏸ متوقف',
                _autoScroll,
                () {
                  setState(() => _autoScroll = !_autoScroll);
                  if (_autoScroll) _scrollConsoleBottom();
                },
              ),
              const SizedBox(width: 6),
              _miniChip('📋 نسخ', false, () async {
                if (filtered.isEmpty) {
                  _toast('لا توجد سجلات للنسخ', color: const Color(0xFFFBBF24));
                  return;
                }
                final txt = filtered.map((l) => '[${l.time}] ${_displayLogText(l)}').join('\n');
                await Clipboard.setData(ClipboardData(text: txt));
                _toast('✅ تم نسخ السجلات', color: const Color(0xFF34D399));
              }),
              const SizedBox(width: 6),
              _miniChip('🧹 مسح', false, () {
                _client.clearLocalLogs();
                _toast('تم مسح شاشة الكونسول');
              }),
              const Spacer(),
              if (!_client.wsConnected)
                _miniChip('🔌 إعادة اتصال', true, () => _client.reconnectNow()),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0x6B03050A),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withAlpha(28)),
              ),
              child: Stack(
                children: [
                  if (filtered.isEmpty)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          _client.wsConnected
                              ? 'لا توجد سجلات مطابقة حالياً...'
                              : (_client.lastError ?? 'اضغط على زر الإعدادات بالأعلى لضبط عنوان السيرفر'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                    )
                  else
                    ListView.builder(
                      controller: _consoleScroll,
                      padding: const EdgeInsets.all(8),
                      itemCount: filtered.length,
                      itemBuilder: (ctx, idx) {
                        final l = filtered[idx];
                        final txt = _displayLogText(l);
                        final Color fg;
                        final Color bg;
                        final Color border;
                        if (l.level == 'error') {
                          fg = const Color(0xFFFCA5A5);
                          bg = const Color(0x30F87171);
                          border = const Color(0xCCF87171);
                        } else if (l.level == 'warn') {
                          fg = const Color(0xFFFDE68A);
                          bg = const Color(0x28FBBF24);
                          border = const Color(0xCCFBBF24);
                        } else if (l.level == 'success') {
                          fg = const Color(0xFF6EE7B7);
                          bg = const Color(0x2634D399);
                          border = const Color(0xCC34D399);
                        } else {
                          fg = const Color(0xFFF8FAFC);
                          bg = const Color(0x28050810);
                          border = Colors.transparent;
                        }
                        return Container(
                          margin: const EdgeInsets.only(bottom: 3),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: bg,
                            borderRadius: BorderRadius.circular(7),
                            border: BorderDirectional(
                              start: BorderSide(color: border, width: 3),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l.time,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 10.5,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: SelectableText(
                                  txt,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                    height: 1.45,
                                    color: fg,
                                    shadows: const [Shadow(color: Colors.black, blurRadius: 4)],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  if (_showJumpBottom)
                    Positioned(
                      bottom: 10,
                      left: 10,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xEE0D1322),
                          foregroundColor: const Color(0xFF38BDF8),
                          side: const BorderSide(color: Color(0xFF38BDF8)),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                        onPressed: _scrollConsoleBottom,
                        icon: const Icon(Icons.arrow_downward, size: 15),
                        label: const Text('آخر سطر', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lvlChip(String lvl, String label, int count) {
    final active = _logLevel == lvl;
    return InkWell(
      onTap: () => setState(() => _logLevel = lvl),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? const Color(0x5538BDF8) : const Color(0x8810182C),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? const Color(0xFF38BDF8) : Colors.white.withAlpha(32),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: active ? const Color(0xFF7DD3FC) : const Color(0xFFE2E8F0),
              ),
            ),
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(24),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text('$count', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniChip(String label, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? const Color(0x5538BDF8) : const Color(0x8810182C),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? const Color(0xFF38BDF8).withAlpha(170) : Colors.white.withAlpha(32),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: active ? const Color(0xFF7DD3FC) : const Color(0xFFF1F5F9),
          ),
        ),
      ),
    );
  }

  Widget _buildExplorerView() {
    final q = _fileSearch.toLowerCase();
    final filtered = _client.files.where((f) {
      if (_typeFilter != 'ALL' && f.groupType != _typeFilter) return false;
      if (q.isEmpty) return true;
      final cmdHit = f.commands.any((c) => c.toLowerCase().contains(q));
      return f.path.toLowerCase().contains(q) ||
          f.category.toLowerCase().contains(q) ||
          cmdHit;
    }).toList();

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0x66060A14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withAlpha(32)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _fileSearchCtrl,
                  decoration: _inputDec('ابحث باسم ملف، مجلد، session، أو أمر...'),
                  onChanged: (v) => setState(() => _fileSearch = v.trim()),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                style: IconButton.styleFrom(backgroundColor: const Color(0x99131C31)),
                onPressed: () async {
                  try {
                    await _client.fetchFiles(force: true);
                    _toast('🔄 تم تحديث كل الملفات');
                  } catch (e) {
                    _toast('❌ $e', color: const Color(0xFFF87171));
                  }
                },
                icon: _client.loadingFiles
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh, size: 19),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: const Color(0x8810182C),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white.withAlpha(32)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _typeFilter,
                      isDense: true,
                      dropdownColor: const Color(0xFF0E1628),
                      style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w700),
                      items: const [
                        DropdownMenuItem(value: 'ALL', child: Text('كل الملفات والمجلدات')),
                        DropdownMenuItem(value: 'command', child: Text('أوامر البوت فقط')),
                        DropdownMenuItem(value: 'system', child: Text('النظام والجلسات والكاش')),
                      ],
                      onChanged: (v) => setState(() => _typeFilter = v ?? 'ALL'),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _miniChip('🗂️ بطاقات', !_treeMode, () => setState(() => _treeMode = false)),
              const SizedBox(width: 5),
              _miniChip('🌳 شجرة', _treeMode, () => setState(() => _treeMode = true)),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Text('لا توجد ملفات مطابقة.', style: TextStyle(color: Color(0xFFCBD5E1))),
                  )
                : (_treeMode ? _buildTreeFiles(filtered) : _buildCardsFiles(filtered)),
          ),
        ],
      ),
    );
  }

  Widget _buildCardsFiles(List<ProjectFile> filtered) {
    final Map<String, List<ProjectFile>> groups = {};
    for (final f in filtered) {
      groups.putIfAbsent(f.category, () => []).add(f);
    }
    final cats = groups.keys.toList();

    return ListView.builder(
      itemCount: cats.length,
      itemBuilder: (ctx, i) {
        final cat = cats[i];
        final items = groups[cat]!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Text('📂 $cat', style: const TextStyle(color: Color(0xFFFBBF24), fontWeight: FontWeight.w800, fontSize: 13.5)),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0x99131C31),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text('${items.length}', style: const TextStyle(fontSize: 11, color: Color(0xFFE2E8F0))),
                  ),
                ],
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: items.map((item) {
                final isOpen = _openTabs.any((t) => t.path == item.path);
                final icon = item.isDir
                    ? '📁'
                    : (item.ext == '.json'
                        ? '🧩'
                        : ((item.ext == '.md' || item.ext == '.txt')
                            ? '📄'
                            : (item.commands.isNotEmpty ? '⚡' : '⚙️')));
                return InkWell(
                  onTap: () => _openFileTab(item),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 240,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0x8810182C),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isOpen ? const Color(0xFF34D399) : Colors.white.withAlpha(32),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(icon, style: const TextStyle(fontSize: 18)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    item.name,
                                    textDirection: TextDirection.ltr,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                  ),
                                  Text(
                                    item.dir.isEmpty ? './' : item.dir,
                                    textDirection: TextDirection.ltr,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              onTap: () => _confirmAndDelete(item.path, isDir: item.isDir),
                              borderRadius: BorderRadius.circular(8),
                              child: const Padding(
                                padding: EdgeInsets.all(4),
                                child: Icon(Icons.delete_outline, size: 17, color: Color(0xFFF87171)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          item.isDir
                              ? 'مجلد'
                              : '${item.sizeKB} KB${item.backupsCount > 0 ? " • ${item.backupsCount} نسخ" : ""}',
                          style: const TextStyle(fontSize: 11, color: Color(0xFFCBD5E1)),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: item.commands.isEmpty
                              ? [_badge(item.isDir ? 'مجلد' : 'ملف نظام', sys: true)]
                              : [
                                  ...item.commands.take(4).map((c) => _badge(c)),
                                  if (item.commands.length > 4)
                                    _badge('+${item.commands.length - 4}', sys: true),
                                ],
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
          ],
        );
      },
    );
  }

  Widget _badge(String text, {bool sys = false}) {
    final c = sys ? const Color(0xFFFBBF24) : const Color(0xFF38BDF8);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: c.withAlpha(36),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.withAlpha(90)),
      ),
      child: Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c)),
    );
  }

  Widget _buildTreeFiles(List<ProjectFile> filtered) {
    final sorted = [...filtered]..sort((a, b) => a.path.compareTo(b.path));
    final Map<String, List<ProjectFile>> byFolder = {};
    for (final f in sorted) {
      final folder = f.isDir ? f.path : (f.dir.isEmpty ? './' : f.dir);
      byFolder.putIfAbsent(folder, () => []);
      if (!f.isDir) byFolder[folder]!.add(f);
    }
    final folders = byFolder.keys.toList()..sort();

    return Container(
      decoration: BoxDecoration(
        color: const Color(0x7804070E),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withAlpha(28)),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ListView.builder(
          padding: const EdgeInsets.all(8),
          itemCount: folders.length,
          itemBuilder: (ctx, i) {
            final folder = folders[i];
            final items = byFolder[folder]!;
            final collapsed = _collapsedFolders.contains(folder);
            final canDeleteFolder = folder != './';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: () => setState(() {
                    if (collapsed) _collapsedFolders.remove(folder);
                    else _collapsedFolders.add(folder);
                  }),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    child: Row(
                      children: [
                        Text(collapsed ? '▶' : '▼', style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8))),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '📁 $folder',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                          ),
                        ),
                        Text('${items.length}', style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
                        if (canDeleteFolder) ...[
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: () => _confirmAndDelete(folder, isDir: true),
                            child: const Icon(Icons.delete_outline, size: 17, color: Color(0xFFF87171)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (!collapsed)
                  ...items.map((f) {
                    final isOpen = _openTabs.any((t) => t.path == f.path);
                    return InkWell(
                      onTap: () => _openFileTab(f),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        margin: const EdgeInsets.only(left: 16, bottom: 2),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: isOpen ? const Color(0x3334D399) : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Text(f.commands.isNotEmpty ? '⚡' : '📄', style: const TextStyle(fontSize: 13)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                f.name,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12.5,
                                  color: isOpen ? const Color(0xFF34D399) : const Color(0xFFF1F5F9),
                                ),
                              ),
                            ),
                            if (f.commands.isNotEmpty) ...[
                              _badge(f.commands.first),
                              const SizedBox(width: 6),
                            ],
                            Text('${f.sizeKB} KB', style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8))),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () => _confirmAndDelete(f.path, isDir: false),
                              child: const Icon(Icons.delete_outline, size: 16, color: Color(0xFFF87171)),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildEditorView() {
    final tab = _activeTab;
    final linesCount = tab == null ? 1 : '\n'.allMatches(tab.content).length + 1;
    final lineNumsText = List.generate(linesCount, (i) => '${i + 1}').join('\n');

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0x66060A14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withAlpha(32)),
      ),
      child: Column(
        children: [
          if (_openTabs.isNotEmpty)
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _openTabs.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (ctx, i) {
                  final t = _openTabs[i];
                  final active = t.path == _activeTabPath;
                  return InkWell(
                    onTap: () => _switchToTab(t.path),
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: active ? const Color(0x5538BDF8) : const Color(0x8810182C),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: active ? const Color(0xFF38BDF8) : Colors.white.withAlpha(30),
                        ),
                      ),
                      child: Row(
                        children: [
                          Text(
                            t.fileName,
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          if (t.isDirty) ...[
                            const SizedBox(width: 5),
                            const Text('●', style: TextStyle(color: Color(0xFFFBBF24), fontSize: 10)),
                          ],
                          const SizedBox(width: 6),
                          InkWell(
                            onTap: () => _closeTab(t.path),
                            child: const Icon(Icons.close, size: 15, color: Color(0xFFCBD5E1)),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          if (tab == null)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('📝', style: TextStyle(fontSize: 34)),
                    const SizedBox(height: 8),
                    const Text('مفيش ملفات مفتوحة حالياً في المحرر.', style: TextStyle(color: Color(0xFFE2E8F0))),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => setState(() => _tabIndex = 1),
                      icon: const Icon(Icons.folder_open, size: 17),
                      label: const Text('افتح ملف من المستكشف'),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _actionBtn('💾 حفظ وفحص', const Color(0xFF38BDF8), _saveCurrentFile),
                  const SizedBox(width: 5),
                  _actionBtn('🔍 بحث/استبدال', const Color(0xFFE2E8F0), () => setState(() => _showFindBar = !_showFindBar)),
                  const SizedBox(width: 5),
                  _actionBtn('✏️ تغيير الاسم', const Color(0xFFE2E8F0), () => setState(() => _showRenameRow = !_showRenameRow)),
                  const SizedBox(width: 5),
                  _actionBtn('🗑️ حذف الملف', const Color(0xFFF87171), () => _confirmAndDelete(tab.path)),
                  const SizedBox(width: 6),
                  if (tab.backups.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: const Color(0x8810182C),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: Colors.white.withAlpha(30)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: tab.backups.any((b) => b.id == _selectedBackupId)
                              ? _selectedBackupId
                              : tab.backups.first.id,
                          isDense: true,
                          dropdownColor: const Color(0xFF0E1628),
                          style: const TextStyle(fontSize: 11, color: Colors.white),
                          items: tab.backups
                              .asMap()
                              .entries
                              .map((e) => DropdownMenuItem(
                                    value: e.value.id,
                                    child: Text('${e.key == 0 ? "الأحدث: " : ""}${e.value.timeLabel}'),
                                  ))
                              .toList(),
                          onChanged: (v) => setState(() => _selectedBackupId = v),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    _actionBtn('↩️ استرجاع', const Color(0xFFFBBF24), _restoreSelectedBackup),
                  ],
                ],
              ),
            ),
            if (_showRenameRow) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _renameCtrl,
                      textDirection: TextDirection.ltr,
                      decoration: _inputDec('plugins/newname.js'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _actionBtn('تأكيد', const Color(0xFF34D399), _renameCurrentFile),
                ],
              ),
            ],
            if (_showFindBar) ...[
              const SizedBox(height: 6),
              Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _findCtrl,
                          textDirection: TextDirection.ltr,
                          decoration: _inputDec('ابحث في الكود...'),
                          onChanged: (_) => _recomputeMatches(),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _findMatches.isEmpty ? '0/0' : '${_findIndex + 1}/${_findMatches.length}',
                        style: const TextStyle(fontSize: 11, color: Color(0xFFCBD5E1)),
                      ),
                      IconButton(
                        onPressed: () => _jumpToMatch(_findIndex - 1),
                        icon: const Icon(Icons.keyboard_arrow_up, size: 18),
                      ),
                      IconButton(
                        onPressed: () => _jumpToMatch(_findIndex + 1),
                        icon: const Icon(Icons.keyboard_arrow_down, size: 18),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _replaceCtrl,
                          textDirection: TextDirection.ltr,
                          decoration: _inputDec('استبدال بـ...'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _actionBtn('استبدال', const Color(0xFF38BDF8), _replaceOne),
                      const SizedBox(width: 4),
                      _actionBtn('الكل', const Color(0xFFFBBF24), _replaceAll),
                    ],
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0x7803050A),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white.withAlpha(30)),
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0x990A101D),
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                        border: Border(bottom: BorderSide(color: Colors.white.withAlpha(24))),
                      ),
                      child: Row(
                        children: [
                          Text(
                            'الأسطر: $linesCount • ',
                            style: const TextStyle(fontSize: 11, color: Color(0xFFCBD5E1)),
                          ),
                          Text(
                            tab.isDirty ? '● غير محفوظ' : '✓ محفوظ',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: tab.isDirty ? const Color(0xFFFBBF24) : const Color(0xFF34D399),
                            ),
                          ),
                          const Spacer(),
                          _miniChip('A-', false, () => setState(() => tab.fontSize = (tab.fontSize - 1.5).clamp(9.5, 22.0))),
                          const SizedBox(width: 4),
                          _miniChip('A+', false, () => setState(() => tab.fontSize = (tab.fontSize + 1.5).clamp(9.5, 22.0))),
                          const SizedBox(width: 4),
                          _miniChip('لف', tab.wrapLines, () => setState(() => tab.wrapLines = !tab.wrapLines)),
                          const SizedBox(width: 4),
                          _miniChip('نسخ', false, () async {
                            await Clipboard.setData(ClipboardData(text: _codeCtrl.text));
                            _toast('📋 تم نسخ الكود', color: const Color(0xFF34D399));
                          }),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              width: 44,
                              color: const Color(0x77070C16),
                              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                              child: SingleChildScrollView(
                                controller: _lineNumScroll,
                                physics: const NeverScrollableScrollPhysics(),
                                child: Text(
                                  lineNumsText,
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: tab.fontSize,
                                    height: 1.55,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: SingleChildScrollView(
                                controller: _editorScroll,
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  physics: tab.wrapLines
                                      ? const NeverScrollableScrollPhysics()
                                      : const ClampingScrollPhysics(),
                                  child: SizedBox(
                                    width: tab.wrapLines
                                        ? (MediaQuery.of(context).size.width - 80).clamp(240.0, 2000.0)
                                        : 1600,
                                    child: TextField(
                                      controller: _codeCtrl,
                                      maxLines: null,
                                      keyboardType: TextInputType.multiline,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: tab.fontSize,
                                        height: 1.55,
                                        color: const Color(0xFFF8FAFC),
                                        shadows: const [Shadow(color: Colors.black, blurRadius: 3)],
                                      ),
                                      decoration: const InputDecoration(
                                        border: InputBorder.none,
                                        contentPadding: EdgeInsets.all(10),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_editorFeedback.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xAA070C16),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(
                    color: _editorFeedbackError
                        ? const Color(0xFFF87171).withAlpha(140)
                        : const Color(0xFF34D399).withAlpha(140),
                  ),
                ),
                child: Text(
                  _editorFeedback,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                    color: _editorFeedbackError ? const Color(0xFFF87171) : const Color(0xFF34D399),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
