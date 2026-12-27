"""Writes version.json for the update popup.

"build" is this release. "phone" is the newest release the phone app should
install: a push whose commits are all marked [pc] (only the PC or web changed)
leaves it where it was.
"""
import json
import os
import sys
import urllib.request

build = int(sys.argv[1])
commits = json.loads(os.environ.get('COMMITS') or 'null') or []
pc_only = bool(commits) and all('[pc]' in c.get('message', '') for c in commits)

phone = build
if pc_only:
    try:
        url = 'https://app.sellorganise.online/version.json?b=%d' % build
        with urllib.request.urlopen(url, timeout=20) as r:
            old = json.load(r)
        phone = int(old.get('phone') or old['build'])
    except Exception as e:  # Unknown: better to offer the update.
        print('old version.json not read: %s' % e, file=sys.stderr)

print(json.dumps({'build': build, 'phone': phone}))
