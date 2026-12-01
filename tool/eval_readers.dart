// Scores a set of OCR results against the saved second readings, to compare
// OCR engines and settings on real pages without checking each by eye.
//
//   dart run tool/eval_readers.dart <cache dir> [second dir] [feed.json]
//                                   [third dir]
//
// <cache dir> is laid out like .cache/: one folder per leaflet holding each
// page's ".ocr.json" (and ".flashes.json"). For every page that has a second
// reading in [second dir] (default data/second), the shop's first reader is
// run on the OCR result and put together with the second reading, as the
// feed builder does. The second reader works quite differently, so:
//
//   agreed   prices both readers give: higher is better
//   differ   prices they disagree on: lower is better
//   repaired names the second reading had to repair (lost sizes): lower
//   added    items only the second reader found: lower (the first missed them)
//
// With [third dir], the cut-out readings in it (tool/third_reader.py) are
// applied as well:
//
//   open     prices the first two readings leave open
//   settled  of those, prices a cut-out reading settled
//   changed  of those, prices now shown differently
//   doubted  prices a cut-out reading put in doubt
//   unread   open prices with no cut-out reading yet
//
// PDF text is left out on purpose: this measures OCR.
import 'dart:convert';
import 'dart:io';

import 'src/page_reader.dart';

void main(List<String> args) {
  final cache = Directory(args[0]);
  final secondDir = Directory(args.length > 1 ? args[1] : 'data/second');
  final feed =
      jsonDecode(
            File(
              args.length > 2 ? args[2] : 'assets/data/feed.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  final thirdDir = args.length > 3 ? Directory(args[3]) : null;

  // Which shop each leaflet folder belongs to.
  final shopOf = <String, String>{};
  for (final c in feed['catalogues'] as List) {
    final pages = c['pages'] as List;
    if (pages.isEmpty) continue;
    final image = pages.first['image'] as String;
    final sid = image.split('/').last.split('-').first;
    shopOf[sid] = c['retailer'] as String;
  }

  final totals = <String, List<int>>{};
  void add(String shop, List<int> row) {
    for (final key in [shop, 'all']) {
      final t = totals.putIfAbsent(key, () => List.filled(row.length, 0));
      for (var i = 0; i < row.length; i++) {
        t[i] += row[i];
      }
    }
  }

  final seconds =
      secondDir
          .listSync()
          .whereType<File>()
          .where((f) => RegExp(r'[0-9a-f]+-\d+\.json$').hasMatch(f.path))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in seconds) {
    final key = f.uri.pathSegments.last.replaceAll('.json', '');
    final sid = key.split('-').first;
    final pageNo = int.parse(key.split('-').last);
    final shop = shopOf[sid];
    final dir = Directory('${cache.path}/$sid');
    if (shop == null || !dir.existsSync()) continue;

    // Pages in the order the feed builder numbers them.
    int number(String path) => int.parse(
      RegExp(r'p-?(\d+)\.[a-z]+\.ocr\.json$').firstMatch(path)!.group(1)!,
    );
    final pages =
        dir
            .listSync()
            .whereType<File>()
            .map((p) => p.path)
            .where((p) => p.endsWith('.ocr.json'))
            .toList()
          ..sort((a, b) => number(a).compareTo(number(b)));
    if (pageNo > pages.length) continue;
    final ocrPath = pages[pageNo - 1];
    final image = ocrPath.replaceFirst(RegExp(r'\.ocr\.json$'), '');
    Map<String, dynamic>? load(String path) {
      final file = File(path);
      if (!file.existsSync()) return null;
      final j = jsonDecode(file.readAsStringSync());
      return j is Map<String, dynamic> && j.isNotEmpty ? j : null;
    }

    final alone = readPage(
      shop,
      ocr: load(ocrPath),
      flashes: load('$image.flashes.json'),
    );
    final both = readPage(
      shop,
      ocr: load(ocrPath),
      flashes: load('$image.flashes.json'),
      second: jsonDecode(f.readAsStringSync()),
    );
    final s = both.second;
    if (s == null) continue;
    final row = [
      1,
      alone.items.length,
      s.agreed,
      s.doubted,
      s.renamed,
      s.added,
    ];
    if (thirdDir != null) {
      final file = File('${thirdDir.path}/$key.json');
      final all = readPage(
        shop,
        ocr: load(ocrPath),
        flashes: load('$image.flashes.json'),
        second: jsonDecode(f.readAsStringSync()),
        third: file.existsSync() ? jsonDecode(file.readAsStringSync()) : null,
      );
      final t = all.third!;
      row.addAll([
        both.items.where((i) => !i.agreed).length,
        t.settled,
        t.changed,
        t.doubted,
        t.waiting.length,
      ]);
      for (final note in t.notes) {
        stdout.writeln('$key $note');
      }
    }
    add(shop, row);
  }

  stdout.writeln(
    '${'shop'.padRight(10)}${'pages'.padLeft(6)}${'items'.padLeft(7)}'
    '${'agreed'.padLeft(8)}${'differ'.padLeft(8)}${'repaired'.padLeft(10)}'
    '${'added'.padLeft(7)}'
    '${thirdDir == null ? '' : '${'open'.padLeft(7)}${'settled'.padLeft(9)}${'changed'.padLeft(9)}${'doubted'.padLeft(9)}${'unread'.padLeft(8)}'}',
  );
  for (final shop in [
    ...totals.keys.where((k) => k != 'all').toList()..sort(),
    'all',
  ]) {
    final t = totals[shop];
    if (t == null) continue;
    stdout.writeln(
      '${shop.padRight(10)}${'${t[0]}'.padLeft(6)}${'${t[1]}'.padLeft(7)}'
      '${'${t[2]}'.padLeft(8)}${'${t[3]}'.padLeft(8)}${'${t[4]}'.padLeft(10)}'
      '${'${t[5]}'.padLeft(7)}'
      '${t.length < 11 ? '' : '${'${t[6]}'.padLeft(7)}${'${t[7]}'.padLeft(9)}${'${t[8]}'.padLeft(9)}${'${t[9]}'.padLeft(9)}${'${t[10]}'.padLeft(8)}'}',
    );
  }
}
