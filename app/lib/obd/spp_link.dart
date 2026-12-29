import 'dart:async';

import 'package:flutter/services.dart';

import '../l10n/strings.dart';
import 'elm_link.dart';

/// Transporte por Bluetooth clássico (porta serial, SPP), pelo `SppLink.kt`. O aparelho
/// precisa estar pareado nas configurações do Android.
class SppLink implements ElmLink {
  SppLink(this.address, {required this.label});

  static const channel = MethodChannel('painel_obd2/spp');

  /// O nativo mantém uma conexão por vez; o número separa os avisos da atual dos de uma antiga.
  static int _lastId = 0;
  static SppLink? _current;

  final String address;
  final String label;
  final int _id = ++_lastId;
  final StreamController<List<int>> _incoming = StreamController<List<int>>.broadcast();
  bool _connected = false;
  bool _closed = false;
  String _dropReason = '';

  /// Aparelhos clássicos já pareados (endereço e nome). Vazio se não der para consultar.
  static Future<List<({String address, String name})>> bonded() async {
    try {
      final r = await channel.invokeListMethod<Map<Object?, Object?>>('bonded');
      return [for (final d in r ?? const []) (address: d['address']! as String, name: d['name']! as String)];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  static Future<void> openSettings() async {
    try {
      await channel.invokeMethod<void>('settings');
    } on MissingPluginException {
      // fora do Android
    } on PlatformException {
      // aparelho sem essa tela
    }
  }

  static Future<void> _onCall(MethodCall call) async {
    final a = call.arguments as Map;
    final link = _current;
    if (link == null || a['id'] != link._id) return;
    if (call.method == 'data') {
      link._incoming.add(a['bytes'] as Uint8List);
    } else if (call.method == 'closed') {
      link._connected = false;
      link._dropReason = a['reason'] as String;
    }
  }

  @override
  String get name => label;
  @override
  bool get isConnected => _connected;
  @override
  String get dropReason => _dropReason;
  @override
  Stream<List<int>> get incoming => _incoming.stream;

  @override
  Future<void> connect() async {
    _current = this;
    channel.setMethodCallHandler(_onCall);
    try {
      await channel.invokeMethod<void>('connect', {'id': _id, 'address': address});
    } on PlatformException catch (e) {
      throw ElmLinkException('${tr.sppConnFailed} (${e.message ?? e.code})');
    }
    if (_closed) {
      await disconnect();
      throw ElmLinkException(tr.bleDisconnected);
    }
    _connected = true;
  }

  @override
  Future<void> write(List<int> bytes) async {
    if (!_connected) throw ElmLinkException(tr.bleDisconnected);
    try {
      await channel
          .invokeMethod<void>('write', {'id': _id, 'bytes': Uint8List.fromList(bytes)})
          .timeout(const Duration(seconds: 3));
    } on PlatformException catch (e) {
      throw ElmLinkException('${tr.bleWriteFailed}: ${e.message ?? e.code}');
    } on TimeoutException {
      throw ElmLinkException(tr.bleWriteFailed);
    }
  }

  /// O Android não informa o sinal de uma conexão clássica.
  @override
  Future<int> readRssi() async => 0;

  @override
  Future<void> disconnect() async {
    _closed = true;
    _connected = false;
    try {
      await channel.invokeMethod<void>('disconnect', _id);
    } on PlatformException {
      // já desconectado
    }
  }
}
