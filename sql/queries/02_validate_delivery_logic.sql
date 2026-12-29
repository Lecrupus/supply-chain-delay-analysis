-- 02. Do the delivery fields agree with each other?
-- Techniques: CTE, FILTER, cross-field consistency checks at order level
-- The file ships with a ready-made late flag. This recomputes it instead of trusting it.
WITH recomputed AS (
    SELECT o.*,
           i.late_delivery_risk,
           CASE WHEN o.order_status IN ('CANCELED', 'SUSPECTED_FRAUD') THEN 'Shipping canceled'
                WHEN o.days_actual > o.days_promised THEN 'Late delivery'
                WHEN o.days_actual < o.days_promised THEN 'Advance shipping'
                ELSE 'Shipping on time' END AS expected_status
    FROM analytics.orders o
    JOIN LATERAL (SELECT max(late_delivery_risk) AS late_delivery_risk
                  FROM analytics.order_items WHERE order_id = o.order_id) i ON true
)
SELECT v.check_name, v.issues, count_all AS orders_checked,
       CASE WHEN v.issues = 0 THEN 'pass' ELSE 'REVIEW' END AS result
FROM (
    SELECT count(*) AS count_all,
           count(*) FILTER (WHERE delivery_status <> expected_status)        AS bad_status,
           count(*) FILTER (WHERE late_delivery_risk <> is_late::int)        AS bad_flag,
           count(*) FILTER (WHERE ship_date - order_date <> days_actual)     AS bad_dates,
           count(*) FILTER (WHERE ship_date < order_date)                    AS ship_before_order
    FROM recomputed
) t
CROSS JOIN LATERAL (VALUES
    (1, 'Delivery status matches days and order status', bad_status),
    (2, 'Supplied late flag matches our own calculation', bad_flag),
    (3, 'Ship date minus order date equals actual days', bad_dates),
    (4, 'Ship date is never before order date',          ship_before_order)
) AS v(sort, check_name, issues)
ORDER BY v.sort;
