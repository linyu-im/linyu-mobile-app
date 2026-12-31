import 'package:flutter/foundation.dart';
import 'package:linyu/im/session.dart';

const defaultService = String.fromEnvironment('LINYU_URL', defaultValue: 'https://api.linyu.chat');
String originOf(String input) {
  final address = input.trim();
  final uri = Uri.tryParse(address);
  if (uri == null ||
      uri.host.isEmpty ||
      address.contains(RegExp(r'[\s\\%]')) ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !['', '/', '/api', '/api/'].contains(uri.path) ||
      !(uri.scheme == 'https' ||
          (!kReleaseMode &&
              uri.scheme == 'http' &&
              ['localhost', '127.0.0.1', '10.0.2.2'].contains(uri.host)))) {
    throw const ServiceError('请输入 HTTPS 服务地址，不含业务路径');
  }
  // Uri drops an empty port and may throw when reading an oversized port.
  // Only a colon after the closing bracket can introduce an IPv6 port.
  final authority = address.substring(uri.scheme.length + 3).split('/').first;
  final colon = authority.lastIndexOf(':');
  if (colon > authority.lastIndexOf(']')) {
    final port = int.tryParse(authority.substring(colon + 1), radix: 10);
    if (port == null || port < 1 || port > 65535) {
      throw const ServiceError('请检查服务器端口，范围为 1–65535');
    }
  }
  return uri.origin;
}
