/// 文件职责：设置页「服务器」卡片，显示当前服务器的证书指纹（SHA-256），可一键复制。
/// 对外接口：ServerCertificateInfo、resolveServerCertificateInfo、ServerCertificateFingerprintTile
///
/// 用途：其他应用（如积微的 WebDAV 同步）首次连接丢棒服务器时会显示它看到的证书指纹，
/// 用户在这里逐组核对，一致才继续。指纹只来自配对时安全取得、已验证并固定（pin）的根证书，
/// 绝不使用未认证的局域网广播值；重新配对或证书轮换后随信任记录更新。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/di/service_locator.dart';
import '../../../../core/desktop/desktop_ui.dart';
import '../../../../core/network/certificate_fingerprint.dart';
import '../../../../core/network/trusted_server_store.dart';
import '../../../../core/node/unified_node_store.dart';

class ServerCertificateInfo {
  const ServerCertificateInfo({
    required this.serverName,
    required this.serverUrl,
    required this.fingerprint,
    this.pinSource = '',
  });

  final String serverName;
  final String serverUrl;

  /// 小写 64 位十六进制；没有可用证书时为 null。
  final String? fingerprint;

  /// 见 [TrustedServerRecord.pinSource]。
  final String pinSource;

  String? get displayFingerprint => CertificateFingerprint.display(fingerprint);
}

/// 当前服务器的证书信息：指纹只由信任记录里配对时固定的根证书 PEM 现算。
/// 未连接任何服务器时返回 null；已连接但没有已配对的根证书时 fingerprint 为 null。
ServerCertificateInfo? resolveServerCertificateInfo({
  required UnifiedNodeStore nodeStore,
  required TrustedServerStore trustedServerStore,
}) {
  final node = nodeStore.currentServer;
  if (node == null) return null;
  final serverId = node.identity.serverId;
  final url = node.network.connectBaseUrl ?? '';
  final record =
      (serverId == null ? null : trustedServerStore.findByServerId(serverId)) ??
      (url.isEmpty ? null : trustedServerStore.findByServerUrl(url));
  // 只用配对时固定并已验证的根证书（TLS 校验用的就是它）。不退回记录里的 caSha256
  // 字符串，也不退回节点上的 certificateSha256（可能来自未认证的局域网广播）。
  final fingerprint = record == null
      ? null
      : CertificateFingerprint.sha256OfPem(record.rootCaPem);
  final name = node.identity.displayName.trim().isNotEmpty
      ? node.identity.displayName.trim()
      : (record?.serverName ?? '');
  return ServerCertificateInfo(
    serverName: name,
    serverUrl: url.isNotEmpty ? url : (record?.lastBaseUrl ?? ''),
    fingerprint: fingerprint,
    pinSource: record?.pinSource ?? '',
  );
}

class ServerCertificateFingerprintTile extends StatefulWidget {
  const ServerCertificateFingerprintTile({
    super.key,
    this.nodeStore,
    this.trustedServerStore,
    this.resolver,
  });

  final UnifiedNodeStore? nodeStore;
  final TrustedServerStore? trustedServerStore;

  /// 测试用：直接给出要显示的信息。
  final ServerCertificateInfo? Function()? resolver;

  @override
  State<ServerCertificateFingerprintTile> createState() =>
      _ServerCertificateFingerprintTileState();
}

class _ServerCertificateFingerprintTileState
    extends State<ServerCertificateFingerprintTile> {
  StreamSubscription<int>? _nodeSub;
  TrustedServerStore? _trust;

  @override
  void initState() {
    super.initState();
    if (widget.resolver == null) {
      final nodes = widget.nodeStore ?? serviceLocator.unifiedNodeStore;
      _trust = widget.trustedServerStore ?? serviceLocator.trustedServerStore;
      _nodeSub = nodes.stream.listen((_) => _refresh());
      _trust!.changes.addListener(_refresh);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _nodeSub?.cancel();
    _trust?.changes.removeListener(_refresh);
    super.dispose();
  }

  ServerCertificateInfo? _resolve() {
    if (widget.resolver != null) return widget.resolver!();
    return resolveServerCertificateInfo(
      nodeStore: widget.nodeStore ?? serviceLocator.unifiedNodeStore,
      trustedServerStore: _trust!,
    );
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('证书指纹已复制')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = _resolve();
    final display = info?.displayFingerprint;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      fontSize: 12.5,
      color: DesktopTokens.textSecondary,
    );

    final String subtitle;
    if (info == null) {
      subtitle = '尚未连接服务器';
    } else {
      final parts = [
        if (info.serverName.isNotEmpty) info.serverName,
        if (info.serverUrl.isNotEmpty) info.serverUrl,
      ];
      subtitle = parts.isEmpty ? '当前服务器' : parts.join(' · ');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            '服务器',
            style: theme.textTheme.labelLarge?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: DesktopTokens.textSecondary,
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: DesktopTokens.border),
          ),
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.verified_user_outlined,
                  size: 20,
                  color: DesktopTokens.textSecondary,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '服务器证书指纹（SHA-256）',
                      style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: secondary),
                    const SizedBox(height: 10),
                    if (display != null)
                      SelectableText(
                        _twoLines(display),
                        key: const ValueKey('server-cert-fingerprint'),
                        style: const TextStyle(
                          fontFamily: 'Consolas',
                          fontFamilyFallback: ['Cascadia Mono', 'monospace'],
                          fontSize: 14,
                          height: 1.5,
                          letterSpacing: 0.3,
                          color: DesktopTokens.textPrimary,
                        ),
                      )
                    else
                      Text('连接服务器后显示', style: secondary),
                    if (display != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        info!.pinSource == TrustedServerRecord.pinSourceQr
                            ? '扫码配对时已与二维码核验。'
                            : '账号密码注册时首次信任；可在服务端「设置 › 服务器证书指纹」核对一致。',
                        key: const ValueKey('server-cert-pin-source'),
                        style: secondary,
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text('其他应用首次连接这台服务器时，逐组核对指纹一致再继续。', style: secondary),
                  ],
                ),
              ),
              if (display != null)
                IconButton(
                  tooltip: '复制指纹',
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: () => _copy(display),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// 16 组分两行显示（每行 8 组），复制时仍是一行。
  static String _twoLines(String display) {
    final groups = display.split(' ');
    if (groups.length != 16) return display;
    return '${groups.sublist(0, 8).join(' ')}\n${groups.sublist(8).join(' ')}';
  }
}
