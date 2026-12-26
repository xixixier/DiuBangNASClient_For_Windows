/// 文件职责：证书 SHA-256 指纹的计算与显示格式。
/// 对外接口：CertificateFingerprint
///
/// 服务端的 caSha256 = 根证书 DER 的 SHA-256（小写十六进制，无分隔）。
/// TLS 握手时服务端发送「叶证书 + 根证书」，其他应用（如积微）取链顶证书算指纹，
/// 得到的就是这个值；局域网广播 TXT 里的 caSha256 也是它。显示时统一为
/// 大写、每 4 位一组、空格分隔、共 16 组，便于逐组口头核对。
library;

import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;

class CertificateFingerprint {
  const CertificateFingerprint._();

  /// PEM 证书（取第一张）DER 的 SHA-256，小写十六进制；解析失败返回 null。
  static String? sha256OfPem(String pem) {
    final match = RegExp(
      r'-----BEGIN CERTIFICATE-----([\s\S]*?)-----END CERTIFICATE-----',
    ).firstMatch(pem);
    if (match == null) return null;
    final body = match.group(1)!.replaceAll(RegExp(r'\s'), '');
    if (body.isEmpty) return null;
    try {
      return crypto.sha256.convert(base64Decode(body)).toString();
    } on FormatException {
      return null;
    }
  }

  /// 去掉空格、冒号、连字符并转小写；不是 64 位十六进制时返回 null。
  static String? normalize(String? value) {
    if (value == null) return null;
    final hex = value.replaceAll(RegExp(r'[\s:\-]'), '').toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hex)) return null;
    return hex;
  }

  /// 「AB12 CD34 …」：大写、每 4 位一组、空格分隔（16 组）；无效时返回 null。
  static String? display(String? value) {
    final hex = normalize(value);
    if (hex == null) return null;
    final upper = hex.toUpperCase();
    return [
      for (var i = 0; i < upper.length; i += 4) upper.substring(i, i + 4),
    ].join(' ');
  }
}
