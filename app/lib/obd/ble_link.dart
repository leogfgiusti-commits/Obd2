import 'dart:async';
import 'dart:math';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../l10n/strings.dart';
import 'ble_channel.dart';
import 'elm_link.dart';

/// `true` se [uuid] é o UUID curto de 16 bits informado (ex.: 'fff0'), em qualquer forma.
bool uuidIs(Guid uuid, String short16) {
  final s = uuid.toString().toLowerCase();
  return s == short16 || s.startsWith('0000$short16-');
}

/// Transporte BLE para o ELM327. O KONNWEI usa o serviço FFF0 (porte de `obd_ble.h`, validado
/// com o adaptador real no firmware); os outros adaptadores, o que [elmChannels] achar.
class BleLink implements ElmLink {
  BleLink(this.device, {this.label});

  final BluetoothDevice device;
  final String? label;

  BluetoothCharacteristic? _rx;
  BluetoothCharacteristic? _tx;
  final StreamController<List<int>> _incoming = StreamController<List<int>>.broadcast();
  StreamSubscription<List<int>>? _notifySub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  bool _connected = false;

  /// [disconnect] já foi chamado: interrompe as novas tentativas.
  bool _closed = false;
  String _dropReason = '';

  /// No Android a primeira tentativa às vezes falha na hora (erro GATT 133) e a seguinte funciona.
  static const _connectTries = 3;

  /// Quanto um canal tem para responder quando há mais de um candidato.
  static const _probeTime = Duration(milliseconds: 1500);

  @override
  String get name => label ?? (device.platformName.isNotEmpty ? device.platformName : device.remoteId.str);
  @override
  bool get isConnected => _connected;
  @override
  String get dropReason => _dropReason;
  @override
  Stream<List<int>> get incoming => _incoming.stream;

  @override
  Future<void> connect() async {
    final since = Stopwatch()..start();
    for (var i = 1;; i++) {
      try {
        await device.connect(timeout: const Duration(seconds: 10));
        break;
      } catch (e) {
        // só insiste em falha imediata: se esgotou o tempo, o adaptador não está por perto
        if (_closed || i >= _connectTries || since.elapsed.inSeconds >= 10) {
          throw ElmLinkException('${tr.bleConnFailed}: $e');
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    if (_closed) {
      await _safeDisconnect();
      throw ElmLinkException(tr.bleDisconnected);
    }
    _connected = true;
    _connSub = device.connectionState.listen((s) {
      if (s != BluetoothConnectionState.disconnected || !_connected) return;
      _connected = false;
      final r = device.disconnectReason;
      if (r != null) _dropReason = '${r.description ?? ''} ${r.code ?? ''}'.trim();
    });

    List<BluetoothService> services = const [];
    try {
      services = await device.discoverServices();
    } catch (e) {
      await _safeDisconnect();
      throw ElmLinkException('${tr.bleDiscoveryFailed}: $e');
    }
    final channels = elmChannels([
      for (final s in services)
        (
          id: s.uuid.toString(),
          chars: [
            for (final c in s.characteristics)
              (
                id: c.uuid.toString(),
                notify: c.properties.notify || c.properties.indicate,
                write: c.properties.write || c.properties.writeWithoutResponse,
              ),
          ],
        ),
    ]);
    // a lista vai na mensagem: é o que falta saber para dar suporte ao adaptador
    final ids = services.map((s) => shortUuid(s.uuid.toString())).join(', ');
    if (channels.isEmpty) {
      await _safeDisconnect();
      throw ElmLinkException('${tr.bleNoService} ($ids)');
    }
    Object? failure;
    for (final ch in channels) {
      if (_closed || !_connected) break;
      final chars = services[ch.service].characteristics;
      try {
        await _open(chars[ch.rx], chars[ch.tx]);
        if (channels.length == 1 || await _answers()) return;
      } catch (e) {
        failure = e;
      }
      await _close();
    }
    await _safeDisconnect();
    if (_closed) throw ElmLinkException(tr.bleDisconnected);
    throw ElmLinkException(failure == null ? '${tr.bleNoAnswer} ($ids)' : '${tr.bleSubscribeFailed}: $failure');
  }

  Future<void> _open(BluetoothCharacteristic rx, BluetoothCharacteristic tx) async {
    await rx.setNotifyValue(true);
    _notifySub = rx.onValueReceived.listen(_incoming.add);
    _rx = rx;
    _tx = tx;
  }

  /// Pergunta a versão e espera o prompt: só o canal do ELM327 devolve `>`.
  Future<bool> _answers() async {
    final prompt = _incoming.stream.firstWhere((b) => b.contains(0x3E)).then((_) => true, onError: (Object _) => false);
    await write('ATI\r'.codeUnits);
    return prompt.timeout(_probeTime, onTimeout: () => false);
  }

  Future<void> _close() async {
    await _notifySub?.cancel();
    _notifySub = null;
    final rx = _rx;
    _rx = null;
    _tx = null;
    if (rx == null || !_connected) return;
    try {
      await rx.setNotifyValue(false);
    } catch (_) {
      // já caiu; quem chamou segue para o próximo canal ou desconecta
    }
  }

  @override
  Future<void> write(List<int> bytes) async {
    final tx = _tx;
    if (tx == null || !_connected) throw ElmLinkException(tr.bleDisconnected);
    var mtu = device.mtuNow - 3;
    if (mtu < 20) mtu = 20;
    // escreve sem resposta quando a característica permite, como o firmware; fragmenta pelo MTU
    final withoutResponse = tx.properties.writeWithoutResponse;
    for (var off = 0; off < bytes.length; off += mtu) {
      final end = min(off + mtu, bytes.length);
      try {
        await tx.write(bytes.sublist(off, end), withoutResponse: withoutResponse);
      } catch (e) {
        throw ElmLinkException('${tr.bleWriteFailed}: $e');
      }
    }
  }

  @override
  Future<int> readRssi() async {
    try {
      return await device.readRssi();
    } catch (_) {
      return 0;
    }
  }

  @override
  Future<void> disconnect() async {
    _closed = true;
    await _connSub?.cancel();
    _connSub = null;
    await _close();
    await _safeDisconnect();
  }

  Future<void> _safeDisconnect() async {
    _connected = false;
    try {
      await device.disconnect();
    } catch (_) {
      // já desconectado
    }
  }
}
