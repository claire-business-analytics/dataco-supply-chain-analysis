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
-- RQ3. Profit drivers in the product and market portfolio
-- #####################################################################

-- ---------------------------------------------------------------------
-- RQ3-1. Which products are loss-making?
-- Which products have negative total profit?
-- ---------------------------------------------------------------------
SELECT
    p.product_card_id,
    p.product_name,
    ROUND(SUM(oi.order_item_total), 2)  							AS total_net_sales,
    ROUND(SUM(oi.order_item_profit), 2) AS total_profit,
    ROUND(100 * SUM(oi.order_item_profit) / SUM(oi.order_item_total), 2) 
																	AS profit_margin_pct,
    COUNT(*)                            							AS line_item_count
FROM order_items AS oi
JOIN orders AS o
    ON oi.order_id = o.order_id
JOIN products AS p
    ON oi.product_card_id = p.product_card_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY
    p.product_card_id,
    p.product_name
HAVING SUM(oi.order_item_profit) < 0
ORDER BY total_profit ASC;

-- RQ3 Sub 1 (extra). Lowest-margin products with real volume (at least 100
-- order lines), since products with only a few lines can turn negative by chance
SELECT
    p.product_card_id,
    p.product_name,
    COUNT(*)                                               AS order_lines,
    ROUND(SUM(oi.order_item_total), 2)                     AS net_sales,
    ROUND(SUM(oi.order_item_profit), 2)                    
														   AS total_profit,
    ROUND(100 * SUM(oi.order_item_profit) / SUM(oi.order_item_total), 2)
                                                           AS profit_margin_pct
FROM order_items AS oi
JOIN orders      AS o ON o.order_id = oi.order_id
JOIN products    AS p ON p.product_card_id = oi.product_card_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY p.product_card_id, p.product_name
HAVING COUNT(*) >= 100
ORDER BY profit_margin_pct ASC
LIMIT 10;

-- ---------------------------------------------------------------------
-- RQ3-2. How do market profits change over time?
-- How do sales and profit by market vary by year?
-- ---------------------------------------------------------------------
-- Step A. One row per year and market. active_months shows how many months the
-- market has orders in that year (most months contain only one market), so
-- profit_per_active_month and profit_margin_pct are the fair comparisons.
SELECT
    YEAR(o.order_date)                                   			AS order_year,
    o.market,
    COUNT(DISTINCT DATE_FORMAT(o.order_date, '%Y-%m'))   			AS active_months,
    ROUND(SUM(oi.order_item_total), 2)                   			AS total_net_sales,
    ROUND(SUM(oi.order_item_profit), 2) AS total_profit,
    ROUND(SUM(oi.order_item_profit)
          / COUNT(DISTINCT DATE_FORMAT(o.order_date, '%Y-%m')), 2)  AS profit_per_active_month,
    ROUND(100 * SUM(oi.order_item_profi) / SUM(OI.order_item_total), 2) AS profit_margin_pct
FROM order_items AS oi
JOIN orders AS o
    ON oi.order_id = o.order_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY
    YEAR(o.order_date),
    o.market
ORDER BY
    o.market,
    order_year;

-- Step B. Overall monthly sales and profit (all markets together)
SELECT
    DATE_FORMAT(o.order_date, '%Y-%m')                     					AS order_month,
    GROUP_CONCAT(DISTINCT o.market ORDER BY o.market)      					AS markets_in_month,
    ROUND(SUM(oi.order_item_total), 2)                     					AS net_sales,
    ROUND(SUM(oi.order_item_profit), 2)         AS total_profit,
    ROUND(100 * SUM(oi.order_item_profit) / SUM(oi.order_item_total), 2)
																			AS profit_margin_pct
FROM order_items AS oi
JOIN orders      AS o ON o.order_id = oi.order_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY DATE_FORMAT(o.order_date, '%Y-%m')
ORDER BY order_month;

-- ---------------------------------------------------------------------
-- RQ3-3. Which departments generate the most sales and profit?
-- ---------------------------------------------------------------------
SELECT
    RANK() OVER (ORDER BY SUM(oi.order_item_profit) DESC)  AS profit_rank,
    d.department_name,
    COUNT(*)                                               				AS order_lines,
    ROUND(SUM(oi.order_item_total), 2)                     				AS net_sales,
    ROUND(SUM(oi.order_item_profit), 2)     AS total_profit,
    ROUND(100 * SUM(oi.order_item_profit) / SUM(oi.order_item_total), 2)
																		AS profit_margin_pct,
    ROUND(100 * SUM(oi.order_item_total) / SUM(SUM(oi.order_item_total))  OVER (), 2)
																		AS share_of_sales_pct,
    ROUND(100 * SUM(oi.order_item_profit) / SUM(SUM(oi.order_item_profit)) OVER (), 2)
																		AS share_of_profit_pct
FROM order_items AS oi
JOIN orders      AS o ON o.order_id = oi.order_id
JOIN products    AS p ON p.product_card_id = oi.product_card_id
JOIN categories  AS c ON c.category_id = p.category_id
JOIN departments AS d ON d.department_id = c.department_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY d.department_name
ORDER BY profit_rank;

-- ---------------------------------------------------------------------
-- RQ3-4. Which product categories generate the most sales and profit?
-- ---------------------------------------------------------------------
SELECT
    RANK() OVER (ORDER BY SUM(oi.order_item_profit) DESC)  AS profit_rank,
    c.category_name,
    d.department_name,
    COUNT(*)                                               AS order_lines,
    ROUND(SUM(oi.order_item_total), 2)                     AS net_sales,
    ROUND(SUM(oi.order_item_profit), 2)                    
														   AS total_profit,
    ROUND(100 * SUM(oi.order_item_profit) / SUM(oi.order_item_total), 2)
                                                           AS profit_margin_pct,
    ROUND(100 * SUM(oi.order_item_profit) / SUM(SUM(oi.order_item_profit)) OVER (), 2)
                                                           AS share_of_profit_pct,
    ROUND(100 * SUM(SUM(oi.order_item_profit)) OVER (ORDER BY SUM(oi.order_item_profit) DESC)
              / SUM(SUM(oi.order_item_profit)) OVER (), 2) AS cumulative_profit_share_pct
FROM order_items AS oi
JOIN orders      AS o ON o.order_id = oi.order_id
JOIN products    AS p ON p.product_card_id = oi.product_card_id
JOIN categories  AS c ON c.category_id = p.category_id
JOIN departments AS d ON d.department_id = c.department_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY c.category_name, d.department_name
ORDER BY profit_rank;

-- ---------------------------------------------------------------------
-- RQ3-5. Which markets and categories generate the most profit?
-- Which market-category combinations contribute the most sales and profit?
-- ---------------------------------------------------------------------
SELECT
    RANK() OVER (ORDER BY SUM(oi.order_item_profit) DESC)  AS overall_profit_rank,
    o.market,
    c.category_name,
    RANK() OVER (PARTITION BY o.market ORDER BY SUM(oi.order_item_profit) DESC)			AS rank_within_market,
    COUNT(*)                                               								AS order_lines,
    ROUND(SUM(oi.order_item_total), 2)                     								AS net_sales,
    ROUND(SUM(oi.order_item_profit), 2)                   						 		AS total_profit,
    ROUND(100 * SUM(oi.order_item_profit) / SUM(oi.order_item_total), 2)				AS profit_margin_pct
FROM order_items AS oi
JOIN orders      AS o ON o.order_id = oi.order_id
JOIN products    AS p ON p.product_card_id = oi.product_card_id
JOIN categories  AS c ON c.category_id = p.category_id
WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
GROUP BY o.market, c.category_name
ORDER BY overall_profit_rank;

-- RQ3-5 (extra). Same category, different result by market: 
-- categories whose margin gap between their best and worst market is largest
-- (markets with at least 100 order lines in that category)
WITH mc AS (
    SELECT
        c.category_name,
        o.market,
        SUM(oi.order_item_profit) / SUM(oi.order_item_total) AS margin
    FROM order_items AS oi
    JOIN orders      AS o ON o.order_id = oi.order_id
    JOIN products    AS p ON p.product_card_id = oi.product_card_id
    JOIN categories  AS c ON c.category_id = p.category_id
    WHERE o.order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
    GROUP BY c.category_name, o.market
    HAVING COUNT(*) >= 100
)
SELECT
    category_name,
    COUNT(*)                                               AS markets,
    ROUND(100 * MAX(margin), 2)                            AS best_market_margin_pct,
    ROUND(100 * MIN(margin), 2)                            AS worst_market_margin_pct,
    ROUND(100 * (MAX(margin) - MIN(margin)), 2)            AS margin_gap_pp
FROM mc
GROUP BY category_name
HAVING COUNT(*) >= 2
ORDER BY margin_gap_pp DESC
LIMIT 10;