# Fills the order value of Meesho orders from the invoices kept with their
# labels. Only orders with no amount are changed; prints counts only.
# Run in Cloud Shell (pip install --user pypdf). Add --write to save.
import base64, gzip, io, json, re, subprocess, sys, urllib.request

from pypdf import PdfReader

tok = subprocess.check_output(['gcloud', 'auth', 'print-access-token'], text=True).strip()
root = 'projects/sellorganise-6878f/databases/(default)/documents'
base = 'https://firestore.googleapis.com/v1/' + root


def call(url, body=None, method=None):
    req = urllib.request.Request(url, json.dumps(body).encode() if body else None,
                                 {'Authorization': 'Bearer ' + tok, 'Content-Type': 'application/json'},
                                 method=method)
    return json.load(urllib.request.urlopen(req))  # nosemgrep


def query(coll, field, value):
    where = {'fieldFilter': {'field': {'fieldPath': field}, 'op': 'EQUAL', 'value': {'stringValue': value}}}
    out = call(base + ':runQuery', {'structuredQuery': {'from': [{'collectionId': coll}], 'where': where}})
    return [x['document'] for x in out if 'document' in x]


def amount_of(pdf):
    text = '\n'.join(p.extract_text() for p in PdfReader(io.BytesIO(pdf)).pages)
    for line in reversed(text.splitlines()):
        if line.strip().startswith('Total'):
            found = re.findall(r'Rs\.\s*([\d,]+(?:\.\d+)?)', line)
            if found:
                return float(found[-1].replace(',', ''))
    return 0


count = dict.fromkeys(['labels', 'no_invoice', 'not_read', 'filled', 'had_amount', 'no_order'], 0)
for doc in query('labels', 'platform', 'Meesho'):
    f = doc['fields']
    count['labels'] += 1
    if 'invoice' not in f:
        count['no_invoice'] += 1
        continue
    value = amount_of(gzip.decompress(base64.b64decode(f['invoice']['bytesValue'])))
    if not value:
        count['not_read'] += 1
        continue
    orders = query('orders', 'orderId', f['orderId']['stringValue'])
    if not orders:
        count['no_order'] += 1
    for o in orders:
        if 'amount' in o['fields'] and 'nullValue' not in o['fields']['amount']:
            count['had_amount'] += 1
            continue
        count['filled'] += 1
        if '--write' in sys.argv:
            call(base + ':commit', {'writes': [{
                'update': {'name': o['name'], 'fields': {'amount': {'doubleValue': value}}},
                'updateMask': {'fieldPaths': ['amount']}}]})
print(json.dumps(count), 'SAVED' if '--write' in sys.argv else 'DRY RUN')
