import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../storage/secure_store.dart';

class TrustedServerRecord {
  const TrustedServerRecord({
    required this.serverId,
    required this.serverName,
    required this.caSha256,
    required this.rootCaPem,
    this.leafSha256,
    required this.lastBaseUrl,
    required this.hosts,
    this.pinSource = '',
  });

  /// 根证书是怎么固定下来的：[pinSourceQr] 扫码配对（与二维码里的指纹核验过），
  /// [pinSourceCredential] 账号密码注册（首次信任，未与带外指纹核验），空 = 旧记录未知。
  static const pinSourceQr = 'qr';
  static const pinSourceCredential = 'credential';

  final String serverId;
  final String serverName;
  final String caSha256;
  final String rootCaPem;
  final String? leafSha256;
  final String lastBaseUrl;
  final List<String> hosts;
  final String pinSource;

  factory TrustedServerRecord.fromJson(Map<String, dynamic> json) {
    final hostsValue = json['hosts'];
    final hosts = hostsValue is List
        ? hostsValue.map((item) => item.toString()).toList()
        : const <String>[];
    return TrustedServerRecord(
      serverId: json['serverId'] as String? ?? '',
      serverName: json['serverName'] as String? ?? '',
      caSha256: json['caSha256'] as String? ?? '',
      rootCaPem: json['rootCaPem'] as String? ?? '',
      leafSha256: json['leafSha256'] as String?,
      lastBaseUrl: json['lastBaseUrl'] as String? ?? '',
      hosts: hosts,
      pinSource: json['pinSource'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'serverId': serverId,
      'serverName': serverName,
      'caSha256': caSha256,
      'rootCaPem': rootCaPem,
      'leafSha256': leafSha256,
      'lastBaseUrl': lastBaseUrl,
      'hosts': hosts,
      'pinSource': pinSource,
    };
  }

  TrustedServerRecord copyWith({
    String? serverName,
    String? caSha256,
    String? rootCaPem,
    String? leafSha256,
    String? lastBaseUrl,
    List<String>? hosts,
  }) {
    return TrustedServerRecord(
      serverId: serverId,
      serverName: serverName ?? this.serverName,
      caSha256: caSha256 ?? this.caSha256,
      rootCaPem: rootCaPem ?? this.rootCaPem,
      leafSha256: leafSha256 ?? this.leafSha256,
      lastBaseUrl: lastBaseUrl ?? this.lastBaseUrl,
      hosts: hosts ?? this.hosts,
      pinSource: pinSource,
    );
  }
}

class TrustedServerStore {
  TrustedServerStore({required SecureStore secureStore})
    : _secureStore = secureStore;

  static const _storageKey = 'trusted_server_records_v1';

  final SecureStore _secureStore;

  /// 信任记录每次变化（重新配对、证书轮换、清空）都会加一，界面据此刷新。
  final ValueNotifier<int> changes = ValueNotifier<int>(0);
  bool _initialized = false;
  List<TrustedServerRecord> _records = const [];

  Future<void> initialize() async {
    if (_initialized) {
      return;
    }
    final raw = await _secureStore.read(_storageKey);
    if (raw == null || raw.trim().isEmpty) {
      _records = const [];
      _initialized = true;
      return;
    }
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      _records = const [];
      _initialized = true;
      return;
    }
    _records = decoded
        .whereType<Map>()
        .map(
          (item) =>
              TrustedServerRecord.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList();
    _initialized = true;
  }

  TrustedServerRecord? findByServerUrl(String serverUrl) {
    if (!_initialized) {
      return null;
    }
    final host = _tryReadHost(serverUrl);
    if (host == null) {
      return null;
    }
    // 同一地址可能先后对应过不同的服务端（例如重装服务端后证书和 serverId 都变了），
    // 以最近配对的记录为准，否则会用旧证书去握手导致连接失败。
    for (final record in _records.reversed) {
      if (record.hosts.contains(host)) {
        return record;
      }
    }
    return null;
  }

  TrustedServerRecord? findByServerId(String serverId) {
    if (!_initialized) {
      return null;
    }
    for (final record in _records) {
      if (record.serverId == serverId) {
        return record;
      }
    }
    return null;
  }

  Future<List<TrustedServerRecord>> listRecords() async {
    await initialize();
    return List<TrustedServerRecord>.from(_records);
  }

  Future<void> trustServer({
    required String serverId,
    String serverName = '',
    required String baseUrl,
    required String rootCaPem,
    required String caSha256,
    String? leafSha256,
    String pinSource = '',
  }) async {
    await initialize();
    final host = _tryReadHost(baseUrl);
    final normalizedHosts = <String>{
      ?host,
      ...?findByServerId(serverId)?.hosts,
    }.toList()..sort();
    final existingIndex = _records.indexWhere(
      (record) => record.serverId == serverId,
    );
    final updatedRecord = TrustedServerRecord(
      serverId: serverId,
      serverName: serverName,
      caSha256: caSha256,
      rootCaPem: rootCaPem,
      leafSha256: leafSha256,
      lastBaseUrl: baseUrl,
      hosts: normalizedHosts,
      pinSource: pinSource,
    );
    // 这个地址现在属于这台服务端：从其他记录里摘掉，没有地址的旧记录直接丢弃。
    final others = <TrustedServerRecord>[];
    for (var i = 0; i < _records.length; i++) {
      if (i == existingIndex) continue;
      final record = _records[i];
      if (host == null || !record.hosts.contains(host)) {
        others.add(record);
        continue;
      }
      final remaining = record.hosts.where((h) => h != host).toList();
      if (remaining.isNotEmpty) {
        others.add(record.copyWith(hosts: remaining));
      }
    }
    // 最近配对的放在最后，findByServerUrl 从后往前找
    _records = [...others, updatedRecord];
    await _persist();
    changes.value++;
  }

  Future<void> clear() async {
    _records = const [];
    _initialized = true;
    await _secureStore.delete(_storageKey);
    changes.value++;
  }

  Future<void> _persist() async {
    final payload = jsonEncode(
      _records.map((record) => record.toJson()).toList(),
    );
    await _secureStore.write(_storageKey, payload);
  }

  String? _tryReadHost(String serverUrl) {
    final uri = Uri.tryParse(serverUrl.trim());
    final host = uri?.host.trim().toLowerCase();
    if (host == null || host.isEmpty) {
      return null;
    }
    return host;
  }
}
