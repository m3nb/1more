import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:one_more/ui/table.dart';

void main() {
  // Table areas during play and with the results panel open.
  const sizes = {
    'phone, playing': Size(375, 560),
    'phone, results': Size(375, 230),
    'small phone, playing': Size(320, 380),
    'small phone, results': Size(320, 130),
    'desktop, playing': Size(1280, 600),
    'desktop, results': Size(1280, 240),
  };

  for (final e in sizes.entries) {
    test('seats never cover each other: ${e.key}', () {
      for (var n = 2; n <= 8; n++) {
        final zoom = tableZoom(e.value, n);
        final table = e.value * zoom;
        for (var bottom = 0; bottom < n; bottom++) {
          final r = seatRects(table, n, bottom);
          for (var i = 0; i < n; i++) {
            expect((Offset.zero & table).inflate(0.5).contains(r[i].topLeft), isTrue);
            expect((Offset.zero & table).inflate(0.5).contains(r[i].bottomRight), isTrue);
            for (var j = i + 1; j < n; j++) {
              expect(r[i].deflate(0.5).overlaps(r[j].deflate(0.5)), isFalse,
                  reason: '$n players, zoom $zoom: seats $i and $j');
            }
          }
        }
      }
    });
  }

  test('a normal phone table is not shrunk during play', () {
    for (var n = 2; n <= 8; n++) {
      expect(tableZoom(const Size(375, 560), n), 1.0, reason: '$n players');
    }
  });
}
