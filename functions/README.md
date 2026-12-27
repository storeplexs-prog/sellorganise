# Marketplace sync on Cloud Functions

Not live yet. Apps Script still does the sync.

## Shift (in this order)
1. `cd functions && npm install && npm test`
2. `npx firebase-tools deploy --only functions --project sellorganise-6878f` (switch is off, so nothing runs).
3. Apps Script: run `moveToCloud` once (it also stops the Apps Script sync).
4. Apps Script: keep the `flipkartSync` time trigger (it now only sends emails).
5. Firestore: set `_server/state/private/switch` field `on` = true.
6. Check one run in the function logs, then point the app's `api_*` calls at the `api` function URL.

Going back: set `on` = false, run `moveBack`.

## Not moved
Login codes and emails stay on Apps Script. The cloud sync puts the Auto Processor's summary email in
`_server/state/outbox`; the Apps Script `flipkartSync` trigger sends it, so keep that trigger.
