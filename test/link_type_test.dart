import 'package:flutter_test/flutter_test.dart';
import 'package:llm_butler_app/core/network/link_type.dart';

void main() {
  group('链路类型分类', () {
    test('Tailscale 网段 100.64.0.0/10', () {
      expect(classifyLink('100.107.4.120'), LinkType.tailscale);
      expect(classifyLink('100.64.0.1'), LinkType.tailscale);
      expect(classifyLink('100.127.255.254'), LinkType.tailscale);
    });

    test('Tailscale 网段边界外不算', () {
      expect(classifyLink('100.63.0.1'), LinkType.other);
      expect(classifyLink('100.128.0.1'), LinkType.other);
    });

    test('RFC1918 私网 → 局域网', () {
      expect(classifyLink('192.168.1.5'), LinkType.lan);
      expect(classifyLink('10.0.0.2'), LinkType.lan);
      expect(classifyLink('172.16.0.1'), LinkType.lan);
      expect(classifyLink('172.31.255.254'), LinkType.lan);
    });

    test('172 网段边界外不算', () {
      expect(classifyLink('172.15.0.1'), LinkType.other);
      expect(classifyLink('172.32.0.1'), LinkType.other);
    });

    test('本机与 localhost → 局域网语义', () {
      expect(classifyLink('127.0.0.1'), LinkType.lan);
      expect(classifyLink('localhost'), LinkType.lan);
    });

    test('公网与域名 → 备用链路', () {
      expect(classifyLink('203.0.113.9'), LinkType.other);
      expect(classifyLink('mbp.tailnet-name.ts.net'), LinkType.other);
      expect(classifyLink('example.com'), LinkType.other);
    });
  });
}
