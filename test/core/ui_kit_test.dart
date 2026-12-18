// Presentation design kit (lib/core/ui_kit): renders without overflow in
// EN/AR on a small phone, and its interactive pieces behave.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mycar/core/ui_kit/ui_kit.dart';

import '../screens/helpers/screen_harness.dart';

Widget _page(List<Widget> children) => Scaffold(
  body: KitBackground(
    navy: true,
    child: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: children,
        ),
      ),
    ),
  ),
);

void main() {
  setUpAll(loadAppFonts);

  for (final locale in [en, ar]) {
    testWidgets('[${locale.languageCode}] every kit widget renders on a '
        'small phone without overflow', (tester) async {
      final long = locale == ar
          ? 'نظام المحول الحفازي كفاءة أقل من الحد المسموح (البنك 1)'
          : 'Catalyst system efficiency below threshold (bank 1) and more';
      await pumpScreen(
        tester,
        _page([
          KitHeader(long, trailing: const KitChip('3', tone: KitTone.crit)),
          KitCard(
            accent: const Color(0xFF00D9FF),
            child: Row(
              children: [
                const KitHealthRing(score: 87, color: Color(0xFF00E676)),
                const SizedBox(width: 12),
                Expanded(child: KitCaption(long)),
              ],
            ),
          ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: KitArcGauge(
                  value: 2150,
                  max: 7000,
                  color: const Color(0xFF00D9FF),
                  label: long,
                ),
              ),
              const Expanded(
                child: KitArcGauge(
                  value: 64,
                  max: 220,
                  color: Color(0xFFFF6B35),
                  label: 'km/h',
                ),
              ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              for (final c in [true, true, false])
                Expanded(
                  child: KitMetric(
                    label: long,
                    value: '123456.7',
                    unit: '°C',
                    compact: c,
                  ),
                ),
            ],
          ),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: 0.95,
            children: [
              for (final s in LampState.values)
                KitLampTile(label: long, state: s),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final t in KitTone.values)
                KitChip(long, tone: t, icon: Icons.bolt),
            ],
          ),
          const KitProgressBar(value: 0.84, tone: KitTone.warn),
          for (final v in KitButtonVariant.values)
            KitButton(label: long, onPressed: () {}, variant: v),
          const KitIconBadge(Icons.bluetooth, bordered: true),
        ]),
        locale: locale,
        size: smallPhone,
      );
      expectNoException(tester);
    });
  }

  testWidgets('KitButton: taps; loading and disabled ignore taps', (
    tester,
  ) async {
    var taps = 0;
    Future<void> pump({bool loading = false, bool enabled = true}) =>
        pumpScreen(
          tester,
          _page([
            KitButton(
              label: 'Scan',
              isLoading: loading,
              onPressed: enabled ? () => taps++ : null,
            ),
          ]),
        );
    await pump();
    await tester.tap(find.byType(KitButton));
    expect(taps, 1);
    await pump(loading: true);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byType(KitButton));
    await pump(enabled: false);
    await tester.tap(find.byType(KitButton));
    expect(taps, 1);
  });

  testWidgets('KitLampTile announces its label and state', (tester) async {
    var tapped = false;
    await pumpScreen(
      tester,
      _page([
        KitLampTile(
          label: 'Airbag',
          state: LampState.unavailable,
          semanticsValue: 'N/A',
          onTap: () => tapped = true,
        ),
      ]),
    );
    final handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.byType(KitLampTile)),
      isSemantics(label: 'Airbag', value: 'N/A', isButton: true),
    );
    handle.dispose();
    await tester.tap(find.byType(KitLampTile));
    expect(tapped, isTrue);
  });

  testWidgets('KitButton exposes its tap to screen readers', (tester) async {
    var taps = 0;
    await pumpScreen(
      tester,
      _page([KitButton(label: 'Scan', onPressed: () => taps++)]),
    );
    final handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.byType(KitButton)),
      isSemantics(
        label: 'Scan',
        isButton: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    tester.semantics.tap(find.semantics.byLabel('Scan'));
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('KitMetric: Arabic word units follow the number RTL, '
      'symbol units stay LTR', (tester) async {
    await pumpScreen(
      tester,
      _page(const [
        KitMetric(label: 'المسافة', value: '-12.5', unit: 'كم'),
        KitMetric(label: 'الحرارة', value: '91', unit: '°C'),
      ]),
      locale: ar,
    );
    Text rich(String unit) => tester.widget<Text>(
      find.byWidgetPredicate(
        (w) => w is Text && w.textSpan?.toPlainText().contains(unit) == true,
      ),
    );
    final km = rich('كم');
    expect(km.textDirection, TextDirection.rtl);
    expect(km.textSpan!.toPlainText(), contains('\u2066-12.5\u2069'));
    expect(rich('°C').textDirection, TextDirection.ltr);
    expectNoException(tester);
  });
}
