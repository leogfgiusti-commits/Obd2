/// Escolha do canal serial de um adaptador ELM327 por BLE. Não existe um padrão: cada
/// fabricante usa um serviço, com uma característica que notifica e outra que recebe.
library;

/// Característica GATT, só com o que a escolha precisa. [id] na forma curta ou longa.
typedef GattChar = ({String id, bool notify, bool write});
typedef GattService = ({String id, List<GattChar> chars});

/// Posições do serviço e das características de recepção e envio na lista recebida.
typedef ElmChannel = ({int service, int rx, int tx});

/// Serviços vistos em adaptadores OBD: serviço, recepção e envio.
const _known = [
  ('fff0', 'fff1', 'fff2'), // KONNWEI e a maioria dos clones
  ('18f0', '2af0', '2af1'),
  ('e7810a71-73ae-499d-8c15-faa9aef0c3f2', 'bef8d6c9-9c21-4c9e-b632-bd58c1009f9f', 'bef8d6c9-9c21-4c9e-b632-bd58c1009f9f'),
  ('ffe0', 'ffe1', 'ffe1'), // módulos HM-10
];

const _baseSuffix = '-0000-1000-8000-00805f9b34fb';

/// Minúsculas e, se for um UUID de 16 bits, só os 4 dígitos.
String shortUuid(String id) {
  final s = id.toLowerCase();
  return s.length == 36 && s.startsWith('0000') && s.endsWith(_baseSuffix) ? s.substring(4, 8) : s;
}

/// Canais que podem ser o do ELM327, do mais provável para o menos. FFF0 completo basta
/// sozinho; senão, os conhecidos; na falta deles, todo serviço que notifica e recebe,
/// fora os padronizados pelo Bluetooth (bateria, informações do aparelho...).
List<ElmChannel> elmChannels(List<GattService> services) {
  final found = <ElmChannel>[];
  for (final (svc, rxId, txId) in _known) {
    for (var s = 0; s < services.length; s++) {
      if (shortUuid(services[s].id) != svc) continue;
      final chars = services[s].chars;
      final rx = chars.indexWhere((c) => shortUuid(c.id) == rxId);
      if (rx < 0) continue;
      var tx = chars.indexWhere((c) => shortUuid(c.id) == txId);
      // alguns clones usam uma só característica para os dois sentidos
      if (tx < 0 && chars[rx].write) tx = rx;
      if (tx < 0) continue;
      found.add((service: s, rx: rx, tx: tx));
      if (svc == 'fff0') return found;
    }
  }
  if (found.isNotEmpty) return found;
  for (var s = 0; s < services.length; s++) {
    final id = shortUuid(services[s].id);
    if (id.length == 4 && id.startsWith('18')) continue;
    final chars = services[s].chars;
    final rx = chars.indexWhere((c) => c.notify);
    if (rx < 0) continue;
    var tx = chars.indexWhere((c) => c.write && !c.notify);
    if (tx < 0) tx = chars.indexWhere((c) => c.write);
    if (tx >= 0) found.add((service: s, rx: rx, tx: tx));
  }
  return found;
}
