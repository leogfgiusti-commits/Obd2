/// Adaptadores encontrados e como falar com cada um. O tipo vai no identificador, que é o que
/// fica salvo: `bt:<endereço>` é Bluetooth clássico; só o endereço é BLE.
library;

import '../config.dart';
import 'ble_link.dart';
import 'ble_scanner.dart';
import 'elm_link.dart';
import 'spp_link.dart';

const _classic = 'bt:';

/// Nome com cara de adaptador OBD (ver [obdNameHints]).
bool looksLikeObdName(String name) {
  final n = name.toUpperCase();
  return obdNameHints.any(n.contains);
}

class FoundAdapter {
  const FoundAdapter({required this.id, required this.name, this.rssi, this.hasFff0 = false});

  final String id;
  final String name;

  /// Null nos pareados: o Android só diz que existem, não se estão por perto.
  final int? rssi;

  /// Anuncia o serviço FFF0, o mais comum entre os ELM327 por BLE.
  final bool hasFff0;

  bool get isClassic => id.startsWith(_classic);
  String get address => isClassic ? id.substring(_classic.length) : id;
  String get kind => isClassic ? 'Bluetooth' : 'BLE';
  String get signal => rssi == null ? '' : '$rssi dBm';

  /// Provável adaptador OBD: anuncia o serviço FFF0 ou tem nome típico de ELM327.
  bool get looksLikeObd => hasFff0 || looksLikeObdName(name);
}

/// Padrão primeiro, depois os que parecem OBD, depois os pareados e por sinal.
List<FoundAdapter> sortDevices(List<FoundAdapter> list, String? savedId) {
  int rank(FoundAdapter d) => d.id == savedId ? 0 : (d.looksLikeObd ? 1 : 2);
  return [...list]..sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : (b.rssi ?? 0).compareTo(a.rssi ?? 0);
    });
}

Future<List<FoundAdapter>> pairedAdapters() async =>
    [for (final d in await SppLink.bonded()) FoundAdapter(id: '$_classic${d.address}', name: d.name)];

/// Pareados e uma varredura BLE completa, para a tela do carro.
Future<List<FoundAdapter>> findAdapters() async => [...await pairedAdapters(), ...await BleScanner.scanOnce()];

ElmLink linkFor(String id, String label) => id.startsWith(_classic)
    ? SppLink(id.substring(_classic.length), label: label)
    : BleLink(BleScanner.deviceFromId(id), label: label);
