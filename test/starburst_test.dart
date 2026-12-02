import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zed_specials/src/models.dart';
import 'package:zed_specials/src/widgets.dart';

import '../tool/src/extract.dart';
import '../tool/src/second_reader.dart';
import '../tool/src/third_reader.dart';

OcrLine _line(String t, double x, double y, double w, double h) =>
    OcrLine(t, x, y, w, h, h, 1);

/// Body text for the reader to size things against, as a real page has.
List<OcrLine> _smallPrint() => [
  for (var i = 0; i < 4; i++)
    _line(
      'Selected products have been styled for photography',
      60,
      2400.0 + 20 * i,
      600,
      17,
    ),
];

// The "Rewards" row of a real Pick n Pay page, as its PDF gives the text:
// three products with a starburst over them, and two without.
List<OcrLine> _cookies({bool oneLine = false}) => [
  if (oneLine)
    _line('BUY ANY 2 FOR', 242, 1058, 100, 17)
  else ...[
    _line('BUY ANY', 242, 1060, 58, 17),
    _line('2', 296, 1055, 20, 20),
    _line('FOR', 311, 1060, 31, 17),
  ],
  _line('12', 238, 1071, 65, 35),
  _line('00', 294, 1072, 42, 20),
  _line('6', 233, 1170, 52, 71),
  _line('49', 281, 1172, 62, 42),
  _line('Each', 294, 1213, 21, 8),
  _line('Cookie Joe Shorties', 224, 1236, 135, 17),
  _line('or Ginger Cookies', 231, 1250, 118, 17),
  _line('110g', 273, 1264, 35, 17),
];

List<OcrLine> _biscuits() => [
  _line('BUY ANY', 576, 1056, 58, 17),
  _line('2', 632, 1050, 20, 20),
  _line('FOR', 647, 1056, 31, 17),
  _line('9', 587, 1067, 36, 35),
  _line('99', 618, 1068, 41, 20),
  _line('5', 573, 1162, 52, 71),
  _line('49', 620, 1163, 62, 42),
  _line('Each', 633, 1205, 21, 8),
  _line('Ulker Biskrem Filled', 564, 1228, 132, 17),
  _line('or Klas Mosaic', 582, 1242, 97, 17),
  _line('Biscuits 40g', 586, 1256, 88, 17),
];

List<OcrLine> _water({String kwacha = '39'}) => [
  _line('BUY', 1601, 1056, 31, 17),
  _line('12', 1628, 1052, 23, 18),
  _line('FOR', 1650, 1056, 29, 17),
  _line(kwacha, 1587, 1067, 68, 33),
  _line('99', 1646, 1068, 39, 20),
  _line('3', 1583, 1170, 54, 71),
  _line('49', 1631, 1172, 62, 42),
  _line('Each', 1644, 1213, 21, 8),
  _line('Go Fresh  Mineral', 1582, 1236, 115, 17),
  _line('Water 600ml', 1596, 1250, 88, 17),
];

List<OcrLine> _chews() => [
  _line('7', 921, 1109, 41, 62),
  _line('99', 959, 1116, 46, 32),
  _line('Each', 965, 1147, 21, 8),
  _line('Amazon Monsta', 913, 1164, 110, 17),
  _line('Chews Assorted 90g', 897, 1178, 139, 17),
  // Its Smart Shopper price.
  _line('7', 922, 1215, 36, 56),
  _line('49', 956, 1218, 47, 32),
  _line('Each', 965, 1248, 21, 8),
];

List<OcrLine> _juice() => [
  _line('7', 1249, 1170, 47, 71),
  _line('99', 1291, 1172, 60, 42),
  _line('Each', 1300, 1213, 21, 8),
  _line('Fruta Juice Assorted', 1232, 1236, 142, 17),
  _line('430ml', 1279, 1250, 47, 17),
];

ExtractedItem _named(List<ExtractedItem> items, String start) =>
    items.singleWhere((i) => i.name.startsWith(start));

void main() {
  group('Pick n Pay starbursts for several', () {
    final items = extractItems(
      'picknpay',
      OcrPage(1753, 2479, [
        ..._cookies(),
        ..._biscuits(),
        ..._chews(),
        ..._juice(),
        ..._water(),
        ..._smallPrint(),
      ]),
    );

    test('"BUY ANY 2 FOR 12.00" is a deal on the product under it', () {
      final cookies = _named(items, 'Cookie Joe');
      expect(cookies.name, 'Cookie Joe Shorties or Ginger Cookies 110g');
      expect(cookies.price, 6.49);
      expect(cookies.dealPrice, 6);
      expect(cookies.dealQty, 2);

      final biscuits = _named(items, 'Ulker');
      expect(biscuits.price, 5.49);
      expect(biscuits.dealPrice, closeTo(4.995, 0.0001));
      expect(biscuits.dealQty, 2);
    });

    test('"BUY 12 FOR 39.99" is one too', () {
      final water = _named(items, 'Go Fresh');
      expect(water.price, 3.49);
      expect(water.dealPrice, closeTo(3.3325, 0.0001));
      expect(water.dealQty, 12);
    });

    test('the products beside them have no deal, and nothing is added', () {
      expect(items, hasLength(5));
      final chews = _named(items, 'Amazon');
      expect(chews.price, 7.99);
      expect(chews.cardPrice, 7.49);
      expect(chews.dealPrice, isNull);
      expect(_named(items, 'Fruta').dealPrice, isNull);
    });

    test('the item\'s cut-out takes in its starburst', () {
      final cookies = _named(items, 'Cookie Joe');
      final region = cookies.regionOn(1753, 2479);
      expect(region.y, lessThanOrEqualTo(1055));
    });

    test('read as one line, as OCR gives it', () {
      final cookies = extractItems(
        'picknpay',
        OcrPage(1753, 2479, [..._cookies(oneLine: true), ..._smallPrint()]),
      ).single;
      expect(cookies.price, 6.49);
      expect(cookies.dealPrice, 6);
      expect(cookies.dealQty, 2);
    });

    test('a "deal" that is no cheaper is a misreading, and left out', () {
      // 12 for 59.99 would be K5 each on water that is K3.49.
      final water = extractItems(
        'picknpay',
        OcrPage(1753, 2479, [..._water(kwacha: '59'), ..._smallPrint()]),
      ).single;
      expect(water.price, 3.49);
      expect(water.dealPrice, isNull);
    });
  });

  group('Pick n Pay starbursts for two products together', () {
    final items = extractItems(
      'picknpay',
      OcrPage(1753, 2479, [
        _line('DELI PROMISE', 42, 774, 153, 17),
        _line('BUY HUNGARIAN &', 57, 808, 115, 17),
        _line('CHIPS + FRUTA JUICE', 49, 824, 131, 17),
        _line('ASSORTED 430ML FOR', 44, 839, 140, 17),
        _line('45', 53, 849, 85, 57),
        _line('00', 127, 851, 50, 33),
        _line('Buy Chicken or Pepper', 1399, 1174, 154, 17),
        _line('Steak Pie + Sprite 500ml', 1392, 1190, 171, 17),
        _line('45', 1396, 1201, 94, 68),
        _line('00', 1479, 1204, 57, 39),
        ..._juice(),
        ..._smallPrint(),
      ]),
    );

    test('are items of their own, named from the starburst', () {
      expect(items, hasLength(3));
      final deli = _named(items, 'Hungarian');
      expect(deli.name, 'Hungarian & Chips + Fruta Juice Assorted 430ml');
      expect(deli.price, 45);
      expect(deli.bundle, isTrue);

      final pie = _named(items, 'Chicken');
      expect(pie.name, 'Chicken or Pepper Steak Pie + Sprite 500ml');
      expect(pie.price, 45);
      expect(pie.bundle, isTrue);
    });

    test('are cut out with the picture beside the starburst', () {
      final pie = _named(items, 'Chicken');
      expect(pie.crop.x, lessThan(1392));
      expect(pie.crop.x + pie.crop.w, greaterThan(1650));
      expect(pie.crop.y + pie.crop.h, greaterThan(1400));
    });
  });

  group('a deal for several, in the app', () {
    const cookies = DealItem(
      id: 'a',
      catalogueId: 'c',
      retailerId: 'picknpay',
      page: 2,
      name: 'Cookie Joe Shorties or Ginger Cookies 110g',
      price: 6.49,
      dealPrice: 6,
      dealQty: 2,
    );
    const biscuits = DealItem(
      id: 'b',
      catalogueId: 'c',
      retailerId: 'picknpay',
      page: 2,
      name: 'Ulker Biskrem Filled or Klas Mosaic Biscuits 40g',
      price: 5.49,
      // 9.99 for 2.
      dealPrice: 4.995,
      dealQty: 2,
    );

    test('is worded as the leaflet prints it', () {
      expect(cookies.multiBuy, '2 for K12');
      expect(biscuits.multiBuy, '2 for K9.99');
      expect(dealNote(cookies, short: true), '2 for K12');
      expect(dealNote(cookies), 'Buy 2 for K12 (K6 each)');
    });

    test('is not offered once the price shown is as low', () {
      expect(cookies.copyWith(price: 6).multiBuy, isNull);
      expect(cookies.copyWith(price: 6.2).multiBuy, '2 for K12');
    });

    test('survives the feed', () {
      final back = DealItem.fromJson(
        jsonDecode(jsonEncode(biscuits.toJson())) as Map<String, dynamic>,
      );
      expect(back.dealQty, 2);
      expect(back.multiBuy, '2 for K9.99');
      expect(back.copyWith(groupId: 'g').multiBuy, '2 for K9.99');
    });

    test('an item without one says nothing', () {
      const plain = DealItem(
        id: 'p',
        catalogueId: 'c',
        retailerId: 'picknpay',
        page: 2,
        name: 'Fruta Juice Assorted 430ml',
        price: 7.99,
      );
      expect(plain.multiBuy, isNull);
      expect(plain.toJson().containsKey('dealPrice'), isFalse);
    });
  });

  group('the other readers', () {
    final cookies = extractItems(
      'picknpay',
      OcrPage(1753, 2479, [..._cookies(), ..._smallPrint()]),
    ).single;

    test('a second reading of the starburst price is no disagreement', () {
      final r = combineReadings(
        [cookies],
        [const SecondItem('Cookie Joe Shorties or Ginger Cookies', 12)],
      );
      expect(r.items.single.price, 6.49);
      expect(r.items.single.otherPrice, isNull);
      expect(r.items.single.dealQty, 2);
    });

    test('a cut-out reading of it puts nothing in doubt', () {
      final out = applyThirdReadings(
        [cookies],
        {
          'items': {
            recheckKey(cookies): {'price': 12, 'quantity': 2},
          },
        },
      );
      expect(out.items.single.price, 6.49);
      expect(out.items.single.otherPrice, isNull);
      expect(out.doubted, 0);
    });
  });
}
