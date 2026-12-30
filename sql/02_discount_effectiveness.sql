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
-- RQ2. Discount effectiveness
-- Discount bands used in every RQ2 query:
-- 0%, 1-5%, 6-10%, 11-15%, 16-25%   (discount rates range from 0 to 25%)
-- #####################################################################

-- ---------------------------------------------------------------------
-- RQ2-1. Discount effectiveness on sales volume
-- How do different discount rates relate to the quantity sold and
-- net sales revenue across product categories?
-- ---------------------------------------------------------------------
SELECT
    c.category_name,
    CASE
        WHEN oi.order_item_discount_rate = 0     THEN '1. 0%'
        WHEN oi.order_item_discount_rate <= 0.05 THEN '2. 1-5%'
        WHEN oi.order_item_discount_rate <= 0.10 THEN '3. 6-10%'
        WHEN oi.order_item_discount_rate <= 0.15 THEN '4. 11-15%'
        ELSE '5. 16-25%'
    END                                                    AS discount_band,
    COUNT(*)                                               AS order_lines,
    ROUND(AVG(oi.order_item_quantity), 2)                  AS avg_quantity,
    SUM(oi.order_item_quantity)                            AS total_quantity,
    ROUND(SUM(oi.order_item_total), 2)                     AS net_sales,
    ROUND(AVG(oi.order_item_total), 2)                     AS avg_net_sales_per_line
FROM order_items AS oi
JOIN orders      AS o ON o.order_id = oi.order_id
JOIN products    AS p ON p.product_card_id = oi.product_card_id
JOIN categories  AS c ON c.category_id = p.category_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY c.category_name, discount_band
ORDER BY c.category_name, discount_band;

-- ---------------------------------------------------------------------
-- RQ2-2. Discount and profitability trade-off
-- At which discount levels do product categories experience diminishing
-- profitability or become unprofitable, despite higher sales volume?
-- ---------------------------------------------------------------------
-- Step A. Full table: profitability for every category and discount band
SELECT
    c.category_name,
    CASE
        WHEN oi.order_item_discount_rate = 0     THEN '1. 0%'
        WHEN oi.order_item_discount_rate <= 0.05 THEN '2. 1-5%'
        WHEN oi.order_item_discount_rate <= 0.10 THEN '3. 6-10%'
        WHEN oi.order_item_discount_rate <= 0.15 THEN '4. 11-15%'
        ELSE '5. 16-25%'
    END                                                   					AS discount_band,
    COUNT(*)                                               					AS order_lines,
    ROUND(AVG(oi.order_item_quantity), 2)                  					AS avg_quantity,
    ROUND(SUM(oi.order_item_total), 2)                     					AS net_sales,
    ROUND(SUM(oi.order_item_profit), 2)                 					AS total_profit,
    ROUND(AVG(oi.order_item_profit), 2)                 					AS avg_profit_per_line,
    ROUND(100 * SUM(oi.order_item_profit) / SUM(oi.order_item_total), 2)	AS profit_margin_pct,
    ROUND(100 * AVG((oi.order_item_profit) < 0), 2)          				AS loss_making_lines_pct
FROM order_items AS oi
JOIN orders      AS o ON o.order_id = oi.order_id
JOIN products    AS p ON p.product_card_id = oi.product_card_id
JOIN categories  AS c ON c.category_id = p.category_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY c.category_name, discount_band
ORDER BY c.category_name, discount_band;

-- Step B. Only the problem cases: category and band combinations with a negative margin, or where 
-- at least 1 in 4 orderx lines lose money (at least 30 order lines, so a few lines do not drive the result)
SELECT
    c.category_name,
    CASE
        WHEN oi.order_item_discount_rate = 0     THEN '1. 0%'
        WHEN oi.order_item_discount_rate <= 0.05 THEN '2. 1-5%'
        WHEN oi.order_item_discount_rate <= 0.10 THEN '3. 6-10%'
        WHEN oi.order_item_discount_rate <= 0.15 THEN '4. 11-15%'
        ELSE '5. 16-25%'
    END                                                    					AS discount_band,
    COUNT(*)                                               					AS order_lines,
    ROUND(SUM(oi.order_item_profit), 2)         AS total_profit,
    ROUND(100 * SUM(oi.order_item_profit) / SUM(oi.order_item_total), 2)	AS profit_margin_pct,
    ROUND(100 * AVG((oi.order_item_profit) < 0), 2)          				AS loss_making_lines_pct
FROM order_items AS oi
JOIN orders      AS o ON o.order_id = oi.order_id
JOIN products    AS p ON p.product_card_id = oi.product_card_id
JOIN categories  AS c ON c.category_id = p.category_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY c.category_name, discount_band
HAVING COUNT(*) >= 30
   AND (SUM(oi.order_item_profit) < 0 OR AVG(oi.order_item_profit < 0) >= 0.25)
ORDER BY profit_margin_pct ASC;

-- ---------------------------------------------------------------------
-- RQ2-3. Customer segment-based discount strategy
-- Which customer segment and product category combinations show the best balance between sales volume 
-- and profitability at different discount levels? 
-- Each band is compared with the same segment and category at 0-5% discount (the baseline).
-- ---------------------------------------------------------------------
WITH band_stats AS (
    SELECT
        cu.customer_segment,
        c.category_name,
        CASE
            WHEN oi.order_item_discount_rate <= 0.05 THEN '1. 0-5% (baseline)'
            WHEN oi.order_item_discount_rate <= 0.10 THEN '2. 6-10%'
            WHEN oi.order_item_discount_rate <= 0.15 THEN '3. 11-15%'
            ELSE '4. 16-25%'
        END                                                			AS discount_band,
        COUNT(*)                                           			AS order_lines,
        AVG(oi.order_item_quantity)                        			AS avg_quantity,
        SUM(oi.order_item_total)                           			AS net_sales,
        SUM(oi.order_item_profit)   								AS total_profit,
        SUM(oi.order_item_profit) / SUM(oi.order_item_total) 		AS profit_margin
    FROM order_items AS oi
    JOIN orders      AS o  ON o.order_id = oi.order_id
    JOIN customers   AS cu ON cu.customer_id = o.customer_id
    JOIN products    AS p  ON p.product_card_id = oi.product_card_id
    JOIN categories  AS c  ON c.category_id = p.category_id
    WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
    GROUP BY cu.customer_segment, c.category_name, discount_band
    HAVING COUNT(*) >= 30
)
SELECT
    b.customer_segment,
    b.category_name,
    b.discount_band,
    b.order_lines,
    ROUND(b.avg_quantity, 2)                               AS avg_quantity,
    ROUND(100 * (b.avg_quantity / base.avg_quantity - 1), 2)
                                                           AS quantity_change_vs_baseline_pct,
    ROUND(100 * b.profit_margin, 2)                        AS profit_margin_pct,
    ROUND(100 * (b.profit_margin - base.profit_margin), 2) AS margin_change_vs_baseline_pp,
    ROUND(b.net_sales, 2)                                  AS net_sales,
    ROUND(b.total_profit, 2)                               AS total_profit
FROM band_stats AS b
JOIN band_stats AS base
  ON  base.customer_segment = b.customer_segment
  AND base.category_name    = b.category_name
  AND base.discount_band    = '1. 0-5% (baseline)'
WHERE b.discount_band <> '1. 0-5% (baseline)'
ORDER BY quantity_change_vs_baseline_pct DESC, margin_change_vs_baseline_pp DESC;

-- RQ2-3 (summary). Same comparison at segment level only
SELECT
    cu.customer_segment,
    CASE
        WHEN oi.order_item_discount_rate <= 0.05 THEN '1. 0-5%'
        WHEN oi.order_item_discount_rate <= 0.10 THEN '2. 6-10%'
        WHEN oi.order_item_discount_rate <= 0.15 THEN '3. 11-15%'
        ELSE '4. 16-25%'
    END                                                    AS discount_band,
    COUNT(*)                                               AS order_lines,
    ROUND(AVG(oi.order_item_quantity), 2)                  AS avg_quantity,
    ROUND(SUM(oi.order_item_total), 2)                     AS net_sales,
    ROUND(100 * SUM(oi.order_item_profit) / SUM(oi.order_item_total), 2)
                                                           AS profit_margin_pct
FROM order_items AS oi
JOIN orders      AS o  ON o.order_id = oi.order_id
JOIN customers   AS cu ON cu.customer_id = o.customer_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY cu.customer_segment, discount_band
ORDER BY cu.customer_segment, discount_band;

-- ---------------------------------------------------------------------
-- RQ2-4. Discount effectiveness across geographical markets
-- How does discount effectiveness vary across geographical markets?
-- Output: one row per market and discount band
-- ---------------------------------------------------------------------
SELECT
    o.market,
    CASE
        WHEN oi.order_item_discount_rate = 0     THEN '1. 0%'
        WHEN oi.order_item_discount_rate <= 0.05 THEN '2. 1-5%'
        WHEN oi.order_item_discount_rate <= 0.10 THEN '3. 6-10%'
        WHEN oi.order_item_discount_rate <= 0.15 THEN '4. 11-15%'
        ELSE '5. 16-25%'
    END                                                    AS discount_band,
    COUNT(*)                                               AS order_lines,
    ROUND(AVG(oi.order_item_quantity), 2)                  AS avg_quantity,
    ROUND(SUM(oi.order_item_total), 2)                     AS net_sales,
    ROUND(100 * AVG(oi.order_item_profit_ratio), 2)        AS avg_profit_ratio_pct,
    ROUND(100 * SUM(oi.order_item_profit) / SUM(oi.order_item_total), 2)
                                                           AS profit_margin_pct
FROM order_items AS oi
JOIN orders      AS o ON o.order_id = oi.order_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY o.market, discount_band
ORDER BY o.market, discount_band;

-- ---------------------------------------------------------------------
-- RQ2-5. Quantity and profit margin as the discount rate rises
-- How do quantity and profit margin change as the discount rate rises?
-- ---------------------------------------------------------------------
-- Step A. By discount band
SELECT
    CASE
        WHEN oi.order_item_discount_rate = 0     THEN '1. 0%'
        WHEN oi.order_item_discount_rate <= 0.05 THEN '2. 1-5%'
        WHEN oi.order_item_discount_rate <= 0.10 THEN '3. 6-10%'
        WHEN oi.order_item_discount_rate <= 0.15 THEN '4. 11-15%'
        ELSE '5. 16-25%'
    END                                                    AS discount_band,
    COUNT(*)                                               AS order_lines,
    ROUND(AVG(oi.order_item_quantity), 2)                  AS avg_quantity,
    ROUND(SUM(oi.sales), 2)                                AS gross_sales,
    ROUND(SUM(oi.order_item_discount), 2)                  AS total_discount,
    ROUND(SUM(oi.order_item_total), 2)                     AS net_sales,
    ROUND(SUM(oi.order_item_profit), 2)                    
														   AS total_profit,
    ROUND(100 * SUM(oi.order_item_profit) / SUM(oi.order_item_total), 2)
                                                           AS profit_margin_pct,
    ROUND(100 * AVG(oi.order_item_profit < 0), 2)          
														   AS loss_making_lines_pct
FROM order_items AS oi
JOIN orders      AS o ON o.order_id = oi.order_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY discount_band
ORDER BY discount_band;

-- Step B. Same measures for each exact discount rate (0%, 1%, 2% ... 25%)
SELECT
    ROUND(100 * oi.order_item_discount_rate, 0)            AS discount_rate_pct,
    COUNT(*)                                               AS order_lines,
    ROUND(AVG(oi.order_item_quantity), 2)                  AS avg_quantity,
    ROUND(SUM(oi.order_item_total), 2)                     AS net_sales,
    ROUND(SUM(oi.order_item_profit), 2)                    AS total_profit,
    ROUND(100 * SUM(oi.order_item_profit) / SUM(oi.order_item_total), 2)
                                                           AS profit_margin_pct,
    ROUND(100 * AVG(oi.order_item_profit < 0), 2)          AS loss_making_lines_pct
FROM order_items AS oi
JOIN orders      AS o ON o.order_id = oi.order_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY ROUND(100 * oi.order_item_discount_rate, 0)
ORDER BY discount_rate_pct;