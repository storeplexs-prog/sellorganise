// Copies the script files into gas/ so they are part of the upload.
'use strict';
const fs = require('fs');
const path = require('path');
const to = path.join(__dirname, 'gas');
fs.mkdirSync(to, { recursive: true });
for (const f of ['otp_apps_script.gs', 'flipkart_sync.gs', 'flipkart_labels.gs', 'amazon_sync.gs']) {
  fs.copyFileSync(path.join(__dirname, '..', 'tool', f), path.join(to, f));
}
