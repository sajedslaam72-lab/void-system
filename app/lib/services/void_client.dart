import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../models/void_models.dart';

class VoidClient extends ChangeNotifier {
  static const int maxLogs = 500;

  String serverUrl = 'http://127.0.0.1:3030';
  String token = '';
  bool dataSaverMode = false;

  bool wsConnected = false;
  bool isConnecting = false;
  int? pingMs;
  String bootId = '';
  String botStatus = 'stopped';
  int uptimeSec = 0;
  int memMB = 0;
  String? lastError;

  final List<LogEntry> logs = [];
  int _lastLogId = 0;

  List<ProjectFile> files = [];
  bool filesDirty = true;
  bool loadingFiles = false;

  WebSocket? _ws;
  Timer? _reconnectTimer;
  Timer? _pingTimer;
  int _reconnectDelaySec = 2;
  bool _disposed = false;
  bool _manualDisconnect = false;

  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..idleTimeout = const Duration(seconds: 30)
    ..autoUncompress = true;

  Uri _buildHttpUri(String path, [Map<String, String>? query]) {
    var base = serverUrl.trim();
    if (!base.startsWith('http://') && !base.startsWith('https://')) {
      base = 'http://$base';
    }
    if (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    final uri = Uri.parse('$base$path');
    final params = <String, String>{
      ...uri.queryParameters,
      if (query != null) ...query,
      if (token.trim().isNotEmpty) 'token': token.trim(),
    };
    return uri.replace(queryParameters: params.isEmpty ? null : params);
  }

  String _buildWsUrl() {
    final httpUri = _buildHttpUri('/ws', {
      if (_lastLogId > 0) 'since': '$_lastLogId',
    });
    final scheme = httpUri.scheme == 'https' ? 'wss' : 'ws';
    return httpUri.replace(scheme: scheme).toString();
  }

  void updateConfig({
    required String url,
    required String authToken,
    required bool dataSaver,
  }) {
    final normalized = url.trim();
    final changed = normalized != serverUrl || authToken.trim() != token;
    serverUrl = normalized.isEmpty ? 'http://127.0.0.1:3030' : normalized;
    token = authToken.trim();
    dataSaverMode = dataSaver;
    if (changed) {
      reconnectNow();
    } else {
      _restartPingTimer();
      notifyListeners();
    }
  }

  Future<void> connect() async {
    if (_disposed || isConnecting) return;
    _manualDisconnect = false;
    _reconnectTimer?.cancel();
    isConnecting = true;
    lastError = null;
    notifyListeners();

    try {
      await _ws?.close();
    } catch (_) {}
    _ws = null;

    try {
      final wsUrl = _buildWsUrl();
      final headers = <String, dynamic>{
        if (token.isNotEmpty) 'x-void-token': token,
      };
      final socket = await WebSocket.connect(wsUrl, headers: headers)
          .timeout(const Duration(seconds: 7));
      if (_disposed) {
        await socket.close();
        return;
      }

      socket.pingInterval = const Duration(seconds: 15);
      _ws = socket;
      wsConnected = true;
      isConnecting = false;
      _reconnectDelaySec = 2;
      lastError = null;
      notifyListeners();

      _restartPingTimer();
      _sendPing();

      socket.listen(
        _onWsMessage,
        onError: (err) {
          wsConnected = false;
          isConnecting = false;
          lastError = 'خطأ اتصال: $err';
          notifyListeners();
          _scheduleReconnect();
        },
        onDone: () {
          wsConnected = false;
          isConnecting = false;
          notifyListeners();
          if (!_manualDisconnect) {
            _scheduleReconnect();
          }
        },
        cancelOnError: true,
      );
    } catch (err) {
      wsConnected = false;
      isConnecting = false;
      lastError = 'تعذر الاتصال بالسيرفر ($err)';
      notifyListeners();
      _scheduleReconnect();
    }
  }

  void reconnectNow() {
    _reconnectDelaySec = 2;
    _reconnectTimer?.cancel();
    connect();
  }

  void _scheduleReconnect() {
    if (_disposed || _manualDisconnect) return;
    _reconnectTimer?.cancel();
    final delay = _reconnectDelaySec;
    _reconnectDelaySec = (_reconnectDelaySec * 2).clamp(2, 16);
    _reconnectTimer = Timer(Duration(seconds: delay), () {
      connect();
    });
  }

  void _restartPingTimer() {
    _pingTimer?.cancel();
    final interval = Duration(seconds: dataSaverMode ? 20 : 8);
    _pingTimer = Timer.periodic(interval, (_) => _sendPing());
  }

  void _sendPing() {
    if (_ws == null || !wsConnected) return;
    try {
      _ws!.add(jsonEncode({
        'type': 'ping',
        'ts': DateTime.now().millisecondsSinceEpoch,
      }));
    } catch (_) {}
  }

  void _onWsMessage(dynamic raw) {
    try {
      final map = jsonDecode(raw.toString()) as Map<String, dynamic>;
      final type = map['type'];

      if (type == 'init') {
        final newBoot = (map['bootId'] ?? '').toString();
        if (bootId.isNotEmpty && newBoot != bootId) {
          logs.clear();
          _lastLogId = 0;
        }
        bootId = newBoot;
        botStatus = (map['status'] ?? 'stopped').toString();
        uptimeSec = (map['uptimeSec'] as num?)?.toInt() ?? 0;
        memMB = (map['memMB'] as num?)?.toInt() ?? 0;

        final incoming = (map['logs'] as List<dynamic>? ?? [])
            .map((e) => LogEntry.fromJson(e as Map<String, dynamic>))
            .toList();
        _appendLogs(incoming);
        notifyListeners();
      } else if (type == 'log') {
        final item = LogEntry.fromJson(map['item'] as Map<String, dynamic>);
        _appendLogs([item]);
        notifyListeners();
      } else if (type == 'stats') {
        botStatus = (map['status'] ?? botStatus).toString();
        uptimeSec = (map['uptimeSec'] as num?)?.toInt() ?? uptimeSec;
        memMB = (map['memMB'] as num?)?.toInt() ?? memMB;
        notifyListeners();
      } else if (type == 'pong') {
        final sentTs = (map['ts'] as num?)?.toInt();
        if (sentTs != null) {
          pingMs = (DateTime.now().millisecondsSinceEpoch - sentTs).clamp(0, 99999);
          notifyListeners();
        }
      } else if (type == 'files_dirty') {
        filesDirty = true;
        notifyListeners();
      }
    } catch (_) {}
  }

  void _appendLogs(List<LogEntry> fresh) {
    if (fresh.isEmpty) return;
    for (final l in fresh) {
      if (l.id > _lastLogId) {
        logs.add(l);
        _lastLogId = l.id;
      }
    }
    if (logs.length > maxLogs) {
      logs.removeRange(0, logs.length - maxLogs);
    }
  }

  void clearLocalLogs() {
    logs.clear();
    notifyListeners();
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    final uri = _buildHttpUri(path, query);
    final req = await _http.openUrl(method, uri);
    req.headers.set('Accept-Encoding', 'gzip');
    if (token.isNotEmpty) {
      req.headers.set('x-void-token', token);
    }
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
    }
    final res = await req.close().timeout(const Duration(seconds: 12));
    final rawText = await res.transform(utf8.decoder).join();
    final decoded = rawText.isNotEmpty
        ? jsonDecode(rawText) as Map<String, dynamic>
        : <String, dynamic>{};

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception((decoded['error'] ?? 'HTTP ${res.statusCode}').toString());
    }
    return decoded;
  }

  Future<void> sendBotAction(String action) async {
    if (wsConnected && _ws != null) {
      try {
        _ws!.add(jsonEncode({'type': 'bot_action', 'action': action}));
        return;
      } catch (_) {}
    }
    await _requestJson('POST', '/api/bot/$action');
  }

  Future<void> fetchFiles({bool force = false}) async {
    if (!force && !filesDirty && files.isNotEmpty) return;
    loadingFiles = true;
    notifyListeners();
    try {
      final data = await _requestJson('GET', '/api/files');
      final list = (data['files'] as List<dynamic>? ?? [])
          .map((e) => ProjectFile.fromJson(e as Map<String, dynamic>))
          .toList();
      files = list;
      filesDirty = false;
    } finally {
      loadingFiles = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> fetchFileContent(String filePath) async {
    return _requestJson('GET', '/api/file', query: {'path': filePath});
  }

  Future<List<BackupItem>> saveFile(String filePath, String content) async {
    final data = await _requestJson(
      'POST',
      '/api/file/save',
      body: {'path': filePath, 'content': content},
    );
    filesDirty = true;
    return (data['backups'] as List<dynamic>? ?? [])
        .map((e) => BackupItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, dynamic>> renameFile(String oldPath, String newPath) async {
    final data = await _requestJson(
      'POST',
      '/api/file/rename',
      body: {'oldPath': oldPath, 'newPath': newPath},
    );
    filesDirty = true;
    return data;
  }

  Future<void> deletePath(String targetPath) async {
    await _requestJson(
      'POST',
      '/api/delete',
      body: {'path': targetPath},
    );
    filesDirty = true;
  }

  Future<String> restoreBackup(String filePath, String backupId) async {
    final data = await _requestJson(
      'POST',
      '/api/file/restore',
      body: {'path': filePath, 'backupId': backupId},
    );
    filesDirty = true;
    return (data['content'] ?? '').toString();
  }

  Future<String> createCommand(String cmdName, String targetPath) async {
    final data = await _requestJson(
      'POST',
      '/api/command/create',
      body: {'cmdName': cmdName, 'path': targetPath},
    );
    filesDirty = true;
    return (data['path'] ?? targetPath).toString();
  }

  static String invertBotDisplayText(String input) {
    var s = input;
    s = s.replaceAll(RegExp('بنج', caseSensitive: false), '@@SWAP_PING_AR@@');
    s = s.replaceAll(RegExp('جامب', caseSensitive: false), '@@SWAP_JUMP_AR@@');
    s = s.replaceAll('@@SWAP_PING_AR@@', 'جامب');
    s = s.replaceAll('@@SWAP_JUMP_AR@@', 'بنج');
    s = s.replaceAll(RegExp('ping', caseSensitive: false), '@@SWAP_PING_EN@@');
    s = s.replaceAll(RegExp('jump', caseSensitive: false), '@@SWAP_JUMP_EN@@');
    s = s.replaceAll('@@SWAP_PING_EN@@', 'jump');
    s = s.replaceAll('@@SWAP_JUMP_EN@@', 'ping');
    return s;
  }

  @override
  void dispose() {
    _disposed = true;
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    try {
      _ws?.close();
    } catch (_) {}
    _http.close(force: true);
    super.dispose();
  }
}
