# Amazon Product Analysis: Pricing, Discounts, Quality and Value

A SQL analysis of an Amazon product catalog, looking at where engagement comes from, whether discounting pays off, and which products deserve promotion.

## Questions

- **A.** What are we working with?
- **B.** Where do engagement and revenue come from?
- **C.** Is discounting worth it, and where might we be overdoing it?
- **D.** Does paying more mean better quality?
- **E.** Which products deserve promotion?

## Data

The script reads one table, `products`, in a database named `sales`.

| Column | Meaning |
|---|---|
| `product_id` | Product identifier |
| `product_name` | Product name |
| `sub_category` | Product sub-category |
| `actual_price` | List price (₹) |
| `discounted_price` | Sale price (₹) |
| `discount_percentage` | Discount, 0 to 100 |
| `rating` | Average customer rating |
| `rating_count` | Number of ratings |

## How to run

1. Use MySQL 8.0 or later (the script needs CTEs and window functions).
2. Install the packages: `pip install pandas sqlalchemy pymysql`. Create a MySQL database named `sales`, put `amazon.csv` in the project folder and run `python load_data.py`.
3. Open `analysis.sql`, run `USE sales;`, then run **one query at a time**.
4. Start with A1 to check data quality before trusting later results.

## What's in the script

| Query | What it does |
|---|---|
| A1 | Checks row counts, unique IDs, missing ratings and invalid prices or discounts |
| A2 | Shows the catalog mix by sub-category |
| B1 | Lists the 10 most-rated products |
| B2 | Lists the top 10 products by estimated revenue proxy |
| B3 | Compares each sub-category's share of the proxy with its share of the catalog |
| B4 | Measures how concentrated ratings are, by decile |
| B5 | Finds up to 3 most-rated products in each sub-category |
| B6 | Compares each product with its sub-category leader |
| C1 | Shows average discount by sub-category |
| C2 | Compares ratings and rating counts across 20-point discount buckets |
| C3 | Looks for diminishing returns across 10-point discount bands |
| C4 | Compares 30–49% with 60%+ discounts inside each sub-category |
| D1 | Lists the 15 biggest savings in rupees |
| D2 | Compares Budget, Mid-range and Premium price tiers |
| D3 | Picks the top-rated products in each tier (at least 50 ratings) |
| E1 | Ranks the top products per sub-category by weighted rating |

## Method notes

- **Popularity proxy:** the table has no units sold, so `rating_count` stands in for demand.
- **Revenue proxy:** `discounted_price × rating_count`. It is useful for rough comparison only and is not actual revenue.
- **Medians:** rating counts are right-skewed, so C2 and C3 use medians.
- **Category normalization:** C3 divides rating counts and rupee discounts by their sub-category medians, so that 1.0 means typical for that category.
- **Weighted rating:** E1 uses `(n × rating + 50 × global_average) / (n + 50)`, where `n` is the rating count. This stops products with very few ratings from dominating. The value 50 is a tunable choice.

## Limitations

- The proxies are not real sales or revenue.
- The results show correlation, not causation. Sellers may discount weak products to move them.
- There is no time dimension, so the effect of changing a discount can't be observed.
- Margin is unknown, and list prices may be inflated.
- Promotion and over-discounting candidates should be A/B tested before acting on them.
