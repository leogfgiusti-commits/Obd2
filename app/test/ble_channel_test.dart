import 'package:flutter_test/flutter_test.dart';
import 'package:painel_tr4/obd/ble_channel.dart';

GattChar c(String id, {bool notify = false, bool write = false}) => (id: id, notify: notify, write: write);

const long = 'e7810a71-73ae-499d-8c15-faa9aef0c3f2';
const longChar = 'bef8d6c9-9c21-4c9e-b632-bd58c1009f9f';
final GattService battery = (id: '180f', chars: [c('2a19', notify: true, write: true)]);

void main() {
  test('UUID de 16 bits vira a forma curta; os outros só minúsculas', () {
    expect(shortUuid('0000FFF0-0000-1000-8000-00805F9B34FB'), 'fff0');
    expect(shortUuid('18F0'), '18f0');
    expect(shortUuid(long.toUpperCase()), long);
  });

  test('FFF0 completo é o único candidato, mesmo com outros canais', () {
    final r = elmChannels([
      (id: '18f0', chars: [c('2af0', notify: true), c('2af1', write: true)]),
      (id: 'fff0', chars: [c('fff2', write: true), c('fff1', notify: true)]),
    ]);
    expect(r, [(service: 1, rx: 1, tx: 0)]);
  });

  test('clone que só tem FFF1 usa a mesma característica nos dois sentidos', () {
    expect(elmChannels([(id: 'fff0', chars: [c('fff1', notify: true, write: true)])]), [(service: 0, rx: 0, tx: 0)]);
    expect(elmChannels([(id: 'fff0', chars: [c('fff1', notify: true)])]), isEmpty);
  });

  test('sem FFF0, oferece 18F0 e o UUID longo, nesta ordem', () {
    final r = elmChannels([
      battery,
      (id: long, chars: [c(longChar, notify: true, write: true)]),
      (id: '000018f0-0000-1000-8000-00805f9b34fb', chars: [c('2af0', notify: true), c('2af1', write: true)]),
    ]);
    expect(r, [(service: 2, rx: 0, tx: 1), (service: 1, rx: 0, tx: 0)]);
  });

  test('serviço desconhecido serve se notifica e recebe; os padronizados não', () {
    final r = elmChannels([
      battery,
      (id: 'abcd', chars: [c('0001', notify: true)]),
      (id: 'ae00', chars: [c('ae02', notify: true, write: true), c('ae01', write: true)]),
    ]);
    expect(r, [(service: 2, rx: 0, tx: 1)]);
    expect(elmChannels([battery]), isEmpty);
  });
}
