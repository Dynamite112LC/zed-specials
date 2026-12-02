// Settles the prices two readings of a page left open, from a close look.
//
// Where the first reader (extract.dart) and the second (second_reader.dart)
// give the same price it is nearly always right. What is left are the prices
// they differ on, and the items the second reader did not name. For those a
// larger vision model is shown a cut-out of just the one item and asked for
// its price (tool/third_reader.py).
//
// Looking at one item instead of a whole page it reads well: on 59 prices
// checked by eye it had 58 right, where the first two readers together had
// 52. Its cut-out also shows the neighbours, though, and now and then it
// reads one of theirs. So it settles a price only together with another
// reader:
//
//   - it gives the price shown: that price is agreed;
//   - it gives the price the other reader gave: that one is shown instead;
//   - the kwacha agree and it adds the ngwee another reader missed: the
//     price with the ngwee is shown;
//   - it gives a price nobody else has: the item is left as it was, or, if
//     there was no doubt about it yet, marked for a person to check.
import 'extract.dart';

class ThirdReading {
  const ThirdReading(this.price, this.quantity);

  /// The price as printed.
  final double price;

  /// How many that price is for: 2 for "ANY 2 FOR K224". Unreliable where
  /// the price is for one: the model takes "6-pack" for a deal too.
  final int quantity;
}

/// The cut-out readings saved for a page, by item (see [recheckKey]).
/// Failed attempts are left out.
Map<String, ThirdReading> parseThirdReadings(Object? json) {
  final out = <String, ThirdReading>{};
  if (json is! Map || json['items'] is! Map) return out;
  (json['items'] as Map).forEach((key, j) {
    if (key is! String || j is! Map) return;
    final price = j['price'];
    final quantity = j['quantity'];
    if (price is! num || price < 1 || price > 250000) return;
    final n = quantity is int && quantity >= 1 && quantity <= 24 ? quantity : 1;
    out[key] = ThirdReading(price.toDouble(), n);
  });
  return out;
}

/// How many times reading this item's cut-out has failed.
int _attempts(Object? json, String key) {
  if (json is! Map || json['items'] is! Map) return 0;
  final j = (json['items'] as Map)[key];
  return j is Map && j['failed'] is int ? j['failed'] as int : 0;
}

/// Names an item among its page's, for keeping its cut-out reading: what
/// the first two readers made of it.
String recheckKey(ExtractedItem i) =>
    'K${i.price.toStringAsFixed(2)}'
    '${i.otherPrice == null ? '' : ' or K${i.otherPrice!.toStringAsFixed(2)}'}'
    ' ${i.name}';

class ThirdOutcome {
  ThirdOutcome(this.items);
  final List<ExtractedItem> items;

  /// Prices the cut-out reading settled.
  int settled = 0;

  /// Of those, prices that are now shown differently.
  int changed = 0;

  /// Prices it put in doubt.
  int doubted = 0;

  /// Items still waiting for their cut-out to be read.
  final List<ExtractedItem> waiting = [];

  /// What a person checking the run would want to know.
  final List<String> notes = [];
}

/// [items] with the open prices settled from the cut-out readings in
/// [json], the decoded readings file of the page (or null).
ThirdOutcome applyThirdReadings(List<ExtractedItem> items, Object? json) {
  final readings = parseThirdReadings(json);
  final out = ThirdOutcome([]);
  for (final i in items) {
    if (i.agreed) {
      out.items.add(i);
      continue;
    }
    final key = recheckKey(i);
    final reading = readings[key];
    if (reading == null) {
      if (_attempts(json, key) < 2) out.waiting.add(i);
      out.items.add(i);
      continue;
    }
    final now = _settle(i, reading);
    if (now == null) {
      out.items.add(i);
      continue;
    }
    final said =
        'K${reading.price.toStringAsFixed(2)}'
        '${reading.quantity > 1 ? ' for ${reading.quantity}' : ''}';
    if (now.agreed) {
      out.settled++;
      if (!_same(now.price, i.price)) {
        out.changed++;
        out.notes.add(
          '"${i.name}": the cut-out says $said; '
          'K${i.price.toStringAsFixed(2)} becomes '
          'K${now.price.toStringAsFixed(2)}',
        );
      }
    } else {
      out.doubted++;
      out.notes.add(
        '"${i.name}": K${i.price.toStringAsFixed(2)}, but the cut-out says '
        '$said; to be checked',
      );
    }
    out.items.add(now);
  }
  return out;
}

// ----------------------------------------------------------------- prices

bool _same(double a, double b) => (a - b).abs() < 0.005;
bool _whole(double p) => _same(p, p.roundToDouble());
int _ngwee(double p) => (p * 100).round() % 100;

final _multiBuyNote = RegExp(r'\s*\((\d+) for K(\d+(?:\.\d+)?)\)');

/// Whether [longer] is [shorter] with one more digit: 1499.99 and 149.99.
/// One of the two readers lost a digit, or the other made one up; a third
/// reading that sides with one of them has likely done the same.
bool _oneDigitApart(double longer, double shorter) {
  final a = (longer * 100).round().toString();
  final b = (shorter * 100).round().toString();
  if (a.length != b.length + 1) return false;
  for (var skip = 0; skip < a.length; skip++) {
    if (a.substring(0, skip) + a.substring(skip + 1) == b) return true;
  }
  return false;
}

/// Whether the second reader's [other] is the cut-out's [price] with its
/// known slips: ngwee left out (16 for 16.99) or run into the kwacha (1699).
bool _backs(double price, double other) {
  if (_same(price, other)) return true;
  if (!_whole(other) || _ngwee(price) == 0) return false;
  return other.round() == price.floor() || _same(other / 100, price);
}

/// The item as the cut-out reading leaves it; null when it says nothing
/// that can be relied on.
ExtractedItem? _settle(ExtractedItem i, ThirdReading t) {
  final shown = i.price, other = i.otherPrice;
  final said = t.price;
  ExtractedItem agreedAt({double? price, String? name}) => i.copyWith(
    name: name ?? i.name,
    price: price,
    firstName: i.firstName,
    agreed: true,
  );
  ExtractedItem doubted() =>
      i.copyWith(name: i.name, firstName: i.firstName, otherPrice: said);

  // The loyalty-card price printed under the usual one is in the cut-out
  // too, and is no opinion on the usual one.
  final card = i.cardPrice;
  if (card != null) {
    if (_same(said, card) || _same(said, card * (i.cardQty ?? 1))) return null;
  }

  // So is the price for several in a starburst over it.
  final each = i.dealPrice;
  if (each != null && _same(said, each * (i.dealQty ?? 1))) return null;

  // "2 for K70", shown as K35 each.
  final deal = _multiBuyNote.firstMatch(i.name);
  if (deal != null) {
    final total = double.parse(deal.group(2)!);
    if (_same(said, total) || _same(said, shown)) return agreedAt();
    // Both other readers give one plain price: there is no such deal.
    if (t.quantity == 1 && other != null && _backs(said, other)) {
      return agreedAt(
        price: said,
        name: i.name.replaceFirst(deal.group(0)!, '').trim(),
      );
    }
    return null;
  }

  if (_same(said, shown)) {
    final apart =
        other != null &&
        (_oneDigitApart(other, shown) || _oneDigitApart(shown, other));
    return apart ? null : agreedAt();
  }

  if (t.quantity > 1) {
    final each = (said / t.quantity * 100).round() / 100;
    if (_same(each, shown)) return agreedAt();
    // A deal for several that the first reader took for something else,
    // where the second reader gives the deal's price too.
    if (other != null && _same(said, other)) {
      final total = said.toStringAsFixed(_whole(said) ? 0 : 2);
      return agreedAt(
        price: each,
        name: '${i.name} (${t.quantity} for K$total)',
      );
    }
    return null;
  }

  // The kwacha agree and it gives no ngwee: left out, as likely as not.
  if (said.floor() == shown.floor() && _ngwee(said) == 0) return null;

  if (other != null) {
    // Two readers against the one that was shown.
    if (_backs(said, other)) return agreedAt(price: said);
    // Three readings, three prices.
    return null;
  }

  if (said.floor() == shown.floor()) {
    // Ngwee it gives where the first reader saw none, or had to assume
    // them, are right.
    if (_ngwee(shown) == 0 || i.assumedNgwee) return agreedAt(price: said);
    return doubted();
  }
  // Raised ngwee run into the kwacha: 1799 for 17.99.
  if (_whole(said) && said >= 100 && _same(said / 100, shown)) return null;
  return doubted();
}
