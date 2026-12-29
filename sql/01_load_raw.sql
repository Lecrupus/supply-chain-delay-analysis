-- 01_load_raw.sql
-- Loads the Kaggle CSV into a staging table exactly as it arrives.
-- Every column is text on purpose: a bad value should show up in our own checks
-- (02_clean.sql and queries/01), not abort the load half way through.
--
-- Run from the project folder with psql (\copy reads the file from your machine):
--   psql -d supply_chain -v ON_ERROR_STOP=1 -f sql/01_load_raw.sql

DROP SCHEMA IF EXISTS raw CASCADE;
CREATE SCHEMA raw;

CREATE TABLE raw.dataco (
    type                           text,
    days_for_shipping_real         text,
    days_for_shipment_scheduled    text,
    benefit_per_order              text,
    sales_per_customer             text,
    delivery_status                text,
    late_delivery_risk             text,
    category_id                    text,
    category_name                  text,
    customer_city                  text,
    customer_country               text,
    customer_email                 text,
    customer_fname                 text,
    customer_id                    text,
    customer_lname                 text,
    customer_password              text,
    customer_segment               text,
    customer_state                 text,
    customer_street                text,
    customer_zipcode               text,
    department_id                  text,
    department_name                text,
    latitude                       text,
    longitude                      text,
    market                         text,
    order_city                     text,
    order_country                  text,
    order_customer_id              text,
    order_date_dateorders          text,
    order_id                       text,
    order_item_cardprod_id         text,
    order_item_discount            text,
    order_item_discount_rate       text,
    order_item_id                  text,
    order_item_product_price       text,
    order_item_profit_ratio        text,
    order_item_quantity            text,
    sales                          text,
    order_item_total               text,
    order_profit_per_order         text,
    order_region                   text,
    order_state                    text,
    order_status                   text,
    order_zipcode                  text,
    product_card_id                text,
    product_category_id            text,
    product_description            text,
    product_image                  text,
    product_name                   text,
    product_price                  text,
    product_status                 text,
    shipping_date_dateorders       text,
    shipping_mode                  text
);

-- The file is Latin-1, not UTF-8. Without ENCODING the accented city names
-- either fail to load or turn into garbage.
\copy raw.dataco FROM 'data/DataCoSupplyChainDataset.csv' WITH (FORMAT csv, HEADER true, ENCODING 'LATIN1')

SELECT count(*) AS rows_loaded FROM raw.dataco;
