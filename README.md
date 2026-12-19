# SwingWise — Android-first swing research MVP

An explainable stock-candidate research app for NSE and BSE equities. Import daily OHLCV CSV files to calculate candidate signals on-device. No broker, live data feed, or order placement is connected.

## MVP and architecture

- **Mobile client (Flutter):** dashboard/watchlist, explainable signal cards, risk-rule controls.
- **Strategy domain:** demand/supply zones, EMA 20/50 trend, RSI(14), relative volume, configurable entry buffer, ATR stop, reward/risk targets. A signal is a candidate only when rules align.
- **Market-data boundary:** `MarketDataProvider` returns normalized daily OHLCV candles. `CsvMarketDataProvider` imports CSV from the device and keeps parsed rows in memory for the current session. A future broker/provider adapter can implement the same interface.
- **Persistence:** imported rows are session-only. Reimport the CSV after restarting the app. Saved local history can be added later.
- **Historical validation:** Before relying on any strategy, add point-in-time constituent data, corporate-action adjustments, brokerage/taxes/slippage, out-of-sample walk-forward runs, and survivorship/look-ahead protections.

## Rules (initial defaults; configurable)

Daily bars; EMA20 above EMA50; RSI 50–70; volume at least 1.2× its 20-day average; price near a provisional demand area or breaking above recent supply; entry on the next session, not at the signal close. Initial stop uses the more conservative of the demand-zone low and 1.5× ATR below entry; targets use 2R and 3R. The settings sheet exposes entry buffer, ATR stop, targets, relative-volume threshold, and risk budget. Signals show the rules that passed/failed. These are initial research heuristics, not validated or claimed to be a “best” or profitable strategy.

## Import market data

Tap the upload icon and choose a CSV file. You can import several files in one session; later rows for the same stock/date replace earlier duplicates. If the CSV has no `exchange` column, the selected NSE/BSE tab is used. Each symbol needs at least 55 daily candles before it can be analyzed. Imported rows stay on the device and are cleared when the app is closed.

Use the included [`assets/market_data_template.csv`](assets/market_data_template.csv). Required headers are:

```csv
exchange,symbol,name,date,open,high,low,close,volume
NSE,EXAMPLE,Example Limited,2025-01-02,100,102,99,101,50000
```

The sample row is fictional. Use one row per symbol per trading day, with dates in `YYYY-MM-DD` format. The importer expects this normalized format; convert exchange bhavcopy files to it before importing.

## Run

Install Flutter (stable), then from this folder create the Android platform scaffold and run:

```sh
flutter create --platforms=android .
flutter pub get
flutter run
```

To produce an Android APK locally, run `flutter build apk --release` (Android SDK required). No Flutter or Android SDK was available in the authoring environment, so an APK could not be built here.

## Build an APK on GitHub

The included `.github/workflows/build-apk.yml` builds on pushes to `main` and can also be started manually. Create a GitHub repository, upload the **contents** of this `swingwise` folder to the repository root (so `pubspec.yaml` and `.github/` are at the root), then open **Actions → Build Android APK → Run workflow**. When the run succeeds, open it and download the `swingwise-android-apk` artifact. Extract the downloaded ZIP to get `app-release.apk`.

## Data adapter contract

Later, implement `MarketDataProvider.fetchDaily(exchange, symbol, from, to)` for a selected broker/data provider and map its response into `Candle(date, open, high, low, close, volume)`. Handle rate limits, missing bars, exchange holidays, corporate actions, timestamps, and stale-data display. Never embed API secrets in the app bundle.

## Risk and disclaimers

Signals are research candidates, are not guaranteed, and are not personalized financial advice or a solicitation to trade. Imported data may be delayed or incomplete. Verify all data and rules independently. Validate the strategy on historical data with realistic costs before relying on it. No order placement is implemented. Trading can result in loss, including loss of capital.
