import 'dart:math';

import 'package:flutter/material.dart';

import '../../app/vehicle_controller.dart';
import '../../layout/block.dart';
import '../../metrics/history.dart';
import '../../metrics/metric.dart';
import '../format.dart';
import '../levels.dart';
import '../theme.dart';
import 'gauge.dart';
import 'one_line.dart';

/// Um bloco do compositor: a métrica no formato pedido, enchendo o espaço que ganhar.
/// As medidas são todas frações do bloco; nada estoura, seja qual for o tamanho ou a fonte.
class MetricBlock extends StatelessWidget {
  const MetricBlock({super.key, required this.metric, required this.format, required this.controller});

  final Metric metric;
  final BlockFormat format;
  final VehicleController controller;

  @override
  Widget build(BuildContext context) {
    final r = metric.read(controller.data, controller.trip, elapsedMs: controller.tripElapsedMs);
    return Semantics(
      container: true,
      label: '${metric.full}: ${r.text} ${r.unit}'.trim(),
      excludeSemantics: true,
      child: format == BlockFormat.speedo
          ? LayoutBuilder(
              builder: (context, box) => Center(
                child: SpeedGauge(
                  speedKmh: controller.data.speedKmh,
                  rpm: controller.data.rpm,
                  size: min(box.maxWidth, box.maxHeight),
                ),
              ),
            )
          : _Card(
              color: r.level.color,
              builder: (w, h) => switch (format) {
                BlockFormat.bar => _number(w, h, r, bar: true),
                BlockFormat.arc => _dial(w, h, r, needle: false),
                BlockFormat.needle => _dial(w, h, r, needle: true),
                BlockFormat.graph => _graph(w, h, r),
                BlockFormat.progress => _across(w, h, r, _BarPainter(r, corner: 0.3)),
                BlockFormat.progressV => _upright(w, h, r, _BarPainter(r, corner: 0.3, vertical: true)),
                BlockFormat.segments => _across(w, h, r, _SegmentsPainter(r, painelTheme.value)),
                BlockFormat.segmentsV => _upright(w, h, r, _SegmentsPainter(r, painelTheme.value, vertical: true)),
                BlockFormat.tank => _upright(w, h, r, _TankPainter(r.part, r.level.color, painelTheme.value), wide: true),
                BlockFormat.zone => _across(w, h, r, _ZonePainter(r, painelTheme.value)),
                BlockFormat.thermometer => _upright(w, h, r, _ThermometerPainter(r.part, r.level.color, painelTheme.value)),
                BlockFormat.ring => _ring(h, r),
                _ => _number(w, h, r),
              },
            ),
    );
  }

  /// Tamanho do rótulo num bloco de altura [h].
  static double _labelSize(double h) => (h * 0.16).clamp(10.0, 20.0);

  Widget _label(double size, {Alignment alignment = Alignment.centerLeft}) => SizedBox(
        height: size * 1.35,
        child: OneLine(metric.short, alignment: alignment, style: TextStyle(color: Palette.muted, fontSize: size)),
      );

  Widget _number(double w, double h, Reading r, {bool bar = false}) {
    final small = _labelSize(h);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(small),
        Expanded(child: _Value(r, w: w, h: h, unitSize: small)),
        if (bar)
          Padding(
            padding: EdgeInsets.only(top: h * 0.04),
            child: SizedBox(
              height: (h * 0.08).clamp(4.0, 14.0),
              child: CustomPaint(painter: _BarPainter(r)),
            ),
          ),
      ],
    );
  }

  /// Desenho deitado, com rótulo e valor em cima e, se houver altura, os limites da faixa embaixo.
  Widget _across(double w, double h, Reading r, CustomPainter painter) {
    final small = _labelSize(h);
    final limits = TextStyle(color: Palette.muted, fontSize: min(small, 14));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 5,
          child: Row(
            children: [
              Expanded(flex: 2, child: Align(alignment: Alignment.topLeft, child: _label(small))),
              Expanded(flex: 3, child: _Inline(r, size: min(h * 0.38, w * 0.2), alignment: Alignment.centerRight)),
            ],
          ),
        ),
        SizedBox(height: h * 0.05),
        Expanded(
          flex: 5,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: w * 0.3),
              child: CustomPaint(size: Size.infinite, painter: painter),
            ),
          ),
        ),
        if (h >= 90)
          SizedBox(
            height: limits.fontSize! * 1.5,
            child: Row(
              children: [
                Expanded(child: OneLine(_limit(r.lo), style: limits)),
                Expanded(child: OneLine(_limit(r.hi), alignment: Alignment.centerRight, style: limits)),
              ],
            ),
          ),
      ],
    );
  }

  static String _limit(double v) => fmt(v, v == v.roundToDouble() ? 0 : 1);

  /// Desenho em pé: o valor vai embaixo ou, num bloco largo, ao lado.
  Widget _upright(double w, double h, Reading r, CustomPainter painter, {bool wide = false}) {
    final beside = w > h * 0.75;
    final small = _labelSize(beside ? h : h * 0.6);
    final thick = min(w * (beside ? 0.35 : (wide ? 0.66 : 0.48)), h * (wide ? 0.55 : 0.3));
    final drawing = SizedBox(width: thick, child: CustomPaint(size: Size.infinite, painter: painter));
    if (beside) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          drawing,
          SizedBox(width: w * 0.05),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [_label(small), Expanded(child: _Value(r, w: w * 0.6, h: h, unitSize: small))],
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        _label(small, alignment: Alignment.center),
        SizedBox(height: h * 0.03),
        Expanded(child: drawing),
        SizedBox(height: h * 0.03),
        SizedBox(height: h * 0.19, width: w, child: _Inline(r, size: h * 0.17, alignment: Alignment.center)),
      ],
    );
  }

  Widget _dial(double w, double h, Reading r, {required bool needle}) {
    final small = _labelSize(h);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(small),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final side = min(box.maxWidth, box.maxHeight * 1.1); // o arco não chega embaixo
              return Center(
                child: SizedBox(
                  width: side,
                  height: side / 1.1,
                  child: CustomPaint(
                    painter: _DialPainter(r.part, r.centered, r.level.color, painelTheme.value, needle: needle),
                    child: Align(
                      // no arco o número fica no meio; com ponteiro, embaixo do eixo
                      alignment: Alignment(0, needle ? 0.98 : 0.2),
                      child: SizedBox(
                        width: side * (needle ? 0.5 : 0.62),
                        height: side * (needle ? 0.28 : 0.44),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(r.text, maxLines: 1, style: _numberStyle(side * (needle ? 0.17 : 0.27))),
                              Text(
                                r.unit,
                                maxLines: 1,
                                style: TextStyle(color: Palette.muted, fontSize: side * 0.09, height: 1.1),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _ring(double h, Reading r) {
    final small = _labelSize(h);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(small),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final side = min(box.maxWidth, box.maxHeight);
              return Center(
                child: SizedBox.square(
                  dimension: side,
                  child: CustomPaint(
                    painter: _RingPainter(r.part, r.centered, r.level.color, painelTheme.value),
                    child: Center(
                      child: SizedBox(
                        width: side * 0.62,
                        height: side * 0.5,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(r.text, maxLines: 1, style: _numberStyle(side * 0.3)),
                              Text(r.unit, maxLines: 1, style: TextStyle(color: Palette.muted, fontSize: side * 0.1, height: 1.1)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _graph(double w, double h, Reading r) {
    final small = _labelSize(h);
    final chart = CustomPaint(
      size: Size.infinite,
      painter: _GraphPainter(
        List.of(controller.historyOf(metric.id)?.samples ?? const []),
        r,
        painelTheme.value,
      ),
    );
    // baixo e largo: número à esquerda, gráfico à direita; senão, um em cima do outro
    if (h < w * 0.62) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [_label(small), Expanded(child: _Value(r, w: w * 0.4, h: h, unitSize: small))],
            ),
          ),
          SizedBox(width: w * 0.03),
          Expanded(flex: 5, child: chart),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(small),
        Expanded(flex: 2, child: _Value(r, w: w, h: h * 0.6, unitSize: small)),
        SizedBox(height: h * 0.03),
        Expanded(flex: 3, child: chart),
      ],
    );
  }
}

TextStyle _numberStyle(double size) => TextStyle(
      color: Palette.txt,
      fontSize: size,
      fontStyle: painelTheme.value.numberStyle,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()], // o número não dança quando muda
      height: 1,
    );

/// Valor e unidade. Em bloco estreito a unidade vai para baixo, e o número ganha a largura toda.
class _Value extends StatelessWidget {
  const _Value(this.r, {required this.w, required this.h, required this.unitSize});
  final Reading r;
  final double w;
  final double h;
  final double unitSize;

  @override
  Widget build(BuildContext context) {
    final narrow = w < h * 1.35;
    final number = Text(r.text, maxLines: 1, style: _numberStyle(min(h * 0.46, w * (narrow ? 0.4 : 0.3))));
    final unit = Text(r.unit, maxLines: 1, style: TextStyle(color: Palette.muted, fontSize: unitSize));
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: r.unit.isEmpty
          ? number
          : narrow
              ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [number, unit])
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [number, SizedBox(width: unitSize * 0.3), unit],
                ),
    );
  }
}

/// Valor e unidade numa linha só, encolhendo se faltar largura.
class _Inline extends StatelessWidget {
  const _Inline(this.r, {required this.size, required this.alignment});
  final Reading r;
  final double size;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(r.text, maxLines: 1, style: _numberStyle(size)),
            if (r.unit.isNotEmpty) ...[
              SizedBox(width: size * 0.12),
              Text(r.unit, maxLines: 1, style: TextStyle(color: Palette.muted, fontSize: size * 0.5)),
            ],
          ],
        ),
      );
}

/// O mesmo cartão do `ValueTile`: filete ao lado no clássico, em cima nos esportivos.
class _Card extends StatelessWidget {
  const _Card({required this.color, required this.builder});
  final Color color;
  final Widget Function(double w, double h) builder;

  @override
  Widget build(BuildContext context) {
    final t = painelTheme.value;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: t.panel, borderRadius: BorderRadius.circular(t.radius)),
      child: Flex(
        direction: t.isClassic ? Axis.horizontal : Axis.vertical,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(width: 4, height: 3, color: color),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final pad = (min(box.maxWidth, box.maxHeight) * 0.07).clamp(3.0, 12.0);
                return Padding(
                  padding: EdgeInsets.all(pad),
                  child: builder(box.maxWidth - 2 * pad, box.maxHeight - 2 * pad),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Desenha em pé o que foi escrito deitado: o começo da faixa fica embaixo.
Size _turnUp(Canvas canvas, Size size) {
  canvas.translate(0, size.height);
  canvas.rotate(-pi / 2);
  return Size(size.height, size.width);
}

/// Barra do valor; a centrada sai do meio.
class _BarPainter extends CustomPainter {
  _BarPainter(Reading r, {this.corner = 0.5, this.vertical = false})
      : part = r.part,
        centered = r.centered,
        color = r.level.color,
        theme = painelTheme.value;
  final double? part;
  final bool centered;
  final Color color;
  final PainelTheme theme;

  /// Raio do canto, em fração da espessura. Abaixo de meio, nunca passa do canto do tema.
  final double corner;
  final bool vertical;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    final s = vertical ? _turnUp(canvas, size) : size;
    final r = Radius.circular(corner < 0.5 ? min(s.height * corner, theme.radius) : s.height * corner);
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & s, r));
    canvas.drawRect(Offset.zero & s, Paint()..color = theme.line);
    final p = part;
    final mid = s.width / 2;
    if (p != null) {
      final rect = centered
          ? Rect.fromLTRB(min(mid, mid + mid * p), 0, max(mid, mid + mid * p), s.height)
          : Rect.fromLTWH(0, 0, s.width * p, s.height);
      canvas.drawRect(rect, Paint()..color = color);
    }
    if (centered) {
      canvas.drawRect(Rect.fromCenter(center: Offset(mid, s.height / 2), width: 1.5, height: s.height), Paint()..color = theme.txt);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BarPainter o) =>
      o.part != part ||
      o.centered != centered ||
      o.color != color ||
      o.theme != theme ||
      o.corner != corner ||
      o.vertical != vertical;
}

/// Fileira de luzes. Cada uma tem a cor da faixa onde está, mas nunca mais grave que a leitura:
/// com a bateria boa, as primeiras não podem acender em vermelho.
class _SegmentsPainter extends CustomPainter {
  _SegmentsPainter(this.r, this.theme, {this.vertical = false});
  final Reading r;
  final PainelTheme theme;
  final bool vertical;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    final s = vertical ? _turnUp(canvas, size) : size;
    // número par: a centrada tem o zero entre duas luzes
    final n = (s.width / 24).round().clamp(5, 14) * 2;
    final step = s.width / n;
    final gap = step * 0.24;
    final part = r.part;
    final at = part == null ? null : (r.centered ? (part + 1) / 2 : part);
    final from = r.centered ? 0.5 : 0.0;
    for (var i = 0; i < n; i++) {
      final f = (i + 0.5) / n;
      final on = at != null && f >= min(from, at) && f <= max(from, at);
      final own = r.levelOn(f);
      final color = on ? (own.index < r.level.index ? own : r.level).color : theme.line;
      // deitada, cresce como as luzes de troca de marcha
      final tall = vertical || r.centered ? s.height : s.height * (0.5 + 0.5 * i / (n - 1));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * step + gap / 2, s.height - tall, step - gap, tall),
          Radius.circular(min(theme.radius, step * 0.2)),
        ),
        Paint()..color = color,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SegmentsPainter o) =>
      o.r.part != r.part ||
      o.r.level != r.level ||
      o.r.levelAt != r.levelAt ||
      o.r.centered != r.centered ||
      o.theme != theme ||
      o.vertical != vertical;
}

/// Reservatório com o líquido na altura do valor.
class _TankPainter extends CustomPainter {
  _TankPainter(this.part, this.color, this.theme);
  final double? part;
  final Color color;
  final PainelTheme theme;

  @override
  void paint(Canvas canvas, Size size) {
    final edge = (size.width * 0.035).clamp(1.5, 4.0);
    final outer = (Offset.zero & size).deflate(edge / 2);
    final radius = size.shortestSide * 0.16;
    canvas.drawRRect(
      RRect.fromRectAndRadius(outer, Radius.circular(radius)),
      Paint()
        ..color = theme.muted
        ..style = PaintingStyle.stroke
        ..strokeWidth = edge,
    );
    final inner = outer.deflate(edge * 1.8);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(inner, Radius.circular(max(0, radius - edge * 1.8))));
    canvas.drawRect(inner, Paint()..color = theme.line);
    final p = part;
    if (p != null && p > 0) {
      final y = inner.bottom - inner.height * p;
      // a onda some nas pontas, para vazio e cheio não enganarem
      final wave = min(inner.width * 0.05, inner.height * min(p, 1 - p));
      final q = inner.width / 4;
      canvas.drawPath(
        Path()
          ..moveTo(inner.left, y)
          ..relativeQuadraticBezierTo(q, -wave * 2, q * 2, 0)
          ..relativeQuadraticBezierTo(q, wave * 2, q * 2, 0)
          ..lineTo(inner.right, inner.bottom)
          ..lineTo(inner.left, inner.bottom)
          ..close(),
        Paint()..color = color,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TankPainter o) => o.part != part || o.color != color || o.theme != theme;
}

/// Coluna de mercúrio com o bulbo sempre cheio.
class _ThermometerPainter extends CustomPainter {
  _ThermometerPainter(this.part, this.color, this.theme);
  final double? part;
  final Color color;
  final PainelTheme theme;

  @override
  void paint(Canvas canvas, Size size) {
    final bulb = min(size.width * 0.32, size.height * 0.16);
    final center = Offset(size.width * 0.42, size.height - bulb);
    final tube = bulb * 0.62;
    final glass = Paint()..color = theme.line;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTRB(center.dx - tube, 0, center.dx + tube, center.dy), Radius.circular(tube)),
      glass,
    );
    canvas.drawCircle(center, bulb, glass);
    // o zero fica logo acima do bulbo
    final low = center.dy - bulb;
    final high = tube;
    for (var i = 0; i <= 4; i++) {
      final y = low + (high - low) * i / 4;
      final x = center.dx + tube + bulb * 0.35;
      canvas.drawLine(
        Offset(x, y),
        Offset(x + bulb * (i.isEven ? 0.6 : 0.35), y),
        Paint()
          ..color = theme.muted
          ..strokeWidth = 1.5,
      );
    }
    final p = part;
    if (p == null) return;
    final fill = Paint()..color = color;
    final inner = tube * 0.58;
    canvas.drawCircle(center, bulb * 0.76, fill);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(center.dx - inner, low + (high - low) * p, center.dx + inner, center.dy),
        Radius.circular(inner),
      ),
      fill,
    );
  }

  @override
  bool shouldRepaint(_ThermometerPainter o) => o.part != part || o.color != color || o.theme != theme;
}

/// Volta completa a partir do alto; a centrada vai para um lado ou para o outro.
class _RingPainter extends CustomPainter {
  _RingPainter(this.part, this.centered, this.color, this.theme);
  final double? part;
  final bool centered;
  final Color color;
  final PainelTheme theme;

  @override
  void paint(Canvas canvas, Size size) {
    final thick = size.shortestSide * 0.11;
    final rect = (Offset.zero & size).deflate(thick / 2);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thick
      ..color = theme.line;
    canvas.drawArc(rect, 0, 2 * pi, false, stroke);
    final p = part;
    if (p != null) canvas.drawArc(rect, -pi / 2, (centered ? pi : 2 * pi) * p, false, stroke..color = color);
    if (centered) {
      canvas.drawRect(Rect.fromLTWH(size.width / 2 - 1, 0, 2, thick), Paint()..color = theme.txt);
    }
  }

  @override
  bool shouldRepaint(_RingPainter o) =>
      o.part != part || o.centered != centered || o.color != color || o.theme != theme;
}

/// Régua com a faixa boa marcada e um cursor no valor.
class _ZonePainter extends CustomPainter {
  _ZonePainter(this.r, this.theme);
  final Reading r;
  final PainelTheme theme;

  @override
  void paint(Canvas canvas, Size size) {
    final top = size.height * 0.45;
    final track = Rect.fromLTRB(0, top, size.width, size.height * 0.9);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(track, Radius.circular(min(theme.radius, track.height / 2))));
    canvas.drawRect(track, Paint()..color = theme.line);
    const steps = 200;
    final good = Paint()..color = Palette.ok.withValues(alpha: 0.5);
    int? start;
    for (var i = 0; i <= steps; i++) {
      final ok = i < steps && r.levelOn((i + 0.5) / steps) == Level.ok;
      if (ok) {
        start ??= i;
      } else if (start != null) {
        canvas.drawRect(Rect.fromLTRB(size.width * start / steps, track.top, size.width * i / steps, track.bottom), good);
        start = null;
      }
    }
    canvas.restore();
    final part = r.part;
    if (part == null) return;
    final half = size.height * 0.2;
    final x = (size.width * (r.centered ? (part + 1) / 2 : part)).clamp(half, size.width - half);
    canvas.drawRect(Rect.fromLTRB(x - 1.5, top, x + 1.5, size.height), Paint()..color = theme.txt);
    canvas.drawPath(
      Path()..addPolygon([Offset(x - half, top - half * 1.8), Offset(x + half, top - half * 1.8), Offset(x, top)], true),
      Paint()..color = r.level.color,
    );
  }

  @override
  bool shouldRepaint(_ZonePainter o) =>
      o.r.part != r.part || o.r.level != r.level || o.r.levelAt != r.levelAt || o.r.hi != r.hi || o.theme != theme;
}

/// Mostrador de 240°: arco cheio até o valor, ou ponteiro sobre marcas.
class _DialPainter extends CustomPainter {
  _DialPainter(this.part, this.centered, this.color, this.theme, {required this.needle});
  final double? part;
  final bool centered;
  final Color color;
  final PainelTheme theme;
  final bool needle;

  static const _start = 150 * pi / 180;
  static const _span = 240 * pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2;
    final center = Offset(radius, radius);
    // a centrada vai de -1 a 1; no mostrador, zero fica no alto
    final p = part;
    final at = p == null ? null : (centered ? (p + 1) / 2 : p);
    final thick = radius * (needle ? 0.07 : 0.17);
    final rect = Rect.fromCircle(center: center, radius: radius - thick / 2);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thick
      ..color = theme.line;
    canvas.drawArc(rect, _start, _span, false, stroke);
    if (!needle) {
      if (at != null) {
        final from = centered ? 0.5 : 0.0;
        canvas.drawArc(rect, _start + _span * min(from, at), _span * (at - from).abs(), false, stroke..color = color);
      }
      if (centered) _radial(canvas, center, _start + _span / 2, radius - thick, radius, 2, theme.txt);
      return;
    }
    for (var k = 0; k <= 20; k++) {
      final major = k % 5 == 0;
      _radial(canvas, center, _start + _span * k / 20, radius * (major ? 0.72 : 0.82), radius * 0.92,
          radius * (major ? 0.035 : 0.018), major ? theme.txt : theme.muted);
    }
    if (at != null) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(_start + _span * at);
      final w = radius * 0.05;
      canvas.drawPath(
        Path()..addPolygon([Offset(-radius * 0.14, -w), Offset(radius * 0.88, -w * 0.25), Offset(radius * 0.88, w * 0.25), Offset(-radius * 0.14, w)], true),
        Paint()..color = color,
      );
      canvas.restore();
    }
    canvas.drawCircle(center, radius * 0.1, Paint()..color = theme.txt);
  }

  void _radial(Canvas canvas, Offset c, double angle, double from, double to, double width, Color color) {
    final dir = Offset(cos(angle), sin(angle));
    canvas.drawLine(c + dir * from, c + dir * to, Paint()..color = color..strokeWidth = width);
  }

  @override
  bool shouldRepaint(_DialPainter o) =>
      o.part != part || o.centered != centered || o.color != color || o.theme != theme || o.needle != needle;
}

/// O último minuto. A escala se ajusta ao que apareceu, mas nunca amplia mais que um quinto da
/// faixa do mostrador: ruído de leitura não pode parecer uma oscilação.
class _GraphPainter extends CustomPainter {
  _GraphPainter(this.samples, this.reading, this.theme);
  final List<Sample> samples;
  final Reading reading;
  final PainelTheme theme;

  /// Mais que isso sem amostra (outra página aberta) é falha, não uma reta ligando os pontos.
  static const _maxGapMs = 5000;

  @override
  void paint(Canvas canvas, Size size) {
    final base = Paint()
      ..color = theme.line
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), base);
    // o consumo troca de unidade ao parar: só se compara o que está na unidade de agora
    double? valueOf(Sample s) => s.unit == reading.unit ? s.value : null;
    final values = samples.map(valueOf).nonNulls;
    if (values.isEmpty) return;
    var lo = values.reduce(min);
    var hi = values.reduce(max);
    final missing = (reading.hi - reading.lo) / 5 - (hi - lo);
    if (missing > 0) {
      lo -= missing / 2;
      hi += missing / 2;
    }
    const inset = 2.0;
    final end = samples.last.at;
    Offset point(Sample s, double v) => Offset(
          size.width * (1 - (end - s.at) / MetricHistory.windowMs),
          inset + (size.height - 2 * inset) * (1 - (v - lo) / (hi - lo)),
        );
    if (reading.centered && lo < 0 && hi > 0) {
      final y = inset + (size.height - 2 * inset) * (hi / (hi - lo));
      canvas.drawLine(Offset(0, y), Offset(size.width, y), base);
    }
    final line = Paint()
      ..color = reading.level.color
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = (size.height * 0.03).clamp(1.5, 4.0);
    final path = Path();
    var pen = false;
    var last = samples.first.at;
    for (final s in samples) {
      if (s.at - last > _maxGapMs) pen = false;
      last = s.at;
      final v = valueOf(s);
      if (v == null) {
        pen = false;
        continue;
      }
      final o = point(s, v);
      pen ? path.lineTo(o.dx, o.dy) : path.moveTo(o.dx, o.dy);
      pen = true;
    }
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawPath(path, line);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GraphPainter o) =>
      o.theme != theme ||
      o.reading.unit != reading.unit ||
      o.reading.level != reading.level ||
      o.samples.length != samples.length ||
      (samples.isNotEmpty && o.samples.last != samples.last);
}
