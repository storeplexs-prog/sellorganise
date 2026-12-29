#!/usr/bin/env python3
"""Moves wrong stock-log rows to the app's Trash (restorable there).

Usage (Cloud Shell): trash_moves.py YYYY-MM-DD END1,END2,... [--do EXPECTED]
Picks today's order rows that took stock for orders whose ID ends with one of
the given endings. Stock figures and orders are not touched.
"""
import json
import secrets
import subprocess
import sys
import urllib.request

ROOT = 'projects/sellorganise-6878f/databases/(default)/documents'
API = 'https://firestore.googleapis.com/v1/'
TOKEN = subprocess.check_output(['gcloud', 'auth', 'print-access-token']).decode().strip()


def call(path, body=None):
    req = urllib.request.Request(
        API + path, data=None if body is None else json.dumps(body).encode(),
        headers={'Authorization': 'Bearer ' + TOKEN, 'Content-Type': 'application/json',
                 'x-goog-user-project': 'sellorganise-6878f'})
    with urllib.request.urlopen(req) as res:
        return json.load(res)


def value(v):
    return next(iter(v.values()), None) if v else None


def main():
    day, ends = sys.argv[1], tuple(sys.argv[2].split(','))
    expected = int(sys.argv[4]) if len(sys.argv) > 4 and sys.argv[3] == '--do' else None
    got = call(ROOT + ':runQuery', {'structuredQuery': {
        'from': [{'collectionId': 'stockMoves'}],
        'where': {'fieldFilter': {'field': {'fieldPath': 'at'}, 'op': 'GREATER_THAN_OR_EQUAL',
                                  'value': {'timestampValue': day + 'T00:00:00+05:30'}}}}})
    rows = []
    for x in got:
        d = x.get('document')
        if not d:
            continue
        f = d['fields']
        if (value(f.get('source')) == 'Order' and float(value(f.get('qty')) or 0) < 0
                and str(value(f.get('orderId')) or '').endswith(ends)):
            rows.append(d)
    totals = {}
    for d in rows:
        code = value(d['fields'].get('code'))
        totals[code] = totals.get(code, 0) + float(value(d['fields'].get('qty')))
    print('rows', len(rows), 'pieces', totals)
    for code in totals:
        inv = call(ROOT + '/masterSkus/' + code)['fields'].get('inv', {})
        shelves = inv.get('mapValue', {}).get('fields', {})
        print(code, 'good now', sum(float(value(s['mapValue']['fields'].get('good')) or 0)
                                    for s in shelves.values()))
    if expected is None:
        return
    if len(rows) != expected:
        sys.exit('Row count is not %d: nothing changed' % expected)
    writes = []
    for d in rows:
        name = d['name']
        writes.append({
            'update': {'name': ROOT + '/trash/' + secrets.token_hex(10), 'fields': {
                'path': {'stringValue': name.split('/documents/')[1]},
                'data': {'mapValue': {'fields': d['fields']}},
                'label': d['fields'].get('orderId'),
                'kind': {'stringValue': 'stockMoves'},
                'relink': {'arrayValue': {}},
                'by': {'stringValue': 'Wrong entry clean-up'}}},
            'updateTransforms': [{'fieldPath': 'at', 'setToServerValue': 'REQUEST_TIME'}]})
        writes.append({'delete': name, 'currentDocument': {'exists': True}})
    call(ROOT + ':commit', {'writes': writes})
    print('moved to Trash', len(rows))


main()
