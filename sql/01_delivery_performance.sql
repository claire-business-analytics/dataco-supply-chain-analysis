-- =====================================================================
-- Big Data Management for Revenue Enhancement
-- SQL for the 3 research questions and 15 sub-research questions
-- Database: dataco (7 tables: departments, categories, products, customers, orders, shipments, order_items)
-- Tested on MySQL-compatible engine with the full DataCo file (180,519 lines)
-- =====================================================================
-- Common rules used in every query
-- 1. Valid orders only: order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD').
--    These two statuses are exactly the orders with delivery_status
--    'Shipping canceled', so this one filter also removes cancelled shipments.
-- 2. Revenue = order_item_total (net sales, after discount).
--    gross_sales = sales (before discount) is shown where discounts matter.
-- 3. Profit = order_item_profit (actual profit recorded per order line).
--    Note: SUM(sales * order_item_profit_ratio) overstates profit by about 11%,
--    because the profit ratio is measured on the after-discount total, not on sales.
-- 4. Delivery questions (RQ1 Sub 1, 2, 4, 5) count ORDERS, using the shipments
--    table, so an order with 5 lines is counted once, not 5 times.
-- 5. From Oct 2017 to Jan 2018 orders have fewer lines each (about 1 line per
--    order instead of about 3), so sales per month are much lower. Treat these
--    months with care in trend questions.
-- 6. Most months contain orders from only ONE market (for example Jan to Apr
--    2015 is LATAM only). Totals by market and year therefore depend on how many
--    months a market appears. RQ3 Sub 2 compares averages per active month.
-- =====================================================================
USE dataco;
-- ---------------------------------------------------------------------
-- STEP 0. Make sure order_item_profit is filled
-- ---------------------------------------------------------------------
SELECT COUNT(*) AS all_rows,
       COUNT(order_item_profit) AS rows_with_profit
FROM order_items;

SET SQL_SAFE_UPDATES = 0;
UPDATE order_items
SET order_item_profit = order_item_total * order_item_profit_ratio;
SET SQL_SAFE_UPDATES = 1;

-- #####################################################################
-- RQ1. Delivery performance and revenue at risk
-- #####################################################################

-- ---------------------------------------------------------------------
-- RQ1-1. Shipping mode performance
-- Which shipping modes have the highest late-delivery rates and average delivery delays?
-- ---------------------------------------------------------------------
SELECT
    s.shipping_mode,
    COUNT(*)                                               AS total_orders,
    SUM(s.late_delivery_risk)                              AS late_orders,
    ROUND(100 * AVG(s.late_delivery_risk), 2)              AS late_rate_pct,
    ROUND(AVG(s.days_shipping_scheduled), 2)               AS avg_scheduled_days,
    ROUND(AVG(s.days_shipping_real), 2)                    AS avg_real_days,
    ROUND(AVG(s.days_shipping_real - s.days_shipping_scheduled), 2)
                                                           AS avg_delay_days_all_orders,
    ROUND(AVG(CASE WHEN s.late_delivery_risk = 1
                   THEN s.days_shipping_real - s.days_shipping_scheduled END), 2)
                                                           AS avg_delay_days_late_orders
FROM shipments AS s
JOIN orders    AS o ON o.order_id = s.order_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY s.shipping_mode
ORDER BY late_rate_pct DESC;

-- ---------------------------------------------------------------------
-- RQ1-2. Geographic delivery performance
-- Which market and order region combinations experience the highest late-delivery rates and delivery delays?
-- ---------------------------------------------------------------------
SELECT
    o.market,
    o.order_region,
    COUNT(*)                                               AS total_orders,
    SUM(s.late_delivery_risk)                              AS late_orders,
    ROUND(100 * AVG(s.late_delivery_risk), 2)              AS late_rate_pct,
    ROUND(AVG(s.days_shipping_real - s.days_shipping_scheduled), 2)
                                                           AS avg_delay_days,
    RANK() OVER (ORDER BY AVG(s.late_delivery_risk) DESC)  AS late_rate_rank
FROM shipments AS s
JOIN orders    AS o ON o.order_id = s.order_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY o.market, o.order_region
ORDER BY late_rate_pct DESC;

-- ---------------------------------------------------------------------
-- RQ1-3. Financial impact of late deliveries
-- How much sales revenue and profit are associated with late deliveries compared with on-time deliveries across different markets?
-- ---------------------------------------------------------------------
SELECT
    o.market,
    ROUND(SUM(CASE WHEN s.late_delivery_risk = 1 THEN oi.order_item_total  ELSE 0 END), 2) AS late_net_sales,
    ROUND(SUM(CASE WHEN s.late_delivery_risk = 0 THEN oi.order_item_total  ELSE 0 END), 2) AS ontime_net_sales,
    ROUND(SUM(CASE WHEN s.late_delivery_risk = 1 THEN oi.order_item_profit ELSE 0 END), 2) AS late_profit,
    ROUND(SUM(CASE WHEN s.late_delivery_risk = 0 THEN oi.order_item_profit ELSE 0 END), 2) AS ontime_profit,
    ROUND(100 * SUM(CASE WHEN s.late_delivery_risk = 1 THEN oi.order_item_total ELSE 0 END)
              / SUM(oi.order_item_total), 2)                                              AS late_share_of_sales_pct,
    ROUND(100 * SUM(CASE WHEN s.late_delivery_risk = 1 THEN oi.order_item_profit ELSE 0 END)
              / NULLIF(SUM(CASE WHEN s.late_delivery_risk = 1 THEN oi.order_item_total ELSE 0 END), 0), 2)
                                                                                          AS late_margin_pct,
    ROUND(100 * SUM(CASE WHEN s.late_delivery_risk = 0 THEN oi.order_item_profit ELSE 0 END)
              / NULLIF(SUM(CASE WHEN s.late_delivery_risk = 0 THEN oi.order_item_total ELSE 0 END), 0), 2)
                                                                                          AS ontime_margin_pct
FROM order_items AS oi
JOIN orders      AS o ON o.order_id = oi.order_id
JOIN shipments   AS s ON s.order_id = oi.order_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY o.market
ORDER BY late_net_sales DESC;

-- ---------------------------------------------------------------------
-- RQ1-4. Delay severity
-- How many days later than scheduled do orders arrive, and what share
-- of orders falls at each delay level?
-- (negative = early, 0 = on schedule, positive = late)
-- ---------------------------------------------------------------------
WITH order_delay AS (
    SELECT s.days_shipping_real - s.days_shipping_scheduled AS delay_days
    FROM shipments AS s
    JOIN orders    AS o ON o.order_id = s.order_id
    WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
)
SELECT
    delay_days,
    CASE
        WHEN delay_days < 0 THEN 'Early'
        WHEN delay_days = 0 THEN 'On schedule'
        WHEN delay_days = 1 THEN 'Late 1 day'
        ELSE 'Late 2+ days'
    END                                                    AS delay_level,
    COUNT(*)                                               AS total_orders,
    ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)       AS share_of_orders_pct,
    ROUND(100 * SUM(COUNT(*)) OVER (ORDER BY delay_days)
              / SUM(COUNT(*)) OVER (), 2)                  AS cumulative_share_pct
FROM order_delay
GROUP BY delay_days
ORDER BY delay_days;

-- RQ1-4 (extra). Delay level by shipping mode, to see where the long delays sit
SELECT
    s.shipping_mode,
    ROUND(100 * AVG(s.days_shipping_real - s.days_shipping_scheduled < 0), 2)  AS early_pct,
    ROUND(100 * AVG(s.days_shipping_real - s.days_shipping_scheduled = 0), 2)  AS on_schedule_pct,
    ROUND(100 * AVG(s.days_shipping_real - s.days_shipping_scheduled = 1), 2)  AS late_1_day_pct,
    ROUND(100 * AVG(s.days_shipping_real - s.days_shipping_scheduled >= 2), 2) AS late_2plus_days_pct
FROM shipments AS s
JOIN orders    AS o ON o.order_id = s.order_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY s.shipping_mode
ORDER BY late_2plus_days_pct DESC;

-- ---------------------------------------------------------------------
-- RQ1-5. Delivery trend
-- How has the late-delivery rate changed month by month?
-- ---------------------------------------------------------------------
SELECT
    DATE_FORMAT(o.order_date, '%Y-%m')                     AS order_month,
    COUNT(*)                                               AS total_orders,
    SUM(s.late_delivery_risk)                              AS late_orders,
    ROUND(100 * AVG(s.late_delivery_risk), 2)              AS late_rate_pct,
    ROUND(AVG(s.days_shipping_real - s.days_shipping_scheduled), 2)
                                                           AS avg_delay_days,
    CASE WHEN o.order_date >= '2017-10-01' THEN 'Fewer lines per order' ELSE '' END
                                                           AS data_note
FROM shipments AS s
JOIN orders    AS o ON o.order_id = s.order_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY DATE_FORMAT(o.order_date, '%Y-%m'),
         CASE WHEN o.order_date >= '2017-10-01' THEN 'Fewer lines per order' ELSE '' END
ORDER BY order_month;