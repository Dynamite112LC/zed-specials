# Zed Specials

Tracks the specials leaflets of Shoprite, Pick n Pay and Game in Zambia,
reads the prices off them, and compares the same or similar items across
shops. Flutter app for Android and web.

## How it fits together

```
tool/update_feed.dart   scrapes the shops, reads the leaflets, writes the feed
assets/data/feed.json   catalogues + every price read (bundled with the app)
assets/data/pages/      leaflet pages, shrunk for phones (not in git)
assets/data/crops/      a small product picture per price (not in git)
data/history.json       every price from every leaflet seen ("data" branch)
lib/                    the app, which only reads the feed
```

Only `feed.json` is packed into the app. Leaflet pictures change weekly, so
the app loads them from the hosted feed instead of carrying them around.

## Automatic updates

`.github/workflows/update-feed.yml` rebuilds the feed every day at 06:00
Zambian time and publishes it with GitHub Pages at:

    https://dynamite112lc.github.io/zed-specials/feed.json

That address is built into the app. It checks for new specials every time
it opens, when it comes back to the foreground after a few hours, and on
pull to refresh.

It runs again at 12:00.

### When a shop refuses GitHub's servers

Shoprite's main site (www.shoprite.co.zm) blocks GitHub's servers; the
host that serves its leaflets (specials.shoprite.co.zm) does not. So the
job cannot see which leaflets Shoprite currently lists, but it can read
any leaflet it already knows about.

A shop that cannot be reached is therefore filled in with the leaflets it
had on the last run that did reach it, each until its own end date
(`tool/src/scrape_memory.dart`). The other shops keep updating. What gets
missed is a new leaflet from the blocked shop. Once a shop has been out of
reach for more than three days the job still publishes, then fails its
last step so that GitHub emails you.

The list of known leaflets is kept on the `data` branch as
`last-scrape.json`. To bring a blocked shop up to date, run this on a
computer the shop does answer (a home connection works):

```
pwsh -File tool/update-leaflet-lists.ps1
```

It asks each shop's specials page once, writes today's lists, and pushes
them to the `data` branch. When it finds a leaflet GitHub did not know
about, it also starts the GitHub job, which reads the new leaflet from the
leaflet host and publishes it. It takes a few seconds and needs neither
Python nor the OCR setup. Its log is `.cache/leaflet-lists.log`.

### Daily run on your own computer

To have Windows run that script every day (at 07:30, or as soon as the
computer is next switched on and online):

```
$script = (Resolve-Path tool/update-leaflet-lists.ps1).Path
$action = New-ScheduledTaskAction -Execute 'pwsh.exe' -Argument "-NoProfile -WindowStyle Hidden -File `"$script`""
$trigger = New-ScheduledTaskTrigger -Daily -At 7:30am
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -RunOnlyIfNetworkAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 15)
Register-ScheduledTask -TaskName 'Zed Specials leaflet lists' -Action $action -Trigger $trigger -Settings $settings
```

The task runs as you, while you are signed in, and pushes with the git
sign-in already saved on the computer. Remove it with
`Unregister-ScheduledTask -TaskName 'Zed Specials leaflet lists'`. If the
project folder moves, register it again from the new place.

The job runs with `--strict`: if a shop fails that has never been reached,
or a leaflet's pages are missing, it stops and leaves the last complete
feed online, and GitHub emails you about the failed run.
To run it by hand, use "Run workflow" on the repository's Actions tab.

## Price history

Shops take a leaflet down when it ends, so the feed builder keeps its own
record: `data/history.json` holds what each product cost in each leaflet,
going back 18 months. When a product comes round again the feed carries
its earlier prices, at the same shop and at the others, and the app shows
them on the item ("Down K5", "It has been lower: K29.99 at Pick n Pay").

The file lives on the `data` branch, where the daily job commits it, so
those commits never collide with work on `main`. To have the same history
when running the feed builder on your own machine:

```
git fetch origin data
git worktree add data data
```

Without that, a local run starts an empty history in `data/`, which git
ignores. A leaflet that is still published is re-read on every run and its
recorded prices replaced, so a fix to a price reader also corrects the
history for current leaflets.

## Running the app

```
flutter run -d chrome
flutter build apk
```

To point a build at another feed, add
`--dart-define=FEED_URL=https://example.com/feed.json`, or change the
address in the app's settings.

## Updating the specials

One-time setup for the price reader (free, runs offline):

```
python -m venv tool/.venv
tool/.venv/Scripts/python -m pip install rapidocr onnxruntime
```

`pdftoppm` (Poppler) must be on the PATH for Pick n Pay's PDF leaflets.

Then, whenever you want fresh specials:

```
dart run tool/update_feed.dart
```

Pages and OCR results are cached in `.cache/`, so only new leaflets are
processed. To use a Python environment somewhere else, set `ZED_OCR_PYTHON`
to its `python` executable.

## Where the data comes from

| Shop | Source | Format |
|---|---|---|
| Shoprite | shoprite.co.zm/specials.html, one store per province and kind of shop | page images |
| Pick n Pay | picknpayzambia.com/specials | PDF (its own text where it has it) |
| Game | game.co.zm promotions (served by Guzzle) | page images |

### Shoprite's stores

Shoprite shows each store the leaflets for its province and its kind of
shop (Shoprite, Select, Mini, LiquorShop). The feed builder asks about one
store for each such area, 17 requests a couple of seconds apart, and reads
a leaflet listed in several areas once. Each leaflet in the feed says where
it applies ("All Shoprite supermarkets", "Shoprite LiquorShop stores"), and
in the app's settings you can choose your own store to see only its
leaflets. The list of stores is in `lib/src/shoprite_stores.dart`; it was
copied by hand from Shoprite's store locator and needs a hand edit when
Shoprite opens or closes a store.

### How the leaflets are read

Prices are read by OCR and each shop has its own reader in
`tool/src/extract.dart`. Multi-buys ("ANY 2 FOR K70") are shown as the
price of one, with the deal in the name. Shoprite's prices are also read a second way, by
their colours (`find_flashes` in `tool/ocr.py`): general OCR gets the small
print right but misreads about a third of the big stylised price digits,
while a red-on-yellow or yellow-on-red price can be cut out cleanly and
its kwacha and raised ngwee read separately. Descriptions are then matched
to the nearest price, whether they sit under it (food), beside or above it
(toys, homeware) or around a price box (Game's appliances).

Where a shop publishes its leaflet as a PDF that still holds its words as
text (two of Pick n Pay's three did when this was written), that text is
used instead of OCR (`tool/src/pdf_text.dart`). It is exact, where OCR was
misreading many of the small raised ngwee. OCR still runs on those pages,
as the check on the text and to fill in letter pairs such as "ff" that
some PDFs cannot name.

Each item in the feed records where it sits on its page, so the app can
show that part of the leaflet enlarged: tap an item's picture to compare
the reading with what is printed.

### Prices by weight

A price printed "per kg" (butchery, loose produce) or "per 100g" (the deli
counter) is marked as such in the feed (`perKg`, `per100g`) and shown with
"/kg" or "/100g" on its price. Both are compared with everything else per
kilogram.

### Pick n Pay's Smart Shopper prices

Pick n Pay prints a second, lower price for holders of its Smart Shopper
card in a yellow box under many products. The reader takes it as the
item's card price (`cardPrice` in the feed), not as a product of its own:
a price with no description, right under another product's description,
in line with its price and a little lower. The box's heading is often a
drawing rather than text, so it is not relied on. Where the box holds a
deal for several ("50.00 FOR 10"), the card price is the price of one in
the deal (K5) and `cardQty` says how many must be bought; the app words it
as "10 for K50 with card".

The app shows the price for everyone and notes the card price beside it.
With "I have a Smart Shopper card" turned on in the settings, the card
price is the one shown, sorted and compared, and the price without the
card is noted instead. The price history keeps to the price for everyone.

### Pick n Pay's starbursts

Pick n Pay also prints deals in a yellow starburst over a product's
picture. "BUY ANY 2 FOR 12.00" over biscuits that are 6.49 each is kept on
that item as a deal for several (`dealPrice`, the price of one in the deal,
and `dealQty`, how many must be bought), and the app notes "2 for K12"
beside the price of one. It goes to the price right under the starburst,
and only when it makes each a little cheaper than that price. Unlike a
Smart Shopper price it is for everyone, so it is shown card or no card.

A starburst that names two products ("Buy Chicken or Pepper Steak Pie +
Sprite 500ml", 45.00) has no price label under it: it becomes an item of
its own, named from the starburst.

### The second reader

Pages read by OCR are read a second time by a vision model that looks at
the whole page and lists every product with its price. It is a small open
model (Qwen3.5 4B, Apache 2.0) run by llama.cpp on the scheduled job's own
machine: there is no account and no fee, and the pages are sent nowhere
else. A page takes two to three minutes there, so the `second-reader` job
runs after the feed is published, saves its readings in `second/` on the
`data` branch, and starts a new run that builds the feed with both
readings. Only new pages are read; a leaflet's readings are dropped when
the leaflet is.

The two readers fail differently, so they are put together rather than one
replacing the other (`tool/src/second_reader.dart`):

- A price both give is marked as agreed, and the app says so.
- Where the kwacha differ, the first reading is shown and the other one is
  carried; the app asks you to check the picture. The run's log lists
  these. Checked against the leaflets, either reader can be the one that
  is right here.
- Where only the ngwee differ, what is known of the second reader decides.
  It loses digits but does not make them up: it runs raised ngwee into the
  kwacha (2699 for 26.99), loses one doing so (2699 for 269.99), or leaves
  them out (399 for 399.99). So ngwee it reports where the first reader
  has none ("K399" for a printed K399.99) are shown, with the first
  reading carried for checking; ngwee it leaves out change nothing.
- Where the first reader could not read the raised ngwee and assumed
  ".99", a whole-kwacha price from the second reader replaces it only on a
  page both readers find priced in whole kwacha.
- A multi-buy ("2 for K70", shown as K35 each) agrees when the second
  reader gives the K70.
- Pack sizes the first reader garbled or lost ("2L" read as "2", "36cm" as
  "3b") are taken from the second. Words keep the first reader's spelling,
  which is the better one.
- An item only the second reader names is added when the page's own text
  shows its price and its words in one place; otherwise it is left out and
  listed in the log. Several products it gives one price (a combo listed
  piece by piece) are left out.

To run it on your own computer, start a model server that speaks the
OpenAI chat API with images (llama.cpp's `llama-server`, or Ollama) and,
after a feed build, run:

```
python tool/second_reader.py --server http://127.0.0.1:11434 --model qwen3.5:4b
dart run tool/update_feed.dart
```

### The cut-out reader

What the first two readings leave open — a price they differ on, or an item
the second reader did not name — is read a third time. A larger open model
(Qwen3.5 9B, Apache 2.0, run the same way on the scheduled job's machine)
is shown a cut-out of just that one item and asked for its price
(`tool/third_reader.py`). Looking at one item instead of a whole page it
reads well: of 59 prices checked by eye it had 58 right, where the first
two readers together had 52, and the smaller model had 52 to 53. A cut-out
takes about half a minute. The job reads them in the run after the page's
second reading, saves them in `third/` on the `data` branch, and starts a
run that builds the feed with them.

A cut-out shows the neighbouring items too, and now and then the model
reads one of theirs, so it settles a price only together with another
reader (`tool/src/third_reader.dart`):

- It gives the price shown: that price is agreed.
- It gives the price the other reader gave: that one is shown, as agreed.
- The kwacha agree and it gives ngwee another reader missed ("K2199" for a
  printed K2199.99): the price with the ngwee is shown, as agreed. Ngwee it
  leaves out change nothing.
- It gives a deal for several ("K224 for 2") at the price the second reader
  gave: the item becomes that deal. A deal the first reader saw and neither
  of the others does is dropped.
- It gives a price nobody else has: a disagreement stays as it was, and an
  item not in doubt before is marked for you to check.
- Two readings one digit apart (K149.99 and K1499.99) stay in doubt even
  when it sides with one: a digit half hidden behind the "K" is lost by two
  readers the same way.

`tool/eval_readers.dart` scores readers against each other on cached pages,
for trying another OCR model or setting without checking pages by eye.

### Corrections

When a reading is wrong, "Fix this reading" in the app takes the right
price or name. The fix shows on that device at once. "Save and send to the
feed" also opens a filled-in issue on this repository; once submitted, the
feed builder applies it at its next run (`tool/src/corrections.dart`), so
it reaches every device and the price history. Only issues written by the
repository's owner count, and each correction is checked field by field.
A correction is tied to the reading it was made against, so it lapses on
its own if the reader later gets the item right.

`test/readers_test.dart` and `test/second_reader_test.dart` check the
readers against real pages kept
in `test/fixtures`. When a shop changes its leaflet design, add a page of
the new design there with the prices you can see on it.

Readings can still be wrong: the app says so on every
item and links back to the leaflet page. `dart run tool/dump_items.dart
<shop> .cache/<folder>` prints what a reader finds, for checking by eye
after a shop changes its leaflet design.

Products are matched across shops in `tool/src/matching.dart` by brand,
name and pack size.
