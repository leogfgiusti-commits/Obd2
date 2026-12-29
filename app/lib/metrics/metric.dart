import '../data/vehicle_data.dart';
import '../l10n/strings.dart';
import '../ui/format.dart';
import '../ui/levels.dart';

/// Grupo da métrica na lista de escolha do editor.
enum MetricGroup {
  trip,
  fuel,
  engine,
  temperature,
  air,
  mixture,
  vehicle;

  String get label => tr.metricGroups[name] ?? name;
}

/// De onde uma métrica lê. [elapsedMs] é o tempo de viagem, que depende do relógio do controlador.
typedef MetricInput = ({VehicleData data, TripData trip, int? elapsedMs});

/// Uma leitura pronta para desenhar. Unidade, faixa e nível vêm junto do valor porque o consumo
/// troca os três quando o carro para.
class Reading {
  const Reading({
    required this.value,
    required this.text,
    this.unit = '',
    this.lo = 0,
    this.hi = 1,
    required this.level,
    this.centered = false,
    this.levelAt,
  });

  /// `null` = sem leitura, ou métrica de texto.
  final double? value;
  final String text;
  final String unit;

  /// Faixa do mostrador.
  final double lo;
  final double hi;
  final Level level;
  final bool centered;

  /// Nível que outro valor da mesma faixa teria; `null` = a métrica não tem faixas.
  final Level Function(double? v)? levelAt;

  /// Nível no ponto [f] do mostrador, de 0 (início) a 1 (fim).
  Level levelOn(double f) => levelAt?.call(lo + f * (hi - lo)) ?? level;

  /// Quanto do mostrador encher: 0 a 1 ou, centrada, -1 a 1 a partir do meio.
  double? get part {
    final v = value;
    if (v == null) return null;
    return centered ? (v / hi).clamp(-1.0, 1.0) : ((v - lo) / (hi - lo)).clamp(0.0, 1.0);
  }
}

/// Um valor que o painel sabe mostrar. O [id] é gravado nas preferências: depois de publicado,
/// nunca muda de nome.
class Metric {
  const Metric(this.id, this.group, this._read, {this.isText = false, this.hasZone = false, this.needs = const [], this.uses = const []});

  /// Métrica numérica comum, de unidade e faixa fixas.
  Metric.number(
    String id,
    MetricGroup group,
    double? Function(MetricInput i) value, {
    required String unit,
    required double lo,
    required double hi,
    int decimals = 0,
    Level Function(double? v) level = plainLevel,
    List<List<int>> needs = const [],
    List<int> uses = const [],
    bool hasZone = false,
  }) : this(id, group, hasZone: hasZone, needs: needs, uses: uses, (i) {
          final v = value(i);
          return Reading(value: v, text: fmt(v, decimals), unit: unit, lo: lo, hi: hi, level: level(v), levelAt: level);
        });

  final String id;
  final MetricGroup group;
  final Reading Function(MetricInput i) _read;

  /// Só aceita o formato de número (malha de combustível, tempo).
  final bool isText;

  /// Tem uma faixa boa que vale marcar no mostrador.
  final bool hasZone;

  /// PIDs de que a métrica precisa. Cada item é uma lista de alternativas em ordem de preferência:
  /// basta o carro ter uma delas. Vazio = não depende do carro (tensão do adaptador, tempo).
  final List<List<int>> needs;

  /// PIDs que melhoram o valor, mas não fazem falta.
  final List<int> uses;

  /// [supported] nulo = carro desconhecido: tudo pode ser escolhido.
  bool availableWith(Set<int>? supported) =>
      supported == null || needs.every((alternatives) => alternatives.any(supported.contains));

  /// Rótulo do bloco.
  String get short => tr.metrics[id]?.short ?? id;

  /// Nome na lista de escolha.
  String get full => tr.metrics[id]?.full ?? id;

  Reading read(VehicleData data, TripData trip, {int? elapsedMs}) =>
      _read((data: data, trip: trip, elapsedMs: elapsedMs));
}
