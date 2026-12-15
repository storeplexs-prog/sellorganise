# SellOrganise

One app for all seller accounts (Flipkart, Amazon, Meesho, Etsy, Shopify).
Runs on Android phones and Windows PC. Data is kept in Firebase (Google), so phone and PC show the same data.

## Version 1 features
- **Home** – today's tasks, overdue tasks, sales, profit, orders to dispatch, returns, low stock.
- **Tasks** – daily and dated tasks per account, priority, status.
- **Sales & P&L** – sales, returns, fees, shipping, product cost, packing, ads → profit / loss per account.
- **Products** – SKU, cost, packing, payout, stock with +/- buttons and low-stock warning.
- **Orders** – orders from all accounts with status (Pending → Delivered, Cancelled, RTO, Customer return), return rate.
- **Settings** – add / rename seller accounts, sign out.

## Install
Open **Releases** on this GitHub page and download the newest files:
- Android: `SellOrganise.apk` → open on the phone (allow "install unknown apps").
- PC: `SellOrganise-Windows.zip` → unzip → run `sellorganise.exe`.

## How it is built
Every push to `main` builds the Android and PC apps on GitHub (see `.github/workflows/build.yml`)
and puts them in a new Release. Firebase settings are in `lib/firebase_options.dart`;
database rules are in `firestore.rules`.

## Adding features
Each screen is one file in `lib/screens/`. Shared helpers are in `lib/data.dart` and `lib/widgets.dart`.
