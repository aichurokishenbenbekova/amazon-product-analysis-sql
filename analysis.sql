-- -----------------------------------------------------------------
-- AMAZON PRODUCT ANALYSIS: pricing, discounts, quality, value
-- Database: sales.  Table: products. MySQL 8.0+ (used CTEs, window functions)
-- Run ONE query at a time.
--
-- Questions I tried to answer:
--   A. What are we working with?
--   B. Where do engagement and revenue come from?
--   C. Is discounting worth it, and where are we overdoing it and losing margin?
--   D. Does paying more mean better quality?
--   E. Which products deserve promotion?
--
-- In this analysis I use rating_count as a popularity signal because this table does not include units sold. 
-- It is imperfect since not every customer leaves a review, but this is closest demand measure available. 
-- For very rough revenue comparison I will use multiplication of discounted_price and rating_count, this does not represent actual revenue.
-- -----------------------------------------------------------------

USE sales;


-- -----------------------------------------------------------------
-- SECTION A: TABLE OVERVIEW  
-- In this section our objective is to observe the data?
-- -----------------------------------------------------------------

-- A1. Sanity check
-- I check the row count, unique ids, missing values and impossible values first so I do not build 
-- my analysis on wrong data. For exmaple, a sale price above listed price or negative discounts. 
SELECT COUNT(*) AS products,
       COUNT(DISTINCT product_id) AS unique_ids,
       SUM(rating IS NULL) AS null_ratings,
       SUM(rating_count IS NULL) AS null_rating_counts,
       SUM(discounted_price > actual_price) AS bad_price_order,
       SUM(actual_price <= 0 OR discounted_price <= 0) AS bad_prices,
       SUM(discount_percentage < 0 OR discount_percentage > 100) AS bad_discounts,
       ROUND(AVG(rating), 2) AS avg_rating,
       ROUND(AVG(discount_percentage), 2) AS avg_discount_pct
FROM products;

-- A2. Catalog mix by sub-category
-- I grouped sub_categories to understandwhat theu consist of before starting to compare categories. 
-- Product count and pct_of_catalog shows categories with most listings.
SELECT sub_category,
       COUNT(*) AS products_num,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)  AS pct_of_catalog,
       ROUND(AVG(rating), 2) AS avg_rating,
       ROUND(AVG(discounted_price), 0) AS avg_price
FROM products
GROUP BY sub_category
ORDER BY products_num DESC;


-- ------------------------------------------------------------------- 
-- SECTION B: DEMAND AND MONEY
-- In this section our objective is to find where do engagement and revenue come from?
-- -----------------------------------------------------------------

-- B1. Most-rated products
-- Rating_count is our popularity proxy. It shows which products draw the most engagement.
-- Also we can check if most popular products have good ratings.
SELECT product_name, sub_category, rating, rating_count
FROM products
WHERE rating_count IS NOT NULL
ORDER BY rating_count DESC, product_name
LIMIT 10;

-- B2. Estimated revenue per product (proxy)
-- Since we do not have units_sold column, rating_count becames a measure to find revenue_proxy. 
-- I multiply discounted_price by rating_count to bring price into the comparison: 1,000 reviews on a Rs 5,000
-- product may represent more money than 1,000 reviews on a Rs 100 product. It shows percent of estimated revenue for each of top 10 products.
SELECT product_name,
       sub_category,
       rating,
       rating_count,
       discounted_price,
       discounted_price * rating_count AS est_revenue_proxy,
       ROUND(100.0 * discounted_price * rating_count
             / SUM(discounted_price * rating_count) OVER (), 2) AS pct_of_total_proxy
FROM products
WHERE rating_count IS NOT NULL AND discounted_price IS NOT NULL
ORDER BY est_revenue_proxy DESC, product_name
LIMIT 10;

-- B3. Revenue proxy by sub-category vs share of catalog
-- Shows which categories carry Amazon sales. 
-- I compare every category's estimated revenue as a share of the total revenue proxy
-- to see which categories are under supplied. The general consideretion is: 
-- high percent of revenue and low percent of catalog means this category is under-supplied.
SELECT sub_category,
       COUNT(*) AS products,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)  AS pct_of_catalog,
       SUM(discounted_price * rating_count) AS est_revenue_proxy,
       ROUND(100.0 * SUM(discounted_price * rating_count)
             / SUM(SUM(discounted_price * rating_count)) OVER (), 1) AS pct_of_revenue_proxy,
       ROUND(AVG(rating), 2) AS avg_rating,
       ROUND(AVG(discount_percentage), 1) AS avg_discount
FROM products
WHERE rating_count IS NOT NULL AND discounted_price IS NOT NULL
GROUP BY sub_category
HAVING COUNT(*) >= 10
ORDER BY pct_of_revenue_proxy DESC;

-- B4. Concentration 
-- if a few products hold most of the ratings, the business depends on them.
-- Used ntile(10) to split into 10 similarly sized groups after sorting by rating_count. 
-- The goal is to see if small group of product generate a large share of reviews - thus customers.
-- Used CTE for clear code, and ntile(10) over() to split product into 10 buckets from highest  rating_count
-- without collapsing rows. 
-- To get cumulative percent I used running total window function divided by grand total window function 
-- to get concentration analysis. 

WITH ranked AS (
    SELECT rating_count,
           NTILE(10) OVER (ORDER BY rating_count DESC) AS decile
    FROM products
    WHERE rating_count IS NOT NULL
)
SELECT decile,
       COUNT(*) AS products,
       SUM(rating_count) AS total_ratings,
       ROUND(100.0 * SUM(rating_count) / SUM(SUM(rating_count)) OVER (), 1) AS pct_of_all_ratings,
       ROUND(100.0 * SUM(SUM(rating_count)) OVER (ORDER BY decile)/ SUM(SUM(rating_count)) OVER (), 1) AS cumulative_pct
FROM ranked
GROUP BY decile
ORDER BY decile;

-- B5. Top 3 products in each sub-category by rating_count
-- Used subqueries and window function (ROW_NUMBER) to find the market leaders per category.
-- The tie-breakers guarantee exactly 3 rows per category.
-- The conclusion we recieve is: In [sub-category], the leader is [product] with __ ratings.
SELECT sub_category, product_name, rating, rating_count, rnk
FROM (
    SELECT sub_category, product_name, rating, rating_count,
           ROW_NUMBER() OVER (PARTITION BY sub_category ORDER BY rating_count DESC, rating DESC, product_name
           ) AS rnk
    FROM products
    WHERE rating IS NOT NULL AND rating_count IS NOT NULL
) t
WHERE rnk <= 3
ORDER BY sub_category, rnk;

-- B6. Each product vs its category leader based on demand/popularity (rating_count)
-- Shows how strong the leader of the category is and the gap for each product in this category 
-- to reach the leader. Used window function lag() to pull the row above without join.
-- The idea we want to get is: "In [category], one product holds __% of all ratings."
SELECT
    sub_category,
    product_name,
    rating_count,
    RANK() OVER (PARTITION BY sub_category ORDER BY rating_count DESC) AS rnk,
    ROUND(
        100.0 * rating_count / SUM(rating_count) OVER (PARTITION BY sub_category), 1
    ) AS pct_of_category,
    MAX(rating_count) OVER (PARTITION BY sub_category) - rating_count AS gap_to_leader,
    LAG(rating_count) OVER (PARTITION BY sub_category ORDER BY rating_count DESC) - rating_count AS gap_to_next_above
FROM products
WHERE rating_count IS NOT NULL
ORDER BY sub_category, rnk;


-- -----------------------------------------------------------------
-- SECTION C: DISCOUNTING
-- In this section our objective is to understand if discounts are worth it and where are we overdoing them.
-- -----------------------------------------------------------------

-- C1. Average discount by sub-category
-- Why: shows which categories rely on discounts and sets the baseline for the next steps.
-- HAVING >= 10 skips tiny categories where the average is unstable.
-- we want to find categories that are discounteed the most and least.
SELECT sub_category,
       COUNT(*) AS products,
       ROUND(AVG(discount_percentage), 1) AS avg_discount
FROM products
GROUP BY sub_category
HAVING COUNT(*) >= 10
ORDER BY avg_discount DESC;

-- C2. Discount buckets vs rating and popularity
-- We want to test if deeper discounts relate to better ratings or more engagement. There are many categories
-- so I used bucketing with 20% range. I compare both avg rating(since rating is bounded using avg is fine) 
-- and review count(use both median and mean since review count is very broad): ratings give a quality signal 
-- while review counts give engagement. The data can be very skewed, which we wil consider in the next question. 
-- So it can show an association but it is not proof that discounts caused it. 

WITH base AS(
	SELECT
		CASE
			WHEN discount_percentage < 20 THEN '1: 0-19%'
			WHEN discount_percentage < 40 THEN '2: 20-39%'
			WHEN discount_percentage < 60 THEN '3: 40-59%'
			WHEN discount_percentage < 80 THEN '4: 60-79%'
			ELSE '5: 80%+'
		END AS discount_bucket,
		rating, 
		rating_count
	FROM products
	WHERE discount_percentage BETWEEN 0 and 100
		AND rating IS NOT NULL
        AND rating_count IS NOT NULL
), 
ranked AS(
	SELECT 
		discount_bucket, 
        rating, 
        rating_count, 
        COUNT(*) OVER (PARTITION BY discount_bucket) AS size_of_bucket, 
        ROW_NUMBER() OVER (PARTITION BY discount_bucket ORDER BY rating_count) AS rn 
	FROM base
)

SELECT 
	discount_bucket, 
	MAX(size_of_bucket) AS num_products,
    ROUND(AVG(rating), 2) AS avg_rating,
    ROUND(AVG(rating_count), 0) AS avg_rating_count, 
    ROUND(AVG(CASE WHEN rn IN (FLOOR((size_of_bucket+1)/2), CEIL((size_of_bucket+1)/2)) 
					THEN rating_count END), 0) AS median_rating_count
FROM ranked 
GROUP BY discount_bucket 
ORDER BY discount_bucket;
-- This query clearly showed that mean is much higher than median thus we can conclude that it is right skewed 
-- distribution. Thus median is a better representation for future exploritory analysis. 
    
-- C3. Diminishing returns: 10-point bands with the change from the previous band
-- C2 shows levels but not whether each extra slice of discount still pays off.
-- Raw rating_count is distorted by category because 5000 reviews on TV and 5000 revies on phone cable are different. 
-- so we first convert it to an index relative to the product's sub-category (1.0 = average for its category).
-- These numbers can be heavily side skewed rather than normally distributed. So we are going to use medean beacuse median is 
-- immune to outliers thus can also protect rupees_off form luxury items like TV. 
-- For clear code I am using CTEs several times to get medians, normalize products, and rank.
-- I will ignore bands under 15 products. This query is for exploratory analysis. It shows association not causation.
WITH base AS (
    SELECT
        sub_category,
        discount_percentage,
        rating,
        rating_count,
        actual_price - discounted_price AS rupees_off,
        FLOOR(discount_percentage / 10) * 10 AS band_start
    FROM products
    WHERE discount_percentage BETWEEN 0 AND 100
      AND rating_count IS NOT NULL
      AND rating IS NOT NULL
      AND actual_price IS NOT NULL
      AND discounted_price IS NOT NULL
),
-- 1. Sub-category medians for BOTH rating_count and rupees_off
cat_ranked AS (
    SELECT
        sub_category,
        rating_count,
        rupees_off,
        COUNT(*) OVER (PARTITION BY sub_category) AS cnt,
        ROW_NUMBER() OVER (PARTITION BY sub_category ORDER BY rating_count) AS rn_eng,
        ROW_NUMBER() OVER (PARTITION BY sub_category ORDER BY rupees_off) AS rn_rup
    FROM base
),
cat_median AS (
    SELECT
        sub_category,
        AVG(CASE WHEN rn_eng IN (FLOOR((cnt + 1) / 2), CEIL((cnt + 1) / 2)) THEN rating_count END) AS median_cat_ratings,
        AVG(CASE WHEN rn_rup IN (FLOOR((cnt + 1) / 2), CEIL((cnt + 1) / 2)) THEN rupees_off END) AS median_cat_rupees_off
    FROM cat_ranked
    GROUP BY sub_category
),
-- 2. Normalize both engagement and rupees_off against each product's sub-category median
idx AS (
    SELECT
        b.band_start,
        b.rating,
        1.0 * b.rating_count / NULLIF(c.median_cat_ratings, 0) AS engagement_index,
        1.0 * b.rupees_off / NULLIF(c.median_cat_rupees_off, 0) AS rupees_off_index
    FROM base b
    JOIN cat_median c
      ON b.sub_category = c.sub_category
),
-- 3. Rank each normalized metric inside each 10% discount band
band_ranked AS (
    SELECT
        band_start,
        engagement_index,
        rupees_off_index,
        rating,
        COUNT(*) OVER (PARTITION BY band_start) AS cnt,
        ROW_NUMBER() OVER (PARTITION BY band_start ORDER BY engagement_index) AS rn_eng,
        ROW_NUMBER() OVER (PARTITION BY band_start ORDER BY rupees_off_index) AS rn_rup,
        ROW_NUMBER() OVER (PARTITION BY band_start ORDER BY rating) AS rn_rat
    FROM idx
),
agg AS (
    SELECT
        band_start,
        MAX(cnt) AS products,
        ROUND(AVG(CASE WHEN rn_eng IN (FLOOR((cnt + 1) / 2), CEIL((cnt + 1) / 2)) THEN engagement_index END), 2) AS median_engagement_index,
        ROUND(AVG(CASE WHEN rn_rat IN (FLOOR((cnt + 1) / 2), CEIL((cnt + 1) / 2)) THEN rating END), 2) AS median_rating,
        ROUND(AVG(CASE WHEN rn_rup IN (FLOOR((cnt + 1) / 2), CEIL((cnt + 1) / 2)) THEN rupees_off_index END), 2) AS median_rupees_off_index
    FROM band_ranked
    GROUP BY band_start
    HAVING MAX(cnt) >= 15
)
SELECT
    CONCAT(band_start, '-', band_start + 9, '%') AS discount_band,
    products,
    median_engagement_index,
    ROUND(
        median_engagement_index - LAG(median_engagement_index) OVER (ORDER BY band_start),
        2
    ) AS engagement_gain_vs_prev_band,
    median_rating,
    median_rupees_off_index,
    ROUND(
        median_rupees_off_index - LAG(median_rupees_off_index) OVER (ORDER BY band_start),
        2
    ) AS extra_rupee_cost_index_gain
FROM agg
ORDER BY band_start;




-- C4. The specific jump: ~40% off vs 60%+ off, inside each sub-category which reduces product mix and answer distortion, thus 
-- produce more accurate results. No indexes needed since the question is:
-- Among phone cables, do 60%+ off cables get more ratings than 30-49% off cables?
SELECT sub_category,
       SUM(discount_percentage BETWEEN 30 AND 49) AS mid_n,
       SUM(discount_percentage >= 60) AS deep_n,
       ROUND(AVG(CASE WHEN discount_percentage BETWEEN 30 AND 49 THEN rating_count END)) AS rc_mid,
       ROUND(AVG(CASE WHEN discount_percentage >= 60 THEN rating_count END)) AS rc_deep,
       ROUND(AVG(CASE WHEN discount_percentage >= 60 THEN rating_count END)
           / AVG(CASE WHEN discount_percentage BETWEEN 30 AND 49 THEN rating_count END), 2) AS deep_vs_mid_ratio
FROM products
WHERE rating_count IS NOT NULL
GROUP BY sub_category
HAVING mid_n >= 3 AND deep_n >= 3
ORDER BY deep_vs_mid_ratio;


-- -----------------------------------------------------------------
-- SECTION D: PRICE AND VALUE  (does paying more buy better quality?)
-- -----------------------------------------------------------------

-- D1. Biggest savings (rupees and %)
-- Why: rupee savings are bigger for more expensive products, so the % column keeps the list fair.
-- We use it to check whether the biggest % savings look suspicious for possible inflated prices. 
-- High savings and veru high savings_pct products show a pattern of inflated list price, while 
-- high savings but modest savings_pct shows possibly expensive products like TV. 
SELECT product_name,
       actual_price - discounted_price AS savings,
       ROUND(100 * (actual_price - discounted_price) / actual_price, 1) AS savings_pct
FROM products
WHERE actual_price > 0
ORDER BY savings DESC
LIMIT 15;

-- D2. Price tiers: Budget / Mid-range / Premium
-- Why: NTILE(3) splits products into equal thirds by price, so each tier has enough data
-- and the tiers adapt to this dataset.
-- The main idea is to get ratings that are similar across tiers, so paying more does / doesn't buy better
-- perceived quality. Budget products get the most ratings.
WITH tiered AS (
    SELECT *,
           NTILE(3) OVER (ORDER BY discounted_price) AS tier_no
    FROM products
    WHERE discounted_price IS NOT NULL AND rating IS NOT NULL
)
SELECT CASE tier_no WHEN 1 THEN 'Budget' WHEN 2 THEN 'Mid-range' ELSE 'Premium' END AS tier,
       COUNT(*) AS num_products,
       MIN(discounted_price) AS min_price,
       MAX(discounted_price) AS max_price,
       ROUND(AVG(rating), 2)AS avg_rating,
       ROUND(AVG(rating_count), 0) AS avg_rating_count,
       ROUND(AVG(discount_percentage), 1) AS avg_discount
FROM tiered
GROUP BY tier_no
ORDER BY tier_no;

-- D3. Best product in each tier
-- This query gives a "best value" pick per price level. rating_count >= 50 removes noisy ratings.
-- Consider as recommended picks.
WITH tiered AS (
    SELECT *, NTILE(3) OVER (ORDER BY discounted_price) AS tier_no
    FROM products
    WHERE discounted_price IS NOT NULL AND rating IS NOT NULL
),
ranked AS (
    SELECT product_name, tier_no, rating, rating_count, discounted_price,
           ROW_NUMBER() OVER (PARTITION BY tier_no
                              ORDER BY rating DESC, rating_count DESC) AS rnk
    FROM tiered
    WHERE rating_count >= 50
)
SELECT tier_no, product_name, rating, rating_count, discounted_price
FROM ranked
WHERE rnk <= 3
ORDER BY tier_no, rnk;


-- -----------------------------------------------------------------
-- SECTION E: QUALITY AND DISCOVERY  (which products deserve promotion?)
-- -----------------------------------------------------------------

-- E1. Top 3 per sub-category by weighted rating
-- Main issue is that 4.8 from 5 reviews shouldn't beat a 4.6 from 5,000. Solved it by using hhe Bayesian rating,
-- which pulls low-count ratings toward the global average. The "50"(taken arbitrary on our own choice) is how many reviews
-- we treat as trustworthy, and it can be tuned.
-- Compare with B5. Differences show where popularity and quality disagree and why we want to use weighted measures.
WITH overall AS (
    SELECT AVG(rating) AS global_avg FROM products WHERE rating IS NOT NULL
),
scored AS (
    SELECT p.sub_category, p.product_name, p.rating, p.rating_count,
           (p.rating_count * p.rating + 50 * o.global_avg) / (p.rating_count + 50) AS adj_rating
    FROM products p CROSS JOIN overall o
    WHERE p.rating IS NOT NULL AND p.rating_count IS NOT NULL
)
SELECT sub_category, product_name, rating, rating_count,
       ROUND(adj_rating, 2) AS adj_rating, rnk
FROM (
    SELECT *, DENSE_RANK() OVER (PARTITION BY sub_category ORDER BY adj_rating DESC) AS rnk
    FROM scored
) t
WHERE rnk <= 3
ORDER BY sub_category, rnk;

-- -----------------------------------------------------------------
-- CONCLUSION AND CAVEATS
--  * Rating_count and price x rating_count are proxies, not real sales or revenue.
--  * Everything here is correlation. Sellers often discount weak products to move them.
--  * There is no time dimension, so we can't see what happened when a discount changed.
--  * Margin is unknown. "Discount given" is list price minus sale price, and list prices
--    can be inflated.
--  * We should treat top products for promotion and over-discounting lists as candidates to test (A/B test), not proof.
-- -----------------------------------------------------------------
