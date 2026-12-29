-- 01. Can we trust the file?
-- Techniques: CTEs, UNION ALL scorecard, window function for duplicate detection
-- "Blocker" checks must be 0 before the data is used. "Issue" rows are known defects; their
-- impact, likely cause and fix are in docs/data_quality_report.md under the same ID.
WITH dupes AS (
    SELECT row_number() OVER (PARTITION BY order_item_id ORDER BY order_id) AS copy_no
    FROM raw.dataco
),
checks (id, severity, check_name, rows_affected) AS (
    SELECT 'B1', 'blocker', 'Duplicate order_item_id',
           (SELECT count(*) FROM dupes WHERE copy_no > 1)
    UNION ALL SELECT 'B2', 'blocker', 'Missing key, date, mode or delivery status',
           count(*) FILTER (WHERE order_id IS NULL OR order_item_id IS NULL
                               OR order_date_dateorders IS NULL OR shipping_mode IS NULL
                               OR delivery_status IS NULL) FROM raw.dataco
    UNION ALL SELECT 'B3', 'blocker', 'Date not in M/D/YYYY H:MM format',
           count(*) FILTER (WHERE order_date_dateorders    !~ '^\d{1,2}/\d{1,2}/\d{4} \d{1,2}:\d{2}$'
                               OR shipping_date_dateorders !~ '^\d{1,2}/\d{1,2}/\d{4} \d{1,2}:\d{2}$') FROM raw.dataco
    UNION ALL SELECT 'B4', 'blocker', 'Unknown shipping mode',
           count(*) FILTER (WHERE shipping_mode NOT IN
               ('Standard Class', 'Second Class', 'First Class', 'Same Day')) FROM raw.dataco
    UNION ALL SELECT 'B5', 'blocker', 'Shipping days negative or above 30',
           count(*) FILTER (WHERE days_for_shipping_real::int NOT BETWEEN 0 AND 30
                               OR days_for_shipment_scheduled::int NOT BETWEEN 0 AND 30) FROM raw.dataco
    UNION ALL SELECT 'D1', 'issue', 'First Class line that took exactly 2 days (all of them)',
           count(*) FILTER (WHERE shipping_mode = 'First Class' AND days_for_shipping_real::int = 2) FROM raw.dataco
    UNION ALL SELECT 'D2', 'issue', 'Placed after the October 2017 customer ID reset',
           count(*) FILTER (WHERE to_date(order_date_dateorders, 'MM/DD/YYYY') >= DATE '2017-10-01') FROM raw.dataco
    UNION ALL SELECT 'D3', 'issue', 'Shipped although payment is pending, in review or on hold',
           count(*) FILTER (WHERE order_status IN ('PENDING_PAYMENT', 'PAYMENT_REVIEW', 'ON_HOLD')
                              AND delivery_status <> 'Shipping canceled') FROM raw.dataco
    UNION ALL SELECT 'D4', 'issue', 'Order zipcode empty',
           count(*) FILTER (WHERE order_zipcode IS NULL) FROM raw.dataco
    UNION ALL SELECT 'D5', 'issue', 'Region name with a double space',
           count(*) FILTER (WHERE order_region ~ '\s\s') FROM raw.dataco
    UNION ALL SELECT 'D6', 'issue', 'Customer address shifted one column',
           count(*) FILTER (WHERE customer_state ~ '^\d+$') FROM raw.dataco
    UNION ALL SELECT 'D7', 'issue', 'Product description empty',
           count(*) FILTER (WHERE product_description IS NULL) FROM raw.dataco
)
SELECT id, severity, check_name, rows_affected,
       round(100.0 * rows_affected / (SELECT count(*) FROM raw.dataco), 2) AS pct_of_rows,
       CASE WHEN severity = 'issue' THEN 'see report'
            WHEN rows_affected = 0  THEN 'pass' ELSE 'FAIL' END            AS result
FROM checks
ORDER BY severity, id;
