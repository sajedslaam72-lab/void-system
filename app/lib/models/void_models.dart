
class LogEntry {
  final int id;
  final String time;
  final String level;
  final String text;
  final String rawText;
  final bool isFromBot;

  LogEntry({
    required this.id,
    required this.time,
    required this.level,
    required this.text,
    required this.rawText,
    required this.isFromBot,
  });

  factory LogEntry.fromJson(Map<String, dynamic> json) {
    return LogEntry(
      id: (json['id'] as num?)?.toInt() ?? 0,
      time: (json['time'] ?? '').toString(),
      level: (json['level'] ?? 'info').toString(),
      text: (json['text'] ?? '').toString(),
      rawText: (json['rawText'] ?? json['text'] ?? '').toString(),
      isFromBot: json['isFromBot'] == true,
    );
  }
}

class ProjectFile {
  final String path;
  final String name;
  final String dir;
  final String ext;
  final bool isDir;
  final String groupType;
  final String category;
  final String sizeKB;
  final double mtimeMs;
  final List<String> commands;
  final int backupsCount;

  ProjectFile({
    required this.path,
    required this.name,
    required this.dir,
    required this.ext,
    required this.isDir,
    required this.groupType,
    required this.category,
    required this.sizeKB,
    required this.mtimeMs,
    required this.commands,
    required this.backupsCount,
  });

  factory ProjectFile.fromJson(Map<String, dynamic> json) {
    return ProjectFile(
      path: (json['path'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      dir: (json['dir'] ?? '').toString(),
      ext: (json['ext'] ?? '').toString(),
      isDir: json['isDir'] == true,
      groupType: (json['groupType'] ?? 'system').toString(),
      category: (json['category'] ?? 'ملفات نظام').toString(),
      sizeKB: (json['sizeKB'] ?? '0').toString(),
      mtimeMs: (json['mtimeMs'] as num?)?.toDouble() ?? 0,
      commands: (json['commands'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      backupsCount: (json['backupsCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class BackupItem {
  final String id;
  final String timeLabel;

  BackupItem({required this.id, required this.timeLabel});

  factory BackupItem.fromJson(Map<String, dynamic> json) {
    return BackupItem(
      id: (json['id'] ?? '').toString(),
      timeLabel: (json['timeLabel'] ?? '').toString(),
    );
  }
}

class EditorTab {
  String path;
  String content;
  String savedContent;
  List<BackupItem> backups;
  double fontSize;
  bool wrapLines;

  EditorTab({
    required this.path,
    required this.content,
    required this.savedContent,
    required this.backups,
    this.fontSize = 13.0,
    this.wrapLines = false,
  });

  bool get isDirty => content != savedContent;
  String get fileName => path.split('/').last;
}
