# Supply chain delay analysis

57% of shipped orders run late. This project finds out why and what to change, using PostgreSQL, Power BI and Excel on 65,752 orders from the [DataCo Smart Supply Chain dataset](https://www.kaggle.com/datasets/shashwatwork/dataco-smart-supply-chain-for-big-data-analysis).

**[One-page memo for managers](memo/delivery_delay_memo.pdf)** · **[Data quality report](docs/data_quality_report.md)** · **[SQL queries](sql/queries)** · **[Excel report](excel/supply_chain_delay_report.xlsx)**

![Overview page: 62,897 shipped orders, 57.3% late, late rate by shipping mode and month](docs/dashboard-1-overview.png)
![What explains it: shipping mode has a 60-point gap in late rate, region 7.5 points, other factors less than 5](docs/dashboard-2-causes.png)
![What to change: Second Class matches Standard, Same Day fails from noon, late rate falls as promises are corrected](docs/dashboard-3-changes.png)

*Layout previews drawn from the same database views the dashboard reads. Open `powerbi/SupplyChainDelay.pbip` for the live version.*

## Findings

| Shipping mode | Days promised | Days taken (avg) | Late rate | Share of all late orders |
| --- | --- | --- | --- | --- |
| Same Day | 0 | 0.5 | 48.4% | 4.6% |
| First Class | 1 | 2.0 | 100.0% | 26.6% |
| Second Class | 2 | 4.0 | 80.0% | 27.2% |
| Standard Class | 4 | 4.0 | 39.8% | 41.6% |

- **Second Class is Standard Class under another name.** Both average 4.0 days, with the same spread from 2 to 6 days (query 10). The open question is whether Second Class should exist at all.
- **First Class cannot keep its promise.** All 9,602 orders took exactly 2 days against a promise of 1 (query 05).
- **Same Day is on time only for orders placed before noon.** Every Same Day order ships exactly 12 hours after it is placed, which suggests simulated data (query 08).
- **Location and product barely matter.** Shipping mode explains 23% of the variation in lateness, region 0.05% (query 09).

## Recommendations

| Change, added one at a time | Late rate |
| --- | --- |
| Today | 57.3% |
| Promise First Class in 2 days | 42.0% |
| Stop selling Second Class as a faster service; treat it as Standard | 34.3% |
| Close Same Day at noon and sell later orders as next day | 31.6% |

This fixes the promise, not the speed. Customers wait just as long, and longer promises may reduce sales, which this data cannot measure.

The remaining late orders are Standard-speed orders that take 5 or 6 days. Promising 5 days would cut the rate further, to 15.9%, but only more consistent transport would get those orders out sooner.

## Files

| Path | Content |
| --- | --- |
| `memo/` | One-page memo as PDF and Word |
| `docs/data_quality_report.md` | Seven data issues with impact, likely cause and fix |
| `sql/01_load_raw.sql` to `03_bi_views.sql` | Load, clean and model the data |
| `sql/queries/` | 12 analysis queries, one question each |
| `sql/query_results.txt` | Output of every query |
| `excel/supply_chain_delay_report.xlsx` | Summary, five PivotTables and the order data |
| `powerbi/SupplyChainDelay.pbip` | Three-page Power BI dashboard |
| `scripts/setup_windows.ps1` | Installs, loads and opens everything on Windows |
| `scripts/build_excel_report.py` | Rebuilds the Excel report from PostgreSQL |

## Run it

On Windows 10 or 11, this does steps 1 to 3 in one go. It installs PostgreSQL and Power BI Desktop if they are missing, downloads the dataset, loads it and opens the dashboard:

```
powershell -ExecutionPolicy Bypass -File scripts\setup_windows.ps1
```

By hand:

1. Download the dataset from Kaggle and put `DataCoSupplyChainDataset.csv` in a new `data` folder here.
2. Create the database and run the scripts from this folder:

   ```
   createdb supply_chain
   psql -d supply_chain -v ON_ERROR_STOP=1 -f sql/01_load_raw.sql -f sql/02_clean.sql -f sql/03_bi_views.sql
   psql -d supply_chain -f sql/queries/04_late_rate_by_shipping_mode.sql
   ```

   `01_load_raw.sql` uses `\copy`, so run it in `psql`, not in the pgAdmin query window.
3. Open `powerbi/SupplyChainDelay.pbip` in a current Power BI Desktop (Windows) and select **Refresh**. It reads `localhost`, database `supply_chain`; change this under **Transform data > Edit parameters**. If Power BI offers an unencrypted connection to your local server, accept it.
4. Optional: `pip install openpyxl psycopg2-binary`, then `python scripts/build_excel_report.py`.

### Dashboard check

After the first refresh, with no filters, the pages should show:

| Page | Expected values |
| --- | --- |
| Overview | 62,897 shipped, 36,048 late, 57.3% late rate, 1.6 days late |
| Overview, Year = 2016 | 19,955 shipped, 11,497 late, 57.6% |
| What explains it | Gap of 60.2% for shipping mode, 7.5% for region, 0.6% for customer segment |
| What to change | About 20% of Second Class and of Standard on each day from 2 to 6; Same Day 0% late for hours 0 to 11 and 100% from 12; scenarios 57.3%, 42.0%, 34.3%, 31.6%, 15.9% |

## Method

- **One row per order.** Shipping mode and delivery status belong to the order. The CSV has one row per product line, so counting lines would weight large orders more.
- **Cancelled orders are excluded.** 2,855 orders (cancelled or suspected fraud) never shipped. Averaging the file's own late flag gives 54.8%, because it counts order lines and includes them.
- **The supplied late flag was recomputed** from the day counts and matches on every order (query 02).
- **The load stops if totals do not reconcile** between the raw file and the clean tables: rows, orders and net sales of $33,054,402.04.

## Limits

- **The data looks simulated.** Shipping times are too regular for real transport. Confirm with carrier tracking before acting on any of this.
- **There is no arrival date.** "Late" is measured to the recorded shipping date.
- **There are no shipping prices or costs,** so the analysis cannot say what customers pay for Second Class or what faster transport would cost.

The dataset is published on Kaggle under CC0. The Power BI base theme file comes from Microsoft.
