# SellOrganise

One app for all seller accounts (Flipkart, Amazon, Meesho, Etsy, Shopify).
Runs as a **web app** (https://app.sellorganise.online), a **Windows PC app** and an **Android app**.
All three share one Firebase (Google) database, so every device shows the same data.

- Home page: https://sellorganise.online (separate repo: `storeplexs-prog/sellorganise-site`)
- Code repo: https://github.com/storeplexs-prog/sellorganise
- Firebase project: `sellorganise-6878f` (owner: storeplexs@gmail.com)

---

## 1. Folder structure

```
pubspec.yaml              Name + Dart SDK only. Packages are added by tool/prepare.sh (see below).
analysis_options.yaml     Lint rules.
firestore.rules           Database security rules (copy of what is published in Firebase console).
lib/
  main.dart               Start-up: Firebase init → login → email code (OTP) → load team member → HomeShell.
  firebase_options.dart   Firebase keys for web + Android (Windows uses the web keys).
  data.dart               Firestore helper col(), account list, money/date helpers, first-run demo data.
  ui.dart                 Colours, theme, cards, gauges, bar lists.
  widgets.dart            Shared widgets: StatCard, Pill, confirm(), toast(), generic add/edit form.
  team.dart               Team members, roles (Admin/Staff), owner email, createMember().
  otp.dart                Email login code screen + mailService() (talks to the Apps Script mail service).
  panels.dart             Seller panel list + Meesho "Done – analyse" steps (JavaScript read from the panel pages).
  update_check.dart       "New version ready → Update now" popup for PC/Android.
  update/                 Downloads and installs the new APK / Setup.exe (stub on web).
  labels/                 Meesho label sorter helpers: save files (PC/phone) and iframe (web).
  screens/
    home_shell.dart       Main layout: side rail (PC) / bottom bar (phone), pages, Ctrl+K search.
    dashboard_screen.dart Today page.
    tasks_screen.dart     Plan page (daily + dated tasks).
    pnl_screen.dart       Money page (sales, costs, profit per account/period).
    products_screen.dart  Stock page (SKU, cost, stock, low-stock).
    orders_screen.dart    Orders page (status, returns, RTO).
    panels_screen.dart    Panels page + in-app browser (InAppWebView) for seller panel login and analyse.
    labels_screen.dart    Labels page (Meesho label sorter).
    team_screen.dart      Team & logins (add, role, on/off, rename, reset, resend welcome, remove).
    settings_screen.dart  Accounts list, team entry, sign out.
    login_screen.dart     Email + password login, forgot password.
    search.dart           Global search.
    verify_email_screen.dart  Old email-link screen (no longer used; OTP replaced it).
web/
  labels.html             Meesho label sorter page (pdf.js + pdf-lib + JSZip, runs fully in the browser).
tool/
  prepare.sh              Turns this folder into a full Flutter project (see section 2).
  installer.iss           Inno Setup script → SellOrganise-Setup.exe.
  otp_apps_script.gs      Mail service code (Google Apps Script) – copy of what is deployed.
  appsscript.json         Its manifest (scopes, web app settings).
.github/workflows/build.yml   Builds Android, Windows and web on every push, makes a GitHub Release.
```

**Not in the repo on purpose:**
- `android/`, `windows/`, `web/index.html` etc. are **generated** by `flutter create` inside `tool/prepare.sh`
  (the script also patches them: app name, permissions, minSdk 23, window title, web colours).
- There is no `assets/` folder – the app uses no image/font files.
- The Android signing key is **not** in the repo. CI reads it from the GitHub secret
  `ANDROID_DEBUG_KEYSTORE_B64`. Keep your copy (`sellorganise.keystore`, alias `androiddebugkey`) safe;
  a different key means phones cannot update over the old app.

---

## 2. Build and run on your PC

Needs: **Flutter stable** (3.24 or newer, Dart 3.4+), Git, and for the PC app Visual Studio 2022 with
"Desktop development with C++". For Android: Android Studio / SDK + Java 21.

```bash
git clone https://github.com/storeplexs-prog/sellorganise
cd sellorganise
bash tool/prepare.sh          # run ONCE: flutter create + adds all packages + patches
flutter run -d chrome         # web
flutter run -d windows        # PC
flutter run -d <phone-id>     # Android (USB debugging on)
```

On Windows without bash, use Git Bash to run `tool/prepare.sh`.

Packages added by prepare.sh: `firebase_core`, `cloud_firestore`, `firebase_auth`, `intl`,
`flutter_inappwebview`, `http`, `url_launcher`, `open_filex`, `path_provider` (+ `flutter_lints`).

Release builds (what CI does):
```bash
flutter build apk --release --build-number=N --dart-define=BUILD=N
flutter build windows --release --dart-define=BUILD=N      # then ISCC tool/installer.iss
flutter build web --release --base-href / --dart-define=BUILD=N
```
`BUILD` is the version number the app compares with `version.json` for the update popup.
If you build locally without `--dart-define=BUILD=...`, the update popup is switched off.

**Publishing:** just push to `main`. GitHub Actions builds everything, creates Release `v1.0.<run>`
(SellOrganise.apk + SellOrganise-Setup.exe) and then deploys the web app with `version.json`.
Installed PC/phone apps then show "Update now". Add `[skip ci]` to a commit message to skip a build.

---

## 3. Where orders and numbers come from

There are **no marketplace APIs** connected yet. Data comes in three ways:

| Account | How |
|---|---|
| **Meesho** (BALAK BAZAAR, STOREPLEXS) | **In-app browser (WebView) login.** Panels → Meesho → "Open panel", log in yourself, tap **Done – analyse**. The app opens each supplier-panel page (pending, ready to ship, shipped, cancelled, returns in transit, due payments, received payments, business dashboard) and reads the numbers with JavaScript (`meeshoSteps` in `lib/panels.dart`). Result is saved to `panelSync/{account}`. |
| **Flipkart, Amazon, Etsy, Shopify** | **In-app login only for now** (Panels page opens the seller panel). Automatic "analyse" is not built yet – next feature. |
| **Orders, Money, Stock pages** | **Typed in by hand** (the + New button / forms). No CSV import yet. |

Passwords are never stored by the app; you log in inside the panel page yourself.

---

## 4. Labels (Meesho label sorter)

- The app does **not create** courier labels (no Delhivery API). Labels are downloaded from the
  Meesho supplier panel as PDFs.
- The **Labels** tab sorts those PDFs: it reads the courier (Delhivery, Valmo, Xpress Bees, Shadowfax,
  Ecom Express, Ekart, DTDC, Bluedart, Shiprocket, Amazon Shipping) and SKU from each page, crops to
  3×5 or 4×6 inch (or keeps A4), and makes one PDF per courier + SKU, a MULTI SKU file, an Unknown
  file and a `summary.csv`, all in one ZIP.
- Code: `web/labels.html` (served at https://app.sellorganise.online/labels.html).
  Everything runs on the device; PDFs are never uploaded.
- Saved to:
  - **Web:** your browser's normal Downloads.
  - **Windows app:** `Downloads\SellOrganise Labels\`
  - **Android app:** `Download/SellOrganise Labels/` (or the app's own folder if the phone blocks it).
  The file opens automatically after saving.

---

## 5. Login, email codes and emails

- Firebase Authentication, **email + password**. No public sign-up: admins add people in Team.
- After the password, every login needs a **6-digit email code** (valid 7 days). A login ends after 7 days; a 4-digit PIN (or fingerprint on Android) locks the app in between.
- Emails (login code, welcome with set-password + app download links, password reset) are sent by a
  **Google Apps Script web app** running as sellorganise@gmail.com, sending **from
  support@sellorganise.online** (Gmail "Send mail as" alias via smtp.hostinger.com).
  - Code copy: `tool/otp_apps_script.gs` — live project "SellOrganise OTP" at script.google.com (sellorganise@gmail.com).
  - URL used by the app: `mailServiceUrl` in `lib/otp.dart`.
  - Actions: `send`, `verify` (sets emailVerified + writes `otp/{uid}`), `invite`, `reset`, `remove` (deletes the login).
  - After changing the script: Deploy → Manage deployments → edit → **New version** (URL stays the same).

---

## 6. Firestore collections

All business collections are shared by the whole team. Rules (`firestore.rules`): a user must have a
verified email, a valid email code (`otp/{uid}.until` in the future) and an **active** `members` doc
(the owner storeplexs@gmail.com is always allowed). Only admins can change `members`.

| Collection | Doc ID | Fields |
|---|---|---|
| `accounts` | auto | `name` (e.g. "Meesho (BALAK BAZAAR)"), `order` |
| `tasks` | auto | `title`, `account`, `date` (yyyy-MM-dd or null), `daily` (bool), `priority` (High/Medium/Low), `status`, `notes`, `doneDates` (list of dates for daily tasks), `createdAt` |
| `products` | auto | `sku`, `name`, `account`, `cost`, `packing`, `price` (payout per piece), `stock`, `lowStock`, `createdAt` |
| `orders` | auto | `orderId`, `account`, `date`, `sku`, `qty`, `sales`, `status` (Pending, Ready to ship, Shipped, Delivered, Cancelled, RTO, Customer return), `notes`, `createdAt` |
| `pnl` | auto | `account`, `period`, `orders`, `sales`, `returns`, `fees`, `shipping`, `productCost`, `packing`, `ads`, `notes`, `createdAt` → profit = sales − all costs |
| `panelSync` | account name | `account`, `syncedAt`, `supplier`, `pending`, `readyToShip`, `shipped`, `cancelled`, `customerReturns`, `rto`, `returnFees`, `upcomingOrderAmount`, `upcomingRecovery`, `upcomingNet`, `next7`, `paid30`, `period`, `dashOrders`, `dashSales` |
| `members` | email (lower case) | `email`, `name`, `role` (Admin/Staff), `active`, `createdAt`, `addedBy` |
| `otp` | Firebase uid | `until` (timestamp), `email` — written only by the mail service; app can only read its own |

---

**IMS tab collections:** `masterSkus/{code}` (`name`, `category`, `shelf`, `active`, `kit`, `cost`, `lowStock`,
`parts` = bundle part → qty, `inv` = shelf → `good`/`bad` pieces) · `listingMap` (`sku`, `account`, `master`; empty
master = un-linked) · `stockMoves` (adjustment log) · `shelves` · `categories` (`name`, `gst`) · `kitJobs` · `imsUploads`.

- Screens: `lib/screens/ims/`. Stock rules: `lib/ims/logic.dart`. Saving: `lib/ims/store.dart`. Excel: `lib/ims/xlsx.dart`.
- A bundle's stock is worked out from its parts; only packed kits (Kit Production) have their own.
- Change stock only through `planEntries` / `planKit` + `saveChanges`, so the log stays complete.
- Pushing any branch except `main` runs the tests in `test/` without releasing anything.

---

## 7. Web addresses and hosting

- `app.sellorganise.online` → GitHub Pages of this repo (CNAME in Hostinger DNS → storeplexs-prog.github.io).
- `sellorganise.online` → home page repo `sellorganise-site` (A record → 185.199.108.153).
- Both domains must be in Firebase → Authentication → Settings → Authorized domains.

## 8. Adding a feature

1. New screen → new file in `lib/screens/`, add it to `_pages` and `pages` in `home_shell.dart`.
2. New data → new Firestore collection via `col('name')` (rules already allow any collection except `members`/`otp`).
3. Push to `main` → wait ~10 min → web is live and PC/phone get "Update now".
