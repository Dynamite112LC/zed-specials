import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/src/extract.dart';
import '../tool/src/third_reader.dart';

ExtractedItem _item(
  String name,
  double price, {
  double? other,
  bool agreed = false,
  bool assumedNgwee = false,
  double? cardPrice,
  int? cardQty,
}) => ExtractedItem(
  name: name,
  price: price,
  crop: const CropBox(0, 0, 10, 10),
  otherPrice: other,
  agreed: agreed,
  assumedNgwee: assumedNgwee,
  cardPrice: cardPrice,
  cardQty: cardQty,
);

/// The item after a cut-out reading of [price] for [quantity].
ExtractedItem _after(ExtractedItem item, double price, [int quantity = 1]) =>
    applyThirdReadings(
      [item],
      {
        'items': {
          recheckKey(item): {'price': price, 'quantity': quantity},
        },
      },
    ).items.single;

bool _same(double a, double b) => (a - b).abs() < 0.005;

void main() {
  group('a cut-out reading', () {
    test('that gives the price shown settles it', () {
      final now = _after(_item('Plush Bear 1m', 399.99, other: 399), 399.99);
      expect(now.price, 399.99);
      expect(now.agreed, isTrue);
      expect(now.otherPrice, isNull);
    });

    test('that gives the other reading has that one shown', () {
      final now = _after(
        _item('Vat 69 Scotch Whisky 750ml', 69, other: 249.99),
        249.99,
      );
      expect(now.price, 249.99);
      expect(now.agreed, isTrue);
      expect(now.otherPrice, isNull);
    });

    test('adds the ngwee the second reader left out', () {
      // First reader K30, second K16, printed K16.99.
      final now = _after(_item('Glass Tumbler 325ml', 30, other: 16), 16.99);
      expect(now.price, 16.99);
      expect(now.agreed, isTrue);
    });

    test('adds the ngwee the first reader missed', () {
      final now = _after(_item('Microwave Oven 20L', 2199), 2199.99);
      expect(now.price, 2199.99);
      expect(now.agreed, isTrue);
    });

    test('without ngwee does not take away the ones shown', () {
      final now = _after(_item('Gripper Cup with Straw', 99.99), 99);
      expect(now.price, 99.99);
      expect(now.agreed, isFalse);
      expect(now.otherPrice, isNull);
      // Not even with the first reader behind it: both leave ngwee out.
      final two = _after(_item('Mini Oven 24L', 2199.99, other: 2199), 2199);
      expect(two.price, 2199.99);
      expect(two.otherPrice, 2199);
    });

    test('with a price nobody else has puts the item in doubt', () {
      // The cut-out shows the neighbours too.
      final now = _after(_item('Jack Collins Perfumes Assorted', 99.99), 16);
      expect(now.price, 99.99);
      expect(now.agreed, isFalse);
      expect(now.otherPrice, 16);
    });

    test('with a third price leaves a disagreement as it was', () {
      final now = _after(
        _item('Wine Assorted 750ml', 13.99, other: 139.99),
        89,
      );
      expect(now.price, 13.99);
      expect(now.otherPrice, 139.99);
      expect(now.agreed, isFalse);
    });

    test('with the point dropped says nothing', () {
      final now = _after(_item('Dawn Roll On 45ml', 13.99), 1399);
      expect(now.price, 13.99);
      expect(now.otherPrice, isNull);
      expect(now.agreed, isFalse);
    });

    test('does not settle two prices that are one digit apart', () {
      // Printed K1499.99, the "1" half hidden behind the K: two readers
      // lose it the same way.
      final now = _after(
        _item('Ottimo Airfryer 5L', 149.99, other: 1499.99),
        149.99,
      );
      expect(now.agreed, isFalse);
      expect(now.otherPrice, 1499.99);
    });
  });

  group('deals for several', () {
    test('agree with the price of one', () {
      final item = _item('Old Chapel Wine Assorted (2 for K270)', 135);
      expect(_after(item, 270, 2).agreed, isTrue);
      expect(_after(item, 270, 2).price, 135);
      expect(_after(item, 135).agreed, isTrue);
    });

    test('are taken up when the second reader has the same total', () {
      final now = _after(_item('Four Cousins 750ml', 8, other: 224), 224, 2);
      expect(now.price, 112);
      expect(now.name, 'Four Cousins 750ml (2 for K224)');
      expect(now.agreed, isTrue);
    });

    test('that are not there are dropped when both others say so', () {
      final now = _after(
        _item('Glass Tumbler 325ml (2 for K60)', 30, other: 16),
        16.99,
      );
      expect(now.price, 16.99);
      expect(now.name, 'Glass Tumbler 325ml');
      expect(now.agreed, isTrue);
    });

    test('a pack count taken for a deal changes nothing', () {
      // "6 x 250ml" at K5: the model says K5 for 6.
      final now = _after(_item('Lacto Milk Drink 250ml', 5), 5, 6);
      expect(now.price, 5);
      expect(now.agreed, isTrue);
      expect(now.name, 'Lacto Milk Drink 250ml');
    });
  });

  test('the card price in the cut-out is no opinion on the shelf price', () {
    final item = _item('Koo Baked Beans 410g', 19.99, cardPrice: 17.99);
    final now = _after(item, 17.99);
    expect(now.price, 19.99);
    expect(now.otherPrice, isNull);
    final deal = _item('Noodles 70g', 6.99, cardPrice: 5, cardQty: 10);
    expect(_after(deal, 50, 10).otherPrice, isNull);
    expect(_after(deal, 50, 10).price, 6.99);
  });

  group('what is read', () {
    test('agreed prices are not read again', () {
      final out = applyThirdReadings([
        _item('Rice 5kg', 244.99, agreed: true),
        _item('Jam 500g', 24.99),
        _item('Soap 175g', 19.99, other: 19),
      ], null);
      expect(out.waiting.map((i) => i.name), ['Jam 500g', 'Soap 175g']);
      expect(out.items, hasLength(3));
    });

    test('an item that failed twice is left alone', () {
      final item = _item('Jam 500g', 24.99);
      Map<String, dynamic> failed(int n) => {
        'items': {
          recheckKey(item): {'failed': n, 'error': 'timed out'},
        },
      };
      expect(applyThirdReadings([item], failed(1)).waiting, hasLength(1));
      expect(applyThirdReadings([item], failed(2)).waiting, isEmpty);
    });

    test('an item that has been read is not asked about again', () {
      final item = _item('Jam 500g', 24.99);
      final out = applyThirdReadings(
        [item],
        {
          'items': {
            recheckKey(item): {'price': 1, 'quantity': 1},
          },
        },
      );
      expect(out.waiting, isEmpty);
    });
  });

  // 60 items from 36 real pages, their printed prices read by eye, and what
  // two models said of each one's cut-out in a trial run ("big": Qwen3.5 9B,
  // which the scheduled job uses; "small": Qwen3.5 4B).
  group('the trial', () {
    final rows =
        (jsonDecode(File('test/fixtures/cutout-trial.json').readAsStringSync())
                as List)
            .cast<Map<String, dynamic>>()
            .where((r) => r['kind'] != 'agreed' && r['truth'] != null)
            .toList();
    double each(Map<String, dynamic> r) =>
        (r['truth']['price'] as num) / (r['truth']['qty'] as num);
    ({int right, int broken, int open}) run(String model) {
      var right = 0, broken = 0, open = 0;
      for (final r in rows) {
        final shown = (r['shown'] as num).toDouble();
        final item = _item(
          r['name'] as String,
          shown,
          other: (r['other'] as num?)?.toDouble(),
        );
        final got = r[model] as List;
        final now = _after(item, (got[0] as num).toDouble(), got[1] as int);
        if (_same(now.price, each(r))) right++;
        if (_same(shown, each(r)) && !_same(now.price, each(r))) broken++;
        if (!now.agreed) open++;
      }
      return (right: right, broken: broken, open: open);
    }

    test('starts with 36 of 43 open prices shown right', () {
      expect(rows, hasLength(43));
      expect(
        rows.where((r) => _same((r['shown'] as num).toDouble(), each(r))),
        hasLength(36),
      );
    });

    test('the larger model settles all but one, and breaks none', () {
      final out = run('big');
      expect(out.right, 42);
      expect(out.broken, 0);
      // The air fryer, printed K1499.99 and read as K149.99 by two.
      expect(out.open, 1);
    });

    test('the smaller model breaks none either', () {
      final out = run('small');
      expect(out.broken, 0);
      expect(out.right, greaterThanOrEqualTo(38));
    });
  });
}
