-- 02_clean.sql
-- Turns the raw text table into two typed tables:
--   analytics.order_items  one row per product line (the grain of the CSV)
--   analytics.orders       one row per order (the grain every delay metric uses)
--
-- Why two grains: shipping mode, promise and delivery status belong to the ORDER.
-- Counting CSV rows would weight a five-line order five times as much as a one-line order.
--
-- Left out: customer names, street, email and password (personal data, or masked with
-- X's), product description (empty), product image, and columns that duplicate others.

DROP SCHEMA IF EXISTS analytics CASCADE;
CREATE SCHEMA analytics;

CREATE TABLE analytics.order_items AS
SELECT
    order_item_id::int                                                 AS order_item_id,
    order_id::int                                                      AS order_id,
    customer_id::int                                                   AS customer_id,
    to_timestamp(order_date_dateorders,    'MM/DD/YYYY HH24:MI')::timestamp AS order_ts,
    to_timestamp(shipping_date_dateorders, 'MM/DD/YYYY HH24:MI')::timestamp AS ship_ts,
    trim(shipping_mode)                                                AS shipping_mode,
    days_for_shipment_scheduled::int                                   AS days_promised,
    days_for_shipping_real::int                                        AS days_actual,
    trim(delivery_status)                                              AS delivery_status,
    late_delivery_risk::int                                            AS late_delivery_risk,
    trim(order_status)                                                 AS order_status,
    trim(type)                                                         AS payment_type,
    trim(customer_segment)                                             AS customer_segment,
    trim(market)                                                       AS market,
    regexp_replace(trim(order_region), '\s+', ' ', 'g')                AS order_region,   -- 'South of  USA' has two spaces
    trim(order_country)                                                AS order_country,
    trim(department_name)                                              AS department_name,
    trim(category_name)                                                AS category_name,
    trim(product_name)                                                 AS product_name,
    order_item_quantity::int                                           AS quantity,
    sales::numeric(12,2)                                               AS gross_sales,
    order_item_total::numeric(12,2)                                    AS net_sales,
    order_profit_per_order::numeric(12,2)                              AS profit
FROM raw.dataco;

ALTER TABLE analytics.order_items ADD PRIMARY KEY (order_item_id);
CREATE INDEX ON analytics.order_items (order_id);

-- GROUP BY every order-level attribute. If an order carried two different shipping modes
-- it would produce two rows here and the primary key below would fail: that is the test.
CREATE TABLE analytics.orders AS
SELECT
    order_id,
    customer_id,
    order_ts,
    order_ts::date                                   AS order_date,
    ship_ts::date                                    AS ship_date,
    shipping_mode,
    days_promised,
    days_actual,
    days_actual - days_promised                      AS days_vs_promise,
    delivery_status,
    order_status,
    delivery_status = 'Shipping canceled'            AS is_cancelled,
    delivery_status <> 'Shipping canceled'
        AND days_actual > days_promised              AS is_late,
    payment_type,
    customer_segment,
    market,
    order_region,
    order_country,
    count(*)::int                                    AS item_lines,
    sum(quantity)::int                               AS units,
    sum(net_sales)                                   AS net_sales,
    sum(profit)                                      AS profit
FROM analytics.order_items
GROUP BY order_id, customer_id, order_ts, ship_ts, shipping_mode, days_promised, days_actual,
         delivery_status, order_status, payment_type, customer_segment, market,
         order_region, order_country;

ALTER TABLE analytics.orders ADD PRIMARY KEY (order_id);
CREATE INDEX ON analytics.orders (order_date);
CREATE INDEX ON analytics.orders (customer_id, order_ts);

-- Every delay rate uses this view. Cancelled orders never shipped, so they cannot be on
-- time or late; leaving them in makes performance look better than it was.
CREATE VIEW analytics.shipped_orders AS
SELECT * FROM analytics.orders WHERE NOT is_cancelled;

ANALYZE analytics.order_items;
ANALYZE analytics.orders;

-- Reconciliation gate: stop here if anything was lost or double-counted on the way through.
DO $$
DECLARE
    raw_rows bigint; item_rows bigint; raw_orders bigint; order_rows bigint;
    raw_sales numeric; order_sales numeric;
BEGIN
    SELECT count(*), count(DISTINCT order_id), sum(order_item_total::numeric(12,2))
      INTO raw_rows, raw_orders, raw_sales FROM raw.dataco;
    SELECT count(*) INTO item_rows FROM analytics.order_items;
    SELECT count(*), sum(net_sales) INTO order_rows, order_sales FROM analytics.orders;

    IF raw_rows <> item_rows THEN
        RAISE EXCEPTION 'Item rows do not reconcile: raw %, clean %', raw_rows, item_rows;
    END IF;
    IF raw_orders <> order_rows THEN
        RAISE EXCEPTION 'Orders do not reconcile: raw %, clean %', raw_orders, order_rows;
    END IF;
    IF raw_sales <> order_sales THEN
        RAISE EXCEPTION 'Sales do not reconcile: raw %, clean %', raw_sales, order_sales;
    END IF;
    RAISE NOTICE 'Reconciled: % item rows, % orders, % net sales', item_rows, order_rows, order_sales;
END $$;
