import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasclient/core/auth/root_info.dart';
import 'package:nasclient/core/network/certificate_fingerprint.dart';
import 'package:nasclient/core/network/trusted_server_store.dart';
import 'package:nasclient/core/node/unified_node_store.dart';
import 'package:nasclient/core/session/current_session.dart';
import 'package:nasclient/core/storage/secure_store.dart';
import 'package:nasclient/features/settings/presentation/widgets/server_info_tile.dart';

// openssl x509 -fingerprint -sha256 → 26:3A:7B:B9:...:F4:24
const _pem = """-----BEGIN CERTIFICATE-----
MIIBbTCCAROgAwIBAgIUcfz0FeybcPoGcTydUXqkQvIfnUcwCgYIKoZIzj0EAwIw
DDEKMAgGA1UEAwwBdDAeFw0yNjEyMjYxOTAwMTVaFw0yNjEyMjcxOTAwMTVaMAwx
CjAIBgNVBAMMAXQwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAARXEMN+h0PF+JEl
FRKHsuofvqKBsKVvcc48iIqZRjyfnkT1RrYEk3eaLXDT5e6A7ZtTMjzP5ff+pEPD
f+OkbQZOo1MwUTAdBgNVHQ4EFgQU5Z4dkNUtDmSOVzEa99lMBqBOy8AwHwYDVR0j
BBgwFoAU5Z4dkNUtDmSOVzEa99lMBqBOy8AwDwYDVR0TAQH/BAUwAwEB/zAKBggq
hkjOPQQDAgNIADBFAiEA0JdoZ0u/IWe6Uke0QLpf3AFw8beYTmPci6yJEJTMHWYC
ICl02rdcKzXVNHwnexpdfHQ2haVxOIW86ZUmQwec2dI/
-----END CERTIFICATE-----""";
const _expectedHex =
    '263a7bb91001dab75953bc0f5615442515f7b3f2df6c98e31dbfc936d31ef424';
const _expectedDisplay =
    '263A 7BB9 1001 DAB7 5953 BC0F 5615 4425 15F7 B3F2 DF6C 98E3 1DBF C936 D31E F424';

class _MemorySecureStore extends SecureStore {
  final Map<String, String> values = {};
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> delete(String key) async => values.remove(key);
}

CurrentSession _session() {
  final session = CurrentSession();
  session.clear();
  session.set(
    serverId: 'server-1',
    serverName: 'MiniNAS',
    serverVersion: '1.1.0',
    serverStatus: 'online',
    serverPlatform: 'android',
    serverUrl: 'https://192.168.1.4:8443',
    username: 'u',
    password: '',
    protocol: 'webdav',
    rootId: 'fs',
    rootName: 'NAS',
    accountId: 'acct-1',
    role: 'client',
    clientId: 'pc-01',
    sessionId: 's',
    accessToken: 't',
    roots: const <RootInfo>[
      RootInfo(
        id: 'fs',
        name: 'NAS',
        path: '/fs',
        type: 'local',
        writable: true,
      ),
    ],
    capabilities: const <String, dynamic>{},
  );
  return session;
}

void main() {
  group('CertificateFingerprint', () {
    test('PEM 的 SHA-256 与 openssl 一致', () {
      expect(CertificateFingerprint.sha256OfPem(_pem), _expectedHex);
    });

    test('显示为大写、4 位一组、16 组', () {
      final display = CertificateFingerprint.display(_expectedHex)!;
      expect(display, _expectedDisplay);
      expect(display.split(' '), hasLength(16));
      // 带冒号的 openssl 格式也能规范化
      expect(
        CertificateFingerprint.display(
          '26:3A:7B:B9:10:01:DA:B7:59:53:BC:0F:56:15:44:25:15:F7:B3:F2:DF:6C:98:E3:1D:BF:C9:36:D3:1E:F4:24',
        ),
        _expectedDisplay,
      );
    });

    test('无效输入返回 null', () {
      expect(CertificateFingerprint.display('abc'), isNull);
      expect(CertificateFingerprint.display(null), isNull);
      expect(CertificateFingerprint.sha256OfPem('OLD'), isNull);
    });
  });

  group('resolveServerCertificateInfo', () {
    test('未连接服务器时为 null', () async {
      final trust = TrustedServerStore(secureStore: _MemorySecureStore());
      await trust.initialize();
      expect(
        resolveServerCertificateInfo(
          nodeStore: UnifiedNodeStore(),
          trustedServerStore: trust,
        ),
        isNull,
      );
    });

    test('只取信任记录里固定的根证书；重新配对后随之更新，无根证书时不退回广播值', () async {
      final trust = TrustedServerStore(secureStore: _MemorySecureStore());
      await trust.initialize();
      final nodes = UnifiedNodeStore()..applyCurrentSession(_session());
      var notified = 0;
      trust.changes.addListener(() => notified++);

      await trust.trustServer(
        serverId: 'server-1',
        baseUrl: 'https://192.168.1.4:8443',
        rootCaPem: _pem,
        caSha256: _expectedHex,
      );
      var info = resolveServerCertificateInfo(
        nodeStore: nodes,
        trustedServerStore: trust,
      )!;
      expect(info.displayFingerprint, _expectedDisplay);
      expect(info.serverName, 'MiniNAS');

      // 记录里没有可解析的根证书：不退回 caSha256 字符串，也不退回节点/广播值
      await trust.trustServer(
        serverId: 'server-1',
        baseUrl: 'https://192.168.1.4:8443',
        rootCaPem: 'not a pem',
        caSha256: _expectedHex,
      );
      info = resolveServerCertificateInfo(
        nodeStore: nodes,
        trustedServerStore: trust,
      )!;
      expect(info.fingerprint, isNull);
      expect(notified, 2);
    });
  });

  testWidgets('显示指纹并一键复制（复制为一行 16 组）', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ServerCertificateFingerprintTile(
            resolver: () => const ServerCertificateInfo(
              serverName: 'MiniNAS',
              serverUrl: 'https://192.168.1.4:8443',
              fingerprint: _expectedHex,
            ),
          ),
        ),
      ),
    );
    expect(find.text('服务器证书指纹（SHA-256）'), findsOneWidget);
    expect(find.textContaining('263A 7BB9 1001 DAB7'), findsOneWidget);
    await tester.tap(find.byTooltip('复制指纹'));
    await tester.pump();
    expect(copied, _expectedDisplay);
    expect(find.text('证书指纹已复制'), findsOneWidget);
  });

  testWidgets('已连接但无已配对根证书时也只提示', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ServerCertificateFingerprintTile(
            resolver: () => const ServerCertificateInfo(
              serverName: 'MiniNAS',
              serverUrl: 'https://192.168.1.4:8443',
              fingerprint: null,
            ),
          ),
        ),
      ),
    );
    expect(find.text('连接服务器后显示'), findsOneWidget);
    expect(find.byTooltip('复制指纹'), findsNothing);
  });

  testWidgets('未连接时提示', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ServerCertificateFingerprintTile(resolver: () => null),
        ),
      ),
    );
    expect(find.text('连接服务器后显示'), findsOneWidget);
    expect(find.byTooltip('复制指纹'), findsNothing);
  });
}
