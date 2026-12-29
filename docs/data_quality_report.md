# Data quality report

The DataCo file passes all five blocking checks: no duplicate keys, no missing key fields, valid dates, known shipping modes and plausible day counts. Seven issues remain. D1 and D2 can change conclusions; the others limit what the data can be used for.

Source: `DataCoSupplyChainDataset.csv`, 180,519 order lines, 65,752 orders. Counts come from [query 01](../sql/queries/01_validate_raw_data.sql). Causes are inferred from patterns in the file, except D4, which the data confirms.

| ID | Issue | Rows affected | Impact | Likely cause | Fix |
| --- | --- | --- | --- | --- | --- |
| D1 | **Shipping times are too regular.** First Class always takes 2 days, Same Day always 12 hours, and Second and Standard Class spread evenly over 2 to 6 days | All 27,814 First Class lines | High. Findings about speed may not hold for real shipments | Simulated data | Compare a sample with carrier tracking before acting. Stated in the README and memo |
| D2 | **Customer IDs restart in October 2017.** Every customer is new from then on, and nearly every order has one line | 8,557 (8,403 orders) | High. Repeat customers appear to vanish, so retention looks worse than it was | System change without an ID mapping | Ask the source owner for an old-to-new ID mapping. Until then, query 11 stops at 30 September 2017 |
| D3 | **Orders marked as shipped while payment is pending, in review or on hold** | 51,529 (18,710 orders) | Medium. Order status cannot show which orders really shipped | Payment status not updated after shipping, or kept in another system | Confirm the status rules with finance. This project uses delivery status instead |
| D4 | **Order zipcode is empty** | 155,679 | Medium. No postcode analysis outside the US | Confirmed: filled on all 24,840 US lines and on no others | Collect postcodes for every country, or rename the field to US zipcode. Not used here |
| D5 | **"South of  USA" has a double space** | 4,045 (1,345 orders) | Medium. A filter or join on "South of USA" returns nothing | Typing error in a lookup table | Correct the lookup value. Repaired in `02_clean.sql` |
| D6 | **Address shifted one column.** Street holds the city, city holds the state, state holds the zipcode | 3 | Low | Missing street value during entry or export | Move the values back and reject numeric states. Not used here |
| D7 | **Product description is empty** | 180,519 | Low. Product name still identifies items | Field never exported | Remove the column or export it again. Not used here |

## Also worth knowing

- **No arrival date.** "Late" is measured to the recorded shipping date, so delivery at the door cannot be checked.
- **Six pairs of columns are identical,** for example `Benefit per order` and `Order Profit Per Order`. Adding both would double the totals.
- **The file is Latin-1, not UTF-8.** Loading it as UTF-8 fails or corrupts names such as "México".

## Checks to run on every new file

`02_clean.sql` stops the load if rows, orders or net sales differ between the raw file and the clean tables. Query 01 shows `FAIL` on any blocking check, and query 02 recalculates the late flag instead of trusting the supplied one.
