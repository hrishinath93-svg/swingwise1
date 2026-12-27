# SwingWise

## Automatic daily prices without a broker

SwingWise can fetch daily history from the [DalalOS data API](https://dalalos.in/data-api/stock-price-data). Create a data API key at [DalalOS](https://dalalos.in/dashboard/keys). No broker app or trading account is connected. Review [current pricing](https://dalalos.in/pricing) and [usage rights](https://dalalos.in/docs/display-rights) first. The service has limited free credits and rate limits. This connection is for personal/internal research. DalalOS does not grant public price redistribution rights.

In the app tap **Set up automatic daily prices**, enter the key and list the stocks to track. Use `NSE:RELIANCE` for an NSE symbol or `BSE:500325` for a BSE code, one per line. Tap **Save & sync**. The app requests 420 calendar days of daily history, calculates charts and levels locally, and caches the result on the device. It requests up to 25 configured stocks, not the entire exchange. BSE requests are accepted only when the provider identifies the result as BSE-sourced. A cross-listed stock may return NSE data and be rejected.

The app schedules an Android background update around 7 PM India time and checks again when opened or resumed. Android may delay or stop background work, especially after force-stop or battery restrictions. Weekends are skipped. Use **Refresh now** to retry manually. The date on each stock card is the latest candle date, which can be older on holidays or if the provider is delayed. Manual refreshes consume credits too. Old cached data is retained if a request fails and the status shows the failure. Each history request can consume credits, so a larger list may exceed the free allowance. The app does not purchase a plan.

The key is entered on the device and stored using the platform secure-storage plugin. Never put it in GitHub. **Turn off** removes the saved key and cached feed data. No orders are placed.

## Project overview

Android-first Flutter research dashboard for NSE and BSE daily equity candles. Import CSV history to explore explainable setups, inspect price charts and compare historical simulations. There is no live feed, brokerage connection or order placement.

## First launch

The dashboard opens a **dated historical Reliance Industries (NSE) example** after loading. Its 247 daily EQ candles span 2025-12-26 to 2026-12-24 and come from the [MarketScreen historical archive](https://marketscreen.in/data/ohlcv/RELIANCE/). The archive reports raw NSE bhavcopy prices. This is a third-party historical snapshot, not a live quote or a recommendation. Check prices and corporate actions independently.

Tap a stock to see its candlestick chart, labelled rupee price levels, rule checks and historical results. Tap a candle to inspect its open, high, low and close. The top-right data-source menu also offers fictional demo data. Tap the import button to switch to your own CSV. Use the NSE/BSE selector to switch exchanges. Save stocks to the watchlist using the bookmark button.

Data and watchlist selections are kept for the current session only. Reimport your CSV after restarting. Prices are only as current as the last imported candle.

## CSV format

See [the template](assets/market_data_template.csv). Example fictional row

```csv
exchange,symbol,name,date,open,high,low,close,volume
NSE,EXAMPLE,Example Limited,2025-01-02,100,102,99,101,50000
```

Use one row per stock per trading day. At least 55 daily candles per stock are needed, and 250 or more are preferable for historical evaluation. Use YYYY-MM-DD dates, numeric prices in rupees and traded share volume. If exchange is omitted, the selected exchange is used. Later imports replace matching stock/date rows. Convert exchange downloads to this format first. Use consistently adjusted OHLC prices and volume where appropriate for splits and other corporate actions.

## How setups work

- **Demand retest** looks for a confirmed pivot low followed by a rally of at least 1.5 ATR. The zone spans the pivot low to 0.5 ATR above it, provided subsequent closes have stayed above the pivot. A bullish candle must touch the zone and close above its low.
- **Supply breakout** looks for a close above the highest high of the previous 20 sessions.
- Both require EMA 20 above EMA 50, price above EMA 50, RSI 14 between 50 and 75, and relative volume above the configured threshold.
- Entry is the close plus the entry buffer. The stop uses the more distant of the structure-based stop and the configured ATR distance. Targets are multiples of the entry-to-stop distance. Change the defaults in Rules.

Zones are estimates from price candles, not observed orders or proof of institutional demand. The chart shows the latest imported candles and the calculated levels in rupees. When checks fail, levels are illustrative and the setup is marked WAIT. A WATCH signal is a research candidate, not an instruction to buy.

## Historical evaluation

Open a stock to see completed simulated trades, win rate, net return in risk units (R), and maximum drawdown in R. One R is the initial entry-to-stop distance. The last 30% of candles is shown separately as a holdout. The history ranking uses average net R on that period and requires at least five completed holdout trades.

The simulation uses daily bars, next-session entry triggers, 10 basis points of fees and 5 basis points of slippage per side, a 20-session maximum hold, and assumes the stop is hit first if both stop and target fall within a candle. It excludes unfinished positions. Targets are recalculated from the simulated fill. Actual costs, gaps, taxes and intraday execution can differ substantially. The simulation uses the first target only and does not model portfolio capital, overlapping positions, liquidity limits or full corporate-action accounting.

The holdout is a simple time split, not a guarantee of future performance. Test across market regimes and multiple stocks with point-in-time universes, realistic costs and independent walk-forward periods. Selecting the best result from many stocks can overstate performance. No strategy works in every market.

## Build an APK using GitHub

1. Extract the project ZIP on your computer and open the `swingwise` folder.
2. In your GitHub repository, upload the contents of the extracted `swingwise` folder to the repository root. The root should contain `pubspec.yaml`, `lib`, `assets` and `.github`.
3. Commit the files to the main branch. The included `.github/workflows/build-apk.yml` builds automatically on pushes to main. If you already have another APK workflow, keep just one to avoid duplicate builds.
4. Open **Actions**, select **Build Android APK**, and open the latest successful run. Download **swingwise-android-apk** under Artifacts and extract the ZIP to find `app-release.apk`.
5. Transfer the APK to your Android device and open it. Android may ask you to allow installation from the app you used to open the file.

For local development, install Flutter, Python and the Android SDK, then run `flutter create --platforms=android .`, `python tool/prepare_android.py`, `flutter pub get` and `flutter run` in this folder. Build with `flutter build apk --release`.

## Data integration

`MarketDataProvider.fetchDaily` defines the daily-candle interface. The CSV implementation runs locally. A future provider can implement the same interface, with appropriate licensing, adjustment, freshness and rate-limit handling. Keep provider credentials on a server, never in the APK.

## Disclaimer

For education and research only. Signals and historical results are not guaranteed and are not personalized financial advice. Verify data and independently assess risks before any investment decision. Trading can result in loss of capital.
