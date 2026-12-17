import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:netease_client/pages/now_playing/player_controls.dart';
import 'package:netease_client/state/player_controller.dart';

import 'support/fakes.dart';

void main() {
  testWidgets('time labels stay at track edges and pills stay centered', (tester) async {
    final f = await fakeServices();
    final player = f.services.player;
    addTearDown(player.dispose);
    const pills = Key('pills');
    for (final width in [320.0, 224.0]) {
      for (final pillWidth in [52.0, 130.0, 186.0]) {
        await tester.pumpWidget(
          PlayerScope(
            controller: player,
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: width,
                    child: SeekBar(center: SizedBox(key: pills, width: pillWidth, height: 24)),
                  ),
                ),
              ),
            ),
          ),
        );
        final track = tester.getRect(find.byType(Slider));
        final left = find.text('00:00');
        final right = find.text('-00:00');
        final group = find.byKey(pills);
        expect(tester.getTopLeft(left).dx, closeTo(track.left, 0.01));
        expect(tester.getTopRight(right).dx, closeTo(track.right, 0.01));
        expect(tester.getCenter(group).dx, closeTo(track.center.dx, 0.01));
        expect(tester.getTopRight(left).dx, lessThan(tester.getTopLeft(group).dx));
        expect(tester.getTopLeft(right).dx, greaterThan(tester.getTopRight(group).dx));
      }
    }
  });
}
