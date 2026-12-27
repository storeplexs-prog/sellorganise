# Read-only: the Auto Processor schedules and one order's status. Run in Cloud Shell.
import json, subprocess, sys, urllib.request

tok = subprocess.check_output(['gcloud', 'auth', 'print-access-token'], text=True).strip()
base = 'https://firestore.googleapis.com/v1/projects/sellorganise-6878f/databases/(default)/documents'

def call(url, body=None):
    r = urllib.request.Request(url, json.dumps(body).encode() if body else None,
                               {'Authorization': 'Bearer ' + tok, 'Content-Type': 'application/json'})
    return json.load(urllib.request.urlopen(r))

def plain(v):
    k, x = next(iter(v.items()))
    if k == 'mapValue':
        return {a: plain(b) for a, b in x.get('fields', {}).items()}
    if k == 'arrayValue':
        return [plain(b) for b in x.get('values', [])]
    return x

for name in ['schedules', 'scheduleMail']:
    try:
        d = call(base + '/settings/' + name)
        print(name, json.dumps({a: plain(b) for a, b in d.get('fields', {}).items()}))
    except Exception as e:
        print(name, 'none', e)

q = {'structuredQuery': {'from': [{'collectionId': 'orders'}], 'where': {'fieldFilter': {
    'field': {'fieldPath': 'orderId'}, 'op': 'EQUAL', 'value': {'stringValue': sys.argv[1]}}}}}
show = ['account', 'sku', 'status', 'hold', 'dispatchAfter', 'shipBy', 'cancelledAt', 'returnedAt',
        'returnType', 'returnStatus', 'returnReason', 'returnId', 'received', 'history', 'date']
for r in call(base + ':runQuery', q):
    f = r.get('document', {}).get('fields', {})
    print(json.dumps({k: plain(f[k]) for k in f if k in show or k.lower().startswith('return')}))
