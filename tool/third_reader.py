"""Reads single items once more, from a cut-out, with a larger vision model.

Two readers go over every page (tool/ocr.py and tool/second_reader.py). The
feed builder lists the items whose price they leave open, with where each
sits on its page, in <dir>/pending.json. This script cuts each of those
items out of its page, shows the cut-out to a vision model, asks for that
one product's price, and saves what it says in <dir>/<page>.json. The next
feed build settles the open prices with it (tool/src/third_reader.dart).

The model runs on this machine, behind a server that speaks the OpenAI chat
API: llama.cpp's llama-server (what the scheduled job uses), or Ollama.
Nothing is sent anywhere else and no account is needed.

  python tool/third_reader.py --images assets/data --dir data/third

  --server URL        the model's server (default http://127.0.0.1:8080)
  --model NAME        model name to ask for; llama-server ignores it, Ollama
                      needs it (for example qwen3.5:9b)
  --images WHERE      folder or web address the page images are under
  --dir DIR           where pending.json is and the readings go
  --budget-minutes N  stop starting new cut-outs after this long (default 120)
  --limit N           read at most N cut-outs

Needs Pillow, to cut the items out.
"""
import argparse
import base64
import io
import json
import os
import sys
import time
import urllib.request

from PIL import Image

PROMPT = (
    'This is a cut-out from a supermarket specials leaflet in Zambia. It may show several '
    'products. Find the product described roughly as "{name}" and read its price as printed. '
    'Prices are in kwacha (K). The big digits are kwacha; two small raised digits after them '
    'are ngwee (cents): a big 149 with a small raised 99 is 149.99. If the price is for several '
    'bought together (for example "ANY 2 FOR" or "2 FOR"), give that price and the number it '
    'is for; otherwise the quantity is 1.'
)
SCHEMA = {
    'type': 'object',
    'properties': {
        'name': {'type': 'string'},
        'price': {'type': 'number'},
        'quantity': {'type': 'integer'},
    },
    'required': ['name', 'price', 'quantity'],
    'additionalProperties': False,
}
MAX_TOKENS = 160
# A cut-out takes half a minute to a minute on four processors.
TIMEOUT = 600
# Cut-outs of the published page copies are 200 to 500 pixels a side, and
# that is enough: the model read those as well as full-size ones, in half
# the time. A larger one (a whole strip of a page) is shrunk to this.
MAX_SIDE = 640


def load_page(where, name):
    if where.startswith('http://') or where.startswith('https://'):
        with urllib.request.urlopen(where.rstrip('/') + '/' + name, timeout=120) as res:
            data = res.read()
    else:
        with open(os.path.join(where, name), 'rb') as f:
            data = f.read()
    return Image.open(io.BytesIO(data)).convert('RGB')


def cut_out(page, box):
    """The part of the page that [box] names, as JPEG bytes. [box] is x, y,
    width and height as fractions of the page."""
    w, h = page.size
    x0, y0 = int(box[0] * w), int(box[1] * h)
    x1, y1 = int(round((box[0] + box[2]) * w)), int(round((box[1] + box[3]) * h))
    part = page.crop((max(0, x0), max(0, y0), min(w, max(x1, x0 + 2)), min(h, max(y1, y0 + 2))))
    k = MAX_SIDE / max(part.size)
    if k < 1:
        part = part.resize((max(2, round(part.width * k)), max(2, round(part.height * k))),
                           Image.LANCZOS)
    out = io.BytesIO()
    part.save(out, 'JPEG', quality=92)
    return out.getvalue()


def ask(server, model, image, name):
    body = {
        'messages': [{
            'role': 'user',
            'content': [
                {'type': 'image_url', 'image_url': {
                    'url': 'data:image/jpeg;base64,' + base64.b64encode(image).decode()}},
                {'type': 'text', 'text': PROMPT.format(name=name)},
            ],
        }],
        'temperature': 0,
        'max_tokens': MAX_TOKENS,
        'response_format': {
            'type': 'json_schema',
            'json_schema': {'name': 'reading', 'strict': True, 'schema': SCHEMA},
        },
    }
    if model:
        body['model'] = model
    req = urllib.request.Request(
        server.rstrip('/') + '/v1/chat/completions',
        data=json.dumps(body).encode(),
        headers={'Content-Type': 'application/json'},
    )
    with urllib.request.urlopen(req, timeout=TIMEOUT) as res:
        answer = json.load(res)
    said = json.loads(answer['choices'][0]['message'].get('content') or '')
    price, quantity = said.get('price'), said.get('quantity')
    if isinstance(price, bool) or not isinstance(price, (int, float)):
        raise ValueError('no price in the answer')
    if isinstance(quantity, bool) or not isinstance(quantity, int) or quantity < 1:
        quantity = 1
    return ({'price': price, 'quantity': quantity, 'name': str(said.get('name') or '').strip()},
            answer.get('model') or model or '')


def write_json(path, doc):
    tmp = path + '.tmp'
    with open(tmp, 'w', encoding='utf-8', newline='\n') as f:
        json.dump(doc, f, ensure_ascii=False, indent=1)
        f.write('\n')
    os.replace(tmp, path)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--server', default='http://127.0.0.1:8080')
    ap.add_argument('--model', default='')
    ap.add_argument('--images', default='assets/data')
    ap.add_argument('--dir', default='data/third')
    ap.add_argument('--budget-minutes', type=float, default=120)
    ap.add_argument('--limit', type=int, default=0)
    args = ap.parse_args()

    pending_file = os.path.join(args.dir, 'pending.json')
    if not os.path.exists(pending_file):
        print('No list of cut-outs to read (run the feed builder first).')
        return 0
    with open(pending_file, encoding='utf-8') as f:
        pending = json.load(f)
    total = sum(len(p['items']) for p in pending)
    if args.limit:
        total = min(total, args.limit)
    print(f'{total} cut-outs to read on {len(pending)} pages', flush=True)

    started = time.time()
    done = failed = 0
    slowest = 0.0
    stop = False
    for page in pending:
        if stop:
            break
        key = page['key']
        out = os.path.join(args.dir, key + '.json')
        doc = {'items': {}}
        if os.path.exists(out):
            try:
                with open(out, encoding='utf-8') as f:
                    earlier = json.load(f)
                if isinstance(earlier.get('items'), dict):
                    doc = earlier
            except (ValueError, OSError):
                pass
        image = None
        for item in page['items']:
            earlier = doc['items'].get(item['id'], {})
            if 'price' in earlier:
                continue
            # Stop while there is still time to save what has been read.
            spent = (time.time() - started) / 60
            if spent + max(slowest, 1.5) > args.budget_minutes:
                print(f'Out of time after {spent:.0f} minutes; the rest wait for the next run.')
                stop = True
                break
            if args.limit and done + failed >= args.limit:
                stop = True
                break
            n = done + failed + 1
            t0 = time.time()
            try:
                if image is None:
                    image = load_page(args.images, page['image'])
                said, model = ask(args.server, args.model, cut_out(image, item['box']), item['name'])
            except Exception as e:  # noqa: BLE001 - any failure is recorded, the run goes on
                failed += 1
                doc['items'][item['id']] = {'failed': int(earlier.get('failed', 0)) + 1,
                                            'error': str(e)[:200]}
                write_json(out, doc)
                print(f'[{n}/{total}] {key} "{item["name"]}": failed after '
                      f'{time.time() - t0:.0f}s: {e}', flush=True)
                continue
            took = time.time() - t0
            slowest = max(slowest, took / 60)
            done += 1
            doc['model'] = model
            doc['items'][item['id']] = {
                **said,
                'read': time.strftime('%Y-%m-%d', time.gmtime()),
                'seconds': round(took),
            }
            write_json(out, doc)
            deal = f' for {said["quantity"]}' if said['quantity'] > 1 else ''
            print(f'[{n}/{total}] {key} "{item["name"]}": K{said["price"]:.2f}{deal} '
                  f'in {took:.0f}s', flush=True)

    print(f'Read {done} cut-outs, {failed} failed, {total - done - failed} left.', flush=True)
    gh = os.environ.get('GITHUB_OUTPUT')
    if gh:
        with open(gh, 'a', encoding='utf-8') as f:
            f.write(f'read={done}\n')
    return 0


if __name__ == '__main__':
    sys.exit(main())
