import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:painel_tr4/data/vehicle_data.dart';
import 'package:painel_tr4/obd/adapters.dart';
import 'package:painel_tr4/obd/ble_link.dart';
import 'package:painel_tr4/obd/elm_link.dart';
import 'package:painel_tr4/obd/elm_source.dart';
import 'package:painel_tr4/obd/spp_link.dart';

import 'fake_link.dart';

/// Perde os primeiros comandos, como alguns adaptadores logo depois de conectar.
class _DeafAtFirst extends FakeLink {
  _DeafAtFirst(super.responses, this.deaf);
  int deaf;
  @override
  Future<void> write(List<int> bytes) async {
    if (deaf > 0) {
      deaf--;
      sent.add('perdido');
      return;
    }
    await super.write(bytes);
  }
}

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(SppLink.channel, null));

  Future<void> fromNative(String method, Map<String, Object?> args) => messenger.handlePlatformMessage(
      SppLink.channel.name, SppLink.channel.codec.encodeMethodCall(MethodCall(method, args)), (_) {});

  test('o identificador salvo diz o transporte; endereço puro continua sendo BLE', () {
    expect(linkFor('AA:BB:CC:DD:EE:FF', 'x'), isA<BleLink>());
    final l = linkFor('bt:AA:BB:CC:DD:EE:FF', 'OBDII');
    expect(l, isA<SppLink>());
    expect((l as SppLink).address, 'AA:BB:CC:DD:EE:FF');
  });

  test('ordena: padrão, com cara de OBD, pareados, sinal', () {
    const list = [
      FoundAdapter(id: '1', name: 'TV', rssi: -80),
      FoundAdapter(id: '2', name: 'Fone', rssi: -40),
      FoundAdapter(id: 'bt:3', name: 'Outro'),
      FoundAdapter(id: '4', name: 'vLinker FD-IOS', rssi: -90),
      FoundAdapter(id: 'bt:5', name: 'OBDII'),
      FoundAdapter(id: '6', name: 'Padrão', rssi: -95),
    ];
    expect([for (final d in sortDevices(list, '6')) d.id], ['6', 'bt:5', '4', 'bt:3', '2', '1']);
  });

  test('Bluetooth clássico: lista, conecta, troca bytes e avisa a queda', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(SppLink.channel, (c) async {
      calls.add(c);
      return c.method == 'bonded' ? [{'address': 'AA', 'name': 'OBDII'}] : null;
    });
    expect((await pairedAdapters()).single.id, 'bt:AA');
    final l = SppLink('AA', label: 'OBDII');
    await l.connect();
    expect(l.isConnected, true);
    final id = (calls.last.arguments as Map)['id'] as int;
    final got = <int>[];
    l.incoming.listen(got.addAll);
    await fromNative('data', {'id': id, 'bytes': Uint8List.fromList([0x3E])});
    await fromNative('data', {'id': id - 1, 'bytes': Uint8List.fromList([1])}); // de uma conexão antiga
    await Future<void>.delayed(Duration.zero);
    expect(got, [0x3E]);
    await l.write('ATZ\r'.codeUnits);
    expect((calls.last.arguments as Map)['bytes'], 'ATZ\r'.codeUnits);
    await fromNative('closed', {'id': id, 'reason': 'bt socket closed'});
    expect(l.isConnected, false);
    expect(l.dropReason, 'bt socket closed');
    await expectLater(l.write([1]), throwsA(isA<ElmLinkException>()));
  });

  test('falha ao conectar vira mensagem com o motivo', () async {
    messenger.setMockMethodCallHandler(SppLink.channel, (c) async => throw PlatformException(code: 'connect', message: 'timeout'));
    await expectLater(SppLink('AA', label: 'x').connect(),
        throwsA(isA<ElmLinkException>().having((e) => e.message, 'message', contains('timeout'))));
    expect(await pairedAdapters(), isEmpty);
  });

  test('adaptador que perde os primeiros comandos ainda conecta', () async {
    final link = _DeafAtFirst(tr4Responses, 2);
    final s = ElmSource(link);
    expect(await s.begin(), true);
    expect(s.state, ObdState.connected);
    expect(link.sent.where((c) => c == 'ATZ'), hasLength(1));
    await s.dispose();
  });

  test('duas centrais respondendo ao 0100: junta os PIDs das duas', () async {
    final link = FakeLink(Map.of(tr4Responses)
      ..['0100'] = 'SEARCHING...\r410080000000\r4100BE3EB811');
    final s = ElmSource(link);
    expect(await s.begin(), true);
    expect(s.has(0x0C), true);
    expect(s.has(0x0D), true);
    await s.dispose();
  });
}
